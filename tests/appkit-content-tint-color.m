// contentTintColor is the colour a template image is drawn in. NSImageView (macOS 10.14) documents it as the
// tint of the template image; a borderless NSButton applies it to its template image. A control without a tint colour keeps
// the colours of the system (black at 50 % opacity in a borderless button and in an image view), a plain image
// keeps its own colours, and a disabled button draws the tinted image at half strength. The image is a red
// 10 x 10 square in a 16 x 16 image; the tint is blue.
// Built without ARC: clang -framework AppKit appkit-content-tint-color.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

typedef struct {
    CGFloat r, g, b, a;
} Pixel;

static NSImage *redSquare(BOOL isTemplate) {
    NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
    [image lockFocus];
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(3, 3, 10, 10));
    [image unlockFocus];
    [image setTemplate: isTemplate];
    return [image autorelease];
}

// The colour at the middle of the view, unpremultiplied; the bitmap is in pixels, the view in points.
static Pixel middleColour(NSView *view) {
    NSRect bounds = [view bounds];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: bounds];
    [view cacheDisplayInRect: bounds toBitmapImageRep: rep];
    NSInteger x = (NSInteger) (NSMidX(bounds) * [rep pixelsWide] / NSWidth(bounds));
    NSInteger y = (NSInteger) (NSMidY(bounds) * [rep pixelsHigh] / NSHeight(bounds));
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    Pixel p = {[c redComponent], [c greenComponent], [c blueComponent], [c alphaComponent]};
    return p;
}

static NSColor *blue(void) {
    return [NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1];
}

static NSButton *borderlessButton(NSView *content, NSImage *image) {
    NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(10, 60, 40, 25)] autorelease];
    [b setButtonType: NSMomentaryPushInButton];
    [b setBordered: NO];
    [b setImage: image];
    [b setImagePosition: NSImageOnly];
    [content addSubview: b];
    return b;
}

static NSImageView *imageView(NSView *content, NSImage *image) {
    NSImageView *v = [[[NSImageView alloc] initWithFrame: NSMakeRect(10, 100, 30, 30)] autorelease];
    [v setImage: image];
    [content addSubview: v];
    return v;
}

static BOOL isBlue(Pixel p, CGFloat alpha) {
    return p.b > 0.8 && p.r < 0.2 && p.g < 0.2 && fabs(p.a - alpha) < 0.1;
}

static void testButton(NSView *content) {
    NSButton *b = borderlessButton(content, redSquare(YES));
    Pixel p = middleColour(b);
    EXPECT(p.r < 0.1 && p.b < 0.1 && fabs(p.a - 0.5) < 0.1); // default: black at half opacity
    EXPECT([b contentTintColor] == nil);

    [b display];
    EXPECT(![b needsDisplay]);
    [b setContentTintColor: blue()];
    EXPECT([b needsDisplay]); // the colour changes the drawing, so the button asks to be drawn again
    EXPECT(isBlue(middleColour(b), 1.0));
    [b setEnabled: NO];
    EXPECT(isBlue(middleColour(b), 0.5));
    [b setEnabled: YES];
    // Only a borderless button applies the tint (macOS 10.14.4 and 26.7.3 draw a bordered one without it).
    [b setBordered: YES];
    [b setBezelStyle: NSBezelStyleRounded];
    EXPECT(!isBlue(middleColour(b), 1.0));
    [b setBordered: NO];
    [b setContentTintColor: nil];
    p = middleColour(b);
    EXPECT(p.r < 0.1 && p.b < 0.1 && fabs(p.a - 0.5) < 0.1);
    [b removeFromSuperview];

    b = borderlessButton(content, redSquare(NO));
    [b setContentTintColor: blue()];
    p = middleColour(b);
    EXPECT(p.r > 0.9 && p.b < 0.1 && p.a > 0.9); // a plain image keeps its colours
    [b removeFromSuperview];
}

static void testImageView(NSView *content) {
    NSImageView *v = imageView(content, redSquare(YES));
    Pixel p = middleColour(v);
    EXPECT(p.r < 0.1 && p.b < 0.1 && fabs(p.a - 0.5) < 0.1);
    EXPECT([v contentTintColor] == nil);

    [v display];
    EXPECT(![v needsDisplay]);
    [v setContentTintColor: blue()];
    EXPECT([v needsDisplay]);
    EXPECT(isBlue(middleColour(v), 1.0));
    [v setContentTintColor: nil];
    p = middleColour(v);
    EXPECT(p.r < 0.1 && p.b < 0.1 && fabs(p.a - 0.5) < 0.1);
    [v removeFromSuperview];

    v = imageView(content, redSquare(NO));
    [v setContentTintColor: blue()];
    p = middleColour(v);
    EXPECT(p.r > 0.9 && p.b < 0.1 && p.a > 0.9);
    [v removeFromSuperview];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if ([NSApp respondsToSelector: @selector(setAppearance:)])
            [NSApp setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO] autorelease];
        [window makeKeyAndOrderFront: nil];
        testButton([window contentView]);
        testImageView([window contentView]);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
