// Copyright (C) 2026 Lubos Dolezel
//
// test_quirk_button_cell_draw_image_size: -[NSButtonCell drawImage:withFrame:inView:] draws the image at its own
// size, scaled as the cell's imageScaling says (NSImageScaleProportionallyDown by default) and centred in the frame
// it is given (the origin rounded to the nearest point), instead of stretching it over the frame. A custom cell may
// pass its whole bounds (a 15 point template image in a 30 x 27 cell). The scaling modes are documented for NSCell
// imageScaling (https://developer.apple.com/documentation/appkit/nscell/imagescaling); the extents checked below
// were observed with the same drawing on macOS 10.14.4 and 26.7.3. The image used to draw over the whole frame,
// which made a 15 point icon 30 x 27 points and blurry.
//
// Build: clang -fobjc-arc -framework AppKit appkit-button-cell-draw-image-size.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface ImageView : NSView {
@public
    NSButtonCell *cell;
    NSImage *image;
    NSRect frame;
}
@end
@implementation ImageView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)r {
    [[NSColor whiteColor] setFill];
    NSRectFill(self.bounds);
    [cell drawImage:image withFrame:frame inView:self];
}
@end

static NSImage *solidImage(CGFloat side, BOOL template) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)side
            pixelsHigh:(NSInteger)side bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
            colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
    // Opaque black: every component 0 but alpha (RGBA, 8 bits each).
    memset([rep bitmapData], 0, [rep bytesPerRow] * [rep pixelsHigh]);
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++)
            [rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3] = 255;
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
    [image addRepresentation:rep];
    [image setTemplate:template];
    return image;
}

// The bounding box of the pixels darker than the white background of drawing image into frame, in a 40 x 40 view; left == -1 when none.
static void drawnBox(NSImage *image, NSImageScaling scaling, NSRect frame, int *left, int *top, int *right, int *bottom) {
    ImageView *view = [[ImageView alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
    view->cell = [[NSButtonCell alloc] init];
    [view->cell setBordered:NO];
    [view->cell setImageScaling:scaling];
    view->image = image;
    view->frame = frame;
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    *left = -1; *top = -1; *right = -1; *bottom = -1;
    for (NSInteger y = 0; y < rep.pixelsHigh; y++)
        for (NSInteger x = 0; x < rep.pixelsWide; x++)
            if ([[rep colorAtX:x y:y] redComponent] < 0.9) {
                if (*left < 0 || x < *left) *left = (int)x;
                if (x > *right) *right = (int)x;
                if (*top < 0) *top = (int)y;
                *bottom = (int)y;
            }
}

static void test_quirk_button_cell_draw_image_size(void) {
    int l, t, r, b;
    NSRect cellFrame = NSMakeRect(0, 0, 30, 27);

    // Default scaling, a 15 point image in a 30 x 27 frame: 15 x 15 at (8, 6) (7.5 rounded), whether template or not.
    for (int template = 0; template < 2; template++) {
        drawnBox(solidImage(15, template), NSImageScaleProportionallyDown, cellFrame, &l, &t, &r, &b);
        CHECK(l == 8 && r == 22 && t == 6 && b == 20);
    }
    // No scaling: the same.
    drawnBox(solidImage(15, YES), NSImageScaleNone, cellFrame, &l, &t, &r, &b);
    CHECK(l == 8 && r == 22 && t == 6 && b == 20);
    // Proportionally up or down: as large as fits, 27 x 27 centred in 30 x 27 (at 1.5, rounded to 2).
    drawnBox(solidImage(15, YES), NSImageScaleProportionallyUpOrDown, cellFrame, &l, &t, &r, &b);
    CHECK(l == 2 && r == 28 && t == 0 && b == 26);
    // Axes independently: the whole frame.
    drawnBox(solidImage(15, YES), NSImageScaleAxesIndependently, cellFrame, &l, &t, &r, &b);
    CHECK(l == 0 && r == 29 && t == 0 && b == 26);
    // A frame of the image's own size, away from the origin (what the cell's own interior passes): the image fills it.
    drawnBox(solidImage(15, YES), NSImageScaleProportionallyDown, NSMakeRect(4, 5, 15, 15), &l, &t, &r, &b);
    CHECK(l == 4 && r == 18 && t == 5 && b == 19);
    // A frame smaller than the image: scaled down to fit.
    drawnBox(solidImage(15, YES), NSImageScaleProportionallyDown, NSMakeRect(0, 0, 10, 10), &l, &t, &r, &b);
    CHECK(l == 0 && r == 9 && t == 0 && b == 9);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_quirk_button_cell_draw_image_size();
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
