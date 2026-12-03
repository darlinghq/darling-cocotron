// Menu state template images (NSMenuCheckmark, NSMenuMixedState,
// NSImageNameMenuOnStateTemplate, NSImageNameMenuMixedStateTemplate):
// +[NSImage imageNamed:] returns cached template images with non-empty rendered
// pixels and identical pointer on repeat lookup, and +_drawnTemplateNamed:
// provides an 11x11 procedural template fallback when bundle PNGs are absent.
// Build without ARC. Prints PASS and exits 0 on success.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSImage (PrivateDrawnTemplates)
+ (NSImage *) _drawnTemplateNamed: (NSString *) name;
@end

static int failures;

#define CHECK(label, c) do { if (!(c)) { \
    fprintf(stderr, "FAIL %s line %d: %s\n", (label), __LINE__, #c); failures++; } } while (0)

static NSInteger countOpaquePixels(NSImage *image, NSSize size) {
    NSInteger w = (NSInteger) size.width;
    NSInteger h = (NSInteger) size.height;
    if (w <= 0 || h <= 0)
        return 0;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: w
                          pixelsHigh: h
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSCalibratedRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 0] autorelease];
    if (rep == nil)
        return -1;

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [image drawInRect: NSMakeRect(0, 0, size.width, size.height)];
    [NSGraphicsContext restoreGraphicsState];

    NSInteger opaquePixels = 0;
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            if ([[rep colorAtX: x y: y] alphaComponent] > 0.5)
                opaquePixels++;
        }
    }
    return opaquePixels;
}

static void checkMenuTemplate(const char *label, NSString *name) {
    NSImage *image = [NSImage imageNamed: name];
    CHECK(label, image != nil);
    if (image == nil)
        return;

    CHECK(label, [image isTemplate]);
    CHECK(label, [[image name] isEqualToString: name]);
    NSSize size = [image size];
    CHECK(label, NSEqualSizes(size, NSMakeSize(11, 11)) || NSEqualSizes(size, NSMakeSize(16, 16)));
    CHECK(label, [NSImage imageNamed: name] == image);
    CHECK(label, countOpaquePixels(image, size) > 0);

    if ([NSImage respondsToSelector: @selector(_drawnTemplateNamed:)]) {
        NSImage *drawn = [NSImage _drawnTemplateNamed: name];
        CHECK(label, drawn != nil);
        if (drawn != nil) {
            CHECK(label, [drawn isTemplate]);
            CHECK(label, [[drawn name] isEqualToString: name]);
            CHECK(label, NSEqualSizes([drawn size], NSMakeSize(11, 11)));
            CHECK(label, countOpaquePixels(drawn, [drawn size]) > 0);
        }
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        checkMenuTemplate("NSMenuCheckmark", @"NSMenuCheckmark");
        checkMenuTemplate("NSMenuMixedState", @"NSMenuMixedState");
        checkMenuTemplate("NSImageNameMenuOnStateTemplate", NSImageNameMenuOnStateTemplate);
        checkMenuTemplate("NSImageNameMenuMixedStateTemplate", NSImageNameMenuMixedStateTemplate);

        NSImage *check = [NSImage imageNamed: @"NSMenuCheckmark"];
        NSImage *mixed = [NSImage imageNamed: @"NSMenuMixedState"];
        CHECK("distinct", check != nil && mixed != nil && check != mixed);
        CHECK("unknown", [NSImage imageNamed: @"NonExistentTemplateImage_12345"] == nil);
    }
    if (failures) {
        fprintf(stderr, "FAILED %d\n", failures);
        return 1;
    }
    printf("PASS: menu state template images\n");
    return 0;
}
