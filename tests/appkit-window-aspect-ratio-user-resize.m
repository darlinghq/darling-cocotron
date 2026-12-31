// Made by Lê Đình Quốc hưng @bobbyshop-vui
// A window with a fixed aspect ratio keeps it while the user resizes it
// (https://developer.apple.com/documentation/appkit/nswindow/aspectratio and /contentaspectratio).
// The window system proposes a size to -platformWindow:frameSizeWillChange: (a private method of Darling's
// backends, so the test only runs there); the answer must have the ratio, of the frame for aspectRatio and of the
// content area for contentAspectRatio, and a window without a ratio keeps the size it was proposed.
// Not run on a Mac: there the resize is done by the window server and the method does not exist.
// Build: guest-cc.sh -o t appkit-window-aspect-ratio-user-resize.m -framework Cocoa
#import <Cocoa/Cocoa.h>

static int failures;

static NSSize propose(NSWindow *w, NSSize size) {
    return [(id) w platformWindow:nil frameSizeWillChange:size];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing:NSBackingStoreBuffered defer:YES];
        if (![w respondsToSelector:NSSelectorFromString(@"platformWindow:frameSizeWillChange:")]) {
            printf("SKIP: not Darling\n");
            return 0;
        }

        NSSize got = propose(w, NSMakeSize(500, 321));
        if (got.width != 500 || got.height != 321) {
            failures++;
            printf("FAIL no ratio: got %g x %g\n", got.width, got.height);
        }

        [w setAspectRatio:NSMakeSize(16, 9)];
        got = propose(w, NSMakeSize(640, 480));
        if (got.width != 640 || got.height != 360) {
            failures++;
            printf("FAIL aspect: got %g x %g\n", got.width, got.height);
        }

        [w setContentAspectRatio:NSMakeSize(4, 3)];
        got = propose(w, NSMakeSize(640, 480));
        NSRect content = [w contentRectForFrameRect:NSMakeRect(0, 0, got.width, got.height)];
        if (content.size.width * 3 != content.size.height * 4 && fabs(content.size.width * 3 - content.size.height * 4) > 2) {
            failures++;
            printf("FAIL content aspect: content %g x %g\n", content.size.width, content.size.height);
        }

        [w setContentAspectRatio:NSZeroSize];
        [w setAspectRatio:NSZeroSize];
        got = propose(w, NSMakeSize(500, 321));
        if (got.width != 500 || got.height != 321) {
            failures++;
            printf("FAIL cleared ratio: got %g x %g\n", got.width, got.height);
        }
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures ? 1 : 0;
}
