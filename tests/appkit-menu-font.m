// Copyright (C) 2026 Lubos Dolezel
//
// The font of a menu (-[NSMenu setFont:]) is the font its items are drawn in, and the rows are 5 points taller than
// its size. Measured on macOS 10.14.4 through -[NSMenu size] (black-box, tier 2): a one item menu is 10 + 19 = 29
// points high with the default font (14 points) and 10 + 18 = 28 with menuFontOfSize:13. The row height of other
// sizes follows the same rule (size plus 5, as the pop-up button's menu does). The drawing part renders Darling's
// NSSubmenuView and runs only where that class exists.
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

static NSMenu *oneItem(void) {
    NSMenu *m = [[NSMenu alloc] init];
    [m setAutoenablesItems: NO];
    [m addItemWithTitle: @"Plain" action: @selector(self) keyEquivalent: @""];
    return m;
}

static void testSizes(void) {
    NSMenu *m = oneItem();
    CHECK(NEAR(menuSize(m).height, 29, 0.5), "default: height %.1f, expected 29", menuSize(m).height);
    [m setFont: [NSFont menuFontOfSize: 13]];
    CHECK(NEAR(menuSize(m).height, 28, 0.5), "13 point font: height %.1f, expected 28", menuSize(m).height);
    [m setFont: [NSFont menuFontOfSize: 14]];
    CHECK(NEAR(menuSize(m).height, 29, 0.5), "14 point font: height %.1f, expected 29", menuSize(m).height);
    CGFloat w14 = menuSize(m).width;
    [m setFont: [NSFont menuFontOfSize: 24]];
    CHECK(NEAR(menuSize(m).height, 10 + 29, 0.5), "24 point font: height %.1f, expected 39", menuSize(m).height);
    CHECK(menuSize(m).width > w14 + 10, "24 point font: width %.1f not larger than %.1f", menuSize(m).width, w14);
    [m setFont: nil];
    CHECK(NEAR(menuSize(m).height, 29, 0.5), "font reset: height %.1f, expected 29", menuSize(m).height);

    // A key equivalent and a submenu follow the font as well.
    NSMenu *k = [[NSMenu alloc] init];
    [k addItemWithTitle: @"Plain" action: @selector(self) keyEquivalent: @"n"];
    CGFloat kw = menuSize(k).width;
    [k setFont: [NSFont menuFontOfSize: 24]];
    CHECK(menuSize(k).width > kw + 10, "key equivalent width does not follow the font: %.1f vs %.1f", menuSize(k).width, kw);
}

static void testDrawing(void) {
    if (NSClassFromString(@"NSSubmenuView") == Nil) { printf("SKIP drawing: no NSSubmenuView (not Darling's AppKit)\n"); return; }
    Px bg = { 246, 246, 246, 255 };
    NSSize size;
    NSMenu *m = oneItem();
    NSBitmapImageRep *rep = render(m, NSNotFound, &size);
    NSInteger f0, l0, f1, l1;
    CHECK(inkRows(rep, 20, (NSInteger)size.width - 4, 4, 23, bg, &f0, &l0), "no text with the default font");
    CHECK(NEAR(size.height, 27, 0.5), "default window height %.1f, expected 27", size.height);

    [m setFont: [NSFont menuFontOfSize: 24]];
    rep = render(m, NSNotFound, &size);
    CHECK(NEAR(size.height, 37, 0.5), "24 point window height %.1f, expected 37", size.height);
    CHECK(inkRows(rep, 20, (NSInteger)size.width - 4, 4, 33, bg, &f1, &l1), "no text with the 24 point font");
    CHECK((l1 - f1) > (l0 - f0) + 4, "24 point text is %ld rows high, the default %ld", (long)(l1 - f1), (long)(l0 - f0));
    CHECK(f1 >= 4 && l1 <= 33, "24 point text rows %ld..%ld leave its row 4..33", (long)f1, (long)l1);

    // The selected row has the height of the font's row, over the full width.
    rep = render(m, 0, &size);
    int first = -1, last = -1;
    for (int y = 0; y < (int)size.height; y++)
        if (isClose(px(rep, 3, y), 0, 86, 217, 6)) { if (first < 0) first = y; last = y; }
    CHECK(first == 4 && last == 4 + 29 - 1, "highlight rows %d..%d, expected 4..32", first, last);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testSizes();
        testDrawing();
        if (failures) { printf("FAILED (%d)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
