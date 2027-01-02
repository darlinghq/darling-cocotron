/*
 This file is part of Darling.

 Copyright (C) 2020 Lubos Dolezel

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

// Event taps and posting.
//
// An event that is posted goes through the enabled taps whose mask has its type, in order: first
// the taps of its location (HID, then session, then annotated session; within one location in
// the order head insert and tail append made), then the taps made for a process. A tap that
// listens only is given a copy and does not hold the event up. An active tap is given the event
// and decides: the event it returns goes on, NULL removes the event. The callback is not called
// on the thread that posts: it runs when the run loop the application put the tap's run loop
// source in handles the message sent to the tap's Mach port. That message is the only message
// there is, and only for a tap. The event stream of the process takes what comes out of the
// last tap (CGEventStream.m).
//
// Events keep their order. While an active tap holds an event, every event posted after it waits
// behind it, whether or not its type is in that tap's mask, and the waiting events go on one by
// one, in the order they were posted, once the held event has left the tap (returned, dropped, or
// given up on after the timeout below). So an event the held tap is not interested in cannot reach
// the stream or the taps after it before the held one does. With no active tap holding an event
// nothing waits and an event goes through at once.
//
// An event posted with CGEventPost() at the HID or session location goes, after the taps, to the window
// system where it takes input from programs (-[CGSConnection postEventToWindowSystem:], X11 with XTEST);
// the window system then delivers it, to this process too. An event posted to another process
// (CGEventPostToPid()) is sent to it and goes through the taps of that process there (CGEventPort.m).
//
// The taps of other processes are in the chain too, as entries with an owner. There is no event router between
// processes: the process that received an event from the window system sends it to the process that has the
// tap, holds it like for a tap of its own, and takes the answer. So a tap sees the input of all Darling programs that
// share a launchd, and nothing of what is typed into other clients of the window system. A key goes to no other process
// while secure event input is on or not known to be off. If the list of taps is out of date, a process with a tap does
// not take its events or dies, or an answer does not come in time, the event goes on to the application.

#include "CGEventObjC.h"
#include <CoreGraphics/CGEventSource.h>
#include "CGEventTapInternal.h"
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach.h>
#include <pthread.h>
#if defined(__clang__) /* the ppc slice has the atomic operations from its compat header */
#include <stdatomic.h>
#endif
#include <time.h>
#include <unistd.h>
#ifdef __BLOCKS__
#include <dispatch/dispatch.h>
#endif
#include <notify.h>
#import <Foundation/NSArray.h>
#import <CoreGraphics/CGSConnection.h>

// How long the active taps may keep an event, all together, before the system stops waiting and the event goes on to
// the application. The tap that has it then is disabled and told (kCGEventTapDisabledByTimeout) if it had it for
// more than half of the time. The time macOS allows is not documented; this is our choice, not an observation.
#define kTapTimeoutSeconds 1.0
#define kWatchdogIntervalMs 250

// The groups taps are ordered in: the three locations, then the taps made for one process.
#define kGroupProcess 3
#define kMachMessageId 0x43474554

static uint64_t nowNs(void)
{
	return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

@class CGEventTap;

// The journey of one event through the taps.
@interface CGEventPass : NSObject {
@public
	CGEventRef event;
	NSArray* taps;
	NSUInteger index;
	// While an active tap holds the event: that tap and when it was sent the event.
	CGEventTap* waiting;
	uint64_t sentAt;
	// Which hand-over to an active tap this is (counted from 1), and the one the system gave up
	// waiting for: the pass went on without that tap.
	uint32_t seq, timedOutSeq;
	// Posted for whatever has the input, not only for this process.
	BOOL external;
	// When the first active tap was given the event. After the time for all taps no other active tap gets it.
	uint64_t startedAt;
	// Names the event to other processes.
	uint64_t number;
	// The event belongs to another process, which waits for the answer at this port; `original` is what it sent.
	mach_port_t answerPort;
	pid_t asker;
	CGTapTicket ticket;
	CGEvent* original;
}
@end

// A callback of an active tap that runs now, and the event it was given: it may have gone on without the tap by now.
@interface CGEventCallout : NSObject {
@public
	CGEventTap* tap;
	CGEventPass* pass;
}
@end
@implementation CGEventCallout
@end

// More than a program posts before the first one comes back
#define kSeenEvents 256
typedef struct {
	CGEventType type;
	int64_t detail;
	CGEventFlags modifiers;
	uint64_t until;
	int64_t steps; // that have not come back yet
} SeenEvent;

@interface CGEventTap : NSObject {
@public
	uint32_t _tapId;
	CGEventTapLocation _location;
	CGEventTapPlacement _placement;
	CGEventTapOptions _options;
	CGEventMask _mask;
	CGEventTapCallBack _callback;
	void* _userInfo;
	// 0 for a tap of a location, else the process the tap was made for
	pid_t _pid;
	BOOL _enabled;
	// The tap was invalidated or is being destroyed.
	BOOL _removed;
	mach_port_t _machPort;
	uint64_t _created;
	// The tap was disabled because it took too long.
	BOOL _timedOut;
	// When the tap last gave back an event that it had for more than half of the time, and whose event that was.
	uint64_t _slowAt;
	pid_t _slowFor;
	// The process that has the tap, if it is another one. _machPort is its port then, and _tapId its number there.
	pid_t _owner;
	uint32_t _callCount;
	double _totalLatency, _minLatency, _maxLatency;
	// The posted events the tap is not to see again, see noteSeenLocked()
	SeenEvent _seen[kSeenEvents];
	uint32_t _seenCount;
	uint64_t _seenUntil;
}

-(instancetype) initWithLocation: (CGEventTapLocation) location
						pid: (pid_t) pid
					placement: (CGEventTapPlacement) placement
						options: (CGEventTapOptions) options
						mask: (CGEventMask) mask
					callback: (CGEventTapCallBack) callback
					userInfo: (void*) userInfo;
-(CFMachPortRef) createCFMachPort;
-(int) group;
@end

// The registry of the taps: ordered by group, so a pass is the taps from where it enters on.
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static CGEventTap** g_taps;
static size_t g_tapCount, g_tapCapacity;
static uint32_t g_nextTapId = 1;
static uint64_t g_nextPass;
// Active taps that hold an event now.
static NSMutableArray* g_pending;
// Events that came after an event that is held (or after one of these) and wait to go on, in order.
static NSMutableArray* g_parked;
// Callbacks of active taps that run now, in the order in which they began.
static NSMutableArray* g_callouts;
// Objects that are released once g_lock is dropped: the last release of a tap takes g_lock.
static NSMutableArray* g_garbage;
// Events held or parked: while this is not zero a new event may not take the short way.
static size_t g_inFlight;
#ifdef __BLOCKS__
static dispatch_source_t g_watchdog;
#else
// Without libdispatch (the ppc slice), a thread of its own runs the watchdog while it is armed. Arming again after a
// cancel starts a new generation: a thread of an older one ends at its next tick.
static BOOL g_watchdogArmed;
static uint32_t g_watchdogGeneration;
#endif

@implementation CGEventPass
-(void) dealloc
{
	if (answerPort != MACH_PORT_NULL)
		mach_port_deallocate(mach_task_self(), answerPort);
	[original release];
	if (event)
		CFRelease(event);
	[taps release];
	[super dealloc];
}
@end

// Releases o, but only after the current holder of g_lock has dropped it (see unlockAndRelease).
static void deferRelease(id o)
{
	if (!g_garbage)
		g_garbage = [[NSMutableArray alloc] init];
	[g_garbage addObject: o];
	[o release];
}

// How many events of this process are held. Those of other processes, which the taps of this one hold for them, keep
// no event of this process waiting: two processes with taps for each other's events would wait for each other.
static NSUInteger heldCountLocked(void)
{
	NSUInteger count = 0;
	for (CGEventPass* pass in g_pending)
		count += pass->answerPort == MACH_PORT_NULL;
	return count;
}

static void updateInFlightLocked(void)
{
	__atomic_store_n(&g_inFlight, heldCountLocked() + [g_parked count], __ATOMIC_RELAXED);
}

// Posted events on their way to the window system, in the order they left the taps. They are sent without g_lock:
// sending talks to the server, and the thread that reads from the server enters events into this pipeline.
static NSMutableArray* g_outgoing;
static pthread_mutex_t g_outgoingLock = PTHREAD_MUTEX_INITIALIZER;

static void flushOutgoing(void)
{
	pthread_mutex_lock(&g_outgoingLock);
	pthread_mutex_lock(&g_lock);
	NSMutableArray* events = g_outgoing;
	g_outgoing = nil;
	pthread_mutex_unlock(&g_lock);

	for (id object in events)
	{
		CGEventRef event = (CGEventRef) object;
		CGSConnectionID connection = CGSMainConnectionID();

		if (connection == 0 || ![_CGSConnectionForID(connection) postEventToWindowSystem: event])
			_CGEventStreamEnqueue(event);
	}
	[events release];
	pthread_mutex_unlock(&g_outgoingLock);
}

// Called with g_lock held.
static void queueOutgoing(CGEventRef event)
{
	if (!g_outgoing)
		g_outgoing = [[NSMutableArray alloc] init];
	[g_outgoing addObject: (id) event];
}

static void unlockAndRelease(void)
{
	NSMutableArray* garbage = g_garbage;

	g_garbage = nil;
	BOOL outgoing = g_outgoing != nil;
	pthread_mutex_unlock(&g_lock);
	[garbage release];
	if (outgoing)
		flushOutgoing();
}

static void cgEventTapCallout(CFMachPortRef mp, void* msg, CFIndex size, void* info);
static void tapInvalidated(CFMachPortRef mp, void* info);

@implementation CGEventTap

-(instancetype) initWithLocation: (CGEventTapLocation) location
						pid: (pid_t) pid
					placement: (CGEventTapPlacement) placement
						options: (CGEventTapOptions) options
						mask: (CGEventMask) mask
					callback: (CGEventTapCallBack) callback
					userInfo: (void*) userInfo
{
	_location = location;
	_pid = pid;
	_placement = placement;
	_options = options;
	_mask = mask;
	_callback = callback;
	_userInfo = userInfo;
	_enabled = YES;
	_minLatency = -1;
	_created = nowNs();

	kern_return_t ret = mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &_machPort);
	if (KERN_SUCCESS == ret)
		ret = mach_port_insert_right(mach_task_self(), _machPort, _machPort, MACH_MSG_TYPE_MAKE_SEND);
	if (KERN_SUCCESS != ret)
	{
		if (MACH_PORT_NULL != _machPort)
			mach_port_destroy(mach_task_self(), _machPort);
		_machPort = MACH_PORT_NULL;
		[self release];
		return nil;
	}

	// Events pile up while the run loop of the tap is busy.
	mach_port_limits_t limits = { .mpl_qlimit = MACH_PORT_QLIMIT_LARGE };
	mach_port_set_attributes(mach_task_self(), _machPort, MACH_PORT_LIMITS_INFO, (mach_port_info_t) &limits, MACH_PORT_LIMITS_INFO_COUNT);

	return self;
}

-(int) group
{
	return _pid != 0 ? kGroupProcess : (int) _location;
}

static void removeFromRegistryLocked(CGEventTap* tap)
{
	for (size_t i = 0; i < g_tapCount; i++)
	{
		if (g_taps[i] == tap)
		{
			memmove(&g_taps[i], &g_taps[i + 1], (g_tapCount - i - 1) * sizeof(CGEventTap*));
			g_tapCount--;
			break;
		}
	}
}

-(void) dealloc
{
	pthread_mutex_lock(&g_lock);
	_removed = YES;
	removeFromRegistryLocked(self);
	pthread_mutex_unlock(&g_lock);

	if (_owner != 0)
		mach_port_deallocate(mach_task_self(), _machPort);
	else if (_machPort != MACH_PORT_NULL)
		mach_port_destroy(mach_task_self(), _machPort);
	[super dealloc];
}

-(CFMachPortRef) createCFMachPort
{
	CFMachPortRef mp;
	CFMachPortContext ctxt = {
		.copyDescription = NULL,
		.info = self,
		.release = (void (*)(const void*)) CFRelease,
		.retain = (const void* (*)(const void*)) CFRetain,
		.version = 0,
	};

	mp = CFMachPortCreateWithPort(NULL, _machPort, cgEventTapCallout, &ctxt, NULL);
	if (mp)
		CFMachPortSetInvalidationCallBack(mp, tapInvalidated);

	return mp;
}

@end

static void insertTapLocked(CGEventTap* tap)
{
	int group = [tap group];
	size_t pos;

	if (g_tapCount == g_tapCapacity)
	{
		g_tapCapacity = g_tapCapacity ? g_tapCapacity * 2 : 8;
		g_taps = (CGEventTap**) realloc(g_taps, g_tapCapacity * sizeof(CGEventTap*));
	}

	if (tap->_placement == kCGHeadInsertEventTap)
	{
		// Before the taps of its group
		for (pos = 0; pos < g_tapCount && [g_taps[pos] group] < group; pos++)
			;
	}
	else
	{
		// After the taps of its group
		for (pos = 0; pos < g_tapCount && [g_taps[pos] group] <= group; pos++)
			;
	}
	memmove(&g_taps[pos + 1], &g_taps[pos], (g_tapCount - pos) * sizeof(CGEventTap*));
	g_taps[pos] = tap;
	g_tapCount++;
}

static void registerTap(CGEventTap* tap)
{
	pthread_mutex_lock(&g_lock);
	insertTapLocked(tap);
	tap->_tapId = g_nextTapId++;
	pthread_mutex_unlock(&g_lock);
}

static void advancePassLocked(CGEventPass* pass);
static void drainParkedLocked(void);

// The events a tap holds are not coming back from it: they go on.
static void giveUpOnTapLocked(CGEventTap* tap)
{
	NSMutableArray* released = nil;

	for (NSUInteger i = 0; i < [g_pending count];)
	{
		CGEventPass* pass = [g_pending objectAtIndex: i];

		if (pass->waiting == tap)
		{
			pass->timedOutSeq = pass->seq;
			pass->waiting = nil;
			if (!released)
				released = [[NSMutableArray alloc] init];
			[released addObject: pass];
			[g_pending removeObjectAtIndex: i];
		}
		else
		{
			i++;
		}
	}
	for (CGEventPass* pass in released)
		advancePassLocked(pass);
	drainParkedLocked();
	updateInFlightLocked();
	if (released)
		deferRelease(released);
}

static void tapInvalidated(CFMachPortRef mp, void* info)
{
	CGEventTap* tap = (CGEventTap*) info;

	pthread_mutex_lock(&g_lock);
	tap->_removed = YES;
	removeFromRegistryLocked(tap);
	giveUpOnTapLocked(tap);
	unlockAndRelease();

	notify_post(kCGNotifyEventTapRemoved);
	_CGEventPortTapsChanged();
}

static CGEventTap* tapForPort(CFMachPortRef mp)
{
	// Called with g_lock held
	mach_port_t port = CFMachPortGetPort(mp);

	for (size_t i = 0; i < g_tapCount; i++)
	{
		if (g_taps[i]->_machPort == port)
			return g_taps[i];
	}
	return nil;
}

static inline BOOL maskHasType(CGEventMask mask, CGEventType type)
{
	if (type >= 64)
		return mask == ~(CGEventMask) 0;
	return (mask >> type) & 1;
}

// Sends the pass to the tap's port. The pass is retained for the receiver of the message.
static BOOL sendToTap(CGEventTap* tap, CGEventPass* pass, BOOL listenOnly, uint32_t seq)
{
	struct TapMachMessage msg;

	memset(&msg, 0, sizeof(msg));
	msg.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
	msg.header.msgh_size = sizeof(msg);
	msg.header.msgh_remote_port = tap->_machPort;
	msg.header.msgh_id = kMachMessageId;
	msg.pass = [pass retain];
	msg.listenOnly = listenOnly;
	msg.seq = seq;

	// Never wait: a tap that does not keep up must not stop the thread that posts.
	kern_return_t kr = mach_msg(&msg.header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(msg), 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);

	if (kr != KERN_SUCCESS)
	{
		[pass release];
		return NO;
	}
	return YES;
}

static void armWatchdogLocked(void);

// What a process has posted and its taps have seen comes from the window system once more, in the process that has the
// focus, and that one asks each tap again. They must not see it twice. The window system does not carry who posted it,
// so it is known by its kind and key or button, for a second. Each tap is asked on its own, so each has its own list.

// A string is typed with whatever key the window system can give it.
#define kAnyDetail -1
// The key code of a change of the flags that the window system named no key for.
#define kNoKey 0xFFFF

static CGEventFlags modifiersOfEvent(CGEventRef event)
{
	return CGEventGetFlags(event) & (kCGEventFlagMaskShift | kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskCommand);
}

static int64_t detailOfEvent(CGEventRef event, CGEventType* type)
{
	*type = CGEventGetType(event);
	switch (*type)
	{
		case kCGEventKeyDown: case kCGEventKeyUp: case kCGEventFlagsChanged:
			return CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
		case kCGEventLeftMouseDragged: case kCGEventRightMouseDragged: case kCGEventOtherMouseDragged:
			*type = kCGEventMouseMoved;
			return 0;
		case kCGEventMouseMoved: case kCGEventScrollWheel:
			return 0;
		default:
			return CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber);
	}
}

// A scroll event comes back as one event for each step of the wheel. On X11 ten points are a step.
static int64_t stepsOfEvent(CGEventRef event)
{
	if (CGEventGetType(event) != kCGEventScrollWheel)
		return 1;
	int64_t steps;
	if (CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous))
		steps = (llabs(CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1)) + 9) / 10 +
			(llabs(CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis2)) + 9) / 10;
	else
		steps = llabs(CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1)) +
			llabs(CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis2));
	return MAX(steps, 1);
}

static void noteSeenLocked(CGEventTap* tap, CGEventRef event)
{
	SeenEvent* seen = &tap->_seen[tap->_seenCount++ % kSeenEvents];
	seen->steps = stepsOfEvent(event);
	seen->detail = detailOfEvent(event, &seen->type);
	if (_CGSEventHasSetString(event))
		seen->detail = kAnyDetail;
	seen->modifiers = modifiersOfEvent(event);
	seen->until = tap->_seenUntil = nowNs() + NSEC_PER_SEC;
}

static void noteSeenByOwnTapsLocked(CGEventRef event)
{
	for (size_t i = 0; i < g_tapCount; i++)
		if (g_taps[i]->_owner == 0 && maskHasType(g_taps[i]->_mask, CGEventGetType(event)))
			noteSeenLocked(g_taps[i], event);
}

static BOOL takeSeenLocked(CGEventTap* tap, CGEventRef event)
{
	CGEventType type;
	int64_t detail = detailOfEvent(event, &type);
	uint64_t now = nowNs();
	if (tap->_seenUntil <= now) // the usual case
		return NO;
	for (uint32_t i = 0; i < kSeenEvents; i++) // the oldest one first
	{
		SeenEvent* seen = &tap->_seen[(tap->_seenCount + i) % kSeenEvents];
		if (seen->until <= now || seen->type != type)
			continue;
		// With an input method the modifiers can come back before their key, which follows as an event of its own.
		if (type == kCGEventFlagsChanged && detail == kNoKey && seen->modifiers == modifiersOfEvent(event))
			return YES;
		if (seen->detail == detail || seen->detail == kAnyDetail)
		{
			seen->steps -= stepsOfEvent(event);
			if (seen->steps <= 0)
				seen->until = 0;
			return YES;
		}
	}
	return NO;
}

void _CGEventTapForgetSeen(CGEventRef event)
{
	pthread_mutex_lock(&g_lock);
	for (size_t i = 0; i < g_tapCount; i++)
		if (g_taps[i]->_owner == 0)
			takeSeenLocked(g_taps[i], event);
	pthread_mutex_unlock(&g_lock);
}

static void finishPass(CGEventPass* pass)
{
	if (pass->external && ((CGEvent*) pass->event)->_fields[kCGSEventTapsOnly] == 0)
	{
		if (pass->answerPort != MACH_PORT_NULL)
			noteSeenLocked([pass->taps objectAtIndex: 0], pass->event);
		else
			noteSeenByOwnTapsLocked(pass->event);
	}

	if (pass->answerPort != MACH_PORT_NULL)
	{
		BOOL changed = pass->event != (CGEventRef) pass->original && ![(CGEvent*) pass->event hasSameContentAs: pass->original];
		_CGEventPortAnswer(pass->answerPort, pass->ticket, changed ? kCGTapAnswerChanged : kCGTapAnswerUnchanged,
			changed ? pass->event : NULL);
	}
	else if (pass->external && ((CGEvent*) pass->event)->_fields[kCGSEventTapsOnly] == 0)
		queueOutgoing(pass->event);
	else
		_CGEventStreamEnqueue(pass->event);
}

static BOOL isKey(CGEventType type)
{
	return type == kCGEventKeyDown || type == kCGEventKeyUp || type == kCGEventFlagsChanged;
}

// Takes the event on from where it is: through the taps that come next, to the stream. Ends when an
// active tap holds the event (it is then in g_pending and comes back by cgEventTapCallout, the
// watchdog or tapInvalidated) or when the event has been given to the stream. Holds g_lock throughout:
// nothing in here waits, and the order of events is the order in which they are taken on.
static void advancePassLocked(CGEventPass* pass)
{
	for (;;)
	{
		CGEventTap* tap = nil;
		CGEventType type = CGEventGetType(pass->event);

		while (pass->index < [pass->taps count])
		{
			CGEventTap* candidate = [pass->taps objectAtIndex: pass->index++];

			if (candidate->_removed || !candidate->_enabled || !maskHasType(candidate->_mask, type))
				continue;
			// A tap made for another process never sees an event of this one.
			if (candidate->_pid != 0 && candidate->_pid != getpid() && pass->answerPort == MACH_PORT_NULL)
				continue;
			// Asked now and not when the event came: an event that was held may have moved the focus to a secure field.
			if (candidate->_owner != 0 && isKey(type) && _CGSIsSecureEventInputEnabled())
				continue;
			tap = candidate;
			break;
		}

		if (!tap)
		{
			finishPass(pass);
			return;
		}

		if (tap->_owner != 0 && (tap->_options & kCGEventTapOptionListenOnly))
		{
			_CGEventPortSendToTap(tap->_machPort, tap->_tapId, pass->event, (CGTapTicket) { 0, 0 },
				kCGTapEventListenOnly | (pass->external ? kCGTapEventPosted : 0));
			continue;
		}
		if (tap->_options & kCGEventTapOptionListenOnly)
		{
			// The tap listens: it is given a copy to look at, and the event does not wait.
			CGEventPass* listen = [[CGEventPass alloc] init];

			listen->event = CGEventCreateCopy(pass->event);
			if (!sendToTap(tap, listen, YES, 0))
			{
				// The tap does not keep up with the events.
			}
			deferRelease(listen);
			continue;
		}

		pass->sentAt = nowNs();
		if (pass->startedAt == 0)
			pass->startedAt = pass->sentAt;
		if (pass->sentAt - pass->startedAt > (uint64_t) (kTapTimeoutSeconds * 1e9))
			continue;
		pass->waiting = tap;
		uint32_t seq = ++pass->seq;
		if (!g_pending)
			g_pending = [[NSMutableArray alloc] init];
		[g_pending addObject: pass];

		if (tap->_owner != 0 ? _CGEventPortSendToTap(tap->_machPort, tap->_tapId, pass->event,
				(CGTapTicket) { pass->number, seq }, pass->external ? kCGTapEventPosted : 0) : sendToTap(tap, pass, NO, seq))
		{
			armWatchdogLocked();
			return;
		}

		// The tap cannot be reached: the event goes on without it.
		pass->waiting = nil;
		[g_pending removeObjectIdenticalTo: pass];
	}
}

// Lets the events that wait go on, one at a time and in order, while no active tap holds an event.
static void drainParkedLocked(void)
{
	while (heldCountLocked() == 0 && [g_parked count] > 0)
	{
		CGEventPass* pass = [[g_parked objectAtIndex: 0] retain];

		[g_parked removeObjectAtIndex: 0];
		advancePassLocked(pass);
		deferRelease(pass);
	}
}

// Puts a new event into the pipeline. It waits behind the events that are held or already
// waiting; with none of those it goes on at once. `via` is the tap that posts the event (an event
// a tap posts from its callback goes on from that tap, in front of what waits for the event
// the tap holds).
static void submitPassLocked(CGEventPass* pass, CGEventTap* via)
{
	BOOL viaHolds = NO;

	if (via)
	{
		for (CGEventPass* held in g_pending)
		{
			if (held->waiting == via && held->answerPort == MACH_PORT_NULL)
			{
				viaHolds = YES;
				break;
			}
		}
	}

	if (!viaHolds && pass->answerPort == MACH_PORT_NULL && (heldCountLocked() > 0 || [g_parked count] > 0))
	{
		if (!g_parked)
			g_parked = [[NSMutableArray alloc] init];
		[g_parked addObject: pass];
	}
	else
	{
		advancePassLocked(pass);
		drainParkedLocked();
	}
	updateInFlightLocked();
}

static BOOL heldTooLong(const CGEventPass* pass, uint64_t now)
{
	return now - pass->sentAt > (uint64_t) (kTapTimeoutSeconds * 1e9) / 2;
}

// The watchdog gives up on active taps that hold an event for too long.
static void cancelWatchdogLocked(void);

static void watchdogFired(void)
{
	NSMutableArray* expired = nil;
	uint64_t limit = (uint64_t) (kTapTimeoutSeconds * 1e9);

	pthread_mutex_lock(&g_lock);
	uint64_t now = nowNs(); // not before the lock: an event could have been sent since
	for (NSUInteger i = 0; i < [g_pending count];)
	{
		CGEventPass* pass = [g_pending objectAtIndex: i];

		if (now - pass->startedAt > limit)
		{
			// The tap is switched off and the event goes on as it came.
			pass->timedOutSeq = pass->seq;
			if (heldTooLong(pass, now))
			{
				pass->waiting->_enabled = NO;
				pass->waiting->_timedOut = YES;
				if (pass->waiting->_owner != 0)
					_CGEventPortTellTimeout(pass->waiting->_machPort, pass->waiting->_tapId);
			}
			pass->waiting = nil;
			if (!expired)
				expired = [[NSMutableArray alloc] init];
			[expired addObject: pass];
			[g_pending removeObjectAtIndex: i];
		}
		else
		{
			i++;
		}
	}
	for (CGEventPass* pass in expired)
		advancePassLocked(pass);
	drainParkedLocked();
	updateInFlightLocked();
	if (expired)
		deferRelease(expired);
	if ([g_pending count] == 0)
		cancelWatchdogLocked();
	unlockAndRelease();
}

#ifdef __BLOCKS__
static void cancelWatchdogLocked(void)
{
	if (g_watchdog)
	{
		dispatch_source_cancel(g_watchdog);
		dispatch_release(g_watchdog);
		g_watchdog = NULL;
	}
}

static void armWatchdogLocked(void)
{
	if (!g_watchdog)
	{
		g_watchdog = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
		dispatch_source_set_timer(g_watchdog, dispatch_time(DISPATCH_TIME_NOW, kWatchdogIntervalMs * NSEC_PER_MSEC),
			kWatchdogIntervalMs * NSEC_PER_MSEC, 50 * NSEC_PER_MSEC);
		dispatch_source_set_event_handler(g_watchdog, ^{ watchdogFired(); });
		dispatch_resume(g_watchdog);
	}
}
#else
static void cancelWatchdogLocked(void)
{
	g_watchdogArmed = NO;
}

static void* watchdogThread(void* arg)
{
	uint32_t generation = (uint32_t) (uintptr_t) arg;
	const struct timespec interval = { kWatchdogIntervalMs / 1000, (kWatchdogIntervalMs % 1000) * 1000000L };

	for (;;)
	{
		nanosleep(&interval, NULL);
		pthread_mutex_lock(&g_lock);
		BOOL current = g_watchdogArmed && g_watchdogGeneration == generation;
		pthread_mutex_unlock(&g_lock);
		if (!current)
			return NULL;
		NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
		watchdogFired();
		[pool drain];
	}
}

static void armWatchdogLocked(void)
{
	if (g_watchdogArmed)
		return;

	pthread_t thread;
	pthread_attr_t attr;
	pthread_attr_init(&attr);
	pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
	g_watchdogGeneration++;
	if (pthread_create(&thread, &attr, watchdogThread, (void*) (uintptr_t) g_watchdogGeneration) == 0)
		g_watchdogArmed = YES;
	pthread_attr_destroy(&attr);
}
#endif

static void recordLatency(CGEventTap* tap, uint64_t sentAt)
{
	double micros = (nowNs() - sentAt) / 1000.0;

	pthread_mutex_lock(&g_lock);
	tap->_callCount++;
	tap->_totalLatency += micros;
	if (tap->_minLatency < 0 || micros < tap->_minLatency)
		tap->_minLatency = micros;
	if (micros > tap->_maxLatency)
		tap->_maxLatency = micros;
	pthread_mutex_unlock(&g_lock);
}

// How many tap callbacks run on the main thread now (the main thread is the one that refreshes the window system's state of
// the keys and buttons, which a callback must not: see _CGEventInTapCallback).
static atomic_int g_mainThreadCallbacks;
static __thread int t_callbacks;

static void enterCallback(void)
{
	t_callbacks++;
	if (pthread_main_np())
		atomic_fetch_add(&g_mainThreadCallbacks, 1);
}

static void leaveCallback(void)
{
	t_callbacks--;
	if (pthread_main_np())
		atomic_fetch_sub(&g_mainThreadCallbacks, 1);
}

// A tap sees the hardware state of the keys and buttons as it was for the event it is given, as it would if the tap were
// run as the event was made: a state asked for from the callback is not brought up to date with what the window system
// has sent since (the release of the key whose press the callback has been given).
bool _CGEventInTapCallback(void)
{
	return pthread_main_np() && atomic_load(&g_mainThreadCallbacks) > 0;
}

bool _CGEventThreadInTapCallback(void)
{
	return t_callbacks > 0;
}

static void notifyTimeout(CGEventTap* tap)
{
	// The callback is told with a null event of the notification's type.
	CGEventRef notice = CGEventCreate(NULL);

	CGEventSetType(notice, kCGEventTapDisabledByTimeout);
	enterCallback();
	tap->_callback((CGEventTapProxy) tap, kCGEventTapDisabledByTimeout, notice, tap->_userInfo);
	leaveCallback();
	CFRelease(notice);
}

// The message of a tap's port: the Mach receive of the tap's run loop source calls this on the
// thread that runs the source.
static void cgEventTapCallout(CFMachPortRef mp, void* msg, CFIndex size, void* info)
{
	CGEventTap* tap = (CGEventTap*) info;
	struct TapMachMessage* message = (struct TapMachMessage*) msg;
	CGEventPass* pass = (CGEventPass*) message->pass;

	if (size < (CFIndex) sizeof(struct TapMachMessage) || message->header.msgh_id != kMachMessageId || pass == nil)
		return;

	[tap retain];

	if (message->listenOnly)
	{
		CGEventRef event = pass->event;

		if (CGEventGetType(event) == kCGEventTapDisabledByTimeout)
		{
			notifyTimeout(tap);
		}
		else if (tap->_enabled)
		{
			enterCallback();
			CGEventRef returned = tap->_callback((CGEventTapProxy) tap, CGEventGetType(event), event, tap->_userInfo);
			leaveCallback();

			if (returned != NULL && returned != event)
				CFRelease(returned);
		}
		[pass release];
		[tap release];
		return;
	}

	CGEventRef event = (CGEventRef) CFRetain(pass->event);
	CGEventRef returned = event;
	BOOL called = NO;

	pthread_mutex_lock(&g_lock);
	BOOL abandoned = (pass->timedOutSeq == message->seq);
	uint64_t sentAt = pass->sentAt;
	CGEventCallout* callout = [[CGEventCallout alloc] init];
	callout->tap = tap;
	callout->pass = pass;
	if (!g_callouts)
		g_callouts = [[NSMutableArray alloc] init];
	[g_callouts addObject: callout];
	pthread_mutex_unlock(&g_lock);

	if (!abandoned && tap->_enabled)
	{
		// The attached object describes the event as it was posted: it is only kept while
		// the tap leaves the event as it is (see _CGSEventSetClientData).
		CGEvent* before = _CGSEventGetClientData(event) ? (CGEvent*) CGEventCreateCopy(event) : nil;

		called = YES;
		enterCallback();
		returned = tap->_callback((CGEventTapProxy) tap, CGEventGetType(event), event, tap->_userInfo);
		leaveCallback();
		if (before != nil && (returned != event || ![(CGEvent*) event hasSameContentAs: before]))
			_CGSEventSetClientData(event, NULL);
		[before release];
	}
	if (called)
		recordLatency(tap, sentAt);

	pthread_mutex_lock(&g_lock);
	[g_callouts removeObjectIdenticalTo: callout];
	[callout release];
	// The tap may have taken too long while it ran.
	abandoned = (pass->timedOutSeq == message->seq);
	if (abandoned)
	{
		// The pass has gone on without this tap, which is off now. Whatever the callback
		// returned is of no use.
		if (returned != NULL && returned != event)
			CFRelease(returned);
		CFRelease(event);
		BOOL told = !tap->_removed;
		unlockAndRelease();
		// The callback is told why it is not called any more.
		if (told && !tap->_enabled)
			notifyTimeout(tap);
		[pass release];
		[tap release];
		return;
	}

	// The event leaves the tap: it is not held any more, and it goes on (or ends) before any
	// event that waits behind it.
	pass->waiting = nil;
	[g_pending removeObjectIdenticalTo: pass];
	if (pass->answerPort != MACH_PORT_NULL && heldTooLong(pass, nowNs()))
	{
		tap->_slowAt = nowNs();
		tap->_slowFor = pass->asker;
	}

	if (returned == NULL)
	{
		// The tap deletes the event.
		CFRelease(event);
		if (pass->answerPort != MACH_PORT_NULL)
			_CGEventPortAnswer(pass->answerPort, pass->ticket, kCGTapAnswerDropped, NULL);
	}
	else
	{
		if (returned != event)
		{
			// The tap made another event: it replaces the original, and the caller of the callback
			// owns the new event until the system has taken it over.
			CGEventRef replaced = pass->event;

			pass->event = (CGEventRef) CFRetain(returned);
			CFRelease(replaced);
			CFRelease(returned);
		}
		CFRelease(event);
		advancePassLocked(pass);
	}
	drainParkedLocked();
	updateInFlightLocked();
	unlockAndRelease();

	[pass release];
	[tap release];
}

// MARK: taps of other processes

static int compareCreated(const void* a, const void* b)
{
	uint64_t x = (*(CGEventTap* const*) a)->_created, y = (*(CGEventTap* const*) b)->_created;
	return x < y ? -1 : x > y;
}

void _CGEventTapSetForeign(pid_t owner, mach_port_t port, const CGEventTapDescription* taps, int count)
{
	pthread_mutex_lock(&g_lock);
	CGEventTap** all = malloc((g_tapCount + count) * sizeof(CGEventTap*) + 1);
	size_t n = 0;

	for (size_t i = 0; i < g_tapCount; i++)
	{
		if (g_taps[i]->_owner != owner)
			all[n++] = g_taps[i];
		else
			deferRelease(g_taps[i]); // an event that it holds keeps it
	}
	for (int i = 0; i < count; i++)
	{
		const CGEventTapDescription* d = &taps[i];
		if (d->location > kCGAnnotatedSessionEventTap || (d->pid != 0 && d->pid != getpid()))
			continue;
		CGEventTap* tap = [CGEventTap alloc];
		tap->_owner = owner;
		tap->_machPort = port;
		mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_SEND, 1);
		tap->_tapId = d->tapId;
		tap->_location = d->location;
		tap->_placement = d->placement;
		tap->_options = d->options;
		tap->_pid = d->pid;
		tap->_mask = d->mask;
		tap->_created = d->created;
		tap->_enabled = d->enabled != 0;
		all[n++] = tap;
	}
	// The order they were made in decides the order within a location, whoever made them.
	qsort(all, n, sizeof(all[0]), compareCreated);
	g_tapCount = 0;
	for (size_t i = 0; i < n; i++)
		insertTapLocked(all[i]);
	free(all);
	unlockAndRelease();
}

void _CGEventTapOwnerDied(mach_port_t port)
{
	pthread_mutex_lock(&g_lock);
	for (size_t i = 0; i < g_tapCount;)
	{
		CGEventTap* tap = g_taps[i];
		if (tap->_owner == 0 || tap->_machPort != port)
		{
			i++;
			continue;
		}
		tap->_removed = YES;
		removeFromRegistryLocked(tap);
		giveUpOnTapLocked(tap);
		deferRelease(tap);
		i = 0;
	}
	// One that is in an older list may still hold an event
	for (NSUInteger i = 0; i < [g_pending count]; i++)
	{
		CGEventTap* tap = ((CGEventPass*) [g_pending objectAtIndex: i])->waiting;
		if (tap->_owner != 0 && tap->_machPort == port)
		{
			tap->_removed = YES;
			giveUpOnTapLocked(tap);
			i = -1;
		}
	}
	unlockAndRelease();
}

// The event the ticket names, if a tap of that process holds it now.
static CGEventPass* heldPassLocked(CGTapTicket ticket, pid_t owner)
{
	for (CGEventPass* pass in g_pending)
		if (pass->number == ticket.pass && pass->seq == ticket.seq && pass->waiting->_owner == owner)
			return pass;
	return nil;
}

// What another process says of an event is what a callback can change. Whose window it is for, where it came from and
// who gets it stay.
static void keepIdentity(CGEvent* event, const CGEvent* original)
{
	static const CGEventField fields[] = {
		kCGEventTargetProcessSerialNumber, kCGEventTargetUnixProcessID, kCGEventSourceUnixProcessID,
		kCGEventSourceStateID, kCGMouseEventWindowUnderMousePointer,
		kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, kCGSEventNativeWindow, kCGSEventInputSerial,
		kCGSEventNativeLocationX, kCGSEventNativeLocationY, kCGSEventPostedLocationX, kCGSEventPostedLocationY,
		kCGSEventTapsOnly, kCGSMouseEventWindowKeyState,
	};
	for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); i++)
		event->_fields[fields[i]] = original->_fields[fields[i]];
}

void _CGEventTapAnswered(CGTapTicket ticket, pid_t owner, int answer, CGEventRef event)
{
	pthread_mutex_lock(&g_lock);
	CGEventPass* pass = [heldPassLocked(ticket, owner) retain];
	if (pass != nil)
	{
		pass->waiting = nil;
		[g_pending removeObjectIdenticalTo: pass];
		if (answer == kCGTapAnswerChanged && event != NULL)
		{
			keepIdentity((CGEvent*) event, (CGEvent*) pass->event);
			CFRelease(pass->event);
			pass->event = (CGEventRef) CFRetain(event);
		}
		if (answer != kCGTapAnswerDropped)
			advancePassLocked(pass);
		drainParkedLocked();
		updateInFlightLocked();
		deferRelease(pass);
	}
	unlockAndRelease();
}

void _CGEventTapPostedAfter(CGTapTicket ticket, pid_t owner, CGEventRef event)
{
	pthread_mutex_lock(&g_lock);
	CGEventPass* held = heldPassLocked(ticket, owner);
	if (held != nil)
	{
		CGEventPass* pass = [[CGEventPass alloc] init];
		pass->event = (CGEventRef) CFRetain(event);
		pass->external = held->external;
		pass->number = ++g_nextPass;
		pass->taps = [[held->taps subarrayWithRange: NSMakeRange(held->index, [held->taps count] - held->index)] retain];
		submitPassLocked(pass, held->waiting);
		deferRelease(pass);
	}
	unlockAndRelease();
}

int _CGEventTapDescribe(CGEventTapDescription* taps, int room)
{
	int count = 0;

	pthread_mutex_lock(&g_lock);
	for (size_t i = 0; i < g_tapCount && count < room; i++)
	{
		const CGEventTap* tap = g_taps[i];
		// The process itself is the only one that a tap made for it needs to be known to
		if (tap->_owner != 0 || tap->_pid == getpid())
			continue;
		taps[count++] = (CGEventTapDescription) {
			.tapId = tap->_tapId, .location = tap->_location, .placement = tap->_placement, .options = tap->_options,
			.pid = tap->_pid, .enabled = !tap->_timedOut, .mask = tap->_mask, .created = tap->_created,
		};
	}
	pthread_mutex_unlock(&g_lock);
	return count;
}

static CGEventTap* ownTapLocked(uint32_t tapId)
{
	for (size_t i = 0; i < g_tapCount; i++)
		if (g_taps[i]->_owner == 0 && g_taps[i]->_tapId == tapId)
			return g_taps[i];
	return nil;
}

void _CGEventTapRequested(uint32_t tapId, pid_t asker, CGEventRef event, CGTapTicket ticket, uint32_t flags, mach_port_t port)
{
	pthread_mutex_lock(&g_lock);
	CGEventTap* tap = ownTapLocked(tapId);
	BOOL listenOnly = (flags & kCGTapEventListenOnly) != 0;

	if (tap == nil || (!(flags & kCGTapEventPosted) && takeSeenLocked(tap, event)) || !tap->_enabled)
	{
		if (!listenOnly)
			_CGEventPortAnswer(port, ticket, kCGTapAnswerUnchanged, NULL);
		mach_port_deallocate(mach_task_self(), port);
	}
	else
	{
		CGEventPass* pass = [[CGEventPass alloc] init];
		pass->event = (CGEventRef) CFRetain(event);
		pass->number = ++g_nextPass;
		if (listenOnly)
		{
			sendToTap(tap, pass, YES, 0);
			mach_port_deallocate(mach_task_self(), port);
			if (flags & kCGTapEventPosted)
				noteSeenLocked(tap, event);
		}
		else
		{
			pass->original = (CGEvent*) CGEventCreateCopy(event);
			pass->answerPort = port;
			pass->asker = asker;
			pass->ticket = ticket;
			pass->taps = [[NSArray alloc] initWithObjects: &tap count: 1];
			pass->external = (flags & kCGTapEventPosted) != 0;
			submitPassLocked(pass, nil);
		}
		deferRelease(pass);
	}
	unlockAndRelease();
}

// Any process of the user can say this, so it counts only if it is true: the tap has or had an event of that very process
// for too long, by the clock of this one. If it was the process that did not run, and not the callback, the tap stays.
void _CGEventTapTimedOut(uint32_t tapId, pid_t asker)
{
	pthread_mutex_lock(&g_lock);
	CGEventTap* tap = [ownTapLocked(tapId) retain];
	const uint64_t now = nowNs();
	BOOL slow = tap != nil && tap->_slowFor == asker && now - tap->_slowAt < (uint64_t) (kTapTimeoutSeconds * 1e9);
	BOOL holds = NO;
	for (CGEventPass* pass in g_pending)
	{
		if (pass->waiting != tap)
			continue;
		holds = YES;
		slow = slow || (pass->answerPort != MACH_PORT_NULL && pass->asker == asker && heldTooLong(pass, now));
	}
	if (tap != nil && tap->_enabled && slow)
	{
		tap->_enabled = NO;
		tap->_timedOut = YES;
		// The callback is told on the run loop the tap is in: when it returns, if it still has an event
		if (holds)
		{
			giveUpOnTapLocked(tap);
		}
		else
		{
			CGEventPass* notice = [[CGEventPass alloc] init];
			notice->event = CGEventCreate(NULL);
			CGEventSetType(notice->event, kCGEventTapDisabledByTimeout);
			sendToTap(tap, notice, YES, 0);
			deferRelease(notice);
		}
	}
	if (tap != nil)
		deferRelease(tap);
	unlockAndRelease();
}

// MARK: public interface

static CGEventTap* createTap(CGEventTapLocation location, pid_t pid, CGEventTapPlacement place, CGEventTapOptions options,
	CGEventMask mask, CGEventTapCallBack callback, void* userInfo, CFMachPortRef* outPort)
{
	if (!CGPreflightListenEventAccess())
		return nil;
	if (callback == NULL || location > kCGAnnotatedSessionEventTap || place > kCGTailAppendEventTap
		|| (options & ~kCGEventTapOptionListenOnly) != 0)
		return nil;

	CGEventTap* tap = [[CGEventTap alloc] initWithLocation: location
													pid: pid
												placement: place
													options: options
													mask: mask
												callback: callback
												userInfo: userInfo];
	if (!tap)
		return nil;

	CFMachPortRef mp = [tap createCFMachPort];

	// The port holds the tap now.
	[tap release];
	if (!mp)
		return nil;

	registerTap(tap);
	notify_post(kCGNotifyEventTapAdded);
	_CGEventPortTapsChanged();
	*outPort = mp;
	return tap;
}

CFMachPortRef CGEventTapCreate(CGEventTapLocation tap, CGEventTapPlacement place,
	CGEventTapOptions options, CGEventMask eventsOfInterest, CGEventTapCallBack callback, void *userInfo)
{
	CFMachPortRef mp = NULL;

	createTap(tap, 0, place, options, eventsOfInterest, callback, userInfo, &mp);
	return mp;
}

CFMachPortRef CGEventTapCreateForPid(pid_t pid, CGEventTapPlacement place,
	CGEventTapOptions options, CGEventMask eventsOfInterest, CGEventTapCallBack callback, void *userInfo)
{
	CFMachPortRef mp = NULL;

	if (pid <= 0)
		return NULL;
	createTap(kCGAnnotatedSessionEventTap, pid, place, options, eventsOfInterest, callback, userInfo, &mp);
	return mp;
}

// The process a process serial number names: the calling one (kCurrentProcess), or the one whose Unix
// process ID is the low word, as the Process Manager makes them. 0 when it names none.
static pid_t pidOfSerialNumber(const void* psn)
{
	const uint32_t* words = (const uint32_t*) psn;
	uint32_t high, low;

	if (!psn)
		return 0;
	high = words[0];
	low = words[1];
	if (high != 0 || low < 2 /* kNoProcess, kSystemProcess */ || low > INT32_MAX)
		return 0;
	return low == 2 /* kCurrentProcess */ ? getpid() : (pid_t) low;
}

CFMachPortRef CGEventTapCreateForPSN(void *processSerialNumber, CGEventTapPlacement place,
	CGEventTapOptions options, CGEventMask eventsOfInterest, CGEventTapCallBack callback, void *userInfo)
{
	const uint32_t* words = (const uint32_t*) processSerialNumber;
	pid_t pid = pidOfSerialNumber(processSerialNumber);

	if (!processSerialNumber)
		return NULL;
	if (pid == 0)
	{
		// A tap for a process of another number: it exists, and sees nothing of this process.
		pid = (pid_t) words[1];
		if (pid <= 0)
			pid = INT32_MAX;
	}
	return CGEventTapCreateForPid(pid, place, options, eventsOfInterest, callback, userInfo);
}

void CGEventTapEnable(CFMachPortRef tap, bool enable)
{
	if (!tap)
		return;

	pthread_mutex_lock(&g_lock);

	CGEventTap* t = tapForPort(tap);
	// The processes that gave up on the tap do not send it anything until they are told.
	BOOL again = enable && t && t->_timedOut;

	if (t)
		t->_enabled = enable;
	if (again)
		t->_timedOut = NO;

	pthread_mutex_unlock(&g_lock);
	if (again)
		_CGEventPortTapsChanged();
}

bool CGEventTapIsEnabled(CFMachPortRef tap)
{
	bool enabled = false;

	if (!tap)
		return false;

	pthread_mutex_lock(&g_lock);

	CGEventTap* t = tapForPort(tap);

	if (t)
		enabled = t->_enabled;

	pthread_mutex_unlock(&g_lock);
	return enabled;
}

static void postToPipeline(CGEventRef event, CGEventTapLocation location, pid_t pid, bool copy, bool external);

void _CGEventPostToPipeline(CGEventRef event, CGEventTapLocation location, pid_t pid, bool copy)
{
	postToPipeline(event, location, pid, copy, false);
}

static void postToPipeline(CGEventRef event, CGEventTapLocation location, pid_t pid, bool copy, bool external)
{
	int firstGroup = location;

	if (!event)
		return;
	if (location > kCGAnnotatedSessionEventTap)
		return;
	// An event for a process: from the annotated session on, which is where the events for a
	// process are.
	if (pid != 0)
		firstGroup = kCGAnnotatedSessionEventTap;

	CGEvent* e = copy ? (CGEvent*) CGEventCreateCopy(event) : (CGEvent*) CFRetain(event);

	if (e->_timestamp == 0)
		e->_timestamp = nowNs();

	if (pid != 0 && pid != getpid())
	{
		_CGEventSendToProcess((CGEventRef) e, pid);
		CFRelease(e);
		return;
	}

	_CGEventStateRecordEvent((CGEventRef) e);

	// Without taps (the usual case) the event goes straight on. A tap made at this very moment
	// may miss the event, which is the same as the tap having been made a moment later. Events
	// that are held or waiting come first, though.
	if (__atomic_load_n(&g_tapCount, __ATOMIC_RELAXED) == 0 && __atomic_load_n(&g_inFlight, __ATOMIC_RELAXED) == 0)
	{
		if (external && e->_fields[kCGSEventTapsOnly] == 0)
		{
			pthread_mutex_lock(&g_lock);
			queueOutgoing((CGEventRef) e);
			unlockAndRelease();
		}
		else
		{
			_CGEventStreamEnqueue((CGEventRef) e);
		}
		CFRelease(e);
		return;
	}

	CGEventPass* pass = [[CGEventPass alloc] init];

	pass->event = (CGEventRef) e;
	pass->external = external;

	pthread_mutex_lock(&g_lock);
	pass->number = ++g_nextPass;
	NSMutableArray* snapshot = [[NSMutableArray alloc] initWithCapacity: g_tapCount];
	size_t i = 0;

	while (i < g_tapCount && [g_taps[i] group] < firstGroup)
		i++;
	// Only what comes from the window system starts at the first tap without being external. A tap of this process has
	// seen it already if another process posted it.
	BOOL returns = !external && location == kCGHIDEventTap;
	for (; i < g_tapCount; i++)
		if (!returns || g_taps[i]->_owner != 0 || !takeSeenLocked(g_taps[i], (CGEventRef) e))
			[snapshot addObject: g_taps[i]];
	pass->taps = snapshot;
	submitPassLocked(pass, nil);
	unlockAndRelease();

	[pass release];
}

void CGEventPost(CGEventTapLocation tap, CGEventRef event)
{
	postToPipeline(event, tap, 0, true, tap == kCGHIDEventTap || tap == kCGSessionEventTap);
}

void CGEventPostToPid(pid_t pid, CGEventRef event)
{
	if (!event || pid <= 0)
		return;

	// The target of the event is named on the event that is delivered, not on the caller's.
	CGEvent* e = (CGEvent*) CGEventCreateCopy(event);

	e->_fields[kCGEventTargetUnixProcessID] = pid;
	_CGEventPostToPipeline((CGEventRef) e, kCGSessionEventTap, pid, false);
	CFRelease(e);
}

void CGEventPostToPSN(void *processSerialNumber, CGEventRef event)
{
	pid_t pid = pidOfSerialNumber(processSerialNumber);

	if (!event || !processSerialNumber)
		return;
	if (pid == 0)
	{
		// It names no process: the event goes nowhere.
		return;
	}

	CGEvent* e = (CGEvent*) CGEventCreateCopy(event);

	e->_fields[kCGEventTargetProcessSerialNumber] = ((int64_t) ((const uint32_t*) processSerialNumber)[0] << 32) | ((const uint32_t*) processSerialNumber)[1];
	_CGEventPostToPipeline((CGEventRef) e, kCGSessionEventTap, pid, false);
	CFRelease(e);
}

void CGEventTapPostEvent(CGEventTapProxy proxy, CGEventRef event)
{
	CGEventTap* tap = (CGEventTap*) proxy;

	if (!event)
		return;

	CGEvent* e = (CGEvent*) CGEventCreateCopy(event);

	if (e->_timestamp == 0)
		e->_timestamp = nowNs();

	CGEventPass* pass = [[CGEventPass alloc] init];

	pass->event = (CGEventRef) e;

	pthread_mutex_lock(&g_lock);
	// Posted from the callback for an event of another process: that one takes it on from this tap, or drops it when the
	// event has gone on without the tap. The last callback that began is the one that runs: it can be within another one,
	// in a run loop of that. The proxy is only compared, as it need not be a tap.
	CGEventPass* current = nil;
	for (CGEventCallout* callout in g_callouts)
		if (callout->tap == tap)
			current = callout->pass;
	if (current != nil && current->answerPort != MACH_PORT_NULL)
	{
		_CGEventPortPostAfterTap(current->answerPort, current->ticket, (CGEventRef) e);
		pthread_mutex_unlock(&g_lock);
		[pass release];
		return;
	}
	pthread_mutex_unlock(&g_lock);

	_CGEventStateRecordEvent((CGEventRef) e);

	pthread_mutex_lock(&g_lock);
	pass->number = ++g_nextPass;
	// From the tap after the one of the proxy on. A proxy that is not a tap of the registry
	// starts at the first tap.
	size_t i = 0;

	for (size_t j = 0; j < g_tapCount; j++)
	{
		if (g_taps[j] == tap)
		{
			i = j + 1;
			break;
		}
	}

	NSMutableArray* snapshot = [[NSMutableArray alloc] initWithCapacity: g_tapCount];

	for (; i < g_tapCount; i++)
		[snapshot addObject: g_taps[i]];
	pass->taps = snapshot;

	submitPassLocked(pass, tap);
	unlockAndRelease();

	[pass release];
}

CGError CGGetEventTapList(uint32_t maxNumberOfTaps, CGEventTapInformation *tapList, uint32_t *eventTapCount)
{
	if (!eventTapCount)
		return kCGErrorIllegalArgument;

	pthread_mutex_lock(&g_lock);

	if (tapList == NULL)
	{
		*eventTapCount = (uint32_t) g_tapCount;
	}
	else
	{
		uint32_t n = 0;

		for (size_t i = 0; i < g_tapCount && n < maxNumberOfTaps; i++, n++)
		{
			CGEventTap* t = g_taps[i];
			CGEventTapInformation* info = &tapList[n];

			memset(info, 0, sizeof(*info));
			info->eventTapID = t->_tapId;
			info->tapPoint = t->_location;
			info->options = t->_options;
			info->eventsOfInterest = t->_mask;
			info->tappingProcess = t->_owner != 0 ? t->_owner : getpid();
			info->processBeingTapped = t->_pid;
			info->enabled = t->_enabled;
			info->minUsecLatency = t->_callCount ? (float) t->_minLatency : 0;
			info->avgUsecLatency = t->_callCount ? (float) (t->_totalLatency / t->_callCount) : 0;
			info->maxUsecLatency = (float) t->_maxLatency;
		}
		*eventTapCount = n;
	}

	pthread_mutex_unlock(&g_lock);
	return kCGErrorSuccess;
}

// Posting is possible where the window system takes events from programs. Darling keeps no right of its own for it:
// where the user has to allow it (the desktop's portal on Wayland), the desktop asks, for the request function or the
// first posted event, never for the preflight. That answers no once it was refused. AXIsProcessTrusted() answers
// the same. Event taps see the input of all Darling programs of the user, with no right to ask for either; that of
// other clients of the window system never, although on X11 CGEventSourceKeyState() sees the whole keyboard.
bool CGPreflightPostEventAccess(void)
{
	CGSConnectionID connection = CGSMainConnectionID();

	return connection != 0 && [_CGSConnectionForID(connection) canPostEvents];
}

bool CGRequestPostEventAccess(void)
{
	CGSConnectionID connection = CGSMainConnectionID();

	if (connection != 0)
		[_CGSConnectionForID(connection) requestPostEvents];
	return CGPreflightPostEventAccess();
}

bool CGPreflightListenEventAccess(void)
{
	return true;
}

bool CGRequestListenEventAccess(void)
{
	return CGPreflightListenEventAccess();
}
