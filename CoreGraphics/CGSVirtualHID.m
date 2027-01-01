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

#import "CGSVirtualHID.h"

#include <IOKit/IOKitLib.h>
#ifdef __BLOCKS__
#include <dispatch/dispatch.h>
#endif
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// The connection to the built-in devices of iokitd (IOHIDInputDevice.h there is the other side of
// it): a connection of type "FEED" to a device with the feed property, whose method 0 takes an array
// of {usage page, usage, value} as one frame of the device's input report.
#define kFeedConnectType 0x46454544
#define kFeedPost 0
#define kFeedProperty "DarlingVirtualHIDFeed"
#define kFeedMaxValues 64

typedef struct {
	uint32_t usagePage;
	uint32_t usage;
	int32_t value;
} FeedValue;

// How soon a process that found no built-in devices looks again (they come and go with the real ones)
#define kLookupIntervalSeconds 5

// Keyboard/Keypad page usage of a key, by the virtual key code of the key (the physical position of
// the key; Carbon's kVK_ constants), or 0. The device has the usages 0x04 .. 0x73 and the modifier keys
// 0xe0 .. 0xe7.
static uint8_t usageOfKeyCode(int64_t keyCode)
{
	static const uint8_t table[128] = {
		/* 0x00 */ 0x04, 0x16, 0x07, 0x09, 0x0b, 0x0a, 0x1d, 0x1b, 0x06, 0x19, 0x64, 0x05, 0x14, 0x1a, 0x08, 0x15,
		/* 0x10 */ 0x1c, 0x17, 0x1e, 0x1f, 0x20, 0x21, 0x23, 0x22, 0x2e, 0x26, 0x24, 0x2d, 0x25, 0x27, 0x30, 0x12,
		/* 0x20 */ 0x18, 0x2f, 0x0c, 0x13, 0x28, 0x0f, 0x0d, 0x34, 0x0e, 0x33, 0x31, 0x36, 0x38, 0x11, 0x10, 0x37,
		/* 0x30 */ 0x2b, 0x2c, 0x35, 0x2a, 0x00, 0x29, 0xe7, 0xe3, 0xe1, 0x39, 0xe2, 0xe0, 0xe5, 0xe6, 0xe4, 0x00,
		/* 0x40 */ 0x6c, 0x63, 0x00, 0x55, 0x00, 0x57, 0x00, 0x53, 0x00, 0x00, 0x00, 0x54, 0x58, 0x00, 0x56, 0x6d,
		/* 0x50 */ 0x6e, 0x67, 0x62, 0x59, 0x5a, 0x5b, 0x5c, 0x5d, 0x5e, 0x5f, 0x6f, 0x60, 0x61, 0x00, 0x00, 0x00,
		/* 0x60 */ 0x3e, 0x3f, 0x40, 0x3c, 0x41, 0x42, 0x00, 0x44, 0x00, 0x68, 0x6b, 0x69, 0x00, 0x43, 0x65, 0x45,
		/* 0x70 */ 0x00, 0x6a, 0x49, 0x4a, 0x4b, 0x4c, 0x3d, 0x4d, 0x3b, 0x4e, 0x3a, 0x50, 0x4f, 0x51, 0x52, 0x00,
	};
	return keyCode >= 0 && keyCode < 128 ? table[keyCode] : 0;
}

// The modifier flag a modifier key sets while it is down, by key code; 0 for the other keys
static CGEventFlags flagOfModifierKeyCode(int64_t keyCode)
{
	switch (keyCode) {
		case 0x38: case 0x3c: return kCGEventFlagMaskShift;
		case 0x3b: case 0x3e: return kCGEventFlagMaskControl;
		case 0x3a: case 0x3d: return kCGEventFlagMaskAlternate;
		case 0x37: case 0x36: return kCGEventFlagMaskCommand;
		case 0x39: return kCGEventFlagMaskAlphaShift;
	}
	return 0;
}

// What an event of the window system says, taken from the event when it is posted
typedef struct {
	CGEventType type;
	int64_t keyCode;
	CGEventFlags flags;
	int64_t button;
	int64_t deltaX, deltaY;
	int64_t scrollY, scrollX;
} Input;

// All of the state below belongs to the queue (without libdispatch, the ppc slice: to the worker thread). The poster
// never handles the input itself: looking for the devices waits for launchd and iokitd, and the poster is usually
// the main thread.
#ifdef __BLOCKS__
static dispatch_queue_t g_queue;
#else
typedef struct Work {
	struct Work* next;
	BOOL releaseAll;
	Input input;
} Work;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_posted = PTHREAD_COND_INITIALIZER;
static Work* g_first;
static Work* g_last;
static BOOL g_workerStarted;
#endif
static io_connect_t g_keyboard, g_pointer;
static time_t g_nextLookup;
// The keys (by usage) and buttons (by usage - 1) this process holds down. A key has a bit for every
// usage a uint8_t holds: the modifier keys are 0xe0 .. 0xe7.
#define kUsageCount (UINT8_MAX + 1)
static uint8_t g_keysDown[kUsageCount / 8];
_Static_assert(sizeof(g_keysDown) * 8 > UINT8_MAX, "g_keysDown must have a bit for the largest usage a uint8_t holds");
static uint8_t g_buttonsDown;

static BOOL isKeyDown(uint8_t usage)
{
	return (g_keysDown[usage / 8] >> (usage % 8)) & 1;
}

static void setKeyDown(uint8_t usage, BOOL down)
{
	if (down)
		g_keysDown[usage / 8] |= 1 << (usage % 8);
	else
		g_keysDown[usage / 8] &= ~(1 << (usage % 8));
}

// Finds the built-in devices and connects to them. Looks at most once in a while.
static void connectDevices(void)
{
	time_t now = time(NULL);

	if (now < g_nextLookup)
		return;
	g_nextLookup = now + kLookupIntervalSeconds;

	CFMutableDictionaryRef matching = IOServiceMatching("IOHIDDevice");
	io_iterator_t iterator = 0;

	if (matching == NULL)
		return;
	CFDictionarySetValue(matching, CFSTR(kFeedProperty), kCFBooleanTrue);
	if (IOServiceGetMatchingServices(kIOMasterPortDefault, matching, &iterator) != KERN_SUCCESS)
		return;

	io_service_t service;
	while ((service = IOIteratorNext(iterator)) != 0) {
		CFTypeRef property = IORegistryEntryCreateCFProperty(service, CFSTR("PrimaryUsage"), kCFAllocatorDefault, 0);
		int usage = 0;

		if (property != NULL) {
			if (CFGetTypeID(property) == CFNumberGetTypeID())
				CFNumberGetValue((CFNumberRef) property, kCFNumberIntType, &usage);
			CFRelease(property);
		}
		// The keyboard is the Generic Desktop usage 6, the pointer the mouse, usage 2
		io_connect_t* slot = usage == 6 ? &g_keyboard : usage == 2 ? &g_pointer : NULL;
		io_connect_t connection = 0;

		if (slot != NULL && *slot == 0 && IOServiceOpen(service, mach_task_self(), kFeedConnectType, &connection) == KERN_SUCCESS)
			*slot = connection;
		IOObjectRelease(service);
	}
	IOObjectRelease(iterator);
}

// One frame to a device. The connection is dropped when the device does not take it (it is gone, or
// iokitd was restarted), and looked for again later.
static void post(io_connect_t* connection, const FeedValue* values, size_t count)
{
	if (count == 0 || *connection == 0)
		return;
	if (IOConnectCallStructMethod(*connection, kFeedPost, values, count * sizeof(FeedValue), NULL, NULL) != KERN_SUCCESS) {
		IOServiceClose(*connection);
		*connection = 0;
	}
}

static void postKey(uint8_t usage, BOOL down)
{
	FeedValue value = { 0x07, usage, down };

	setKeyDown(usage, down);
	post(&g_keyboard, &value, 1);
}

static void postButton(int64_t button, BOOL down)
{
	// The built-in pointer has three buttons
	if (button < 0 || button > 2)
		return;
	FeedValue value = { 0x09, (uint32_t) button + 1, down };

	if (down)
		g_buttonsDown |= 1 << button;
	else
		g_buttonsDown &= ~(1 << button);
	post(&g_pointer, &value, 1);
}

static int32_t clampToInt32(int64_t value)
{
	return value > INT32_MAX ? INT32_MAX : value < INT32_MIN ? INT32_MIN : (int32_t) value;
}

static void handle(const Input* input)
{
	switch (input->type) {
		case kCGEventKeyDown:
		case kCGEventKeyUp: {
			uint8_t usage = usageOfKeyCode(input->keyCode);

			if (g_keyboard == 0)
				connectDevices();
			// Auto-repeat is the window system's, a held key is down once
			if (usage != 0 && (input->type == kCGEventKeyUp || !isKeyDown(usage)))
				postKey(usage, input->type == kCGEventKeyDown);
			break;
		}
		case kCGEventFlagsChanged: {
			// A modifier key: the event says that one changed, its key code which
			uint8_t usage = usageOfKeyCode(input->keyCode);
			CGEventFlags flag = flagOfModifierKeyCode(input->keyCode);

			if (g_keyboard == 0)
				connectDevices();
			if (usage != 0 && flag != 0) {
				BOOL down = (input->flags & flag) != 0;

				// Caps Lock reports the state of the lock; of the other modifiers the flag stays while
				// the other key of the pair is down, so there each event turns the key over
				if (flag != kCGEventFlagMaskAlphaShift && down)
					down = !isKeyDown(usage);
				postKey(usage, down);
			}
			break;
		}
		case kCGEventLeftMouseDown:
		case kCGEventRightMouseDown:
		case kCGEventOtherMouseDown:
		case kCGEventLeftMouseUp:
		case kCGEventRightMouseUp:
		case kCGEventOtherMouseUp: {
			BOOL down = input->type == kCGEventLeftMouseDown || input->type == kCGEventRightMouseDown
				|| input->type == kCGEventOtherMouseDown;

			if (g_pointer == 0)
				connectDevices();
			postButton(input->button, down);
			break;
		}
		case kCGEventMouseMoved:
		case kCGEventLeftMouseDragged:
		case kCGEventRightMouseDragged:
		case kCGEventOtherMouseDragged: {
			FeedValue values[2] = { { 0x01, 0x30, clampToInt32(input->deltaX) }, { 0x01, 0x31, clampToInt32(input->deltaY) } };

			if (g_pointer == 0)
				connectDevices();
			if (input->deltaX != 0 || input->deltaY != 0)
				post(&g_pointer, values, 2);
			break;
		}
		case kCGEventScrollWheel: {
			// A scroll event is a vertical and a horizontal wheel, in lines
			FeedValue values[2] = { { 0x01, 0x38, clampToInt32(input->scrollY) }, { 0x0c, 0x238, clampToInt32(input->scrollX) } };

			if (g_pointer == 0)
				connectDevices();
			if (input->scrollY != 0 || input->scrollX != 0)
				post(&g_pointer, values, 2);
			break;
		}
		default:
			break;
	}
}

static void releaseAll(void)
{
	FeedValue values[kFeedMaxValues];
	size_t count = 0;

	for (int usage = 0; usage < kUsageCount; usage++)
		if (isKeyDown((uint8_t) usage)) {
			values[count++] = (FeedValue) { 0x07, (uint32_t) usage, 0 };
			setKeyDown((uint8_t) usage, NO);
			if (count == kFeedMaxValues) {
				post(&g_keyboard, values, count);
				count = 0;
			}
		}
	post(&g_keyboard, values, count);

	count = 0;
	for (int button = 0; button < 3; button++)
		if (g_buttonsDown & (1 << button))
			values[count++] = (FeedValue) { 0x09, (uint32_t) button + 1, 0 };
	g_buttonsDown = 0;
	post(&g_pointer, values, count);
}

#ifdef __BLOCKS__
static void createQueue(void)
{
	g_queue = dispatch_queue_create("CoreGraphics.virtual-hid", DISPATCH_QUEUE_SERIAL);
}

static dispatch_queue_t queue(void)
{
	static pthread_once_t once = PTHREAD_ONCE_INIT;

	pthread_once(&once, createQueue);
	return g_queue;
}
#else
static void* work(void* unused)
{
	for (;;) {
		pthread_mutex_lock(&g_lock);
		while (g_first == NULL)
			pthread_cond_wait(&g_posted, &g_lock);
		Work* item = g_first;
		g_first = item->next;
		if (g_first == NULL)
			g_last = NULL;
		pthread_mutex_unlock(&g_lock);

		if (item->releaseAll)
			releaseAll();
		else
			handle(&item->input);
		free(item);
	}
	return NULL;
}

// Hands the input to the worker, in order. NULL releases everything.
static void enqueue(const Input* input)
{
	Work* item = calloc(1, sizeof(*item));

	if (item == NULL)
		return;
	if (input != NULL)
		item->input = *input;
	else
		item->releaseAll = YES;

	pthread_mutex_lock(&g_lock);
	if (!g_workerStarted) {
		pthread_t thread;

		if (pthread_create(&thread, NULL, work, NULL) != 0) {
			pthread_mutex_unlock(&g_lock);
			free(item);
			return;
		}
		pthread_detach(thread);
		g_workerStarted = YES;
	}
	if (g_last != NULL)
		g_last->next = item;
	else
		g_first = item;
	g_last = item;
	pthread_cond_signal(&g_posted);
	pthread_mutex_unlock(&g_lock);
}
#endif

void _CGSVirtualHIDPost(CGEventRef event)
{
	Input input;

	if (event == NULL)
		return;
	memset(&input, 0, sizeof(input));
	input.type = CGEventGetType(event);

	switch (input.type) {
		case kCGEventKeyDown:
		case kCGEventKeyUp:
			if (input.type == kCGEventKeyDown && CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat))
				return;
			// fall through
		case kCGEventFlagsChanged:
			input.keyCode = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
			input.flags = CGEventGetFlags(event);
			break;
		case kCGEventLeftMouseDown:
		case kCGEventRightMouseDown:
		case kCGEventOtherMouseDown:
		case kCGEventLeftMouseUp:
		case kCGEventRightMouseUp:
		case kCGEventOtherMouseUp:
			input.button = CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber);
			break;
		case kCGEventMouseMoved:
		case kCGEventLeftMouseDragged:
		case kCGEventRightMouseDragged:
		case kCGEventOtherMouseDragged:
			input.deltaX = CGEventGetIntegerValueField(event, kCGMouseEventDeltaX);
			input.deltaY = CGEventGetIntegerValueField(event, kCGMouseEventDeltaY);
			break;
		case kCGEventScrollWheel:
			input.scrollY = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1);
			input.scrollX = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis2);
			// A smooth scroll that moved less than a line still moved
			if (input.scrollY == 0) {
				int64_t points = CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1);
				input.scrollY = points > 0 ? 1 : points < 0 ? -1 : 0;
			}
			if (input.scrollX == 0) {
				int64_t points = CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis2);
				input.scrollX = points > 0 ? 1 : points < 0 ? -1 : 0;
			}
			break;
		default:
			return;
	}
#ifdef __BLOCKS__
	dispatch_async(queue(), ^{
		handle(&input);
	});
#else
	enqueue(&input);
#endif
}

void _CGSVirtualHIDReleaseAll(void)
{
#ifdef __BLOCKS__
	dispatch_async(queue(), ^{
		releaseAll();
	});
#else
	enqueue(NULL);
#endif
}
