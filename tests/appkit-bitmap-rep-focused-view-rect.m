// -[NSBitmapImageRep initWithFocusedViewRect:] on an image focus (-[NSImage lockFocus]) returns a rep
// holding the pixels inside the rect: a rect partly outside the image is clipped to it, a rect fully
// outside gives nil instead of an exception (darlinghq/darling#1677, Google Earth 7.3.6). Expectations
// are from the macOS probe P17 (arm64 and x86_64 agree, flipped and unflipped): the 16x16 image has
// its left half red and its right half green. Sizes are checked in points and the pixel grid only for
// its proportions, since macOS gives 2x pixels on a Retina backing store. View focus in a window is not
// probed and not asserted.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

static BOOL isRed(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return [c redComponent] > 0.8 && [c greenComponent] < 0.4 && [c blueComponent] < 0.4;
}

static BOOL isGreen(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return [c greenComponent] > 0.8 && [c redComponent] < 0.6 && [c blueComponent] < 0.5;
}

static BOOL isBlue(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return [c blueComponent] > 0.8 && [c redComponent] < 0.4 && [c greenComponent] < 0.5;
}

// width/height 0: the rect must give nil. first: the colour of pixel (0,0); the last pixel is always green.
static void checkRect(const char *name, NSRect rect, CGFloat width, CGFloat height, BOOL firstIsRed) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: rect] autorelease];
    if (width == 0) {
        CHECK(rep == nil, "%s: rect (%g,%g,%g,%g) gave a rep", name, rect.origin.x, rect.origin.y, rect.size.width,
              rect.size.height);
        return;
    }
    CHECK(rep != nil, "%s: rect (%g,%g,%g,%g) gave nil", name, rect.origin.x, rect.origin.y, rect.size.width,
          rect.size.height);
    if (rep == nil)
        return;
    CHECK(NSEqualSizes([rep size], NSMakeSize(width, height)), "%s: size %s, expected %gx%g", name,
          [NSStringFromSize([rep size]) UTF8String], width, height);
    CHECK([rep pixelsWide] * height == [rep pixelsHigh] * width && [rep pixelsWide] >= width,
          "%s: pixels %ldx%ld do not fit size %gx%g", name, (long) [rep pixelsWide], (long) [rep pixelsHigh], width,
          height);
    CHECK(firstIsRed ? isRed(rep, 0, 0) : isGreen(rep, 0, 0), "%s: first pixel has the wrong colour", name);
    CHECK(isGreen(rep, [rep pixelsWide] - 1, [rep pixelsHigh] - 1), "%s: last pixel is not green", name);
}

static void imageFocus(BOOL flipped) {
    const char *name = flipped ? "image flipped" : "image";
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [image setFlipped: flipped];
    [image lockFocus];
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(0, 0, 8, 16));
    [[NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(8, 0, 8, 16));

    checkRect(name, NSMakeRect(4, 4, 8, 8), 8, 8, YES);
    checkRect(name, NSMakeRect(12, 12, 20, 20), 4, 4, NO);
    checkRect(name, NSMakeRect(40, 40, 4, 4), 0, 0, NO);
    checkRect(name, NSMakeRect(-100, -100, 4, 4), 0, 0, NO);
    checkRect(name, NSMakeRect(0, 0, 16, 16), 16, 16, YES);
    [image unlockFocus];
}

// Vertical position, from NSImage's coordinate system (unflipped: origin at the bottom left, flipped: at the
// top left) and the rows of a rep running from the top down. The image is blue in its top half as it is seen
// and red in its bottom half.
static void checkColumn(const char *name, NSRect rect, BOOL topIsBlue, BOOL bottomIsBlue) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: rect] autorelease];
    CHECK(rep != nil, "%s: rect (%g,%g,%g,%g) gave nil", name, rect.origin.x, rect.origin.y, rect.size.width,
          rect.size.height);
    if (rep == nil)
        return;
    NSInteger last = [rep pixelsHigh] - 1;
    CHECK(topIsBlue ? isBlue(rep, 0, 0) : isRed(rep, 0, 0), "%s: rect (%g,%g): top-left pixel is wrong", name,
          rect.origin.x, rect.origin.y);
    CHECK(bottomIsBlue ? isBlue(rep, 0, last) : isRed(rep, 0, last), "%s: rect (%g,%g): bottom-left pixel is wrong",
          name, rect.origin.x, rect.origin.y);
}

static void imageVertical(BOOL flipped) {
    const char *name = flipped ? "image vertical flipped" : "image vertical";
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [image setFlipped: flipped];
    [image lockFocus];
    // blue over the top half as it is seen, red over the bottom half
    [[NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1] set];
    NSRectFill(NSMakeRect(0, flipped ? 0 : 8, 16, 8));
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(0, flipped ? 8 : 0, 16, 8));

    checkColumn(name, NSMakeRect(4, 4, 8, 8), YES, NO);
    checkColumn(name, NSMakeRect(0, 0, 4, 4), flipped, flipped);
    checkColumn(name, NSMakeRect(0, 12, 4, 4), !flipped, !flipped);
    [image unlockFocus];
}

int main(void) {
    @autoreleasepool {
        imageFocus(NO);
        imageFocus(YES);
        imageVertical(NO);
        imageVertical(YES);
    }
    if (failures != 0) {
        printf("bitmap rep focused view rect: FAIL (%d)\n", failures);
        return 1;
    }
    printf("bitmap rep focused view rect: PASS\n");
    return 0;
}
