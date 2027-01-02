// Copyright (C) 2027 Lubos Dolezel
//
// A window takes its views out while it is deallocated. -viewWillMoveToWindow:nil still has the
// window, whose objects are all usable; only the content view is already nil (macOS 26.7.3).
#import <Cocoa/Cocoa.h>

static int failures;
static int imageAlive, titleAsked, windowGone;

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface CountedImage : NSImage
@end
@implementation CountedImage
- (void)dealloc
{
	imageAlive = 0;
	[super dealloc];
}
@end

@interface CountedWindow : NSWindow
@end
@implementation CountedWindow
- (void)dealloc
{
	[super dealloc];
	windowGone = 1;
}
@end

@interface LeavingView : NSView
@end
@implementation LeavingView
- (void)viewWillMoveToWindow:(NSWindow*)next
{
	NSWindow* w = [self window];
	if (next == nil && w != nil) {
		titleAsked++;
		// A release of anything the window holds would show here.
		CHECK(imageAlive);
		CHECK([[w title] isEqualToString: @"a title that is not a tagged string"]);
		CHECK([w contentView] == nil);
		CHECK([[w childWindows] count] == 0);
		CHECK([w effectiveAppearance] != nil);
		CHECK([w delegate] != nil);
		[[w retain] release];
	}
	[super viewWillMoveToWindow: next];
}
@end

@interface Delegate : NSObject <NSWindowDelegate>
@end
@implementation Delegate
@end

// A closed window leaves the application's list, and with it goes away, in the event loop.
static void runEventsUntilTheWindowIsGone(void)
{
	for (int i = 0; i < 100 && !windowGone; i++) {
		@autoreleasepool {
			NSDate* end = [NSDate dateWithTimeIntervalSinceNow: 0.1];
			NSEvent* event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
			if (event != nil)
				[NSApp sendEvent: event];
		}
	}
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
	}
	Delegate* delegate = [Delegate new];
	for (int shown = 0; shown < 2; shown++) {
		LeavingView* kept = nil;
		@autoreleasepool {
			windowGone = 0;
			NSWindow* w = [[CountedWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
				styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
			[w setReleasedWhenClosed: NO];
			[w setDelegate: delegate];
			[w setTitle: [NSMutableString stringWithString: @"a title that is not a tagged string"]];
			CountedImage* image = [[CountedImage alloc] initWithSize: NSMakeSize(16, 16)];
			imageAlive = 1;
			[w setMiniwindowImage: image];
			[image release];
			kept = [[LeavingView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
			[[w contentView] addSubview: kept];
			if (shown)
				[w orderFront: nil];
			[w close];
			[w release];
		}
		runEventsUntilTheWindowIsGone();
		CHECK(windowGone);
		CHECK([kept window] == nil);
		[kept release];
	}
	CHECK(titleAsked == 2);
	CHECK(!imageAlive);
	puts(failures ? "FAILED" : "OK");
	return failures != 0;
}
