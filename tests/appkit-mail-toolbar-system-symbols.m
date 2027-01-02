// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Verifies system symbols requested by Mail's compose and viewer toolbars resolve
// to non-nil template images whose rendered glyphs are non-empty and distinct from
// the generic rounded-square fallback placeholder, while unknown names return nil.
// Prints PASS/FAIL lines and exits non-zero on failure.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static NSBitmapImageRep *blankBitmap(NSInteger w, NSInteger h) {
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                    pixelsWide: w
                                                    pixelsHigh: h
                                                 bitsPerSample: 8
                                               samplesPerPixel: 4
                                                      hasAlpha: YES
                                                      isPlanar: NO
                                                colorSpaceName: NSCalibratedRGBColorSpace
                                                   bytesPerRow: w * 4
                                                  bitsPerPixel: 32] autorelease];
}

static NSBitmapImageRep *renderPlaceholder(NSSize sz) {
    NSInteger w = (NSInteger) sz.width;
    NSInteger h = (NSInteger) sz.height;
    NSBitmapImageRep *rep = blankBitmap(w, h);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor clearColor] setFill];
    NSRectFill(NSMakeRect(0, 0, sz.width, sz.height));
    CGFloat line = MAX(1.0, floor(sz.width / 12.0));
    NSRect box = NSInsetRect(NSMakeRect(0, 0, sz.width, sz.height), line * 1.5, line * 1.5);
    CGFloat radius = NSWidth(box) / 5.0;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: box xRadius: radius yRadius: radius];
    [path setLineWidth: line];
    [[NSColor blackColor] set];
    [path stroke];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static BOOL imageDrawsRealGlyph(NSImage *img) {
    if (img == nil)
        return NO;
    NSSize sz = [img size];
    if (sz.width <= 0 || sz.height <= 0)
        return NO;
    NSInteger w = (NSInteger) sz.width;
    NSInteger h = (NSInteger) sz.height;
    NSBitmapImageRep *rep = blankBitmap(w, h);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor clearColor] setFill];
    NSRectFill(NSMakeRect(0, 0, sz.width, sz.height));
    [img drawInRect: NSMakeRect(0, 0, sz.width, sz.height)];
    [NSGraphicsContext restoreGraphicsState];

    NSBitmapImageRep *placeholder = renderPlaceholder(sz);
    unsigned char *data = [rep bitmapData];
    unsigned char *pdata = [placeholder bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    NSInteger pbpr = [placeholder bytesPerRow];
    BOOL anyInk = NO;
    BOOL differsFromPlaceholder = NO;
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            unsigned char a = data[y * bpr + x * 4 + 3];
            unsigned char pa = pdata[y * pbpr + x * 4 + 3];
            if (a > 0)
                anyInk = YES;
            if (abs((int) a - (int) pa) > 16)
                differsFromPlaceholder = YES;
        }
    }
    return anyInk && differsFromPlaceholder;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSArray *symbols = @[
            @"arrow.backward.to.line",
            @"arrow.forward.to.line",
            @"arrow.right.to.line",
            @"arrow.up.circle.badge.clock",
            @"arrow.uturn.backward.circle",
            @"bolt.horizontal.circle.fill",
            @"chevron.forward.2",
            @"clock.badge.xmark",
            @"decrease.quotelevel",
            @"emoji.face.grinning",
            @"envelope.and.arrow.trianglehead.branch",
            @"envelope.badge",
            @"increase.quotelevel",
            @"list.dash.header.rectangle",
            @"mail.and.text.magnifyingglass.rtl",
            @"mail.stack",
            @"photo.badge.magnifyingglass",
            @"quotelevel",
            @"rectangle.and.paperclip",
            @"textformat.characters",
            @"textformat.characters.dottedunderline",
            @"text.page.badge.magnifyingglass",
            @"wrench.adjustable",
            @"xmark.seal.fill",
        ];

        for (NSString *name in symbols) {
            NSImage *img = [NSImage imageWithSystemSymbolName: name accessibilityDescription: nil];
            expect(img != nil && [img isTemplate] && imageDrawsRealGlyph(img),
                   [NSString stringWithFormat: @"symbol '%@' resolves to non-placeholder template image", name]);
        }

        NSImage *unknown = [NSImage imageWithSystemSymbolName: @"not.a.real.mail.symbol.xyz"
                                     accessibilityDescription: nil];
        expect(unknown == nil, @"unknown symbol name still returns nil");
    }

    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS appkit-mail-toolbar-system-symbols\n");
    return 0;
}
