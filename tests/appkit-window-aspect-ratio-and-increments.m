// -[NSWindow aspectRatio], contentAspectRatio, resizeIncrements and contentResizeIncrements are separate
// properties; an aspect ratio and resize increments cancel each other, and neither constrains -setFrame:display:
// (https://developer.apple.com/documentation/appkit/nswindow/aspectratio and /resizeincrements).
// Unguarded: each getter answers what its setter got, and -setFrame:display: takes any size. Only on Darling (told
// apart by a private method), as choices of its own that macOS was not measured for: the defaults, a 0x0 ratio, both
// values of one kind together and what the getters answer after cancelling. Not run on a Mac yet.
// Build: guest-cc.sh -o t appkit-window-aspect-ratio-and-increments.m -framework Cocoa
#import <Cocoa/Cocoa.h>

static int failures;
#define CHECK_SIZE(expression, w_, h_) do { NSSize got = (expression); if (!(got.width == (w_) && got.height == (h_))) { \
    failures++; printf("FAIL line %d: got %g x %g\n", __LINE__, got.width, got.height); } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing:NSBackingStoreBuffered defer:YES];
        BOOL darling = [w respondsToSelector:NSSelectorFromString(@"platformWindow:frameSizeWillChange:")];
        if (darling) {
            CHECK_SIZE([w aspectRatio], 0, 0);
            CHECK_SIZE([w contentAspectRatio], 0, 0);
            CHECK_SIZE([w resizeIncrements], 1, 1);
            CHECK_SIZE([w contentResizeIncrements], 1, 1);
        }

        [w setAspectRatio:NSMakeSize(16, 9)];
        CHECK_SIZE([w aspectRatio], 16, 9);
        [w setContentAspectRatio:NSMakeSize(4, 3)];
        CHECK_SIZE([w contentAspectRatio], 4, 3);
        if (darling)
            CHECK_SIZE([w aspectRatio], 16, 9);

        [w setResizeIncrements:NSMakeSize(10, 20)];
        CHECK_SIZE([w resizeIncrements], 10, 20);
        if (darling) {
            CHECK_SIZE([w aspectRatio], 0, 0);
            CHECK_SIZE([w contentAspectRatio], 0, 0);
        }
        [w setContentResizeIncrements:NSMakeSize(5, 6)];
        CHECK_SIZE([w contentResizeIncrements], 5, 6);
        if (darling)
            CHECK_SIZE([w resizeIncrements], 10, 20);

        [w setFrame:NSMakeRect(100, 100, 337, 228) display:NO];
        CHECK_SIZE([w frame].size, 337, 228);

        [w setAspectRatio:NSMakeSize(2, 1)];
        CHECK_SIZE([w aspectRatio], 2, 1);
        if (darling) {
            CHECK_SIZE([w resizeIncrements], 1, 1);
            CHECK_SIZE([w contentResizeIncrements], 1, 1);
        }
        [w setFrame:NSMakeRect(100, 100, 333, 222) display:NO];
        CHECK_SIZE([w frame].size, 333, 222);

        if (darling) {
            [w setContentResizeIncrements:NSMakeSize(7, 14)];
            CHECK_SIZE([w aspectRatio], 0, 0);
            [w setContentAspectRatio:NSMakeSize(3, 2)];
            CHECK_SIZE([w contentResizeIncrements], 1, 1);
            // increments of one point are increments too
            [w setResizeIncrements:NSMakeSize(1, 1)];
            CHECK_SIZE([w contentAspectRatio], 0, 0);

            [w setAspectRatio:NSZeroSize];
            CHECK_SIZE([w aspectRatio], 0, 0);
            [w setContentAspectRatio:NSZeroSize];
            CHECK_SIZE([w contentAspectRatio], 0, 0);
        }
        [w release];
    }
    if (failures > 0) {
        printf("FAILED %d\n", failures);
        return 1;
    }
    printf("PASS appkit-window-aspect-ratio-and-increments\n");
    return 0;
}
