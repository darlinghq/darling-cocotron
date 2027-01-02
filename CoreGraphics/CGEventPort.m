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
//
// The same port serves the event taps (CGEventTap.m). A process with taps registers it under a second name, and says by a
// libnotify name that its taps have changed. The other processes then look the name up for every process ID and ask each
// process they find for its taps. Nobody waits for the list, and one process that does not answer keeps no other from
// being known. The process that has an event sends it to the tap's process, which answers with a message to the port of
// the asker. The processes of a tap must be of the same user, as the audit trailers say.

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSAutoreleasePool.h>
#include <bootstrap_priv.h>
#include <libproc.h>
#include <mach/mach.h>
#include <mach/notify.h>
#include <notify.h>
#include <pthread.h>
#include <servers/bootstrap.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <time.h>
#include <unistd.h>
#ifdef __BLOCKS__
#include <dispatch/dispatch.h>
#endif
#include "CGEventTapInternal.h"
#import "CGEventObjC.h"

#define kServiceName "org.darlinghq.CoreGraphics.events"
#define kTapServiceName "org.darlinghq.CoreGraphics.event-taps"
#define kTapChangeName "org.darlinghq.CoreGraphics.event-taps.change"
enum {
	kPostedEventMessage = 0x43475045, // "CGPE"
	kTapEventMessage, // an event for a tap of the receiver, with a right to send the answer
	kTapAnswerMessage,
	kTapPostMessage, // an event posted from the callback, for behind the tap
	kTapTimeoutMessage, // with a right to send the list
	kListTapsMessage, // with a right to send the list
	kTapListMessage, // CGEventTapDescription, `length` bytes of them
	kActivationTokenMessage, // the characters of a token of the compositor
};
// How long to wait for a process that has not taken the last 1024 events. After that the event is dropped, and so are the
// next ones without waiting, until the process takes events again.
#define kSendTimeoutMs 100

// The event follows as CGEventCreateData() writes it, which leaves out what is here. Little endian, and the same layout in
// all slices.
typedef struct {
	mach_msg_header_t header;
	uint32_t length;
	int32_t sourceStateID;
	int64_t sourceUserData;
	uint32_t unicodeDerived;
	uint32_t tapId;
	uint32_t flags; // kCGTapEvent… of an event for a tap, kCGTapAnswer… of an answer
	uint32_t seq;
	uint64_t pass;
	int32_t sourcePid; // of an event for a tap: the process that posted it, 0 for the window system
	uint32_t reserved;
} EventMessage;

static mach_port_t g_port;
static int g_changeToken = -1;

static void scanTaps(void);

static EventMessage* createMessage(mach_msg_id_t identifier, CGEventRef event, uint32_t tapId, uint32_t flags, CGTapTicket ticket)
{
	const CGEvent* e = (const CGEvent*) event;
	CFDataRef data = event != NULL ? CGEventCreateData(NULL, event) : NULL;
	const uint32_t length = data != NULL ? (uint32_t) CFDataGetLength(data) : 0;
	const mach_msg_size_t size = (sizeof(EventMessage) + length + 3) & ~3u;
	EventMessage* message = calloc(1, size);

	if (message != NULL)
	{
		message->header.msgh_size = size;
		message->header.msgh_id = identifier;
		message->length = CFSwapInt32HostToLittle(length);
		message->tapId = CFSwapInt32HostToLittle(tapId);
		message->flags = CFSwapInt32HostToLittle(flags);
		message->seq = CFSwapInt32HostToLittle(ticket.seq);
		message->pass = CFSwapInt64HostToLittle(ticket.pass);
	}
	if (message != NULL && data != NULL)
	{
		CFDataGetBytes(data, CFRangeMake(0, length), (UInt8*) (message + 1));
		message->sourceStateID = (int32_t) CFSwapInt32HostToLittle((uint32_t) e->_fields[kCGEventSourceStateID]);
		message->sourceUserData = (int64_t) CFSwapInt64HostToLittle((uint64_t) e->_fields[kCGEventSourceUserData]);
		message->sourcePid = (int32_t) CFSwapInt32HostToLittle((uint32_t) e->_fields[kCGEventSourceUnixProcessID]);
		message->unicodeDerived = CFSwapInt32HostToLittle(e->_unicodeDerived ? 1 : 0);
	}
	if (data != NULL)
		CFRelease(data);
	return message;
}

static kern_return_t sendMessage(EventMessage* message, mach_port_t port, bool answered, mach_msg_timeout_t timeout)
{
	message->header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, answered ? MACH_MSG_TYPE_MAKE_SEND : 0);
	message->header.msgh_remote_port = port;
	message->header.msgh_local_port = answered ? g_port : MACH_PORT_NULL;
	kern_return_t kr = mach_msg(&message->header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, message->header.msgh_size, 0,
		MACH_PORT_NULL, timeout, MACH_PORT_NULL);
	// A message that was not queued comes back with the send rights it carried
	if (kr == MACH_SEND_TIMED_OUT)
		mach_msg_destroy(&message->header);
	return kr;
}

// Sends and frees the message, without waiting
static bool sendNow(EventMessage* message, mach_port_t port, bool answered)
{
	bool sent = message != NULL && sendMessage(message, port, answered, 0) == KERN_SUCCESS;
	free(message);
	return sent;
}

static CGEvent* createEvent(const EventMessage* message)
{
	CFDataRef data = CFDataCreate(NULL, (const UInt8*) (message + 1), CFSwapInt32LittleToHost(message->length));
	CGEvent* event = (CGEvent*) CGEventCreateFromData(NULL, data);
	CFRelease(data);
	if (event == nil)
		return nil;

	event->_fields[kCGEventSourceStateID] = (int32_t) CFSwapInt32LittleToHost((uint32_t) message->sourceStateID);
	event->_fields[kCGEventSourceUserData] = (int64_t) CFSwapInt64LittleToHost((uint64_t) message->sourceUserData);
	event->_unicodeDerived = message->unicodeDerived != 0;
	// Who it is from and for is not the sender's to say, and what it got from its own window system names a window and an
	// input of that connection
	static const CGEventField cleared[] = {
		kCGEventSourceUnixProcessID, kCGEventTargetUnixProcessID,
		kCGSEventNativeWindow, kCGSEventInputSerial, kCGSEventNativeLocationX, kCGSEventNativeLocationY,
		kCGSEventPostedLocationX, kCGSEventPostedLocationY, kCGSEventTapsOnly, kCGSMouseEventWindowKeyState,
	};
	for (size_t i = 0; i < sizeof(cleared) / sizeof(cleared[0]); i++)
		event->_fields[cleared[i]] = 0;
	return event;
}

// The other processes with taps, and their ports as launchd has them. Used with g_tappersLock held, also while CGEventTap.m
// is told about them.
static pthread_mutex_t g_tappersLock = PTHREAD_MUTEX_INITIALIZER;
typedef struct {
	pid_t pid;
	mach_port_t port;
} Tapper;
static Tapper* g_tappers;
static int g_tapperCount;

static void removeTapperLocked(int index)
{
	mach_port_t port = g_tappers[index].port;

	g_tappers[index] = g_tappers[--g_tapperCount];
	_CGEventTapOwnerDied(port);
	mach_port_deallocate(mach_task_self(), port);
}

static void portDied(mach_port_t port)
{
	pthread_mutex_lock(&g_tappersLock);
	for (int i = 0; i < g_tapperCount; i++)
	{
		if (g_tappers[i].port == port)
		{
			removeTapperLocked(i);
			break;
		}
	}
	pthread_mutex_unlock(&g_tappersLock);
	mach_port_deallocate(mach_task_self(), port); // the notification has a reference of its own
}

static void swapDescription(CGEventTapDescription* d)
{
	d->tapId = CFSwapInt32LittleToHost(d->tapId);
	d->location = CFSwapInt32LittleToHost(d->location);
	d->placement = CFSwapInt32LittleToHost(d->placement);
	d->options = CFSwapInt32LittleToHost(d->options);
	d->pid = (int32_t) CFSwapInt32LittleToHost((uint32_t) d->pid);
	d->enabled = CFSwapInt32LittleToHost(d->enabled);
	d->mask = CFSwapInt64LittleToHost(d->mask);
	d->created = CFSwapInt64LittleToHost(d->created);
}

#define kMaxListedTaps 64

static void sendTapList(mach_port_t port)
{
	struct {
		EventMessage message;
		CGEventTapDescription taps[kMaxListedTaps];
	} list = {};
	int count = _CGEventTapDescribe(list.taps, kMaxListedTaps);

	for (int i = 0; i < count; i++)
		swapDescription(&list.taps[i]);
	list.message.length = CFSwapInt32HostToLittle(count * sizeof(CGEventTapDescription));
	list.message.header.msgh_id = kTapListMessage;
	list.message.header.msgh_size = sizeof(EventMessage) + count * sizeof(CGEventTapDescription);
	sendMessage(&list.message, port, false, 0);
}

static void receiveTapList(EventMessage* message, uint32_t length, pid_t sender)
{
	CGEventTapDescription* taps = (CGEventTapDescription*) (message + 1);
	int count = length / sizeof(CGEventTapDescription);

	for (int i = 0; i < count; i++)
		swapDescription(&taps[i]);
	pthread_mutex_lock(&g_tappersLock);
	for (int i = 0; i < g_tapperCount; i++)
		if (g_tappers[i].pid == sender)
			_CGEventTapSetForeign(sender, g_tappers[i].port, taps, count);
	pthread_mutex_unlock(&g_tappersLock);
}

static void deliver(EventMessage* message, const mach_msg_audit_trailer_t* trailer)
{
	if ((message->header.msgh_bits & MACH_MSGH_BITS_COMPLEX) || trailer->msgh_trailer_size < sizeof(*trailer))
		return;
	const pid_t sender = trailer->msgh_audit.val[5];
	const mach_msg_id_t identifier = message->header.msgh_id;

	// From the kernel. The structure has the trailer at its end.
	if (identifier == MACH_NOTIFY_DEAD_NAME && sender == 0 &&
		message->header.msgh_size >= offsetof(mach_dead_name_notification_t, trailer))
	{
		portDied(((const mach_dead_name_notification_t*) message)->not_port);
		return;
	}
	if (message->header.msgh_size < sizeof(*message) ||
		CFSwapInt32LittleToHost(message->length) > message->header.msgh_size - sizeof(*message))
		return;
	// The taps are a matter between processes of one user
	if (identifier != kPostedEventMessage && trailer->msgh_audit.val[1] != geteuid())
		return;

	const uint32_t tapId = CFSwapInt32LittleToHost(message->tapId), flags = CFSwapInt32LittleToHost(message->flags);
	const uint32_t length = CFSwapInt32LittleToHost(message->length);
	const CGTapTicket ticket = { CFSwapInt64LittleToHost(message->pass), CFSwapInt32LittleToHost(message->seq) };
	CGEvent* event = length > 0 && identifier != kTapListMessage && identifier != kActivationTokenMessage ? createEvent(message) : nil;

	switch (identifier)
	{
		case kPostedEventMessage:
			if (event == nil)
				break;
			event->_fields[kCGEventSourceUnixProcessID] = sender;
			event->_fields[kCGEventTargetUnixProcessID] = getpid();
			_CGEventPostToPipeline((CGEventRef) event, kCGSessionEventTap, getpid(), false);
			break;
		case kTapEventMessage:
			if (event == nil)
				break;
			// Only the process that got the event knows who posted it
			event->_fields[kCGEventSourceUnixProcessID] = (int32_t) CFSwapInt32LittleToHost((uint32_t) message->sourcePid);
			if (!(flags & kCGTapEventPosted))
				event->_fields[kCGEventTargetUnixProcessID] = sender;
			_CGEventTapRequested(tapId, sender, (CGEventRef) event, ticket, flags, message->header.msgh_remote_port);
			message->header.msgh_remote_port = MACH_PORT_NULL; // given away
			break;
		case kTapAnswerMessage:
			_CGEventTapAnswered(ticket, sender, flags, (CGEventRef) event);
			break;
		case kTapPostMessage:
			if (event == nil)
				break;
			event->_fields[kCGEventSourceUnixProcessID] = sender;
			_CGEventTapPostedAfter(ticket, sender, (CGEventRef) event);
			break;
		case kTapTimeoutMessage:
			_CGEventTapTimedOut(tapId, sender);
			sendTapList(message->header.msgh_remote_port); // the sender has the tap as disabled, which may not be so
			break;
		case kListTapsMessage:
			sendTapList(message->header.msgh_remote_port);
			break;
		case kTapListMessage:
			receiveTapList(message, length, sender);
			break;
		case kActivationTokenMessage:
			_CGSActivationTokenReceived((const char*) (message + 1), length);
			break;
	}
	[event release];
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
		deliver((EventMessage*) message,
			(const mach_msg_audit_trailer_t*) ((const char*) message + round_msg(message->msgh_size)));
		mach_msg_destroy(message);
		[pool drain];
	}
	free(message);
}

#ifndef __BLOCKS__
static void* receiveThread(void* unused)
{
	receiveEvents(0);
	return NULL;
}

static mach_port_t g_changePort;

static void* watchThread(void* unused)
{
	struct {
		mach_msg_header_t header;
		uint8_t rest[256];
	} message;
	while (mach_msg(&message.header, MACH_RCV_MSG, 0, sizeof(message), g_changePort, 0, MACH_PORT_NULL) == KERN_SUCCESS)
		scanTaps();
	return NULL;
}
#endif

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

// On a thread of its own: launchd can be busy for seconds.
static void runInBackground(void* (*function)(void*))
{
	pthread_t thread;
	if (pthread_create(&thread, NULL, function, NULL) == 0)
		pthread_detach(thread);
}

static void openPort(void)
{
	mach_port_limits_t limits = { .mpl_qlimit = MACH_PORT_QLIMIT_LARGE };
	mach_port_t port = MACH_PORT_NULL;
	uint64_t change = 0;

	if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port) != KERN_SUCCESS)
		return;
	mach_port_set_attributes(mach_task_self(), port, MACH_PORT_LIMITS_INFO, (mach_port_info_t) &limits, MACH_PORT_LIMITS_INFO_COUNT);
	mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND);
	if (bootstrap_register2(serviceContext(), kServiceName, port, BOOTSTRAP_PER_PID_SERVICE) != KERN_SUCCESS)
	{
		mach_port_deallocate(mach_task_self(), port);
		mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
		return;
	}
	g_port = port;
#ifdef __BLOCKS__
	dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV, port, 0,
		dispatch_queue_create("org.darlinghq.CoreGraphics.events", NULL));
	dispatch_source_set_event_handler(source, ^{ receiveEvents(MACH_RCV_TIMEOUT); });
	dispatch_resume(source);
#else
	runInBackground(receiveThread);
#endif
#ifdef __BLOCKS__
	uint32_t status = notify_register_dispatch(kTapChangeName, &g_changeToken,
		dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^(int token) { scanTaps(); });
#else
	uint32_t status = notify_register_mach_port(kTapChangeName, &g_changePort, 0, &g_changeToken);
	if (status == NOTIFY_STATUS_OK)
		runInBackground(watchThread);
#endif
	// The state is 0 as long as no process has made a tap
	if (status == NOTIFY_STATUS_OK && notify_get_state(g_changeToken, &change) == NOTIFY_STATUS_OK && change != 0)
		scanTaps();
}

static pthread_once_t g_opened = PTHREAD_ONCE_INIT;

static void* openThread(void* unused)
{
	pthread_once(&g_opened, openPort);
	return NULL;
}

// Input must not wait for launchd, which can be busy for seconds
static void openPortInBackground(void)
{
	runInBackground(openThread);
}

void _CGEventPortOpen(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	pthread_once(&once, openPortInBackground);
}

// The processes that have registered a per-PID service of this name, and send rights to its ports (the caller's). Returns
// how many, or -1 when it cannot be told. The caller itself is not listed.
static int copyServicePorts(const char* service, pid_t** outPids, mach_port_t** outPorts)
{
	int room = proc_listallpids(NULL, 0) + 64, found = 0;
	pid_t* pids = malloc(room * sizeof(pid_t));
	mach_port_t* ports = malloc(room * sizeof(mach_port_t));
	int count = pids != NULL && ports != NULL ? proc_listallpids(pids, room * sizeof(pid_t)) : -1;

	if (count <= 0 || count >= room)
		found = -1;
	for (int i = 0; found >= 0 && i < count; i++)
	{
		mach_port_t port = MACH_PORT_NULL;
		if (pids[i] <= 0 || pids[i] == getpid())
			continue;
		kern_return_t kr = bootstrap_look_up2(serviceContext(), service, &port, pids[i], BOOTSTRAP_PER_PID_SERVICE);
		if (kr == BOOTSTRAP_UNKNOWN_SERVICE)
			continue;
		if (kr != KERN_SUCCESS)
		{
			// Not an answer to the question
			while (found > 0)
				mach_port_deallocate(mach_task_self(), ports[--found]);
			found = -1;
			break;
		}
		pids[found] = pids[i];
		ports[found++] = port;
	}
	if (found < 0)
	{
		free(pids);
		free(ports);
		return -1;
	}
	*outPids = pids;
	*outPorts = ports;
	return found;
}

static int g_scanning;

static void* scanThread(void* unused)
{
	pid_t* pids = NULL;
	mach_port_t* ports = NULL;

	// A change from here on needs another scan
	__atomic_store_n(&g_scanning, 0, __ATOMIC_RELEASE);
	int count = copyServicePorts(kTapServiceName, &pids, &ports);

	for (int i = 0; i < count; i++)
	{
		bool known = false;

		pthread_mutex_lock(&g_tappersLock);
		for (int k = 0; k < g_tapperCount && !known; k++)
		{
			if (g_tappers[k].pid != pids[i])
				continue;
			known = g_tappers[k].port == ports[i];
			if (!known)
				removeTapperLocked(k--); // the process ID is used again
		}
		if (known)
		{
			mach_port_deallocate(mach_task_self(), ports[i]);
		}
		else
		{
			mach_port_t previous = MACH_PORT_NULL;
			g_tappers = realloc(g_tappers, (g_tapperCount + 1) * sizeof(Tapper));
			g_tappers[g_tapperCount++] = (Tapper) { pids[i], ports[i] };
			mach_port_request_notification(mach_task_self(), ports[i], MACH_NOTIFY_DEAD_NAME, 1, g_port,
				MACH_MSG_TYPE_MAKE_SEND_ONCE, &previous);
		}
		sendNow(createMessage(kListTapsMessage, NULL, 0, 0, (CGTapTicket) {}), ports[i], true);
		pthread_mutex_unlock(&g_tappersLock);
	}
	if (count >= 0)
	{
		free(pids);
		free(ports);
	}
	return NULL;
}

static void scanTaps(void)
{
	if (!__atomic_exchange_n(&g_scanning, 1, __ATOMIC_ACQ_REL))
		runInBackground(scanThread);
}

static void* announceThread(void* unused)
{
	static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
	static bool registered;

	pthread_once(&g_opened, openPort);
	pthread_mutex_lock(&lock);
	if (!registered && g_port != MACH_PORT_NULL)
		registered = bootstrap_register2(serviceContext(), kTapServiceName, g_port, BOOTSTRAP_PER_PID_SERVICE) == KERN_SUCCESS;
	if (registered)
	{
		notify_set_state(g_changeToken, clock_gettime_nsec_np(CLOCK_UPTIME_RAW));
		notify_post(kTapChangeName);
	}
	pthread_mutex_unlock(&lock);
	return NULL;
}

void _CGEventPortTapsChanged(void)
{
	runInBackground(announceThread);
}

bool _CGEventPortSendToTap(mach_port_t port, uint32_t tapId, CGEventRef event, CGTapTicket ticket, uint32_t flags)
{
	return sendNow(createMessage(kTapEventMessage, event, tapId, flags, ticket), port, !(flags & kCGTapEventListenOnly));
}

void _CGEventPortTellTimeout(mach_port_t port, uint32_t tapId)
{
	sendNow(createMessage(kTapTimeoutMessage, NULL, tapId, 0, (CGTapTicket) {}), port, true);
}

void _CGEventPortAnswer(mach_port_t port, CGTapTicket ticket, int answer, CGEventRef event)
{
	sendNow(createMessage(kTapAnswerMessage, event, 0, answer, ticket), port, false);
}

void _CGEventPortPostAfterTap(mach_port_t port, CGTapTicket ticket, CGEventRef event)
{
	sendNow(createMessage(kTapPostMessage, event, 0, 0, ticket), port, false);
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

// Sends and frees the message. Returns whether the process has it in its queue.
static bool sendToProcess(EventMessage* message, pid_t pid)
{
	kern_return_t kr = KERN_FAILURE;

	// The events of one thread arrive in order: the lock is held until the event is in the queue
	pthread_mutex_lock(&g_targetsLock);
	for (int attempt = 0; attempt < 2; attempt++)
	{
		Target* target = message != NULL ? targetLocked(pid) : NULL;
		if (target == NULL)
			break;
		kr = sendMessage(message, target->port, false, target->stalled ? 0 : kSendTimeoutMs);
		target->stalled = kr == MACH_SEND_TIMED_OUT;
		if (kr != MACH_SEND_INVALID_DEST)
			break;
		// The port is gone; the process may have a new one
		mach_port_deallocate(mach_task_self(), target->port);
		target->port = MACH_PORT_NULL;
	}
	pthread_mutex_unlock(&g_targetsLock);
	free(message);
	return kr == KERN_SUCCESS;
}

void _CGEventSendToProcess(CGEventRef event, pid_t pid)
{
	sendToProcess(createMessage(kPostedEventMessage, event, 0, 0, (CGTapTicket) {}), pid);
}

bool _CGEventPortSendActivationToken(const char* token, pid_t pid)
{
	const size_t length = strlen(token);
	const mach_msg_size_t size = (sizeof(EventMessage) + length + 3) & ~3u;
	EventMessage* message = calloc(1, size);

	if (message != NULL)
	{
		message->header.msgh_size = size;
		message->header.msgh_id = kActivationTokenMessage;
		message->length = CFSwapInt32HostToLittle((uint32_t) length);
		memcpy(message + 1, token, length);
	}
	return sendToProcess(message, pid);
}
