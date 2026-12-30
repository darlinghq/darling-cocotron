// Copyright (C) 2026 Lubos Dolezel
//
// System symbols that the Adwaita symbolic icon theme has an equivalent for are drawn from the bundled Adwaita SVG
// rather than from a drawing of our own: each name below must have its SVG in AppKit's SystemSymbols resources, and
// the symbol must render to a non-empty template image from it. The SVGs are the unmodified Adwaita files, so the
// check is that the resource is an SVG document (the licence text sits next to them as COPYING.Adwaita).
// Build: clang -framework AppKit appkit-system-symbol-adwaita-resources.m (no ARC, Darling's SDK headers)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

static const struct {
    const char *symbol;
    const char *svg;
} kSymbols[] = {
    { "arrow.right.to.line.compact", "go-last-symbolic" },
    { "arrow.up.to.line", "go-top-symbolic" },
    { "backward.end", "media-skip-backward-symbolic" },
    { "backward.end.fill", "media-skip-backward-symbolic" },
    { "backward.frame", "media-skip-backward-symbolic" },
    { "backward.frame.fill", "media-skip-backward-symbolic" },
    { "calendar", "x-office-calendar-symbolic" },
    { "camera", "camera-photo-symbolic" },
    { "camera.on.rectangle", "camera-photo-symbolic" },
    { "decrease.indent", "format-indent-less-symbolic" },
    { "ellipsis.circle.fill", "view-more-horizontal-symbolic" },
    { "forward.end", "media-skip-forward-symbolic" },
    { "forward.end.fill", "media-skip-forward-symbolic" },
    { "forward.frame", "media-skip-forward-symbolic" },
    { "forward.frame.fill", "media-skip-forward-symbolic" },
    { "headphones", "audio-headphones-symbolic" },
    { "house", "go-home-symbolic" },
    { "increase.indent", "format-indent-more-symbolic" },
    { "link.badge.plus", "insert-link-symbolic" },
    { "person.crop.circle.fill", "avatar-default-symbolic" },
    { "photo.on.rectangle", "image-x-generic-symbolic" },
    { "puzzlepiece.extension", "application-x-addon-symbolic" },
    { "record.circle.fill", "media-record-symbolic" },
    { "rectangle.righthalf.filled", "sidebar-show-right-symbolic" },
    { "rotate.left", "object-rotate-left-symbolic" },
    { "rotate.right", "object-rotate-right-symbolic" },
    { "shuffle", "media-playlist-shuffle-symbolic" },
    { "textformat.alt", "format-text-rich-symbolic" },
};

static int inkedPixels(NSImage *image) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 32 pixelsHigh: 32
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 128 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor blackColor] set];
    [image drawInRect: NSMakeRect(0, 0, 32, 32) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    int ink = 0;
    for (int y = 0; y < 32; y++)
        for (int x = 0; x < 32; x++)
            if ([rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3] > 0)
                ink++;
    return ink;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSBundle *bundle = [NSBundle bundleForClass: [NSImage class]];
    for (size_t i = 0; i < sizeof(kSymbols) / sizeof(kSymbols[0]); i++) {
        NSString *svgName = [NSString stringWithUTF8String: kSymbols[i].svg];
        NSString *path = [bundle pathForResource: svgName ofType: @"svg" inDirectory: @"SystemSymbols"];
        CHECK(path != nil, "%s: no bundled SystemSymbols/%s.svg", kSymbols[i].symbol, kSymbols[i].svg);
        if (path != nil) {
            NSData *data = [NSData dataWithContentsOfFile: path];
            NSString *text = [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
            CHECK([text rangeOfString: @"<svg"].location != NSNotFound, "%s: %s.svg is not an SVG document",
                  kSymbols[i].symbol, kSymbols[i].svg);
        }
        NSImage *image = [NSImage imageWithSystemSymbolName: [NSString stringWithUTF8String: kSymbols[i].symbol]
                                   accessibilityDescription: nil];
        CHECK(image != nil, "%s: no image", kSymbols[i].symbol);
        if (image != nil) {
            CHECK([image isTemplate], "%s: not a template image", kSymbols[i].symbol);
            CHECK(inkedPixels(image) > 0, "%s: renders no ink", kSymbols[i].symbol);
        }
    }
    [pool drain];
    printf("system symbol adwaita resources: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
