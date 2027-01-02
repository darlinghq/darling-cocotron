// Tests -[NSStatusItem drawStatusBarBackgroundInRect:withHighlight:].
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

static BOOL colorsNear(NSColor *a, NSColor *b, CGFloat tol) {
    NSColor *ra = [a colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    NSColor *rb = [b colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    if (ra == nil || rb == nil)
        return NO;
    return fabs([ra redComponent] - [rb redComponent]) <= tol &&
           fabs([ra greenComponent] - [rb greenComponent]) <= tol &&
           fabs([ra blueComponent] - [rb blueComponent]) <= tol &&
           fabs([ra alphaComponent] - [rb alphaComponent]) <= tol;
}

static void fillBitmap(NSBitmapImageRep *rep, NSColor *color) {
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: ctx];
    [color setFill];
    NSRectFill(NSMakeRect(0, 0, [rep pixelsWide], [rep pixelsHigh]));
    [NSGraphicsContext restoreGraphicsState];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        NSStatusItem *item = [bar statusItemWithLength: NSVariableStatusItemLength];
        check(item != nil, "created NSStatusItem");

        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
                initWithBitmapDataPlanes: NULL
                              pixelsWide: 32
                              pixelsHigh: 24
                           bitsPerSample: 8
                         samplesPerPixel: 4
                                hasAlpha: YES
                                isPlanar: NO
                          colorSpaceName: NSCalibratedRGBColorSpace
                             bytesPerRow: 0
                            bitsPerPixel: 0];
        NSColor *sentinel = [NSColor colorWithCalibratedRed: 0.0 green: 1.0 blue: 0.0 alpha: 1.0];
        NSColor *stateSentinel = [NSColor colorWithCalibratedRed: 0.0 green: 0.0 blue: 1.0 alpha: 1.0];
        // Asymmetric rect (x: [6,20), bottom-up y: [3,13) => top-down rows [11,21))
        NSRect targetRect = NSMakeRect(6, 3, 14, 10);

        // 1. Highlighted background fill
        fillBitmap(rep, sentinel);
        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: ctx];
        [stateSentinel setFill];
        [item drawStatusBarBackgroundInRect: targetRect withHighlight: YES];
        NSRectFill(NSMakeRect(0, 0, 4, 4));
        [NSGraphicsContext restoreGraphicsState];

        NSColor *hiInterior = [rep colorAtX: 12 y: 15];
        NSColor *hiLeft = [rep colorAtX: 5 y: 15];
        NSColor *hiRight = [rep colorAtX: 20 y: 15];
        NSColor *hiAbove = [rep colorAtX: 12 y: 10];
        NSColor *hiBelow = [rep colorAtX: 12 y: 21];
        NSColor *hiMirroredY = [rep colorAtX: 12 y: 6];
        NSColor *hiStateCheck = [rep colorAtX: 2 y: 21];
        NSColor *expectedHi = [NSColor selectedMenuItemColor];
        check(colorsNear(hiInterior, expectedHi, 0.02),
              "highlighted draw fills interior with selectedMenuItemColor");
        check(!colorsNear(hiInterior, sentinel, 0.05),
              "highlighted draw changes interior away from sentinel");
        check(colorsNear(hiLeft, sentinel, 0.02) &&
              colorsNear(hiRight, sentinel, 0.02) &&
              colorsNear(hiAbove, sentinel, 0.02) &&
              colorsNear(hiBelow, sentinel, 0.02) &&
              colorsNear(hiMirroredY, sentinel, 0.02),
              "highlighted draw leaves pixels outside all four sides and mirrored Y untouched");
        check(colorsNear(hiStateCheck, stateSentinel, 0.02),
              "highlighted draw preserves prior fill color in graphics state");

        // 2. Unhighlighted background fill
        fillBitmap(rep, sentinel);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: ctx];
        [item drawStatusBarBackgroundInRect: targetRect withHighlight: NO];
        [NSGraphicsContext restoreGraphicsState];

        NSColor *normalInterior = [rep colorAtX: 12 y: 15];
        NSColor *normalLeft = [rep colorAtX: 5 y: 15];
        NSColor *normalRight = [rep colorAtX: 20 y: 15];
        NSColor *normalAbove = [rep colorAtX: 12 y: 10];
        NSColor *normalBelow = [rep colorAtX: 12 y: 21];
        NSColor *expectedNormal = [NSColor mainMenuBarColor];
        check(colorsNear(normalInterior, expectedNormal, 0.02),
              "unhighlighted draw fills interior with mainMenuBarColor");
        check(!colorsNear(normalInterior, sentinel, 0.05),
              "unhighlighted draw changes interior away from sentinel");
        check(!colorsNear(normalInterior, expectedHi, 0.02),
              "unhighlighted and highlighted colors differ");
        check(colorsNear(normalLeft, sentinel, 0.02) &&
              colorsNear(normalRight, sentinel, 0.02) &&
              colorsNear(normalAbove, sentinel, 0.02) &&
              colorsNear(normalBelow, sentinel, 0.02),
              "unhighlighted draw leaves pixels outside all four sides untouched");

        // 3. Empty rect is a no-op
        fillBitmap(rep, sentinel);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: ctx];
        [item drawStatusBarBackgroundInRect: NSZeroRect withHighlight: YES];
        [NSGraphicsContext restoreGraphicsState];
        check(colorsNear([rep colorAtX: 12 y: 15], sentinel, 0.02),
              "NSZeroRect does not paint");

        // 4. Nil graphics context is a no-op
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: nil];
        [item drawStatusBarBackgroundInRect: targetRect withHighlight: YES];
        [NSGraphicsContext restoreGraphicsState];
        check(YES, "nil graphics context does not crash");

        [rep release];
        [bar removeStatusItem: item];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
