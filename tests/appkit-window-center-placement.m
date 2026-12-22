// Standalone AppKit regression: where -[NSWindow center] puts a window.
// Observed on macOS 26.1 (main screen visible frame {{0, 61}, {1800, 1068}}): x centres the frame across the visible
// frame, also when the frame is wider; y is three quarters of the way up the room the visible frame leaves, e.g. a
// 300x600 frame at {750, 412}; a frame taller than the visible frame has its top at the visible frame's top, e.g. a
// 300x1200 frame at y = -71.
// Not covered: the rounding direction (every P27 case was whole), and the visible frame against the full frame
// (Darling's screens have no insets, so the two are equal here).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int checks, failures;

static void expect(BOOL ok, const char *what, NSRect got, NSPoint want) {
    checks++;
    if (!ok) {
        failures++;
        printf("FAIL: %s: got %s, want {%g, %g}\n", what, [NSStringFromRect(got) UTF8String], want.x, want.y);
    }
}

static NSRect centred(NSSize size) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(5, 7, size.width, size.height)
                                                    styleMask: NSBorderlessWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES] autorelease];
    [window center];
    return [window frame];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    if ([[NSScreen screens] count] == 0) {
        printf("no screens, nothing to centre on\n");
        [pool release];
        return 1;
    }
    NSRect visible = [[[NSScreen screens] objectAtIndex: 0] visibleFrame];
    CGFloat fits = floor(visible.size.height / 2);
    CGFloat y = floor(NSMinY(visible) + (visible.size.height - fits) * 3 / 4);
    CGFloat x = floor(NSMinX(visible) + (visible.size.width - 300) / 2);

    NSRect got = centred(NSMakeSize(300, fits));
    NSPoint want = NSMakePoint(x, y);
    expect(NSEqualPoints(got.origin, want), "a frame that fits sits three quarters of the way up", got, want);

    got = centred(NSMakeSize(300, visible.size.height + 100));
    want = NSMakePoint(x, NSMaxY(visible) - (visible.size.height + 100));
    expect(NSEqualPoints(got.origin, want), "a taller frame has its top at the visible frame's top", got, want);

    got = centred(NSMakeSize(visible.size.width + 200, fits));
    want = NSMakePoint(NSMinX(visible) - 100, y);
    expect(NSEqualPoints(got.origin, want), "a wider frame is still centred across the visible frame", got, want);

    printf("window center placement checks=%d failures=%d\n", checks, failures);
    [pool release];
    return failures != 0;
}
