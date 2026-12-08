#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSWindow (PlatformReports)
- (void) platformWindow: (id) window didChangeFullScreen: (BOOL) fullScreen;
- (void) platformWindow: (id) window frameChanged: (NSRect) frame didSize: (BOOL) didSize;
@end

static NSMutableArray *log_;
static int failures;

static void expectTrue(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface FakePlatformWindow : NSObject {
    NSRect _frame;
}
@property NSRect frame;
@end

@implementation FakePlatformWindow
@synthesize frame = _frame;
@end

@interface TestFullscreenWindow : NSWindow {
    BOOL _fakeMiniaturized;
}
@property BOOL fakeMiniaturized;
@end

@implementation TestFullscreenWindow
@synthesize fakeMiniaturized = _fakeMiniaturized;
- (BOOL) isMiniaturized {
    return _fakeMiniaturized || [super isMiniaturized];
}
@end

@interface FullscreenObserver : NSObject <NSWindowDelegate> {
@public
    NSWindow *window;
    BOOL maskInsideWillEnter;
    BOOL maskInsideWillExit;
    NSRect frameAtDidEnter;
    NSRect frameAtDidExit;
}
- (void) observe: (NSNotification *) note;
@end

@implementation FullscreenObserver
- (void) windowWillEnterFullScreen: (NSNotification *) note {
    maskInsideWillEnter = ([window styleMask] & NSWindowStyleMaskFullScreen) != 0;
    [log_ addObject: @"delegate:willEnter"];
}
- (void) windowDidEnterFullScreen: (NSNotification *) note {
    frameAtDidEnter = [window frame];
    [log_ addObject: @"delegate:didEnter"];
}
- (void) windowWillExitFullScreen: (NSNotification *) note {
    maskInsideWillExit = ([window styleMask] & NSWindowStyleMaskFullScreen) != 0;
    [log_ addObject: @"delegate:willExit"];
}
- (void) windowDidExitFullScreen: (NSNotification *) note {
    frameAtDidExit = [window frame];
    [log_ addObject: @"delegate:didExit"];
}
- (void) observe: (NSNotification *) note {
    NSString *name = [note name];
    if ([name isEqualToString: NSWindowWillEnterFullScreenNotification])
        [log_ addObject: @"note:willEnter"];
    else if ([name isEqualToString: NSWindowDidEnterFullScreenNotification])
        [log_ addObject: @"note:didEnter"];
    else if ([name isEqualToString: NSWindowWillExitFullScreenNotification])
        [log_ addObject: @"note:willExit"];
    else if ([name isEqualToString: NSWindowDidExitFullScreenNotification])
        [log_ addObject: @"note:didExit"];
    else if ([name isEqualToString: NSWindowDidResizeNotification])
        [log_ addObject: @"note:didResize"];
    else if ([name isEqualToString: NSWindowDidMoveNotification])
        [log_ addObject: @"note:didMove"];
}
@end

static void spinOnce(void) {
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        NSMenu *mainMenu = [[[NSMenu alloc] initWithTitle: @"MainMenu"] autorelease];
        NSMenuItem *appItem = [[[NSMenuItem alloc] initWithTitle: @"App" action: NULL keyEquivalent: @""] autorelease];
        [mainMenu addItem: appItem];
        [app setMainMenu: mainMenu];

        log_ = [NSMutableArray array];

        // Deferred non-resizable titled window with maxSize set (no live server round-trips).
        NSRect initialContent = NSMakeRect(320, 189, 640, 400);
        TestFullscreenWindow *window = [[TestFullscreenWindow alloc]
                initWithContentRect: initialContent
                          styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing: NSBackingStoreBuffered
                              defer: YES];
        [window setMaxSize: NSMakeSize(640, 422)];
        window.releasedWhenClosed = NO;
        FullscreenObserver *observer = [[[FullscreenObserver alloc] init] autorelease];
        observer->window = window;
        [window setDelegate: observer];
        for (NSNotificationName name in @[
                NSWindowWillEnterFullScreenNotification,
                NSWindowDidEnterFullScreenNotification,
                NSWindowWillExitFullScreenNotification,
                NSWindowDidExitFullScreenNotification,
                NSWindowDidResizeNotification,
                NSWindowDidMoveNotification]) {
            [[NSNotificationCenter defaultCenter] addObserver: observer
                                                     selector: @selector(observe:)
                                                         name: name
                                                       object: window];
        }

        NSRect windowedFrame = [window frame];
        NSRect fullFrame = NSMakeRect(0, 0, 1280, 800);
        [log_ removeAllObjects];

        // Compositor-initiated fullscreen: didChangeFullScreen:YES (with platformWindow already
        // holding fullFrame, as WaylandWindow does) then combined move+resize.
        FakePlatformWindow *waylandLikePlatform = [[[FakePlatformWindow alloc] init] autorelease];
        waylandLikePlatform.frame = fullFrame;
        [window platformWindow: waylandLikePlatform didChangeFullScreen: YES];
        expectTrue(([window styleMask] & NSWindowStyleMaskFullScreen) != 0,
                   "compositor fullscreen entry sets NSWindowStyleMaskFullScreen");
        expectTrue(!observer->maskInsideWillEnter,
                   "style mask lacks NSWindowStyleMaskFullScreen during WillEnter");
        expectTrue([log_ containsObject: @"note:willEnter"] && ![log_ containsObject: @"note:didEnter"],
                   "WillEnter fires immediately and DidEnter waits for resize");

        [window platformWindow: waylandLikePlatform frameChanged: fullFrame didSize: YES];
        expectTrue(NSEqualRects([window frame], fullFrame),
                   "fullscreen frame is not clamped to windowed maxSize");
        expectTrue(NSEqualRects(observer->frameAtDidEnter, fullFrame),
                   "window has fullscreen frame when DidEnter fires");

        NSUInteger resizeCount = 0;
        NSUInteger moveCount = 0;
        for (NSString *entry in log_) {
            if ([entry isEqualToString: @"note:didResize"])
                resizeCount++;
            else if ([entry isEqualToString: @"note:didMove"])
                moveCount++;
        }
        // macOS 10.14.4 and 26.7.3 (black-box, public API): entering full screen posts WillEnter, one DidResize
        // and DidEnter, and no DidMove although the origin changes with the size.
        expectTrue(resizeCount == 1 && moveCount == 0,
                   "compositor fullscreen posts DidResize once and no DidMove");

        NSUInteger willEnterIdx = [log_ indexOfObject: @"note:willEnter"];
        NSUInteger resizeIdx = [log_ indexOfObject: @"note:didResize"];
        NSUInteger didEnterIdx = [log_ indexOfObject: @"note:didEnter"];
        expectTrue(willEnterIdx != NSNotFound && resizeIdx != NSNotFound && didEnterIdx != NSNotFound,
                   "combined move+resize posts WillEnter, DidResize and DidEnter");
        expectTrue(willEnterIdx < resizeIdx && resizeIdx < didEnterIdx,
                   "notification order is WillEnter -> DidResize -> DidEnter");

        // Compositor-initiated fullscreen exit with in-window menu bar active.
        [log_ removeAllObjects];
        [window platformWindow: nil didChangeFullScreen: NO];
        expectTrue(([window styleMask] & NSWindowStyleMaskFullScreen) == 0,
                   "compositor fullscreen exit clears NSWindowStyleMaskFullScreen");
        expectTrue(observer->maskInsideWillExit,
                   "style mask keeps NSWindowStyleMaskFullScreen during WillExit");
        expectTrue([log_ containsObject: @"note:willExit"] && ![log_ containsObject: @"note:didExit"],
                   "WillExit fires immediately and DidExit waits for resize");

        [window platformWindow: nil frameChanged: windowedFrame didSize: YES];
        expectTrue(NSEqualRects([window frame], windowedFrame),
                   "windowed frame is restored without menu-bar resize clobber");
        expectTrue(NSEqualRects(observer->frameAtDidExit, windowedFrame),
                   "window has restored frame when DidExit fires");
        expectTrue([log_ containsObject: @"note:didResize"] && ![log_ containsObject: @"note:didMove"] &&
                           [log_ containsObject: @"note:didExit"],
                   "compositor fullscreen exit posts DidResize and DidExit, and no DidMove");

        // A miniaturized window still reports a move (macOS 10.14.4 and 26.7.3, black-box, public API).
        [log_ removeAllObjects];
        window.fakeMiniaturized = YES;
        [window platformWindow: nil frameChanged: NSMakeRect(10, 10, 640, 422) didSize: NO];
        expectTrue([log_ containsObject: @"note:didMove"],
                   "miniaturized window posts DidMove on platformWindow:frameChanged:didSize:NO");
        window.fakeMiniaturized = NO;

        // Resize before didChangeFullScreen:YES (X11 ordering) re-syncs unclamped frame from platformWindow.
        [log_ removeAllObjects];
        FakePlatformWindow *fakePlatform = [[[FakePlatformWindow alloc] init] autorelease];
        fakePlatform.frame = fullFrame;
        [window platformWindow: fakePlatform frameChanged: fullFrame didSize: YES];
        [window platformWindow: fakePlatform didChangeFullScreen: YES];
        spinOnce();
        expectTrue([log_ containsObject: @"note:didEnter"],
                   "DidEnter fires when frameChanged precedes didChangeFullScreen");
        expectTrue(NSEqualRects([window frame], fullFrame),
                   "unclamped fullscreen frame is synced when frameChanged preceded didChangeFullScreen");

        // Borderless window (eligible for backend monitor-coverage promotion) must not gain NSWindowStyleMaskFullScreen.
        [log_ removeAllObjects];
        NSWindow *borderless = [[NSWindow alloc]
                initWithContentRect: fullFrame
                          styleMask: NSWindowStyleMaskBorderless
                            backing: NSBackingStoreBuffered
                              defer: YES];
        borderless.releasedWhenClosed = NO;
        FullscreenObserver *borderlessObs = [[[FullscreenObserver alloc] init] autorelease];
        borderlessObs->window = borderless;
        [borderless setDelegate: borderlessObs];
        [[NSNotificationCenter defaultCenter] addObserver: borderlessObs
                                                 selector: @selector(observe:)
                                                     name: NSWindowDidEnterFullScreenNotification
                                                   object: borderless];
        [borderless platformWindow: nil didChangeFullScreen: YES];
        expectTrue(([borderless styleMask] & NSWindowStyleMaskFullScreen) == 0,
                   "borderless window does not gain NSWindowStyleMaskFullScreen on compositor fullscreen");
        expectTrue(![log_ containsObject: @"delegate:willEnter"] && ![log_ containsObject: @"note:didEnter"],
                   "borderless window does not emit fullscreen notifications on compositor promotion");

        [borderless close];
        [window close];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
