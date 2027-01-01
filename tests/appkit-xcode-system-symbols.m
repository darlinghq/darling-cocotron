// Standalone regression test for all 37 system symbol names requested by
// Xcode (#3461) that previously returned nil in AppKit.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static const char *const kXcodeSymbols[37] = {
    "arrow.right.to.line.compact",
    "arrow.up.to.line",
    "backward.frame",
    "calendar",
    "circle.rectangle.dashed",
    "curlybraces",
    "decrease.indent",
    "escape",
    "forward.frame",
    "highlighter",
    "increase.indent",
    "inset.filled.rectangle",
    "ipad.landscape.and.iphone",
    "line.3.horizontal",
    "list.bullet.indent",
    "long.text.page.and.pencil",
    "minus.forwardslash.plus",
    "paintbrush",
    "person.2",
    "plus.bubble",
    "puzzlepiece.extension",
    "record.circle",
    "rectangle.2.swap",
    "rectangle.compress.vertical",
    "rectangle.expand.vertical",
    "rectangle.on.rectangle.dashed",
    "rectangle.righthalf.filled",
    "rectangle.split.1x2",
    "rectangle.split.2x1",
    "rectangle.trailingthird.inset.filled",
    "shuffle",
    "stethoscope",
    "text.append",
    "text.line.magnify",
    "text.replace",
    "text.square.filled",
    "textformat.size",
};

static int countInkedPixels24(NSImage *image) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: 24
                          pixelsHigh: 24
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 24 * 4
                        bitsPerPixel: 32] autorelease];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    if (ctx == nil)
        return 0;
    NSGraphicsContext *prev = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext: ctx];
    [[NSColor blackColor] set];
    [image drawInRect: NSMakeRect(0, 0, 24, 24)
             fromRect: NSZeroRect
            operation: NSCompositingOperationSourceOver
             fraction: 1.0];
    [NSGraphicsContext setCurrentContext: prev];

    const unsigned char *data = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    int nonZero = 0;
    for (int y = 0; y < 24; y++) {
        for (int x = 0; x < 24; x++) {
            if (data[y * bpr + x * 4 + 3] > 0)
                nonZero++;
        }
    }
    return nonZero;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    int passed = 0;
    for (int i = 0; i < 37; i++) {
        NSString *name = [NSString stringWithUTF8String: kXcodeSymbols[i]];
        NSImage *img = [NSImage imageWithSystemSymbolName: name
                                 accessibilityDescription: nil];
        if (img == nil) {
            fprintf(stderr, "FAIL nil symbol: %s\n", kXcodeSymbols[i]);
            failures++;
            continue;
        }
        NSSize sz = [img size];
        if (![img isTemplate] || sz.width <= 0 || sz.height <= 0) {
            fprintf(stderr, "FAIL bad template/size for %s: tmpl=%d (%.1f,%.1f)\n",
                    kXcodeSymbols[i], [img isTemplate], sz.width, sz.height);
            failures++;
            continue;
        }
        int ink = countInkedPixels24(img);
        if (ink <= 0) {
            fprintf(stderr, "FAIL zero inked pixels for %s\n", kXcodeSymbols[i]);
            failures++;
            continue;
        }
        passed++;
    }

    if ([NSImage imageWithSystemSymbolName: @"no.such.symbol.xcode"
                  accessibilityDescription: nil] != nil) {
        fprintf(stderr, "FAIL unknown symbol returned non-nil\n");
        failures++;
    }
    if ([NSImage imageWithSystemSymbolName: @""
                  accessibilityDescription: nil] != nil) {
        fprintf(stderr, "FAIL empty symbol returned non-nil\n");
        failures++;
    }

    [pool release];
    if (failures == 0) {
        printf("PASS %d/37\n", passed);
        return 0;
    }
    fprintf(stderr, "FAIL %d/%d failures\n", failures, 37);
    return 1;
}
