// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Events posted with CGEventPost() on Wayland, where the desktop's RemoteDesktop portal gives them to other programs after
// it has asked the user. Driven by cg-event-post-portal/run.py, which stands in for the portal. Modes:
//   preflight 0|1  only asks whether posting is possible
//   other          posts while no window of this process is there, and exits with a key and a button held
//   order          posts capitals in each way there is, and a click after them, while no window of this process is there
//   fast           posts small letters, which takes no time to speak of
//   points X Y...  posts a movement of the pointer to each of these places, a click and a scroll event at the first
//                  one, and a scroll event that names no place
//   many           posts thousands of movements to the window of another program: the memory in use does not grow
//   window         that other program, which waits for a click
//   warp 0|1       warps the pointer without and with the permission, over no window of this process and over one
//   warpclick      warps the pointer within a window of its own, and at once clicks elsewhere, scrolls or warps on
//   slow           warps, posts and reads the location in several threads while the portal takes its time
//   user           clicks in the window of another program, opens a window there, and the user clicks at the same place
//   mouse          posts to a window of its own, allowed: each mouse event is seen once, as the keys are in "own"
//   own            posts to a window of its own, allowed: each key is seen once at the event tap and in the application
//   late           the same with many keys, read more than two seconds later
//   strings        posts strings to a window of its own, allowed: each comes once, down and up in turn
//   picky          posts to a window of its own, and the desktop does not take the second of the two keys
//   ended          posts to a window of its own before the answer, and after the session was refused, has ended, or does not
//                  have the keyboard
//   silent         the user never answers

#import <Cocoa/Cocoa.h>
#include <malloc/malloc.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { kKeyA = 0, kKeyS = 1, kKeyCommand = 55, kKeyShift = 56, kUserData = 0x5151 };

static int tapped[32], arrived[32], marked;
static char characters[64], order[64];
static CGFloat scrolledX, scrolledY;

static void key(CGKeyCode code, bool down, CGEventFlags flags) {
	CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, down);
	CGEventSetFlags(event, flags);
	CGEventSetIntegerValueField(event, kCGEventSourceUserData, kUserData);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
}

static void string(CGKeyCode code, bool down, NSString *text, CGEventFlags flags) {
	UniChar buffer[32];
	[text getCharacters: buffer range: NSMakeRange(0, text.length)];
	CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, down);
	CGEventSetFlags(event, flags);
	CGEventKeyboardSetUnicodeString(event, text.length, buffer);
	CGEventSetIntegerValueField(event, kCGEventSourceUserData, kUserData);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
}

static CGEventRef tap(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
	if (type < 32)
		tapped[type]++;
	return event;
}

static void mouse(CGEventType type, CGFloat x, CGFloat y, CGEventFlags flags) {
	CGMouseButton button = type == kCGEventRightMouseDown || type == kCGEventRightMouseUp ? kCGMouseButtonRight :
		type == kCGEventOtherMouseDown || type == kCGEventOtherMouseUp ? 3 : kCGMouseButtonLeft;
	CGEventRef event = CGEventCreateMouseEvent(NULL, type, CGPointMake(x, y), button);
	CGEventSetFlags(event, flags);
	CGEventSetIntegerValueField(event, kCGEventSourceUserData, kUserData);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
}

// Without a place when x is less than zero.
static void scroll(CGScrollEventUnit unit, int32_t up, int32_t left, CGFloat x, CGFloat y) {
	CGEventRef event = CGEventCreateScrollWheelEvent(NULL, unit, 2, up, left);
	if (x >= 0)
		CGEventSetLocation(event, CGPointMake(x, y));
	CGEventSetIntegerValueField(event, kCGEventSourceUserData, kUserData);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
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
			if (event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp)
				strlcat(order, event.type == NSEventTypeKeyDown ? "d" : "u", sizeof(order));
			if (event.type == NSEventTypeKeyDown)
				strlcat(characters, event.characters.UTF8String, sizeof(characters));
			if (event.type == NSEventTypeScrollWheel) {
				scrolledX += event.scrollingDeltaX;
				scrolledY += event.scrollingDeltaY;
			}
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
	characters[0] = order[0] = '\0';
	marked = 0;
}

// Without a frame, so that the desktop can be told to put it where the program believes it is: its corner is at
// 100, 420.
@interface Window : NSWindow
@end

@implementation Window
- (BOOL) canBecomeKeyWindow {
	return YES;
}
@end

static void openWindow(void) {
	[NSApplication sharedApplication];
	[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
	NSWindow *window = [[Window alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
		styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	window.title = @"portal";
	window.acceptsMouseMovedEvents = YES;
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

// The mouse events, each of them once at the tap and in the application. The tap alone sees the movements away from the
// window, which reach whatever is there.
static void expectMouse(const char *when, int away, int moved, int left, int dragged, int right, int other,
		int scrolled) {
	const struct {
		const char *name;
		CGEventType type;
		int count;
	} all[] = {
		{ "moved", kCGEventMouseMoved, moved }, { "left down", kCGEventLeftMouseDown, left },
		{ "left up", kCGEventLeftMouseUp, left }, { "dragged", kCGEventLeftMouseDragged, dragged },
		{ "right down", kCGEventRightMouseDown, right }, { "right up", kCGEventRightMouseUp, right },
		{ "other down", kCGEventOtherMouseDown, other }, { "other up", kCGEventOtherMouseUp, other },
		{ "scrolled", kCGEventScrollWheel, scrolled },
	};
	int total = 0;
	for (int i = 0; i < 9; i++) {
		printf("%s: %s %d/%d (tap/application)\n", when, all[i].name, tapped[all[i].type], arrived[all[i].type]);
		CHECK(tapped[all[i].type] == all[i].count + (i == 0 ? away : 0));
		CHECK(arrived[all[i].type] == all[i].count);
		total += all[i].count;
	}
	printf("%s: marked %d, scrolled %g and %g\n", when, marked, scrolledY, scrolledX);
	CHECK(marked == total);
	scrolledX = scrolledY = 0;
	forget();
}

// Another program, with a window where the one of this process would be.
static pid_t openOther(const char *program) {
	extern char **environ;
	char *arguments[] = { (char *) program, "window", NULL };
	pid_t child = 0;
	CHECK(posix_spawn(&child, program, NULL, NULL, arguments, environ) == 0);
	sleep(4);
	return child;
}

static bool closeOther(pid_t child) {
	int status = -1;
	return waitpid(child, &status, 0) == child && status == 0;
}

// Seconds on a clock that is not set back.
static double now(void) {
	return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9;
}

static double seconds(dispatch_block_t block) {
	double start = now();
	block();
	return now() - start;
}

static CGPoint location(void) {
	CGEventRef event = CGEventCreate(NULL);
	CGPoint point = CGEventGetLocation(event);
	CFRelease(event);
	return point;
}

static bool pointerIsAt(CGFloat x, CGFloat y) {
	CGPoint at = location();
	bool there = fabs(at.x - x) <= 1 && fabs(at.y - y) <= 1;
	if (!there)
		printf("the pointer is at %g, %g and not at %g, %g\n", at.x, at.y, x, y);
	return there;
}

// Runs the block in another thread while this one waits, so that it cannot carry out anything for that one meanwhile.
static void runInOtherThread(dispatch_block_t block) {
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	dispatch_async(dispatch_get_global_queue(0, 0), ^{
		block();
		dispatch_semaphore_signal(done);
	});
	CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
}

static int compare(const void *a, const void *b) {
	return *(const double *) a < *(const double *) b ? -1 : 1;
}

// Posts movements and gives the median time of one, in microseconds.
static double postMany(int count) {
	double *times = malloc(count * sizeof(double));
	for (int i = 0; i < count; i++) {
		uint64_t start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
		mouse(kCGEventMouseMoved, 120 + i % 200, 440 + i % 100, 0);
		times[i] = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1000.0;
	}
	qsort(times, count, sizeof(double), compare);
	double median = times[count / 2];
	free(times);
	return median;
}

static size_t memoryInUse(void) {
	malloc_statistics_t statistics;
	malloc_zone_statistics(NULL, &statistics);
	return statistics.size_in_use;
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
		string(kKeyA, true, @"Q\u00e9\u6f22\U0001f600\r", 0);
		string(kKeyA, false, @"Q\u00e9\u6f22\U0001f600\r", 0);
		// What the keys type by themselves, as in an event that is posted again.
		string(kKeyA, true, @"a", 0);
		string(kKeyA, false, @"a", 0);
		string(kKeyS, true, @"s", kCGEventFlagMaskCommand);
		string(kKeyS, false, @"s", kCGEventFlagMaskCommand);
		mouse(kCGEventMouseMoved, 200, 100, 0);
		mouse(kCGEventLeftMouseDown, 210.5, 110, 0);
		mouse(kCGEventLeftMouseDragged, 220, 120, 0);
		mouse(kCGEventLeftMouseUp, 220, 120, 0);
		mouse(kCGEventRightMouseDown, 10, 20, kCGEventFlagMaskCommand);
		mouse(kCGEventRightMouseUp, 10, 20, 0);
		mouse(kCGEventOtherMouseDown, 10, 20, 0);
		mouse(kCGEventOtherMouseUp, 10, 20, 0);
		// Two lines up and one to the right, then 25 points down.
		scroll(kCGScrollEventUnitLine, 2, -1, 10, 20);
		scroll(kCGScrollEventUnitPixel, -25, 0, 10, 20);
		CHECK(CGPreflightPostEventAccess());
		mouse(kCGEventLeftMouseDown, 30, 40, 0);
		key(kKeyShift, true, kCGEventFlagMaskShift);
	} else if (strcmp(mode, "order") == 0) {
		CHECK(CGRequestPostEventAccess());
		sleep(2);
		stroke(0);
		stroke(kCGEventFlagMaskShift);
		stroke(0);
		key(kKeyShift, true, kCGEventFlagMaskShift);
		stroke(kCGEventFlagMaskShift);
		key(kKeyShift, false, 0);
		string(kKeyA, true, @"qRsT", 0);
		string(kKeyA, false, @"qRsT", 0);
		stroke(0);
		mouse(kCGEventLeftMouseDown, 200, 100, 0);
		mouse(kCGEventLeftMouseUp, 200, 100, 0);
	} else if (strcmp(mode, "fast") == 0) {
		CHECK(CGRequestPostEventAccess());
		sleep(2);
		uint64_t start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
		for (int i = 0; i < 100; i++)
			stroke(0);
		for (int i = 0; i < 100; i++)
			string(kKeyA, true, @"q", 0);
		CHECK(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start < 2000000000);
	} else if (strcmp(mode, "points") == 0) {
		CHECK(CGRequestPostEventAccess());
		sleep(2);
		CGDirectDisplayID displays[8];
		uint32_t count = 0;
		CGGetActiveDisplayList(8, displays, &count);
		for (uint32_t i = 0; i < count; i++) {
			CGRect bounds = CGDisplayBounds(displays[i]);
			printf("display %g,%g %gx%g\n", bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height);
		}
		for (int i = 2; i + 1 < argc; i += 2)
			mouse(kCGEventMouseMoved, atof(argv[i]), atof(argv[i + 1]), 0);
		CGPoint first = CGPointMake(atof(argv[2]), atof(argv[3]));
		mouse(kCGEventLeftMouseDown, first.x, first.y, 0);
		mouse(kCGEventLeftMouseUp, first.x, first.y, 0);
		scroll(kCGScrollEventUnitLine, 1, 0, first.x, first.y);
		scroll(kCGScrollEventUnitLine, -1, 0, -1, -1);
	} else if (strcmp(mode, "window") == 0) {
		openWindow();
		for (int i = 0; i < 80 && arrived[kCGEventLeftMouseUp] == 0; i++)
			run(0.5);
		printf("the other program: %d movements, %d and %d clicks\n", arrived[kCGEventMouseMoved],
			arrived[kCGEventLeftMouseDown], arrived[kCGEventLeftMouseUp]);
		CHECK(arrived[kCGEventLeftMouseDown] == 1 && arrived[kCGEventLeftMouseUp] == 1 && marked == 0);
	} else if (strcmp(mode, "many") == 0) {
		pid_t other = openOther(argv[0]);
		CHECK(CGRequestPostEventAccess());
		sleep(2);
		size_t memory[4];
		for (int i = 0; i < 4; i++) {
			double median = postMany(i == 0 ? 100 : 3000);
			// What may still come back is kept for five seconds, until the next one is posted.
			usleep(5200000);
			mouse(kCGEventMouseMoved, 200, 500, 0);
			memory[i] = memoryInUse();
			printf("after %d movements: %zu bytes in use, %.0f microseconds for one\n", 100 + i * 3000, memory[i], median);
		}
		CHECK(memory[3] < memory[1] + 100000);
		mouse(kCGEventLeftMouseDown, 200, 500, 0);
		mouse(kCGEventLeftMouseUp, 200, 500, 0);
		CHECK(closeOther(other));
	} else if (strcmp(mode, "user") == 0) {
		pid_t other = openOther(argv[0]);
		CHECK(CGRequestPostEventAccess());
		sleep(2);
		mouse(kCGEventLeftMouseDown, 200, 500, 0);
		mouse(kCGEventLeftMouseUp, 200, 500, 0);
		// The user clicks 3.5 seconds after it, moves the pointer away and back.
		openWindow();
		run(2.5);
		printf("the user: down %d/%d, up %d/%d, moved %d/%d (tap/application), marked %d\n", tapped[kCGEventLeftMouseDown],
			arrived[kCGEventLeftMouseDown], tapped[kCGEventLeftMouseUp], arrived[kCGEventLeftMouseUp],
			tapped[kCGEventMouseMoved], arrived[kCGEventMouseMoved], marked);
		CHECK(tapped[kCGEventLeftMouseDown] == 1 && arrived[kCGEventLeftMouseDown] == 1);
		CHECK(tapped[kCGEventLeftMouseUp] == 1 && arrived[kCGEventLeftMouseUp] == 1);
		CHECK(tapped[kCGEventMouseMoved] == 2 && arrived[kCGEventMouseMoved] == 2);
		CHECK(marked == 0);
		CHECK(closeOther(other));
	} else if (strcmp(mode, "warp") == 0) {
		CHECK(CGWarpMouseCursorPosition(CGPointMake(300, 200)) != kCGErrorSuccess);
		if (argc > 2 && argv[2][0] == '1') {
			CHECK(CGRequestPostEventAccess());
			sleep(2);
			CHECK(CGWarpMouseCursorPosition(CGPointMake(300, 200)) == kCGErrorSuccess);
			CHECK(pointerIsAt(300, 200));
			mouse(kCGEventLeftMouseDown, 300, 200, 0);
			mouse(kCGEventLeftMouseUp, 300, 200, 0);
			// The user may have moved the pointer since: an event with a place goes there.
			scroll(kCGScrollEventUnitLine, 1, 0, 300, 200);
			// The main thread waits for the one that warps.
			dispatch_semaphore_t warped = dispatch_semaphore_create(0);
			dispatch_async(dispatch_get_global_queue(0, 0), ^{
				CHECK(CGWarpMouseCursorPosition(CGPointMake(310, 210)) == kCGErrorSuccess);
				CHECK(pointerIsAt(310, 210));
				dispatch_semaphore_signal(warped);
			});
			CHECK(dispatch_semaphore_wait(warped, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
			openWindow();
			mouse(kCGEventMouseMoved, 200, 500, 0);
			run(0.5);
			CHECK(pointerIsAt(200, 500));
			// In the window it is the program's own warp, and out of it right after that the desktop's again.
			CHECK(CGWarpMouseCursorPosition(CGPointMake(220, 520)) == kCGErrorSuccess);
			CHECK(pointerIsAt(220, 520));
			CHECK(CGWarpMouseCursorPosition(CGPointMake(600, 300)) == kCGErrorSuccess);
			CHECK(pointerIsAt(600, 300));
			run(0.5);
			CHECK(pointerIsAt(600, 300));
			mouse(kCGEventMouseMoved, 210, 510, 0);
			run(0.5);
			CHECK(pointerIsAt(210, 510));
		}
	} else if (strcmp(mode, "warpclick") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		for (int thread = 0; thread < 2; thread++) {
			mouse(kCGEventMouseMoved, 200, 500, 0);
			run(0.5);
			forget();
			dispatch_block_t warpAndClick = ^{
				CHECK(CGWarpMouseCursorPosition(CGPointMake(220, 520)) == kCGErrorSuccess);
				mouse(kCGEventLeftMouseDown, 600, 300, 0);
				mouse(kCGEventLeftMouseUp, 600, 300, 0);
			};
			if (thread == 0)
				warpAndClick();
			else
				runInOtherThread(warpAndClick);
			run(0.5);
			CHECK(pointerIsAt(600, 300));
			// It is not a click in the window that the pointer was over.
			CHECK(arrived[kCGEventLeftMouseDown] == 0 && arrived[kCGEventLeftMouseUp] == 0);
		}
		mouse(kCGEventMouseMoved, 200, 500, 0);
		run(0.5);
		// An event without a place of its own comes after the warp.
		runInOtherThread(^{
			CHECK(CGWarpMouseCursorPosition(CGPointMake(240, 540)) == kCGErrorSuccess);
			scroll(kCGScrollEventUnitLine, 1, 0, -1, -1);
		});
		run(0.5);
		CHECK(pointerIsAt(240, 540));
		// Warps of another thread in steps, the last ones out of the window, while this thread turns its run loop.
		for (int round = 0; round < 20; round++) {
			mouse(kCGEventMouseMoved, 200, 500, 0);
			run(0.1);
			__block int wrong = 0;
			dispatch_semaphore_t done = dispatch_semaphore_create(0);
			dispatch_async(dispatch_get_global_queue(0, 0), ^{
				for (int step = 1; step <= 8; step++) {
					CGPoint to = CGPointMake(200 + step * 50, 500 - step * 25);
					if (CGWarpMouseCursorPosition(to) != kCGErrorSuccess || !pointerIsAt(to.x, to.y))
						wrong++;
				}
				dispatch_semaphore_signal(done);
			});
			run(0.2);
			CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
			CHECK(wrong == 0);
			CHECK(pointerIsAt(600, 300));
		}
	} else if (strcmp(mode, "slow") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		mouse(kCGEventMouseMoved, 200, 500, 0);
		run(0.5);
		__block volatile bool stop = false;
		__block double readThere = 0;
		dispatch_group_t threads = dispatch_group_create();
		dispatch_queue_t queue = dispatch_get_global_queue(0, 0);
		dispatch_group_async(threads, queue, ^{
			for (int i = 0; !stop; i++) {
				CGWarpMouseCursorPosition(CGPointMake(210 + i % 50, 510));
				CGWarpMouseCursorPosition(CGPointMake(600, 300 + i % 50));
			}
		});
		dispatch_group_async(threads, queue, ^{
			for (int i = 0; !stop; i++)
				mouse(kCGEventMouseMoved, 650, 320 + i % 50, 0);
		});
		dispatch_group_async(threads, queue, ^{
			while (!stop) {
				readThere = fmax(readThere, seconds(^{ location(); }));
				usleep(200);
			}
		});
		double read = 0, turned = 0, warped = 0;
		double (^readFor)(double) = ^(double time) {
			double longest = 0;
			for (double end = now() + time; now() < end;) {
				longest = fmax(longest, seconds(^{ location(); }));
				usleep(100);
			}
			return longest;
		};
		for (int i = 0; i < 12; i++) {
			read = fmax(read, readFor(0.3));
			turned = fmax(turned, seconds(^{ run(0.005); }));
			if (i % 4 == 3)
				warped = fmax(warped, seconds(^{ CGWarpMouseCursorPosition(CGPointMake(220 + i, 520)); }));
		}
		stop = true;
		read = fmax(read, readFor(1));
		CHECK(dispatch_group_wait(threads, dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC)) == 0);
		// One that is never answered: the location can be read meanwhile, and after the session has ended.
		dispatch_group_async(threads, queue, ^{ CGWarpMouseCursorPosition(CGPointMake(1000, 100)); });
		read = fmax(read, readFor(2.5));
		CHECK(dispatch_group_wait(threads, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
		printf("longest stop: %.3f s to read the location (%.3f s in another thread), %.3f s to turn the run loop, %.3f s to warp\n",
			read, readThere, turned, warped);
		CHECK(read < 0.2 && readThere < 0.2);
	} else if (strcmp(mode, "mouse") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		forget();
		dispatch_async(dispatch_get_global_queue(0, 0), ^{
			// Into the window, in it, and out of it.
			mouse(kCGEventMouseMoved, 200, 500, 0);
			mouse(kCGEventMouseMoved, 210, 510, 0);
			mouse(kCGEventLeftMouseDown, 220, 510, 0);
			mouse(kCGEventLeftMouseDragged, 230, 510, 0);
			mouse(kCGEventLeftMouseUp, 230, 510, 0);
			mouse(kCGEventRightMouseDown, 230, 510, 0);
			mouse(kCGEventRightMouseUp, 230, 510, 0);
			mouse(kCGEventOtherMouseDown, 230, 510, 0);
			mouse(kCGEventOtherMouseUp, 230, 510, 0);
			scroll(kCGScrollEventUnitLine, 3, 0, 230, 510);
			scroll(kCGScrollEventUnitPixel, -25, 0, 230, 510);
			mouse(kCGEventMouseMoved, 10, 10, 0);
		});
		run(3);
		CHECK(fabs(scrolledX) < 0.01);
		expectMouse("a window of its own", 1, 2, 1, 1, 1, 1, 2);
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
	} else if (strcmp(mode, "strings") == 0) {
		openWindow();
		CHECK(CGRequestPostEventAccess());
		run(2);
		forget();
		dispatch_async(dispatch_get_global_queue(0, 0), ^{
			for (int i = 0; i < 2; i++) {
				string(kKeyA, true, @";", 0);
				string(kKeyA, false, @";", 0);
			}
			string(kKeyA, true, @"q;", 0);
			// Late enough for all of it to be back.
			usleep(300000);
			string(kKeyA, false, @"q;", 0);
			stroke(0);
		});
		run(2);
		CHECK(strcmp(order, "dudududu") == 0);
		expect("strings", 4, 4, 0, ";;q;a");
		// Nothing is read while these are posted.
		for (int i = 0; i < 10; i++) {
			string(kKeyA, true, @"q", 0);
			string(kKeyA, false, @"q", 0);
		}
		run(1);
		CHECK(strcmp(order, "dudududududududududu") == 0);
		expect("many strings", 10, 10, 0, "qqqqqqqqqq");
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
		string(kKeyA, true, @"q;", 0);
		string(kKeyA, false, @"q;", 0);
		run(1);
		expect("a string", 1, 1, 0, "q;");
		mouse(kCGEventLeftMouseDown, 200, 500, 0);
		mouse(kCGEventLeftMouseUp, 200, 500, 0);
		run(1);
		expectMouse("later", 0, 0, 1, 0, 0, 0, 0);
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
