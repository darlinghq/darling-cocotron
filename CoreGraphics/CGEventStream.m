/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// The event stream of the process: the events that went through the event taps and are for this
// process, in the order they arrived. The frameworks above CoreGraphics read it (HIToolbox, on
// the thread that waits for events), and so can the program itself (CGEventCreateNextEvent). The
// events stay in this process; a program that asked for the event port (CGSGetEventPort) gets an
// empty message there when there is something to read.
//
// The stream keeps events only while a reader is registered (_CGSEventStreamSetReadySource) or
// once the program has used one of these two functions: nobody would ever take them out otherwise,
// and a program that only posts events must not grow.

#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <mach/mach.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include "CGEventTapInternal.h"
#include "CGSVirtualHID.h"
#import "CGEventObjC.h"
#import <CoreGraphics/CGSConnection.h>

// More than this many events wait for the reader: the new ones are dropped.
#define kStreamCapacityLimit 65536

static pthread_mutex_t g_streamLock = PTHREAD_MUTEX_INITIALIZER;
static CGEventRef* g_ring;
static size_t g_ringCapacity, g_ringHead, g_ringCount;
static CFRunLoopSourceRef g_readySource;
static CFRunLoopRef g_readyRunLoop;
// The event port of the main connection, once the program reads the stream itself.
static mach_port_t g_eventPort;
// The reader has been told that there is something to read and has not seen the stream empty since.
static bool g_signalled;

// Scroll wheel events that wait in the stream together are one larger scroll: a compositor sends
// about 55 wheel events a second and the reader applies a queued event at a time, so when drawing
// takes longer than the interval between two events they pile up and a list keeps scrolling after
// the user has stopped. An event is merged only with the one that arrived just before it and is
// still unread, so no other event moves.

// What a scroll wheel event moves: the fields that add up.
static const CGEventField kScrollDeltaFields[] = {
	kCGScrollWheelEventDeltaAxis1, kCGScrollWheelEventDeltaAxis2, kCGScrollWheelEventDeltaAxis3,
	kCGScrollWheelEventFixedPtDeltaAxis1, kCGScrollWheelEventFixedPtDeltaAxis2, kCGScrollWheelEventFixedPtDeltaAxis3,
	kCGScrollWheelEventPointDeltaAxis1, kCGScrollWheelEventPointDeltaAxis2, kCGScrollWheelEventPointDeltaAxis3,
	kCGScrollWheelEventAcceleratedDeltaAxis1, kCGScrollWheelEventAcceleratedDeltaAxis2,
	kCGScrollWheelEventRawDeltaAxis1, kCGScrollWheelEventRawDeltaAxis2,
};

// What two scroll wheel events must have in common to be one scroll: the same unit, phase, native window
// and, for an event of the application (or of a backend that names no native window: macOS.backend), the window
// number of kCGSTouchWindowNumber. The window under the pointer is not a field of a scroll wheel event.
// kCGSTouchWindowNumber is 0 on the events of X11 and Wayland, which name their window natively, so for them
// the comparison is of 0 with 0 and nothing changes.
static const CGEventField kScrollSameFields[] = {
	kCGScrollWheelEventIsContinuous, kCGScrollWheelEventScrollPhase, kCGScrollWheelEventMomentumPhase,
	kCGScrollWheelEventMomentumOptionPhase, kCGSEventNativeWindow, kCGSTouchWindowNumber,
};

// Only the events inside a phase merge: the phase that starts or ends a gesture (began, ended,
// cancelled, may begin, and the same of the momentum) is the information the reader acts on, so
// an event with one stays as it is. Events without a phase, as a wheel makes them, and the changes
// of a gesture merge.
static BOOL scrollPhasesMerge(const CGEvent* event)
{
	int64_t phase = event->_fields[kCGScrollWheelEventScrollPhase];
	int64_t momentum = event->_fields[kCGScrollWheelEventMomentumPhase];

	return (phase == 0 || phase == kCGScrollPhaseChanged) &&
		   (momentum == kCGMomentumScrollPhaseNone || momentum == kCGMomentumScrollPhaseContinue);
}

// The scroll the two events make together, as a new event, or NULL if they are not one scroll.
// The later event keeps everything but the amounts: its time, place and the rest.
static CGEventRef copyMergedScroll(CGEventRef olderRef, CGEventRef newerRef)
{
	const CGEvent* older = (const CGEvent*) olderRef;
	const CGEvent* newer = (const CGEvent*) newerRef;

	if (older->_type != kCGEventScrollWheel || newer->_type != kCGEventScrollWheel)
		return NULL;
	// An event made of a record or carrying the object it stands for has more than the fields.
	if (older->_eventRecord != NULL || newer->_eventRecord != NULL || older->_clientData != nil || newer->_clientData != nil)
		return NULL;
	if (older->_flags != newer->_flags || !scrollPhasesMerge(older))
		return NULL;
	for (size_t i = 0; i < sizeof(kScrollSameFields) / sizeof(kScrollSameFields[0]); i++)
	{
		if (older->_fields[kScrollSameFields[i]] != newer->_fields[kScrollSameFields[i]])
			return NULL;
	}

	CGEvent* merged = (CGEvent*) CGEventCreateCopy(newerRef);

	if (merged == nil)
		return NULL;
	for (size_t i = 0; i < sizeof(kScrollDeltaFields) / sizeof(kScrollDeltaFields[0]); i++)
		merged->_fields[kScrollDeltaFields[i]] += older->_fields[kScrollDeltaFields[i]];
	return (CGEventRef) merged;
}

// Makes the event port readable. It holds one message: while that is unread there is nothing to add.
static void signalEventPort(mach_port_t port)
{
	mach_msg_header_t message = {
		.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0),
		.msgh_size = sizeof(message),
		.msgh_remote_port = port,
	};

	// A message that was not queued comes back with the send right it carried
	if (mach_msg(&message, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(message), 0, MACH_PORT_NULL, 0, MACH_PORT_NULL) == MACH_SEND_TIMED_OUT)
		mach_msg_destroy(&message);
}

void _CGEventStreamEnqueue(CGEventRef event)
{
	CFRunLoopSourceRef source = NULL;
	CFRunLoopRef runLoop = NULL;
	mach_port_t port = MACH_PORT_NULL;

	// The event was for the event taps only (kCGSEventTapsOnly)
	if (((CGEvent*) event)->_fields[kCGSEventTapsOnly] != 0)
		return;

	pthread_mutex_lock(&g_streamLock);

	if ((g_readySource == NULL && g_eventPort == MACH_PORT_NULL) || g_ringCount >= kStreamCapacityLimit)
	{
		pthread_mutex_unlock(&g_streamLock);
		return;
	}

	if (g_ringCount > 0 && CGEventGetType(event) == kCGEventScrollWheel)
	{
		size_t last = (g_ringHead + g_ringCount - 1) % g_ringCapacity;
		CGEventRef merged = copyMergedScroll(g_ring[last], event);

		if (merged != NULL)
		{
			// The reader has been told about the older event already; this one takes its place.
			CGEventRef older = g_ring[last];

			g_ring[last] = merged;
			pthread_mutex_unlock(&g_streamLock);
			CFRelease(older);
			return;
		}
	}

	if (g_ringCount == g_ringCapacity)
	{
		size_t newCapacity = g_ringCapacity ? g_ringCapacity * 2 : 64;
		CGEventRef* newRing = (CGEventRef*) malloc(newCapacity * sizeof(CGEventRef));

		for (size_t i = 0; i < g_ringCount; i++)
			newRing[i] = g_ring[(g_ringHead + i) % g_ringCapacity];
		free(g_ring);
		g_ring = newRing;
		g_ringCapacity = newCapacity;
		g_ringHead = 0;
	}

	g_ring[(g_ringHead + g_ringCount) % g_ringCapacity] = (CGEventRef) CFRetain(event);
	g_ringCount++;

	if (!g_signalled)
	{
		g_signalled = true;
		port = g_eventPort;
		if (g_readySource)
		{
			source = (CFRunLoopSourceRef) CFRetain(g_readySource);
			runLoop = (CFRunLoopRef) CFRetain(g_readyRunLoop);
		}
	}

	pthread_mutex_unlock(&g_streamLock);

	if (source)
	{
		CFRunLoopSourceSignal(source);
		CFRunLoopWakeUp(runLoop);
		CFRelease(source);
		CFRelease(runLoop);
	}
	if (port != MACH_PORT_NULL)
		signalEventPort(port);
}

extern BOOL _CGSScreenWindowPointFromGlobal(CGPoint global, CGPoint* point);

// While a window of the process is its screen (_CGSDisplaySetScreenWindow), the pointer is in that screen's space: the
// location of a pointer event of the window system is moved there, and the location it was posted with with it.
static void mapPointerLocation(CGEventRef event)
{
	switch (CGEventGetType(event)) {
		case kCGEventLeftMouseDown: case kCGEventLeftMouseUp: case kCGEventRightMouseDown: case kCGEventRightMouseUp:
		case kCGEventMouseMoved: case kCGEventLeftMouseDragged: case kCGEventRightMouseDragged: case kCGEventScrollWheel:
		case kCGEventTabletPointer: case kCGEventTabletProximity: case kCGEventOtherMouseDown: case kCGEventOtherMouseUp:
		case kCGEventOtherMouseDragged:
			break;
		default:
			return;
	}
	CGPoint global = CGEventGetLocation(event), point;
	if (!_CGSScreenWindowPointFromGlobal(global, &point))
		return;
	BOOL posted = CGEventGetIntegerValueField(event, kCGSEventPostedLocationX) == llround(global.x * 1024) &&
		CGEventGetIntegerValueField(event, kCGSEventPostedLocationY) == llround(global.y * 1024);
	CGEventSetLocation(event, point);
	if (posted) {
		CGEventSetIntegerValueField(event, kCGSEventPostedLocationX, llround(point.x * 1024));
		CGEventSetIntegerValueField(event, kCGSEventPostedLocationY, llround(point.y * 1024));
	}
}

// The posted event that is coming back from the window system on this thread (see CoreGraphicsPrivate.h).
static __thread struct {
	CGEventRef posted;
	CGEventType type;
	bool active, delivered;
} g_echo;

// Events of one class are the same input: a pointer movement comes back as moved or dragged by the buttons the
// window system sees, and a modifier key as a flags changed event.
static int echoClass(CGEventType type)
{
	switch (type) {
		case kCGEventMouseMoved: case kCGEventLeftMouseDragged: case kCGEventRightMouseDragged: case kCGEventOtherMouseDragged:
			return kCGEventMouseMoved;
		default:
			return type;
	}
}

void _CGSEventStreamBeginEcho(CGEventRef posted, CGEventType type)
{
	g_echo.posted = posted;
	g_echo.type = type;
	g_echo.active = true;
	g_echo.delivered = false;
}

void _CGSEventStreamEndEcho(void)
{
	g_echo.active = false;
	g_echo.posted = NULL;
}

// Whether the event is the posted one returning, and if so puts it into the stream.
static bool takeEcho(CGEventRef event)
{
	if (!g_echo.active || echoClass(CGEventGetType(event)) != echoClass(g_echo.type))
		return false;
	_CGEventTapForgetSeen(event);
	if (g_echo.posted == NULL || g_echo.delivered)
		return true;
	g_echo.delivered = true;

	// What the window system says of the event (window, location, click count) stays; what the poster said
	// and the window system does not carry is put back.
	static const CGEventField fields[] = {
		kCGEventSourceUserData, kCGEventSourceStateID, kCGEventSourceUnixProcessID, kCGMouseEventClickState,
	};
	for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); i++) {
		int64_t value = CGEventGetIntegerValueField(g_echo.posted, fields[i]);
		if (value != 0)
			CGEventSetIntegerValueField(event, fields[i], value);
	}
	if (CGEventGetType(event) == kCGEventScrollWheel) {
		// One wheel step of several that make up the posted event: it carries the whole movement.
		for (size_t i = 0; i < sizeof(kScrollDeltaFields) / sizeof(kScrollDeltaFields[0]); i++)
			((CGEvent*) event)->_fields[kScrollDeltaFields[i]] = ((CGEvent*) g_echo.posted)->_fields[kScrollDeltaFields[i]];
	}
	if (_CGSEventHasSetString(g_echo.posted)) {
		UniChar string[32];
		UniCharCount length = 0;
		CGEventKeyboardGetUnicodeString(g_echo.posted, 32, &length, string);
		CGEventKeyboardSetUnicodeString(event, length, string);
	}
	_CGEventStreamEnqueue(event);
	return true;
}

void _CGSEventStreamPost(CGEventRef event)
{
	if (event) {
		mapPointerLocation(event);
		if (takeEcho(event))
			return;
		// QUIRK: input of the window system has the source process 0, not the process that made the event object.
		// Not documented. Evidence: inference only, from the field being the process that is the source of the event,
		// and hardware input having none. Not observed on macOS.
		// Test: appkit-event-tap-real-input.m, "come from no process"
		CGEventSetIntegerValueField(event, kCGEventSourceUnixProcessID, 0);
		// What the keyboard and pointer of the machine would have delivered
		_CGSVirtualHIDPost(event);
		_CGEventStateBeginWindowSystemPost();
		_CGEventPostToPipeline(event, kCGHIDEventTap, 0, false);
		_CGEventStateEndWindowSystemPost();
	}
}

void _CGSEventStreamSyncKeys(const uint8_t bitmap[32])
{
	_CGEventStateSyncWindowSystemKeys(bitmap);
}

void _CGSEventStreamReleaseButtons(void)
{
	_CGEventStateReleaseWindowSystemButtons();
}

void _CGSEventSetClientData(CGEventRef event, CFTypeRef data)
{
	if (!event)
		return;

	void* value = [(id) data retain];
	id old = (id) __atomic_exchange_n((void**) &((CGEvent*) event)->_clientData, value, __ATOMIC_ACQ_REL);
	[old release];
}

CFTypeRef _CGSEventGetClientData(CGEventRef event)
{
	if (!event)
		return NULL;
	return (CFTypeRef) __atomic_load_n((void**) &((CGEvent*) event)->_clientData, __ATOMIC_ACQUIRE);
}

CGEventRef _CGSEventStreamCopyNextEvent(void)
{
	CGEventRef event = NULL;

	pthread_mutex_lock(&g_streamLock);

	if (g_ringCount > 0)
	{
		event = g_ring[g_ringHead];
		g_ringHead = (g_ringHead + 1) % g_ringCapacity;
		g_ringCount--;
	}
	else
	{
		g_signalled = false;
	}

	pthread_mutex_unlock(&g_streamLock);
	return event;
}

// The stream is that of the main connection. The port and the events of a second connection of the
// process are its own on macOS; here such a connection has neither.
static CGError eventPortOfConnection(CGSConnectionID cid, mach_port_t* port)
{
	bool waiting = false;

	if (_CGSConnectionForID(cid) == nil)
		return kCGErrorFailure;
	if (cid != CGSMainConnectionID())
		return kCGErrorNotImplemented;

	pthread_mutex_lock(&g_streamLock);
	if (g_eventPort == MACH_PORT_NULL && mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &g_eventPort) == KERN_SUCCESS)
	{
		mach_port_limits_t limits = { .mpl_qlimit = 1 };

		mach_port_insert_right(mach_task_self(), g_eventPort, g_eventPort, MACH_MSG_TYPE_MAKE_SEND);
		mach_port_set_attributes(mach_task_self(), g_eventPort, MACH_PORT_LIMITS_INFO, (mach_port_info_t) &limits, MACH_PORT_LIMITS_INFO_COUNT);
		waiting = g_ringCount > 0;
	}
	*port = g_eventPort;
	pthread_mutex_unlock(&g_streamLock);
	_CGEventPortOpen();

	if (waiting)
		signalEventPort(*port);
	return *port != MACH_PORT_NULL ? kCGErrorSuccess : kCGErrorFailure;
}

CGError CGSGetEventPort(CGSConnectionID cid, mach_port_t* port)
{
	mach_port_t eventPort;
	CGError error = eventPortOfConnection(cid, &eventPort);

	if (error == kCGErrorSuccess)
		*port = eventPort;
	return error;
}

CGEventRef CGEventCreateNextEvent(CGSConnectionID cid)
{
	mach_port_t port;

	if (eventPortOfConnection(cid, &port) != kCGErrorSuccess)
		return NULL;

	CGEventRef event = _CGSEventStreamCopyNextEvent();

	// The main run loop takes the events of the window system. A main thread that reads them in a loop
	// of its own does not turn it, so the input that has arrived is taken here.
	if (event == NULL && pthread_main_np())
	{
		[_CGSConnectionForID(cid) refreshHardwareState];
		event = _CGSEventStreamCopyNextEvent();
	}
	return event;
}

void _CGSEventStreamSetReadySource(CFRunLoopSourceRef source, CFRunLoopRef runLoop)
{
	CFRunLoopSourceRef oldSource;
	CFRunLoopRef oldRunLoop;
	bool signalNow = false;
	CGEventRef* discarded = NULL;
	size_t discardedCount = 0;

	if (source)
		CFRetain(source);
	if (runLoop)
		CFRetain(runLoop);

	pthread_mutex_lock(&g_streamLock);

	oldSource = g_readySource;
	oldRunLoop = g_readyRunLoop;
	g_readySource = runLoop ? source : NULL;
	g_readyRunLoop = source ? runLoop : NULL;

	if (g_readySource == NULL && g_eventPort == MACH_PORT_NULL)
	{
		// Nobody reads any more: what is waiting is not wanted.
		discarded = g_ring;
		discardedCount = g_ringCount;
		if (discarded)
		{
			// Keep the order for the release loop below.
			CGEventRef* copy = (CGEventRef*) malloc(discardedCount * sizeof(CGEventRef) + 1);
			for (size_t i = 0; i < discardedCount; i++)
				copy[i] = g_ring[(g_ringHead + i) % g_ringCapacity];
			free(g_ring);
			discarded = copy;
		}
		g_ring = NULL;
		g_ringCapacity = g_ringHead = g_ringCount = 0;
		g_signalled = false;
	}
	else if (g_readySource != NULL && g_ringCount > 0)
	{
		g_signalled = true;
		signalNow = true;
	}
	else
	{
		g_signalled = false;
	}

	pthread_mutex_unlock(&g_streamLock);

	if (source && runLoop)
		_CGEventPortOpen();
	if (signalNow)
	{
		CFRunLoopSourceSignal(source);
		CFRunLoopWakeUp(runLoop);
	}

	for (size_t i = 0; i < discardedCount; i++)
		CFRelease(discarded[i]);
	free(discarded);

	if (oldSource)
		CFRelease(oldSource);
	if (oldRunLoop)
		CFRelease(oldRunLoop);
	// The retains taken above are the ones the stream keeps; a NULL pair keeps none.
	if (!(source && runLoop))
	{
		if (source)
			CFRelease(source);
		if (runLoop)
			CFRelease(runLoop);
	}
}
