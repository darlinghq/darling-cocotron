// Copyright (C) 2026 Lubos Dolezel
//
// Menus drawn in the dark appearance. Measured on macOS 10.14.4 (black-box, tier 2, through window images of
// popped-up menus read back in sRGB, run with the application's appearance set to DarkAqua; probe:
// vd-upstream/mac-probes/menu-look/menuprobe-dark.m): the menu's background is the opaque grey 55, the separator
// two rows of grey 90, the selected row the same blue as in the light appearance (0,86,217), the item text white at
// 84.7%; the menu's window, corners and rows have the same geometry. The menu bar is not part of the menu: it follows
// its window or the system, not the application (appkit-menu-bar-dark.m).
// Menus take the appearance set on the menu, else on the nearest supermenu that has one, else the application's.
// The drawing part renders Darling's NSSubmenuView and NSPopUpView and runs only where they exist.
#import <AppKit/AppKit.h>
#import <objc/message.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL: "); printf(__VA_ARGS__); printf("\n"); } } while (0)
#define NEAR(a, b, tol) (fabs((double)(a) - (double)(b)) <= (tol))

typedef struct { int r, g, b, a; } Px;
static Px px(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    CGFloat r, g, bl, a;
    [c getRed: &r green: &g blue: &bl alpha: &a];
    Px p = { (int)lround(r * 255), (int)lround(g * 255), (int)lround(bl * 255), (int)lround(a * 255) };
    return p;
}
static BOOL isClose(Px p, int r, int g, int b, int tol) {
    return abs(p.r - r) <= tol && abs(p.g - g) <= tol && abs(p.b - b) <= tol;
}
static NSSize menuSize(NSMenu *m) {
    return ((NSSize (*)(id, SEL))objc_msgSend)(m, @selector(size));
}
static NSBitmapImageRep *render(NSMenu *m, NSInteger selected, NSSize *outSize) {
    Class cls = NSClassFromString(@"NSSubmenuView");
    NSView *v = [[cls alloc] performSelector: @selector(initWithMenu:) withObject: m];
    ((void (*)(id, SEL, NSUInteger))objc_msgSend)(v, @selector(setSelectedItemIndex:), (NSUInteger)selected);
    NSRect b = [v bounds];
    *outSize = b.size;
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
    [v cacheDisplayInRect: b toBitmapImageRep: rep];
    return rep;
}
// The rows of ink (pixels away from the background) within x0..x1 and the first and last of them.
static BOOL inkRows(NSBitmapImageRep *rep, NSInteger x0, NSInteger x1, NSInteger y0, NSInteger y1, Px bg, NSInteger *first, NSInteger *last) {
    *first = -1; *last = -1;
    for (NSInteger y = y0; y < y1; y++)
        for (NSInteger x = x0; x < x1; x++) {
            Px p = px(rep, x, y);
            if (abs(p.r - bg.r) > 40 || abs(p.g - bg.g) > 40 || abs(p.b - bg.b) > 40) {
                if (*first < 0) *first = y;
                *last = y;
                break;
            }
        }
    return *first >= 0;
}

static NSMenu *makeMenu(void) {
    NSMenu *m = [[NSMenu alloc] init];
    [m setAutoenablesItems: NO];
    [m addItemWithTitle: @"Plain" action: @selector(self) keyEquivalent: @""];
    [m addItemWithTitle: @"Second" action: @selector(self) keyEquivalent: @"n"];
    NSMenuItem *d = [m addItemWithTitle: @"Disabled" action: @selector(self) keyEquivalent: @""];
    [d setEnabled: NO];
    [m addItem: [NSMenuItem separatorItem]];
    [m addItemWithTitle: @"Last" action: @selector(self) keyEquivalent: @""];
    return m;
}

static NSAppearance *dark(void) { return [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]; }

// Rows of the window: 4 padding, three 19 point rows (4..60), the separator (61..72, its line in rows 66, 67).
static void checkDark(NSBitmapImageRep *rep, NSSize size, const char *what) {
    NSInteger W = (NSInteger)size.width;
    CHECK(isClose(px(rep, 3, 12), 55, 55, 55, 2), "%s: background is %d %d %d, expected 55", what, px(rep, 3, 12).r, px(rep, 3, 12).g, px(rep, 3, 12).b);
    CHECK(isClose(px(rep, 0, 40), 55, 55, 55, 3), "%s: the left edge is %d, no frame line expected", what, px(rep, 0, 40).r);
    CHECK(px(rep, 0, 0).a < 30 && px(rep, W - 1, 0).a < 30, "%s: corners are not transparent", what);
    int sepRows = 0, sepFirst = -1;
    for (int y = 60; y < 80; y++)
        if (isClose(px(rep, W / 2, y), 90, 90, 90, 5)) { sepRows++; if (sepFirst < 0) sepFirst = y; }
    CHECK(sepRows == 2 && sepFirst == 66, "%s: separator: %d rows of grey 90 from %d, expected 2 from 66", what, sepRows, sepFirst);
    // Text is light on the dark ground; the disabled item is dimmer than the enabled ones.
    int maxEnabled = 0, maxDisabled = 0;
    for (int y = 5; y < 23; y++)
        for (int x = 20; x < 80; x++)
            if (px(rep, x, y).r > maxEnabled) maxEnabled = px(rep, x, y).r;
    for (int y = 42; y < 60; y++)
        for (int x = 20; x < 80; x++)
            if (px(rep, x, y).r > maxDisabled) maxDisabled = px(rep, x, y).r;
    CHECK(maxEnabled > 190, "%s: enabled text is at most %d, expected light (about 224)", what, maxEnabled);
    CHECK(maxDisabled < maxEnabled - 40, "%s: disabled text %d is not dimmer than %d", what, maxDisabled, maxEnabled);
}

static void testSubmenuView(void) {
    NSSize size;
    NSMenu *m = makeMenu();
    NSBitmapImageRep *rep = render(m, NSNotFound, &size);
    CHECK(isClose(px(rep, 3, 12), 246, 246, 246, 2), "light menu: background is %d, expected 246", px(rep, 3, 12).r);

    [m setAppearance: dark()];
    rep = render(m, NSNotFound, &size);
    checkDark(rep, size, "menu appearance");
    rep = render(m, 1, &size);
    int first = -1, last = -1;
    for (int y = 0; y < (int)size.height; y++)
        if (isClose(px(rep, 3, y), 0, 86, 217, 6)) { if (first < 0) first = y; last = y; }
    CHECK(first == 23 && last == 41, "dark highlight rows %d..%d, expected 23..41 (blue as in the light appearance)", first, last);
    CHECK(isClose(px(rep, 3, 30), 0, 86, 217, 6), "dark highlight is %d %d %d, expected 0 86 217", px(rep, 3, 30).r, px(rep, 3, 30).g, px(rep, 3, 30).b);
    CHECK(isClose(px(rep, 3, 12), 55, 55, 55, 2), "an unselected row next to the highlight is %d", px(rep, 3, 12).r);
    // The selected text stays white.
    BOOL white = NO;
    for (int y = 25; y < 40 && !white; y++)
        for (int x = 20; x < 100 && !white; x++)
            if (px(rep, x, y).r > 235 && px(rep, x, y).g > 235) white = YES;
    CHECK(white, "no white text in the highlighted dark row");

    // Back to the light look when the appearance is cleared.
    [m setAppearance: nil];
    rep = render(m, NSNotFound, &size);
    CHECK(isClose(px(rep, 3, 12), 246, 246, 246, 2), "cleared appearance: background is %d, expected 246", px(rep, 3, 12).r);

    // The application's appearance applies to a menu that has none.
    [NSApp setAppearance: dark()];
    rep = render(m, NSNotFound, &size);
    checkDark(rep, size, "application appearance");
    // A menu's own appearance wins over the application's.
    [m setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    rep = render(m, NSNotFound, &size);
    CHECK(isClose(px(rep, 3, 12), 246, 246, 246, 2), "own light appearance under a dark application: background is %d, expected 246", px(rep, 3, 12).r);
    [m setAppearance: nil];
    [NSApp setAppearance: nil];

    // A submenu without an appearance of its own takes its supermenu's.
    NSMenu *parent = [[NSMenu alloc] init];
    NSMenuItem *it = [parent addItemWithTitle: @"Sub" action: nil keyEquivalent: @""];
    NSMenu *sub = makeMenu();
    [it setSubmenu: sub];
    [parent setAppearance: dark()];
    rep = render(sub, NSNotFound, &size);
    checkDark(rep, size, "submenu of a dark menu");
}

static void testPopUp(void) {
    Class cls = NSClassFromString(@"NSPopUpView");
    if (cls == Nil) { printf("SKIP pop-up view\n"); return; }
    NSMenu *m = [[NSMenu alloc] init];
    for (int i = 0; i < 4; i++)
        [m addItemWithTitle: [NSString stringWithFormat: @"Choice %d", i] action: @selector(self) keyEquivalent: @""];
    [m setAppearance: dark()];
    NSView *v = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 120, 80)];
    [v setMenu: m];
    ((void (*)(id, SEL, id))objc_msgSend)(v, @selector(setFont:), [NSFont systemFontOfSize: 13]);
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(v, @selector(selectItemAtIndex:), 1);
    NSSize sz = ((NSSize (*)(id, SEL))objc_msgSend)(v, @selector(sizeForContents));
    [v setFrameSize: NSMakeSize(120, sz.height)];
    NSRect b = [v bounds];
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
    [v cacheDisplayInRect: b toBitmapImageRep: rep];
    CHECK(isClose(px(rep, 3, 12), 55, 55, 55, 2), "dark pop-up: background is %d %d %d, expected 55", px(rep, 3, 12).r, px(rep, 3, 12).g, px(rep, 3, 12).b);
    CHECK(isClose(px(rep, 100, 30), 0, 86, 217, 6), "dark pop-up: the selected row is %d %d %d, expected 0 86 217", px(rep, 100, 30).r, px(rep, 100, 30).g, px(rep, 100, 30).b);
    int maxText = 0;
    for (int y = 5; y < 20; y++)
        for (int x = 20; x < 100; x++)
            if (px(rep, x, y).r > maxText) maxText = px(rep, x, y).r;
    CHECK(maxText > 190, "dark pop-up: text is at most %d, expected light", maxText);
}

// A menu bar that is in no window does not take the appearance of the application.
static void testBar(void) {
    Class cls = NSClassFromString(@"NSMainMenuView");
    if (cls == Nil) { printf("SKIP menu bar view\n"); return; }
    [NSApp setAppearance: dark()];
    NSView *v = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)];
    NSAppearance *a = [v effectiveAppearance];
    CHECK([[a name] isEqualToString: NSAppearanceNameAqua], "the menu bar's appearance is %s under a dark application", [[a name] UTF8String]);
    [NSApp setAppearance: nil];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (NSClassFromString(@"NSSubmenuView") == Nil) { printf("SKIP: no NSSubmenuView (not Darling's AppKit)\n"); return 0; }
        testSubmenuView();
        testPopUp();
        testBar();
        if (failures) { printf("FAILED (%d)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
