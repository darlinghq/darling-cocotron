// Copyright (C) 2026 Lubos Dolezel
//
// Events posted with CGEventPost at the HID and session locations reach other programs through the window
// system, and reach the posting program once. Driven by cg-event-post-window-system-x11.sh, which records what
// a program of the host receives. Modes:
//   post X Y   posts to whatever is at (X, Y): pointer, buttons, scrolling, keys, a string
//   own        posts to a window of its own and counts what arrives, at the event tap and in the application
//   late       posts many keys and a click to a window of its own and reads them more than two seconds later
//   type X Y   types a string and exits at once
//   idle       types a string, waits and ends without running the exit handlers
//   hold X Y   leaves a key, a button and a character down and exits
//   down X Y   posts the key down of a string twice and no key up, as programs that type text do
//   check      nothing is held down

#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifdef DARLING
extern Boolean AXIsProcessTrusted(void);
#endif

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { kKeyA = 0, kKeyY = 0x10, kKeyShift = 56, kKeyCommand = 55, kUserData = 0x5151 };

static void post(CGEventRef event) {
	CGEventSetIntegerValueField(event, kCGEventSourceUserData, kUserData);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
	usleep(30000);
}

static void mouse(CGEventType type, CGPoint point, CGMouseButton button, int clicks) {
	CGEventRef event = CGEventCreateMouseEvent(NULL, type, point, button);
	CGEventSetIntegerValueField(event, kCGMouseEventClickState, clicks);
	post(event);
}

static void key(CGKeyCode code, bool down, CGEventFlags flags) {
	CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, down);
	CGEventSetFlags(event, flags);
	post(event);
}

static void string(UniChar character, bool down) {
	CGEventRef event = CGEventCreateKeyboardEvent(NULL, 0, down);
	CGEventKeyboardSetUnicodeString(event, 1, &character);
	post(event);
}

static void postSequence(CGPoint at) {
	mouse(kCGEventMouseMoved, CGPointMake(at.x - 10, at.y), kCGMouseButtonLeft, 0);
	mouse(kCGEventMouseMoved, at, kCGMouseButtonLeft, 0);
	mouse(kCGEventLeftMouseDown, at, kCGMouseButtonLeft, 1);
	mouse(kCGEventLeftMouseDragged, CGPointMake(at.x + 5, at.y), kCGMouseButtonLeft, 1);
	mouse(kCGEventLeftMouseUp, CGPointMake(at.x + 5, at.y), kCGMouseButtonLeft, 1);
	mouse(kCGEventRightMouseDown, at, kCGMouseButtonRight, 1);
	mouse(kCGEventRightMouseUp, at, kCGMouseButtonRight, 1);
	mouse(kCGEventOtherMouseDown, at, kCGMouseButtonCenter, 1);
	mouse(kCGEventOtherMouseUp, at, kCGMouseButtonCenter, 1);
	mouse(kCGEventOtherMouseDown, at, (CGMouseButton) 3, 1);
	mouse(kCGEventOtherMouseUp, at, (CGMouseButton) 3, 1);

	// Two lines up and one to the right, then 25 points down in steps of 5.
	post(CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 2, 2, -1));
	for (int i = 0; i < 5; i++)
		post(CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, -5));

	key(kKeyA, true, 0);
	key(kKeyA, false, 0);
	// The flags ask for shift, which is not down.
	key(kKeyA, true, kCGEventFlagMaskShift);
	key(kKeyA, false, kCGEventFlagMaskShift);
	// The key to the right of T: its character is the layout's.
	key(kKeyY, true, 0);
	key(kKeyY, false, 0);
	// A modifier held across a key.
	key(kKeyCommand, true, kCGEventFlagMaskCommand);
	key(kKeyA, true, kCGEventFlagMaskCommand);
	key(kKeyA, false, kCGEventFlagMaskCommand);
	key(kKeyCommand, false, 0);
	string(0x00e9, true);
	string(0x00e9, false);
	string(0x6f22, true);
	string(0x6f22, false);

	// Neither of these reaches other programs.
	CGEventRef event = CGEventCreateKeyboardEvent(NULL, kKeyA, true);
	CGEventPost(kCGAnnotatedSessionEventTap, event);
	CGEventPostToPid(1, event);
	CFRelease(event);
}

static int tapCount[32], appCount[64], userData, withString;
// The keys of the strings the program posts to its own window, in the order they arrive: 'd' down, 'u' up.
static char strings[32];

static CGEventRef tapped(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
	if (type < 32) {
		tapCount[type]++;
		if (CGEventGetIntegerValueField(event, kCGEventSourceUserData) == kUserData)
			userData++;
	}
	return event;
}

static void run(NSTimeInterval seconds) {
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
	while (end.timeIntervalSinceNow > 0) {
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
		if (event != nil) {
			if ((event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp) && strlen(strings) + 1 < sizeof(strings)) {
				if ([event.characters isEqualToString: @"\u6f22"])
					strings[strlen(strings)] = event.type == NSEventTypeKeyDown ? 'd' : 'u';
			}
			if (event.type < 64)
				appCount[event.type]++;
			if (event.type == NSEventTypeKeyDown) {
				printf("key down %d '%s'\n", event.keyCode, event.characters.UTF8String);
				if ([event.characters isEqualToString: @"\u6f22"])
					withString++;
			}
			[NSApp sendEvent: event];
		}
		[pool drain];
	}
}

// Opens a window and counts from now on. Returns a point in the window.
static CGPoint openWindow(void) {
	[NSApplication sharedApplication];
	[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
		styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
	window.title = @"cg-event-post";
	window.acceptsMouseMovedEvents = YES;
	[window makeKeyAndOrderFront: nil];
	[NSApp activateIgnoringOtherApps: YES];

	CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly,
		kCGEventMaskForAllEvents, tapped, NULL);
	CHECK(tap != NULL);
	CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
	CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
	run(1);
	memset(tapCount, 0, sizeof(tapCount));
	memset(appCount, 0, sizeof(appCount));
	userData = 0;

	NSRect frame = window.frame;
	return CGPointMake(NSMidX(frame), NSHeight([NSScreen mainScreen].frame) - NSMidY(frame));
}

static void checkCounts(const int *types, const int *expected, int count) {
	for (int i = 0; i < count; i++) {
		printf("type %d: tap %d, application %d\n", types[i], tapCount[types[i]], appCount[types[i]]);
		CHECK(tapCount[types[i]] == expected[i]);
		CHECK(appCount[types[i]] == expected[i]);
	}
}

static void late(void) {
	CGPoint at = openWindow();
	mouse(kCGEventMouseMoved, at, kCGMouseButtonLeft, 0);
	for (int i = 0; i < 300; i++) {
		CGEventRef event = CGEventCreateKeyboardEvent(NULL, kKeyA, i % 2 == 0);
		CGEventPost(kCGHIDEventTap, event);
		CFRelease(event);
	}
	mouse(kCGEventLeftMouseDown, at, kCGMouseButtonLeft, 1);
	mouse(kCGEventLeftMouseUp, at, kCGMouseButtonLeft, 1);
	usleep(2500000);
	run(3);

	static const int types[] = { kCGEventKeyDown, kCGEventKeyUp, kCGEventLeftMouseDown, kCGEventLeftMouseUp };
	static const int expected[] = { 150, 150, 1, 1 };
	checkCounts(types, expected, 4);
}

static void own(void) {
	CGPoint at = openWindow();

	dispatch_async(dispatch_get_global_queue(0, 0), ^{
		mouse(kCGEventMouseMoved, at, kCGMouseButtonLeft, 0);
		mouse(kCGEventLeftMouseDown, at, kCGMouseButtonLeft, 1);
		mouse(kCGEventLeftMouseUp, at, kCGMouseButtonLeft, 1);
		mouse(kCGEventRightMouseDown, at, kCGMouseButtonRight, 1);
		mouse(kCGEventRightMouseUp, at, kCGMouseButtonRight, 1);
		post(CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 3));
		key(kKeyA, true, 0);
		key(kKeyA, false, 0);
		key(kKeyShift, true, kCGEventFlagMaskShift);
		key(kKeyShift, false, 0);
		string(0x6f22, true);
		string(0x6f22, false);
		// The same character again, down and up with no pause between them.
		CGEventRef events[2];
		for (int i = 0; i < 2; i++) {
			UniChar character = 0x6f22;
			events[i] = CGEventCreateKeyboardEvent(NULL, 0, i == 0);
			CGEventKeyboardSetUnicodeString(events[i], 1, &character);
		}
		for (int i = 0; i < 2; i++) {
			CGEventPost(kCGHIDEventTap, events[i]);
			CFRelease(events[i]);
		}
	});
	run(3);

	static const int types[] = { kCGEventLeftMouseDown, kCGEventLeftMouseUp, kCGEventRightMouseDown,
		kCGEventRightMouseUp, kCGEventScrollWheel, kCGEventKeyDown, kCGEventKeyUp, kCGEventFlagsChanged };
	static const int expected[] = { 1, 1, 1, 1, 1, 3, 3, 2 };
	checkCounts(types, expected, 8);
	CHECK(userData >= 12);
	CHECK(withString == 2);
	printf("strings: %s\n", strings);
	CHECK(strcmp(strings, "dudu") == 0);
}

static void checkNothingDown(void) {
	for (int code = 0; code < 128; code++) {
		if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, code)) {
			printf("FAIL: key %d is down\n", code);
			failures++;
		}
	}
	for (int button = 0; button < 5; button++)
		CHECK(!CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, button));
}

int main(int argc, char **argv) {
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	setvbuf(stdout, NULL, _IONBF, 0);
	alarm(60);
	CHECK(argc > 1);
	const char *mode = argc > 1 ? argv[1] : "";
	CGPoint at = CGPointMake(argc > 2 ? atof(argv[2]) : 0, argc > 3 ? atof(argv[3]) : 0);

	if (strcmp(mode, "check") != 0) {
		CHECK(CGPreflightPostEventAccess());
#ifdef DARLING
		CHECK(AXIsProcessTrusted());
#endif
		CHECK(!CGPreflightListenEventAccess());
	}
	if (strcmp(mode, "post") == 0) {
		postSequence(at);
		sleep(1);
	} else if (strcmp(mode, "own") == 0) {
		own();
	} else if (strcmp(mode, "late") == 0) {
		late();
	} else if (strcmp(mode, "type") == 0) {
		// A string typed and the program gone at once.
		mouse(kCGEventMouseMoved, at, kCGMouseButtonLeft, 0);
		string(0x6f22, true);
		string(0x6f22, false);
	} else if (strcmp(mode, "idle") == 0) {
		// A string typed by a program that stays: the keyboard mapping is restored while it runs.
		string(0x6f22, true);
		string(0x6f22, false);
		sleep(4);
		char command[] = "killed";
		printf("%s\n", command);
		_exit(0);
	} else if (strcmp(mode, "hold") == 0) {
		mouse(kCGEventMouseMoved, at, kCGMouseButtonLeft, 0);
		key(kKeyShift, true, kCGEventFlagMaskShift);
		mouse(kCGEventLeftMouseDown, at, kCGMouseButtonLeft, 1);
		string(0x6f22, true);
	} else if (strcmp(mode, "down") == 0) {
		mouse(kCGEventMouseMoved, at, kCGMouseButtonLeft, 0);
		string(0x6f22, true);
		string(0x6f22, true);
		// Longer than the server takes to repeat a held key.
		sleep(2);
	} else if (strcmp(mode, "check") == 0) {
		checkNothingDown();
	}

	printf(failures ? "FAILED %s\n" : "PASSED %s\n", mode);
	[pool drain];
	return failures != 0;
}
