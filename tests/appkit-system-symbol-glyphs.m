// Copyright (C) 2026 Lubos Dolezel
//
// +[NSImage imageWithSystemSymbolName:accessibilityDescription:] draws the shape of the named symbol. The
// documentation (https://developer.apple.com/documentation/appkit/nsimage/init(systemsymbolname:accessibilitydescription:))
// names the symbol by its SF Symbols name; the shape drawn for "plus" is a plus sign (two bars crossing at the
// centre, nothing in the corners), for "xmark" a cross of two diagonal strokes (nothing at the middles of the
// edges), and for "magnifyingglass" a lens with a handle towards the bottom right. Observed on macOS 26.7.3
// (x86_64) by drawing the template image in black into a 32 x 32 bitmap: for "plus" the centre and the
// middles of the four arms are opaque and the four corners clear; for "xmark" the centre is opaque and the
// middle of the top edge clear; for "magnifyingglass" the bottom right corner region has ink and the top right
// corner is clear.
// Build: clang -framework AppKit appkit-system-symbol-glyphs.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The symbol drawn into a 32 x 32 RGBA bitmap; pixel (x, y) from the top left.
static NSBitmapImageRep *render(NSString *name) {
    NSImage *image = [NSImage imageWithSystemSymbolName: name accessibilityDescription: nil];
    if (image == nil)
        return nil;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 32 pixelsHigh: 32
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 128 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor blackColor] set];
    [image drawInRect: NSMakeRect(0, 0, 32, 32) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

// Whether any pixel of the 5 x 5 block around (x, y) has alpha above 100 / is clear.
static BOOL inkAround(NSBitmapImageRep *rep, int x, int y) {
    for (int dy = -2; dy <= 2; dy++)
        for (int dx = -2; dx <= 2; dx++)
            if ([rep bitmapData][(y + dy) * [rep bytesPerRow] + (x + dx) * 4 + 3] > 100)
                return YES;
    return NO;
}

static BOOL clearAround(NSBitmapImageRep *rep, int x, int y) {
    for (int dy = -1; dy <= 1; dy++)
        for (int dx = -1; dx <= 1; dx++)
            if ([rep bitmapData][(y + dy) * [rep bytesPerRow] + (x + dx) * 4 + 3] > 40)
                return NO;
    return YES;
}

static BOOL sameBitmap(NSBitmapImageRep *a, NSBitmapImageRep *b) {
    return a != nil && b != nil && memcmp([a bitmapData], [b bitmapData], 32 * [a bytesPerRow]) == 0;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSBitmapImageRep *plus = render(@"plus");
    CHECK(plus != nil);
    if (plus != nil) {
        CHECK(inkAround(plus, 16, 16));
        CHECK(inkAround(plus, 16, 8) && inkAround(plus, 16, 24));
        CHECK(inkAround(plus, 8, 16) && inkAround(plus, 24, 16));
        CHECK(clearAround(plus, 5, 5) && clearAround(plus, 26, 5) && clearAround(plus, 5, 26) && clearAround(plus, 26, 26));
    }

    NSBitmapImageRep *xmark = render(@"xmark");
    CHECK(xmark != nil);
    if (xmark != nil) {
        CHECK(inkAround(xmark, 16, 16));
        CHECK(clearAround(xmark, 16, 5) && clearAround(xmark, 5, 16));
    }

    NSBitmapImageRep *lens = render(@"magnifyingglass");
    CHECK(lens != nil);
    if (lens != nil) {
        CHECK(inkAround(lens, 24, 24));
        CHECK(clearAround(lens, 28, 4));
    }

    NSBitmapImageRep *globe = render(@"globe");
    CHECK(globe != nil);
    if (globe != nil) {
        CHECK(inkAround(globe, 16, 16));
        CHECK(clearAround(globe, 2, 2));
    }

    NSBitmapImageRep *deleteLeft = render(@"delete.left");
    CHECK(deleteLeft != nil);
    if (deleteLeft != nil) {
        CHECK(inkAround(deleteLeft, 18, 16));
    }

    NSBitmapImageRep *atom = render(@"atom");
    CHECK(atom != nil);
    if (atom != nil) {
        CHECK(inkAround(atom, 16, 16));
        CHECK(clearAround(atom, 2, 2));
    }

    NSBitmapImageRep *ruler = render(@"ruler");
    CHECK(ruler != nil);
    if (ruler != nil) {
        CHECK(inkAround(ruler, 16, 16));
        CHECK(clearAround(ruler, 4, 4));
    }

    // Names without a glyph of their own are all drawn as one generic placeholder (Darling; macOS returns nil for
    // unknown names, so the placeholder comparisons are skipped there with a notice). Each name below is drawn with
    // the same glyph as the existing name listed beside it; macwindow.badge.plus has none and is only checked to
    // differ from the placeholder.
    NSBitmapImageRep *placeholder = render(@"no.such.symbol.a");
    if (placeholder != nil)
        CHECK(sameBitmap(placeholder, render(@"no.such.symbol.b")));
    static const char *const variants[][2] = {
        { "chevron.backward", "chevron.left" }, { "chevron.forward", "chevron.right" },
        { "sidebar.leading", "sidebar.left" }, { "sidebar.trailing", "sidebar.right" },
        { "uiwindow.split.2x1", "rectangle.split.3x1" },
        { "arrow.uturn.backward", "arrow.counterclockwise" }, { "bold", "bold.italic.underline" },
        { "list.dash", "list" }, { "pause.fill", "pause" }, { "play.fill", "play" }, { "stop.fill", "stop" },
        { "doc.badge.plus", "doc" }, { "line.3.horizontal.decrease.circle", "line.3.horizontal.decrease" },
        { "macwindow.badge.plus", NULL },
    };
    if (placeholder == nil)
        fprintf(stderr, "SKIP: unknown symbol names return nil here, the placeholder and shared-glyph checks did not run\n");
    for (size_t i = 0; i < sizeof(variants) / sizeof(variants[0]); i++) {
        NSBitmapImageRep *named = render([NSString stringWithUTF8String: variants[i][0]]);
        CHECK(named != nil);
        if (placeholder == nil)
            continue;
        CHECK(!sameBitmap(named, placeholder));
        if (variants[i][1] != NULL) {
            NSBitmapImageRep *sibling = render([NSString stringWithUTF8String: variants[i][1]]);
            CHECK(!sameBitmap(sibling, placeholder));
            CHECK(sameBitmap(named, sibling));
        }
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
