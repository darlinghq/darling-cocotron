// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Keys posted with CGEventPost() on Wayland, where the desktop's RemoteDesktop portal gives them to other programs after
// it has asked the user. Driven by cg-event-post-portal/run.py, which stands in for the portal. Modes:
//   preflight 0|1  only asks whether posting is possible
//   other          posts keys while no window of this process is there, and exits with one held
//   own            posts to a window of its own, allowed: each key is seen once at the event tap and in the application
//   late           the same with many keys, read more than two seconds later
//   picky          posts to a window of its own, and the desktop does not take the second of the two keys
//   ended          posts to a window of its own before the answer, and after the session was refused or has ended
//   silent         the user never answers

#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { kKeyA = 0, kKeyS = 1, kKeyCommand = 55, kKeyShift = 56, kUserData = 0x5151 };

static int tapped[32], arrived[32], marked;
static char characters[64];

static void key(CGKeyCode code, bool down, CGEventFlags flags) {
	CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, down);
	CGEventSetFlags(event, flags);
	CGEventSetIntegerValueField(event, kCGEventSourceUserData, kUserData);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
}

static CGEventRef tap(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
	if (type < 32)
		tapped[type]++;
	return event;
}

static void run(NSTimeInterval seconds) {
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
	while (end.timeIntervalSinceNow > 0) {
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
		if (event != nil) {
			if (event.type < 32)
				arrived[event.type]++;
			if (event.CGEvent != NULL && CGEventGetIntegerValueField(event.CGEvent, kCGEventSourceUserData) == kUserData)
				marked++;
			if (event.type == NSEventTypeKeyDown)
				strlcat(characters, event.characters.UTF8String, sizeof(characters));
			// The keys do nothing in the window.
			if (event.type != NSEventTypeKeyDown && event.type != NSEventTypeKeyUp)
				[NSApp sendEvent: event];
		}
		[pool drain];
	}
}

static void forget(void) {
	memset(tapped, 0, sizeof(tapped));
	memset(arrived, 0, sizeof(arrived));
	characters[0] = '\0';
	marked = 0;
}

static void openWindow(void) {
	[NSApplication sharedApplication];
	[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
		styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
	[window makeKeyAndOrderFront: nil];
	[NSApp activateIgnoringOtherApps: YES];
	CFMachPortRef port = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly,
		kCGEventMaskForAllEvents, tap, NULL);
	CHECK(port != NULL);
	CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(NULL, port, 0), kCFRunLoopCommonModes);
	run(2);
	CHECK(window.isKeyWindow);
	forget();
}

static void expect(const char *when, int downs, int ups, int modifiers, const char *text) {
	printf("%s: down %d/%d, up %d/%d, modifiers %d/%d (tap/application), marked %d, '%s'\n", when, tapped[kCGEventKeyDown],
		arrived[kCGEventKeyDown], tapped[kCGEventKeyUp], arrived[kCGEventKeyUp], tapped[kCGEventFlagsChanged],
		arrived[kCGEventFlagsChanged], marked, characters);
	CHECK(tapped[kCGEventKeyDown] == downs && arrived[kCGEventKeyDown] == downs);
	CHECK(tapped[kCGEventKeyUp] == ups && arrived[kCGEventKeyUp] == ups);
	CHECK(tapped[kCGEventFlagsChanged] == modifiers && arrived[kCGEventFlagsChanged] == modifiers);
	CHECK(marked == downs + ups + modifiers);
	CHECK(strcmp(characters, text) == 0);
	forget();
}

static void stroke(CGEventFlags flags) {
	key(kKeyA, true, flags);
	key(kKeyA, false, flags);
}

int main(int argc, char **argv) {
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	setvbuf(stdout, NULL, _IONBF, 0);
	const char *mode = argc > 1 ? argv[1] : "";
	alarm(strcmp(mode, "silent") == 0 ? 170 : 60);

	if (strcmp(mode, "preflight") == 0) {
		bool expected = argc > 2 && argv[2][0] == '1';
		for (int i = 0; i < 100; i++)
			CHECK(CGPreflightPostEventAccess() == expected);
	} else if (strcmp(mode, "other") == 0) {
		CHECK(CGRequestPostEventAccess());
		sleep(2);
		stroke(0);
		stroke(kCGEventFlagMaskShift);
		key(kKeyCommand, true, kCGEventFlagMaskCommand);
		key(kKeyS, true, kCGEventFlagMaskCommand);
		key(kKeyS, false, kCGEventFlagMaskCommand);
		key(kKeyCommand, false, 0);
		CHECK(CGPreflightPostEventAccess());
		key(kKeyShift, true, kCGEventFlagMaskShift);
	} else if (strcmp(mode, "own") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		forget();
		dispatch_async(dispatch_get_global_queue(0, 0), ^{
			stroke(0);
			stroke(kCGEventFlagMaskShift);
			key(kKeyShift, true, kCGEventFlagMaskShift);
			stroke(kCGEventFlagMaskShift);
			key(kKeyShift, false, 0);
		});
		run(2);
		expect("another thread", 3, 3, 2, "aAA");
		stroke(0);
		run(1);
		expect("the main thread", 1, 1, 0, "a");
	} else if (strcmp(mode, "picky") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		forget();
		// Nothing is read in between, so that the first key is still on its way when the second one is refused.
		stroke(0);
		key(kKeyS, true, 0);
		key(kKeyS, false, 0);
		run(1);
		expect("one refused", 2, 2, 0, "sa");
	} else if (strcmp(mode, "late") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		forget();
		for (int i = 0; i < 30; i++)
			stroke(0);
		usleep(2500000);
		run(2);
		expect("late", 30, 30, 0, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
	} else if (strcmp(mode, "ended") == 0) {
		openWindow();
		// Asks the user, and does not wait for the answer.
		stroke(0);
		run(2);
		expect("before the answer", 1, 1, 0, "a");
		stroke(0);
		run(1);
		expect("the first after it", 1, 1, 0, "a");
		CHECK(!CGPreflightPostEventAccess());
		CHECK(!CGRequestPostEventAccess());
		stroke(kCGEventFlagMaskShift);
		run(1);
		expect("later", 1, 1, 0, argc > 2 ? argv[2] : "A");
		CHECK(!CGPreflightPostEventAccess());
	} else if (strcmp(mode, "silent") == 0) {
		CHECK(CGRequestPostEventAccess());
		sleep(110);
		CHECK(CGPreflightPostEventAccess());
		sleep(20);
		CHECK(!CGPreflightPostEventAccess());
	} else {
		CHECK(!"mode");
	}

	printf(failures ? "FAILED %s\n" : "PASSED %s\n", mode);
	[pool drain];
	return failures != 0;
}
