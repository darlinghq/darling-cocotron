/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Events posted to other processes. There is no window server that all events go through: a process that reads its event
// stream has a Mach port for the events other processes post to it, and the poster sends them there directly.
//
// The port is a per-PID service of launchd. launchd files it under the process that the audit token of the registration
// names, and finds it under that process ID only, so no process can take the events meant for another one.
//
// Any process of the container can send to the port. What it says about itself is not believed: the source process of an
// event is the one in the audit trailer of its message.

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSAutoreleasePool.h>
#include <bootstrap_priv.h>
#include <mach/mach.h>
#include <pthread.h>
#include <servers/bootstrap.h>
#include <stdlib.h>
#include <sys/event.h>
#include <unistd.h>
#ifdef __BLOCKS__
#include <dispatch/dispatch.h>
#endif
#include "CGEventTapInternal.h"
#import "CGEventObjC.h"

#define kServiceName "org.darlinghq.CoreGraphics.events"
#define kPostedEventMessage 0x43475045 // "CGPE"
// How long to wait for a process that has not taken the last 1024 events. After that the event is dropped, and so are the
// next ones without waiting, until the process takes events again.
#define kSendTimeoutMs 100

// The event follows as CGEventCreateData() writes it, which leaves out what is here. Little endian.
typedef struct {
	mach_msg_header_t header;
	uint32_t length;
	int32_t sourceStateID;
	int64_t sourceUserData;
	uint32_t unicodeDerived;
	uint32_t reserved;
} PostedEventMessage;

static mach_port_t g_port;

static void deliver(const PostedEventMessage* message, const mach_msg_audit_trailer_t* trailer)
{
	if (message->header.msgh_id != kPostedEventMessage || (message->header.msgh_bits & MACH_MSGH_BITS_COMPLEX) ||
		message->header.msgh_size < sizeof(*message) || trailer->msgh_trailer_size < sizeof(*trailer))
		return;
	uint32_t length = CFSwapInt32LittleToHost(message->length);
	if (length > message->header.msgh_size - sizeof(*message))
		return;

	CFDataRef data = CFDataCreate(NULL, (const UInt8*) (message + 1), length);
	CGEvent* event = (CGEvent*) CGEventCreateFromData(NULL, data);
	CFRelease(data);
	if (event == nil)
		return;

	event->_fields[kCGEventSourceUnixProcessID] = trailer->msgh_audit.val[5];
	event->_fields[kCGEventTargetUnixProcessID] = getpid();
	event->_fields[kCGEventSourceStateID] = (int32_t) CFSwapInt32LittleToHost((uint32_t) message->sourceStateID);
	event->_fields[kCGEventSourceUserData] = (int64_t) CFSwapInt64LittleToHost((uint64_t) message->sourceUserData);
	event->_unicodeDerived = message->unicodeDerived != 0;
	// An event that the poster got from its own window system names a window and an input of that connection
	static const CGEventField connectionFields[] = {
		kCGSEventNativeWindow, kCGSEventInputSerial, kCGSEventNativeLocationX, kCGSEventNativeLocationY,
		kCGSEventPostedLocationX, kCGSEventPostedLocationY, kCGSEventTapsOnly, kCGSMouseEventWindowKeyState,
	};
	for (size_t i = 0; i < sizeof(connectionFields) / sizeof(connectionFields[0]); i++)
		event->_fields[connectionFields[i]] = 0;

	_CGEventPostToPipeline((CGEventRef) event, kCGSessionEventTap, getpid(), false);
	CFRelease(event);
}

// Takes the messages of the port, until there is none (MACH_RCV_TIMEOUT) or for ever (0)
static void receiveEvents(mach_msg_option_t option)
{
	const mach_msg_option_t options = MACH_RCV_MSG | MACH_RCV_LARGE | option |
		MACH_RCV_TRAILER_TYPE(MACH_MSG_TRAILER_FORMAT_0) | MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT);
	mach_msg_size_t capacity = 4096;
	mach_msg_header_t* message = malloc(capacity);

	while (message != NULL)
	{
		kern_return_t kr = mach_msg(message, options, 0, capacity, g_port, 0, MACH_PORT_NULL);
		if (kr == MACH_RCV_TOO_LARGE)
		{
			capacity = message->msgh_size + MAX_TRAILER_SIZE;
			free(message);
			message = malloc(capacity);
			continue;
		}
		if (kr != KERN_SUCCESS)
			break;
		NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
		deliver((const PostedEventMessage*) message,
			(const mach_msg_audit_trailer_t*) ((const char*) message + round_msg(message->msgh_size)));
		mach_msg_destroy(message);
		[pool drain];
	}
	free(message);
}

// launchd keeps a per-PID service in the context of the process that registers it, and looks it up in that of the caller.
// A program started by LaunchServices is in another one than a program started by a shell. All processes of a user meet in
// the per-user context; which user that is launchd takes from the audit token.
static mach_port_t g_context;

static void findContext(void)
{
	if (geteuid() == 0 || bootstrap_look_up_per_user(bootstrap_port, NULL, 0, &g_context) != KERN_SUCCESS || g_context == MACH_PORT_NULL)
		g_context = bootstrap_port;
}

static mach_port_t serviceContext(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	pthread_once(&once, findContext);
	return g_context;
}

static void* openPort(void* unused)
{
	mach_port_limits_t limits = { .mpl_qlimit = MACH_PORT_QLIMIT_LARGE };
	mach_port_t port = MACH_PORT_NULL;

	if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port) != KERN_SUCCESS)
		return NULL;
	mach_port_set_attributes(mach_task_self(), port, MACH_PORT_LIMITS_INFO, (mach_port_info_t) &limits, MACH_PORT_LIMITS_INFO_COUNT);
	mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND);
	kern_return_t kr = bootstrap_register2(serviceContext(), kServiceName, port, BOOTSTRAP_PER_PID_SERVICE);
	mach_port_deallocate(mach_task_self(), port); // the registration has its own right
	if (kr != KERN_SUCCESS)
	{
		mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
		return NULL;
	}
	g_port = port;
#ifdef __BLOCKS__
	dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV, port, 0,
		dispatch_queue_create("org.darlinghq.CoreGraphics.events", NULL));
	dispatch_source_set_event_handler(source, ^{ receiveEvents(MACH_RCV_TIMEOUT); });
	dispatch_resume(source);
#else
	receiveEvents(0);
#endif
	return NULL;
}

// Input must not wait for launchd, which can be busy for seconds
static void openPortInBackground(void)
{
#ifdef __BLOCKS__
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ openPort(NULL); });
#else
	pthread_t thread;
	if (pthread_create(&thread, NULL, openPort, NULL) == 0)
		pthread_detach(thread);
#endif
}

void _CGEventPortOpen(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	pthread_once(&once, openPortInBackground);
}

// The ports of the processes that events were posted to. A port can outlive its process, if that gave the receive right to
// another one, so a port is forgotten when the process ends, not when the port dies.
static pthread_mutex_t g_targetsLock = PTHREAD_MUTEX_INITIALIZER;
typedef struct {
	pid_t pid;
	mach_port_t port;
	bool stalled;
} Target;
static Target g_targets[16];
static unsigned g_nextTarget;
static int g_exits = -1; // kqueue that tells when a process ends that events were posted to

static Target* targetLocked(pid_t pid)
{
	const unsigned count = sizeof(g_targets) / sizeof(g_targets[0]);
	const struct timespec now = { 0, 0 };
	mach_port_t port = MACH_PORT_NULL;
	struct kevent change;

	while (kevent(g_exits, NULL, 0, &change, 1, &now) == 1)
	{
		for (unsigned i = 0; i < count; i++)
		{
			if (g_targets[i].pid == (pid_t) change.ident && g_targets[i].port != MACH_PORT_NULL)
			{
				mach_port_deallocate(mach_task_self(), g_targets[i].port);
				g_targets[i].port = MACH_PORT_NULL;
			}
		}
	}
	for (unsigned i = 0; i < count; i++)
	{
		if (g_targets[i].pid == pid && g_targets[i].port != MACH_PORT_NULL)
			return &g_targets[i];
	}
	// Before the look-up: a process that ends after it is noticed
	if (g_exits < 0)
		g_exits = kqueue();
	EV_SET(&change, pid, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
	if (kevent(g_exits, &change, 1, NULL, 0, NULL) != 0)
		return NULL;
	if (bootstrap_look_up2(serviceContext(), kServiceName, &port, pid, BOOTSTRAP_PER_PID_SERVICE) != KERN_SUCCESS)
		return NULL;
	unsigned slot = g_nextTarget++ % count;
	if (g_targets[slot].port != MACH_PORT_NULL)
		mach_port_deallocate(mach_task_self(), g_targets[slot].port);
	g_targets[slot] = (Target) { .pid = pid, .port = port };
	return &g_targets[slot];
}

void _CGEventSendToProcess(CGEventRef event, pid_t pid)
{
	const CGEvent* e = (const CGEvent*) event;
	CFDataRef data = CGEventCreateData(NULL, event);
	const uint32_t length = (uint32_t) CFDataGetLength(data);
	const mach_msg_size_t size = (sizeof(PostedEventMessage) + length + 3) & ~3u;
	PostedEventMessage* message = calloc(1, size);

	if (message != NULL)
	{
		CFDataGetBytes(data, CFRangeMake(0, length), (UInt8*) (message + 1));

		// The events of one thread arrive in order: the lock is held until the event is in the queue
		pthread_mutex_lock(&g_targetsLock);
		for (int attempt = 0; attempt < 2; attempt++)
		{
			Target* target = targetLocked(pid);
			if (target == NULL)
				break;
			message->header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
			message->header.msgh_size = size;
			message->header.msgh_remote_port = target->port;
			message->header.msgh_id = kPostedEventMessage;
			message->length = CFSwapInt32HostToLittle(length);
			message->sourceStateID = (int32_t) CFSwapInt32HostToLittle((uint32_t) e->_fields[kCGEventSourceStateID]);
			message->sourceUserData = (int64_t) CFSwapInt64HostToLittle((uint64_t) e->_fields[kCGEventSourceUserData]);
			message->unicodeDerived = CFSwapInt32HostToLittle(e->_unicodeDerived ? 1 : 0);
			kern_return_t kr = mach_msg(&message->header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, size, 0, MACH_PORT_NULL,
				target->stalled ? 0 : kSendTimeoutMs, MACH_PORT_NULL);
			target->stalled = kr == MACH_SEND_TIMED_OUT;
			// A message that was not queued comes back with the send right it carried
			if (kr == MACH_SEND_TIMED_OUT)
				mach_msg_destroy(&message->header);
			if (kr != MACH_SEND_INVALID_DEST)
				break;
			// The port is gone; the process may have a new one
			mach_port_deallocate(mach_task_self(), target->port);
			target->port = MACH_PORT_NULL;
		}
		pthread_mutex_unlock(&g_targetsLock);
		free(message);
	}
	CFRelease(data);
}
