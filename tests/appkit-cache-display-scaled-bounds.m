// Copyright (C) 2026 Lubos Dolezel
//
// -cacheDisplayInRect:toBitmapImageRep: draws a subview whose bounds differ in size from its frame scaled to the
// frame, as drawing in a window does, and so is that subview's focus ring. A scroll view's magnification is such a
// clip view. The drawn ring needs a key window, so that part needs a display, and runs on Darling only: Mojave shows no
// ring of a custom view in such a capture (appkit-focus-ring.m).
// Build: clang -framework AppKit appkit-cache-display-scaled-bounds.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// Fills the upper right quarter of its 40 x 20 bounds, which start at (10, 20), with red.
@interface QuarterView : NSView {
  @public
    BOOL flipped;
}
@end

@implementation QuarterView
- (BOOL) isFlipped {
    return flipped;
}
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(30, flipped ? 20 : 30, 20, 10));
}
@end

// A key window of an active application, as in appkit-focus-ring.m.
@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow {
    return YES;
}
- (BOOL) canBecomeKeyWindow {
    return YES;
}
@end

@interface ActiveApp : NSApplication
@end
@implementation ActiveApp
- (BOOL) isActive {
    return YES;
}
@end

// Draws nothing; its focus ring mask is its bounds.
@interface MaskView : NSView
@end
@implementation MaskView
- (BOOL) acceptsFirstResponder {
    return YES;
}
- (NSRect) focusRingMaskBounds {
    return [self bounds];
}
- (void) drawFocusRingMask {
    NSRectFill([self bounds]);
}
@end

static CGFloat alphaAt(NSBitmapImageRep *bitmap, NSInteger x, NSInteger y) {
    return [[bitmap colorAtX: x y: y] alphaComponent];
}

// Keeps the rectangle it was last asked to redraw.
@interface RecordingView : NSView {
  @public
    NSRect asked;
}
@end
@implementation RecordingView
- (void) setNeedsDisplayInRect: (NSRect) rect {
    asked = rect;
    [super setNeedsDisplayInRect: rect];
}
@end

// The area to redraw for the ring of a 40 x 40 frame at (20, 20), showing bounds of the given side.
static NSRect ringArea(CGFloat side) {
    RecordingView *holder = [[[RecordingView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    MaskView *mask = [[[MaskView alloc] initWithFrame: NSMakeRect(20, 20, 40, 40)] autorelease];
    [mask setBounds: NSMakeRect(0, 0, side, side)];
    [holder addSubview: mask];
    [mask setKeyboardFocusRingNeedsDisplayInRect: [mask bounds]];
    return holder->asked;
}

static BOOL onDarling(void) {
    return access("/Volumes/SystemRoot", F_OK) == 0;
}

// A 20 x 20 view shown 40 x 40: its ring runs around the 40 x 40 frame.
static void checkFocusRing(void) {
    NSWindow *window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
    NSView *holder = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 100, 100)] autorelease];
    MaskView *mask = [[[MaskView alloc] initWithFrame: NSMakeRect(20, 20, 40, 40)] autorelease];
    [mask setBounds: NSMakeRect(0, 0, 20, 20)];
    [holder addSubview: mask];
    [[window contentView] addSubview: holder];
    [window makeKeyAndOrderFront: nil];
    CHECK([window makeFirstResponder: mask]);

    // One pixel a point, whatever the display's scale.
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                        pixelsWide: 100
                                                                        pixelsHigh: 100
                                                                     bitsPerSample: 8
                                                                   samplesPerPixel: 4
                                                                          hasAlpha: YES
                                                                          isPlanar: NO
                                                                    colorSpaceName: NSDeviceRGBColorSpace
                                                                       bytesPerRow: 0
                                                                      bitsPerPixel: 0] autorelease];
    [holder cacheDisplayInRect: [holder bounds] toBitmapImageRep: bitmap];
    // Just right of and just above the frame (20..60 from the lower left), and well away from it.
    CHECK(alphaAt(bitmap, 60, 60) > 0.15);
    CHECK(alphaAt(bitmap, 40, 39) > 0.15);
    CHECK(alphaAt(bitmap, 80, 60) == 0);
}

static BOOL isRed(NSBitmapImageRep *bitmap, NSInteger x, NSInteger y) {
    NSColor *color = [[bitmap colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    return [color redComponent] > 0.9 && [color alphaComponent] > 0.9;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [ActiveApp sharedApplication];

    for (int flipped = 0; flipped < 2; flipped++) {
        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        QuarterView *child = [[[QuarterView alloc] initWithFrame: NSMakeRect(20, 10, 80, 60)] autorelease];
        child->flipped = flipped;
        [child setBounds: NSMakeRect(10, 20, 40, 20)];
        [root addSubview: child];

        NSBitmapImageRep *bitmap = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
        [root cacheDisplayInRect: [root bounds] toBitmapImageRep: bitmap];
        CHECK([bitmap pixelsWide] == 100 && [bitmap pixelsHigh] == 100);
        // Row 0 is the top. The frame is shown twice the bounds' width and three times their height, so the quarter
        // is x 60..100, y 40..70 from the lower left: rows 30..59.
        CHECK(isRed(bitmap, 90, 35));
        CHECK(isRed(bitmap, 65, 55));
        CHECK(!isRed(bitmap, 55, 35));
        CHECK(!isRed(bitmap, 90, 65));
    }

    if (onDarling()) {
        // The ring of bounds shown twice as large reaches twice as far; at their size or smaller the area stays.
        // The reach of 4 points is Darling's own.
        CHECK(NSEqualRects(ringArea(20), NSMakeRect(12, 12, 56, 56)));
        CHECK(NSEqualRects(ringArea(40), NSMakeRect(16, 16, 48, 48)));
        CHECK(NSEqualRects(ringArea(80), NSMakeRect(16, 16, 48, 48)));
        checkFocusRing();
    }

    if (failures == 0)
        printf("PASS appkit-cache-display-scaled-bounds\n");
    [pool release];
    return failures != 0;
}
