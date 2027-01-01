// Build: clang -fobjc-arc -framework AppKit appkit-scroll-view-live-scroll-notification.m
// Needs a Darling guest with a window system. Prints PASS and exits 0 on success.
//
// NSScrollViewDidLiveScrollNotification is posted on the main thread, with the scroll view as its object, after an event
// of the user has changed the origin of the clip view, and not when code scrolls.
// https://developer.apple.com/documentation/appkit/nsscrollview/didlivescrollnotification
// With "code" as argument only scrolling by code is checked, which needs no window: macOS 26.7.3 passes that. It does not
// move a scroll view outside a window for a wheel event, so the rest has not been run there.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface Observer : NSObject {
@public
    int count;
    id object;
    CGFloat y;
}
@end
@implementation Observer
- (void)didScroll:(NSNotification *)notification {
    count++;
    object = [notification object];
    y = [[(NSScrollView *)object contentView] bounds].origin.y;
}
@end

static void spin(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.8]]; }

static NSEvent *wheel(CGFloat dy) {
    return [NSEvent mouseEventWithType:NSScrollWheel location:NSMakePoint(5, 5) modifierFlags:0 window:nil
                            clickCount:1 deltaX:0 deltaY:dy];
}

int main(int argc, char **argv) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    [sv setHasVerticalScroller:YES];
    [sv setDocumentView:[[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 100, 1000)]];
    NSClipView *clip = [sv contentView];
    Observer *observer = [Observer new];
    [[NSNotificationCenter defaultCenter] addObserver:observer selector:@selector(didScroll:)
                                                 name:NSScrollViewDidLiveScrollNotification object:nil];

    [clip scrollToPoint:NSMakePoint(0, 100)];
    [sv reflectScrolledClipView:clip];
    CHECK([clip bounds].origin.y == 100);
    [[sv documentView] scrollPoint:NSMakePoint(0, 200)];
    CHECK([clip bounds].origin.y == 200);
    [[sv documentView] scrollRectToVisible:NSMakeRect(0, 500, 10, 10)];
    CHECK([clip bounds].origin.y > 200);
    CHECK(observer->count == 0);

    if (argc < 2 || strcmp(argv[1], "code") != 0) {
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSTitledWindowMask
                                                         backing:NSBackingStoreBuffered defer:NO];
        [window setReleasedWhenClosed:NO];
        [window setContentView:sv];
        [window orderFront:nil];
        spin();
        CHECK(observer->count == 0);

        CGFloat before = [clip bounds].origin.y;
        [sv scrollWheel:wheel(-1)];
        spin();
        CHECK([clip bounds].origin.y > before);
        CHECK(observer->count > 0);
        CHECK(observer->object == sv);
        CHECK(observer->y == [clip bounds].origin.y);

        // At the end there is nothing left to scroll.
        [clip scrollToPoint:NSMakePoint(0, 0)];
        observer->count = 0;
        [sv scrollWheel:wheel(1)];
        spin();
        CHECK(observer->count == 0);

        NSScroller *scroller = [sv verticalScroller];
        [scroller setDoubleValue:0.5];
        [NSApp sendAction:[scroller action] to:[scroller target] from:scroller];
        CHECK([clip bounds].origin.y > 0);
        CHECK(observer->count == 1);
        CHECK(observer->object == sv);
    }
    printf(failures == 0 ? "PASS\n" : "FAIL: %d check(s)\n", failures);
    return failures != 0;
} }
