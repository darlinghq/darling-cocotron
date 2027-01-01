// Copyright (C) 2027 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The menu strip inside a window follows the appearance of the window, and the menu bar along the top of the screen the
// interface style of the system. Measured on macOS 10.14.4 (black-box, tier 2, from screen images in sRGB): the bar is the
// grey 34 on all its rows in dark mode, with titles in opaque white and a selected title over its full height in the same
// blue as in light mode; an application's own appearance does not change the bar. The light bar is (251,252,251).
// Changing the appearance of a window tells its views and has them drawn again, except those with an appearance of their
// own, which is documented for -[NSView viewDidChangeEffectiveAppearance].
// Needs Darling's AppKit (the classes of the bar are not public); prints SKIP where there is none.
#import <AppKit/AppKit.h>
#import <objc/message.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

typedef struct { int r, g, b; } Px;

static Px px(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    CGFloat r, g, b, a;
    [[[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]] getRed: &r green: &g blue: &b alpha: &a];
    return (Px) {(int) lround(r * 255), (int) lround(g * 255), (int) lround(b * 255)};
}

static BOOL isPx(Px p, int r, int g, int b) {
    return abs(p.r - r) <= 1 && abs(p.g - g) <= 1 && abs(p.b - b) <= 1;
}

static BOOL isNamed(NSAppearance *appearance, NSAppearanceName name) {
    return [[appearance name] isEqualToString: name];
}

@interface Watcher : NSView {
  @public
    int told;
}
@end
@implementation Watcher
- (void) viewDidChangeEffectiveAppearance {
    told++;
}
@end

static NSMenu *barMenu(void) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    for (NSString *title in @[ @"HHHH", @"HHHH", @"Edit" ]) {
        NSMenuItem *item = [menu addItemWithTitle: title action: NULL keyEquivalent: @""];
        [item setSubmenu: [[[NSMenu alloc] initWithTitle: title] autorelease]];
    }
    return menu;
}

static NSBitmapImageRep *render(NSView *view) {
    NSRect b = [view bounds];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: (NSInteger) NSWidth(b)
        pixelsHigh: (NSInteger) NSHeight(b) bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
        colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    [view cacheDisplayInRect: b toBitmapImageRep: rep];
    return rep;
}

// The bar's own colour on every row, and the lightest and the darkest pixel of the titles.
static void checkBar(NSView *bar, BOOL dark, const char *what) {
    NSBitmapImageRep *rep = render(bar);
    NSInteger height = [rep pixelsHigh];
    int low = 255, high = 0;

    for (NSInteger y = 0; y < height; y++) {
        Px p = px(rep, 2, y);
        CHECK(dark ? isPx(p, 34, 34, 34) : isPx(p, 251, 252, 251), "%s: row %d is %d,%d,%d", what, (int) y, p.r, p.g, p.b);
        for (NSInteger x = 12; x < 150; x++) {
            p = px(rep, x, y);
            low = MIN(low, p.g);
            high = MAX(high, p.g);
        }
    }
    if (dark)
        CHECK(high >= 250, "%s: the titles are at most %d, not white", what, high);
    else
        CHECK(low <= 90, "%s: the titles are at least %d, not dark", what, low);
}

static void checkSelected(NSView *bar, const char *what) {
    ((void (*)(id, SEL, NSUInteger)) objc_msgSend)(bar, @selector(setSelectedItemIndex:), 1);
    NSBitmapImageRep *rep = render(bar);
    NSUInteger blue = 0;
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
        if (isPx(px(rep, x, 0), 0, 86, 217) && isPx(px(rep, x, [rep pixelsHigh] - 1), 0, 86, 217))
            blue++;
    CHECK(blue > 30, "%s: the selected title is blue over the full height in %d columns", what, (int) blue);
    ((void (*)(id, SEL, NSUInteger)) objc_msgSend)(bar, @selector(setSelectedItemIndex:), NSNotFound);
}

static void setInterfaceStyle(NSString *style) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *arguments = [[[defaults volatileDomainForName: NSArgumentDomain] mutableCopy] autorelease];
    if (arguments == nil)
        arguments = [NSMutableDictionary dictionary];
    [arguments setObject: style forKey: @"AppleInterfaceStyle"];
    [defaults removeVolatileDomainForName: NSArgumentDomain];
    [defaults setVolatileDomain: arguments forName: NSArgumentDomain];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class barClass = NSClassFromString(@"NSMainMenuView"), barWindowClass = NSClassFromString(@"NSMenuBarWindow");
        if (barClass == Nil || barWindowClass == Nil) {
            printf("SKIP: not Darling's AppKit\n");
            return 0;
        }
        NSAppearance *aqua = [NSAppearance appearanceNamed: NSAppearanceNameAqua];
        NSAppearance *darkAqua = [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua];
        NSMenu *menu = barMenu();
        setInterfaceStyle(@"Light");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSView *strip = ((id (*)(id, SEL, NSRect, id)) objc_msgSend)([barClass alloc], @selector(initWithFrame:menu:),
                                                                     NSMakeRect(0, 100, 400, 22), menu);
        NSView *frameView = [[window contentView] superview];
        [frameView addSubview: strip];
        Watcher *follows = [[Watcher alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        Watcher *own = [[Watcher alloc] initWithFrame: NSMakeRect(20, 0, 10, 10)];
        [own setAppearance: aqua];
        [[window contentView] addSubview: follows];
        [[window contentView] addSubview: own];
        follows->told = own->told = 0;

        // The strip follows its window.
        [NSApp setAppearance: aqua];
        checkBar(strip, NO, "light strip");
        checkSelected(strip, "light strip");
        follows->told = own->told = 0;
        [window orderFront: nil];
        [window displayIfNeeded];
        [window setAppearance: darkAqua];
        CHECK([strip needsDisplay], "the strip is not drawn again");
        CHECK(follows->told == 1 && own->told == 0, "told: %d, with an appearance of its own: %d", follows->told, own->told);
        CHECK(isNamed([strip effectiveAppearance], NSAppearanceNameDarkAqua), "the strip of a dark window is not dark");
        checkBar(strip, YES, "dark strip");
        checkSelected(strip, "dark strip");
        [window setAppearance: darkAqua];
        CHECK(follows->told == 1, "told of no change");
        [window setAppearance: nil];
        CHECK(follows->told == 2, "not told of the change back");
        checkBar(strip, NO, "light strip again");
        [window displayIfNeeded];
        [NSApp setAppearance: darkAqua];
        CHECK([strip needsDisplay], "the strip is not drawn again for the application's appearance");
        CHECK(follows->told == 3 && own->told == 0, "told of the application's: %d, %d", follows->told, own->told);
        checkBar(strip, YES, "strip of a dark application");

        // test_quirk: the bar of the screen follows the system and not the application.
        NSWindow *barWindow = ((id (*)(id, SEL, id, id)) objc_msgSend)([barWindowClass alloc],
                                                                       @selector(initWithMenu:applicationName:), menu, @"HHHH");
        NSView *bar = [[[barWindow contentView] subviews] firstObject];
        CHECK([bar isKindOfClass: barClass], "no bar in the bar's window");
        checkBar(bar, NO, "bar of a dark application in light mode");
        [NSApp setAppearance: aqua];
        setInterfaceStyle(@"Dark");
        checkBar(bar, YES, "bar of a light application in dark mode");
        checkSelected(bar, "dark bar");

        // Titles that do not fit: the mark at the right end stands on the bar's colour.
        [window setAppearance: darkAqua];
        [strip setFrameSize: NSMakeSize(90, 22)];
        NSBitmapImageRep *rep = render(strip);
        Px p = px(rep, 88, 1);
        CHECK(isPx(p, 34, 34, 34), "behind the overflow mark: %d,%d,%d", p.r, p.g, p.b);
        int high = 0;
        for (NSInteger y = 0; y < 22; y++)
            for (NSInteger x = 76; x < 90; x++)
                high = MAX(high, px(rep, x, y).g);
        CHECK(high > 120, "the overflow mark is at most %d on the dark bar", high);
        printf(failures ? "FAILED (%d)\n" : "PASS\n", failures);
    }
    return failures != 0;
}
