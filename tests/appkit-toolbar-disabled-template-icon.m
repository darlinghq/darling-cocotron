// A disabled toolbar item's template image (every system symbol is one) is drawn lighter than an enabled
// one's. A non-template image keeps its hue and fades toward the background.
//
// Build: clang -framework AppKit -fno-objc-arc appkit-toolbar-disabled-template-icon.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface NSToolbarItem (PrivateDrawing)
- (void) drawInRect: (NSRect) bounds highlighted: (BOOL) highlighted;
@end

static NSImage *squareImage(NSColor *fill) {
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(32, 32)] autorelease];
    [image lockFocus];
    [fill set];
    NSRectFill(NSMakeRect(0, 0, 32, 32));
    [image unlockFocus];
    return image;
}

// Draws the items side by side into one context, 60 points each, as item views do on a white background.
static NSBitmapImageRep *draw(NSArray *items, BOOL highlighted) {
    NSInteger width = 60 * [items count];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: width
                                                                     pixelsHigh: 60
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSCalibratedRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor whiteColor] set];
    NSRectFill(NSMakeRect(0, 0, width, 60));
    for (NSUInteger i = 0; i < [items count]; i++)
        [[items objectAtIndex: i] drawInRect: NSMakeRect(60 * i, 0, 60, 60) highlighted: highlighted];
    [[NSGraphicsContext currentContext] flushGraphics];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

// The pixel in the middle of the item's image.
static NSColor *centre(NSToolbarItem *item, BOOL enabled, BOOL highlighted) {
    [item setEnabled: enabled];
    return [draw(@[ item ], highlighted) colorAtX: 30 y: 30];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (![NSToolbarItem instancesRespondToSelector: @selector(drawInRect:highlighted:)]) {
            printf("SKIP: -[NSToolbarItem drawInRect:highlighted:] is private to Darling\n");
            return 0;
        }
        [NSApp setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];

        NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: @"template"] autorelease];
        NSImage *glyph = squareImage([NSColor blackColor]);
        [glyph setTemplate: YES];
        [item setImage: glyph];

        CGFloat enabled = [centre(item, YES, NO) redComponent];
        CGFloat disabled = [centre(item, NO, NO) redComponent];
        printf("template: enabled %.2f disabled %.2f\n", enabled, disabled);
        expect(enabled < 0.4, "enabled template image is visible");
        expect(disabled > enabled + 0.3, "disabled template image is clearly lighter");
        expect(disabled < 0.95, "disabled template image is still drawn");
        CGFloat pressed = [centre(item, YES, YES) redComponent];
        expect(pressed > enabled + 0.2 && pressed < 0.95, "highlighted template image is visible and lighter");

        NSToolbarItem *coloured = [[[NSToolbarItem alloc] initWithItemIdentifier: @"coloured"] autorelease];
        [coloured setImage: squareImage([NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1])];
        NSColor *on = centre(coloured, YES, NO);
        NSColor *off = centre(coloured, NO, NO);
        printf("coloured: enabled %.2f %.2f %.2f disabled %.2f %.2f %.2f\n", [on redComponent], [on greenComponent],
               [on blueComponent], [off redComponent], [off greenComponent], [off blueComponent]);
        expect([on redComponent] > 0.5 && [on greenComponent] < 0.2, "enabled coloured image keeps its colour");
        expect([off redComponent] + [off greenComponent] + [off blueComponent] >
                       [on redComponent] + [on greenComponent] + [on blueComponent] + 0.2,
               "disabled coloured image is lighter");
        expect([off redComponent] > [off greenComponent] + 0.3 &&
                       fabs([off greenComponent] - [off blueComponent]) < 0.1,
               "disabled coloured image keeps its hue");
        [coloured setEnabled: NO];
        [item setEnabled: YES];
        NSColor *second = [draw(@[ coloured, item ], NO) colorAtX: 90 y: 30];
        expect([second redComponent] < 0.4, "an item drawn after a disabled one is not clipped away");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
