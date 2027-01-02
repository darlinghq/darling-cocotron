// NSView default scrolling hooks: -adjustScroll: returns proposed rect unchanged,
// -scrollClipView:toPoint: forwards to [clipView scrollToPoint:], and
// -reflectScrolledClipView: is a clean no-op on plain NSView.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface SuperAdjustView : NSView
@end
@implementation SuperAdjustView
- (NSRect) adjustScroll: (NSRect) proposed {
    NSRect r = [super adjustScroll: proposed];
    r.origin.x += 5.0;
    return r;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. adjustScroll: returns proposedVisibleRect unchanged (and super call works)
        NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSRect proposed = NSMakeRect(12.5, 34.0, 80.0, 60.0);
        CHECK(NSEqualRects([v adjustScroll: proposed], proposed),
              "NSView adjustScroll: returns proposed rect unchanged");
        SuperAdjustView *sub = [[[SuperAdjustView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        CHECK(NSEqualRects([sub adjustScroll: proposed], NSMakeRect(17.5, 34.0, 80.0, 60.0)),
              "subclass calling [super adjustScroll:] gets proposed rect");

        // 2. scrollClipView:toPoint: sends scrollToPoint: to clipView
        NSView *container = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
        NSClipView *clip = [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
        [clip setDocumentView: doc];
        [container addSubview: clip];

        [container scrollClipView: clip toPoint: NSMakePoint(25, 40)];
        CHECK(NSEqualPoints([clip bounds].origin, NSMakePoint(25, 40)),
              "scrollClipView:toPoint: moves clipView bounds origin to (25, 40)");

        // nil clipView is safe
        [container scrollClipView: nil toPoint: NSMakePoint(10, 10)];

        // 3. reflectScrolledClipView: on plain NSView does not log unimplemented or alter clipView
        int pfd[2];
        int savedErr = dup(STDERR_FILENO);
        BOOL loggedUnimpl = NO;
        if (pipe(pfd) == 0) {
            dup2(pfd[1], STDERR_FILENO);
            close(pfd[1]);
            [container reflectScrolledClipView: clip];
            fflush(stderr);
            dup2(savedErr, STDERR_FILENO);
            close(savedErr);
            char buf[4096];
            ssize_t n = read(pfd[0], buf, sizeof(buf) - 1);
            close(pfd[0]);
            if (n > 0) {
                buf[n] = '\0';
                loggedUnimpl = strstr(buf, "unimplemented") != NULL;
            }
        } else {
            if (savedErr >= 0) close(savedErr);
            [container reflectScrolledClipView: clip];
        }
        CHECK(!loggedUnimpl, "reflectScrolledClipView: on plain NSView does not log unimplemented");
        CHECK(NSEqualPoints([clip bounds].origin, NSMakePoint(25, 40)),
              "reflectScrolledClipView: on plain NSView leaves clipView unchanged");
    }
    printf(failures ? "FAIL appkit-view-scroll-hooks\n" : "PASS appkit-view-scroll-hooks\n");
    return failures != 0;
}
