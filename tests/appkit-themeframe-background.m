// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// NSThemeFrame regression test:
// - isOpaque follows the opacity of the window background colour
// - opaque window with clearColor background fills windowBackgroundColor instead of black
// - non-opaque window with clearColor background clears destination with Copy
// - opaque window with translucent background composites SourceOver windowBackgroundColor
#import <Cocoa/Cocoa.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        failures++; \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fprintf(stderr, "\n"); \
    } \
} while (0)

@interface NilBgWindow : NSWindow
@end

@implementation NilBgWindow
- (NSColor *) backgroundColor {
    return nil;
}
@end

@interface DisplaySpySubview : NSView {
    int _drawCount;
}
- (int) drawCount;
@end

@implementation DisplaySpySubview
- (BOOL) isOpaque {
    return NO;
}
- (int) drawCount {
    return _drawCount;
}
- (void) drawRect: (NSRect) rect {
    _drawCount++;
}
@end

static NSBitmapImageRep *makeRep(int width, int height) {
    return [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: width
                          pixelsHigh: height
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSCalibratedRGBColorSpace
                         bytesPerRow: width * 4
                        bitsPerPixel: 32];
}

static void drawFrameIntoRep(NSView *frameView, NSBitmapImageRep *rep, NSColor *preFill) {
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext setCurrentContext: ctx];
    if (preFill != nil) {
        [preFill setFill];
        NSRectFillUsingOperation([frameView bounds], NSCompositingOperationCopy);
    }
    [frameView drawRect: [frameView bounds]];
    [ctx flushGraphics];
    [NSGraphicsContext restoreGraphicsState];
}

static void sampleRep(NSBitmapImageRep *rep, int x, int y, unsigned char out[4]) {
    const unsigned char *data = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    const unsigned char *p = data + y * bpr + x * 4;
    out[0] = p[0];
    out[1] = p[1];
    out[2] = p[2];
    out[3] = p[3];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSRect rect = NSMakeRect(0, 0, 32, 32);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: rect
                                                      styleMask: NSWindowStyleMaskBorderless
                                                        backing: NSBackingStoreBuffered
                                                          defer: YES];
        NSView *frameView = [[window contentView] superview];
        CHECK(frameView != nil, "window has theme frame view");
        CHECK([frameView isOpaque] == YES, "theme frame is opaque with the opaque default background colour");

        // The window's own isOpaque does not matter, the background colour does.
        [window setOpaque: NO];
        CHECK([frameView isOpaque] == YES, "theme frame stays opaque for a non-opaque window with an opaque background");
        [window setBackgroundColor: [NSColor clearColor]];
        CHECK([frameView isOpaque] == NO, "theme frame is not opaque with a clear background");
        [window setBackgroundColor: [NSColor colorWithCalibratedWhite: 0.5 alpha: 0.5]];
        CHECK([frameView isOpaque] == NO, "theme frame is not opaque with a translucent background");
        [window setOpaque: YES];
        CHECK([frameView isOpaque] == NO, "theme frame is not opaque with a translucent background in an opaque window");
        [window setBackgroundColor: [NSColor windowBackgroundColor]];
        CHECK([frameView isOpaque] == YES, "theme frame is opaque again with an opaque background");
        [window setBackgroundColor: [NSColor clearColor]];
        [window setOpaque: NO];

        // Changing window opacity must invalidate the theme frame view.
        [frameView setNeedsDisplay: NO];
        [window setOpaque: YES];
        CHECK([frameView needsDisplay] == YES, "setOpaque: YES invalidates theme frame");
        [window setOpaque: NO];

        // Non-opaque window display and invalidation must propagate to root theme frame
        // even though opaqueAncestor returns nil.
        [window setOpaque: NO];
        DisplaySpySubview *spy = [[DisplaySpySubview alloc] initWithFrame: NSMakeRect(2, 2, 12, 12)];
        DisplaySpySubview *sibling = [[DisplaySpySubview alloc] initWithFrame: NSMakeRect(2, 2, 12, 12)];
        [[window contentView] addSubview: spy];
        [[window contentView] addSubview: sibling];
        [spy setNeedsDisplay: NO];
        [sibling setNeedsDisplay: NO];
        [frameView setNeedsDisplay: NO];
        [spy setNeedsDisplayInRect: NSMakeRect(0, 0, 8, 8)];
        CHECK([spy opaqueAncestor] == nil, "non-opaque subview in non-opaque window has nil opaqueAncestor");
        CHECK([frameView needsDisplay] == YES, "setNeedsDisplayInRect on non-opaque subview dirties root theme frame");

        const NSRect *siblingRects = NULL;
        NSInteger siblingRectsCount = 0;
        [sibling getRectsBeingDrawn: &siblingRects count: &siblingRectsCount];
        CHECK(siblingRectsCount > 0 && [sibling needsToDrawRect: NSMakeRect(0, 0, 8, 8)],
              "clean overlapping sibling sees dirty rect from display root in non-opaque window (count=%ld)",
              (long) siblingRectsCount);

        [spy displayRect: [spy bounds]];
        CHECK([spy drawCount] > 0, "displayRect on non-opaque subview renders instead of dropping display (count=%d)",
              [spy drawCount]);
        CHECK([sibling drawCount] > 0, "overlapping sibling also redraws via display root (count=%d)",
              [sibling drawCount]);
        [sibling removeFromSuperview];
        [sibling release];
        [spy removeFromSuperview];
        [spy release];
        [window setOpaque: YES];

        // Measure reference windowBackgroundColor pixel in the same bitmap format.
        NSBitmapImageRep *refRep = makeRep(32, 32);
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext *refCtx = [NSGraphicsContext graphicsContextWithBitmapImageRep: refRep];
        [NSGraphicsContext setCurrentContext: refCtx];
        [[NSColor windowBackgroundColor] setFill];
        NSRectFill(rect);
        [refCtx flushGraphics];
        [NSGraphicsContext restoreGraphicsState];
        unsigned char refPx[4];
        sampleRep(refRep, 16, 16, refPx);
        CHECK(refPx[3] == 255 && (refPx[0] > 0 || refPx[1] > 0 || refPx[2] > 0),
              "windowBackgroundColor is opaque non-black (%u,%u,%u,%u)",
              refPx[0], refPx[1], refPx[2], refPx[3]);

        // 1. Opaque window + clearColor background -> windowBackgroundColor (not black).
        [window setOpaque: YES];
        [window setBackgroundColor: [NSColor clearColor]];
        NSBitmapImageRep *opaqueClearRep = makeRep(32, 32);
        drawFrameIntoRep(frameView, opaqueClearRep, [NSColor blackColor]);
        unsigned char px[4];
        sampleRep(opaqueClearRep, 16, 16, px);
        CHECK(abs((int) px[0] - (int) refPx[0]) <= 2 &&
              abs((int) px[1] - (int) refPx[1]) <= 2 &&
              abs((int) px[2] - (int) refPx[2]) <= 2 &&
              px[3] == 255,
              "opaque window clear background got (%u,%u,%u,%u) expected windowBackgroundColor (%u,%u,%u,%u)",
              px[0], px[1], px[2], px[3], refPx[0], refPx[1], refPx[2], refPx[3]);

        // 2. Non-opaque window + clearColor background -> clears destination (alpha = 0).
        [window setOpaque: NO];
        [window setBackgroundColor: [NSColor clearColor]];
        NSBitmapImageRep *nonOpaqueClearRep = makeRep(32, 32);
        drawFrameIntoRep(frameView, nonOpaqueClearRep, [NSColor redColor]);
        sampleRep(nonOpaqueClearRep, 16, 16, px);
        CHECK(px[0] == 0 && px[1] == 0 && px[2] == 0 && px[3] == 0,
              "non-opaque window clear background got (%u,%u,%u,%u) expected (0,0,0,0)",
              px[0], px[1], px[2], px[3]);

        // 3. Opaque window + semi-transparent red background -> SourceOver windowBackgroundColor.
        [window setOpaque: YES];
        [window setBackgroundColor: [NSColor colorWithCalibratedRed: 1.0 green: 0.0 blue: 0.0 alpha: 0.5]];
        NSBitmapImageRep *translucentRep = makeRep(32, 32);
        drawFrameIntoRep(frameView, translucentRep, [NSColor blackColor]);
        sampleRep(translucentRep, 16, 16, px);
        int expR = (int) lround(127.5 + 0.5 * refPx[0]);
        int expG = (int) lround(0.5 * refPx[1]);
        int expB = (int) lround(0.5 * refPx[2]);
        CHECK(abs((int) px[0] - expR) <= 4 &&
              abs((int) px[1] - expG) <= 4 &&
              abs((int) px[2] - expB) <= 4 &&
              px[3] == 255,
              "opaque window 50%% red got (%u,%u,%u,%u) expected (~%d,~%d,~%d,255)",
              px[0], px[1], px[2], px[3], expR, expG, expB);

        [refRep release];
        [opaqueClearRep release];
        [nonOpaqueClearRep release];
        [translucentRep release];
        [window release];

        // 4. nil backgroundColor must draw deterministically (windowBackgroundColor when opaque, clear when non-opaque).
        NilBgWindow *nilWin = [[NilBgWindow alloc] initWithContentRect: rect
                                                             styleMask: NSWindowStyleMaskBorderless
                                                               backing: NSBackingStoreBuffered
                                                                 defer: YES];
        NSView *nilFrame = [[nilWin contentView] superview];
        [nilWin setOpaque: YES];
        NSBitmapImageRep *nilOpaqueRep = makeRep(32, 32);
        drawFrameIntoRep(nilFrame, nilOpaqueRep, [NSColor greenColor]);
        sampleRep(nilOpaqueRep, 16, 16, px);
        CHECK(abs((int) px[0] - (int) refPx[0]) <= 2 &&
              abs((int) px[1] - (int) refPx[1]) <= 2 &&
              abs((int) px[2] - (int) refPx[2]) <= 2 &&
              px[3] == 255,
              "opaque nil backgroundColor got (%u,%u,%u,%u) expected windowBackgroundColor (%u,%u,%u,%u)",
              px[0], px[1], px[2], px[3], refPx[0], refPx[1], refPx[2], refPx[3]);

        [nilWin setOpaque: NO];
        NSBitmapImageRep *nilClearRep = makeRep(32, 32);
        drawFrameIntoRep(nilFrame, nilClearRep, [NSColor redColor]);
        sampleRep(nilClearRep, 16, 16, px);
        CHECK(px[0] == 0 && px[1] == 0 && px[2] == 0 && px[3] == 0,
              "non-opaque nil backgroundColor got (%u,%u,%u,%u) expected (0,0,0,0)",
              px[0], px[1], px[2], px[3]);

        [nilOpaqueRep release];
        [nilClearRep release];
        [nilWin release];
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
