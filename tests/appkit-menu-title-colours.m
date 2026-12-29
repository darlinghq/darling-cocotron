// Copyright (C) 2026 Lubos Dolezel
//
// The colours of menu item titles that carry attributes, and of titles in a menu or pop-up button with a font of its
// own. Documented for -[NSMenuItem attributedTitle]: text without a colour is black, white in the selected row and grey
// when the item is disabled; coloured text keeps its colour when it is selected. Renders Darling's menu views into a
// bitmap and runs only where those classes exist.
#import <AppKit/AppKit.h>
#import <objc/message.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL: "); printf(__VA_ARGS__); printf("\n"); } } while (0)

enum { PLAIN, UNCOLOURED, RED, DISABLED, ITEMS };

typedef struct { BOOL dark, white, red, grey; } Ink;

static NSAttributedString *title(NSString *text, NSColor *colour) {
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithObject: [NSFont boldSystemFontOfSize: 13]
                                                                forKey: NSFontAttributeName];
    if (colour != nil)
        [a setObject: colour forKey: NSForegroundColorAttributeName];
    return [[NSAttributedString alloc] initWithString: text attributes: a];
}

static NSMenu *makeMenu(void) {
    NSMenu *m = [[NSMenu alloc] initWithTitle: @"M"];
    [m setAutoenablesItems: NO];
    for (int i = 0; i < ITEMS; i++)
        [m addItemWithTitle: @"HHHHHHHH" action: @selector(self) keyEquivalent: @""];
    [[m itemAtIndex: UNCOLOURED] setAttributedTitle: title(@"HHHHHHHH", nil)];
    [[m itemAtIndex: RED] setAttributedTitle: title(@"HHHHHHHH", [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1])];
    [[m itemAtIndex: DISABLED] setAttributedTitle: title(@"HHHHHHHH", nil)];
    [[m itemAtIndex: DISABLED] setEnabled: NO];
    return m;
}

// What the title of one row is drawn in: the four rows share the view's height evenly, apart from its padding.
static Ink inkOfRow(NSBitmapImageRep *rep, int row) {
    Ink ink = { NO, NO, NO, NO };
    NSInteger H = [rep pixelsHigh], W = [rep pixelsWide];
    double scale = H / [rep size].height, padding = 4 * scale, height = (H - 2 * padding) / ITEMS;

    for (NSInteger y = padding + row * height + 2 * scale; y < padding + (row + 1) * height - 2 * scale; y++)
        for (NSInteger x = 24 * scale; x < W - 4 * scale; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            CGFloat r, g, b, a;
            [c getRed: &r green: &g blue: &b alpha: &a];
            if (r < 0.3 && g < 0.3 && b < 0.3) ink.dark = YES;
            if (r > 0.97 && g > 0.97 && b > 0.97) ink.white = YES;
            if (r > 0.8 && g < 0.3 && b < 0.3) ink.red = YES;
            if (r > 0.6 && r < 0.85 && fabs(r - g) < 0.05 && fabs(r - b) < 0.05) ink.grey = YES;
        }
    return ink;
}

static NSBitmapImageRep *render(NSView *v) {
    NSRect b = [v bounds];
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
    [v cacheDisplayInRect: b toBitmapImageRep: rep];
    return rep;
}

static void testView(const char *name, NSView *(*make)(int selected)) {
    NSBitmapImageRep *none = render(make(-1));
    CHECK(inkOfRow(none, PLAIN).dark, "%s: plain title is not dark", name);
    CHECK(inkOfRow(none, UNCOLOURED).dark, "%s: title without a colour is not dark", name);
    CHECK(inkOfRow(none, RED).red, "%s: red title is not red", name);
    Ink disabled = inkOfRow(none, DISABLED);
    CHECK(disabled.grey && !disabled.dark, "%s: disabled title is not grey", name);

    for (int row = PLAIN; row <= UNCOLOURED; row++) {
        Ink ink = inkOfRow(render(make(row)), row);
        CHECK(ink.white && !ink.dark, "%s: selected row %d: white %d, dark %d", name, row, ink.white, ink.dark);
    }
    Ink red = inkOfRow(render(make(RED)), RED);
    CHECK(red.red && !red.white, "%s: selected red title: red %d, white %d", name, red.red, red.white);
}

static NSView *submenuView(int selected) {
    NSMenu *m = makeMenu();
    [m setFont: [NSFont systemFontOfSize: 13]];
    NSView *v = [[NSClassFromString(@"NSSubmenuView") alloc] performSelector: @selector(initWithMenu:) withObject: m];
    ((void (*)(id, SEL, NSUInteger))objc_msgSend)(v, @selector(setSelectedItemIndex:), selected < 0 ? NSNotFound : selected);
    return v;
}

static NSView *popUpView(int selected) {
    NSView *v = [[NSClassFromString(@"NSPopUpView") alloc] initWithFrame: NSMakeRect(0, 0, 200, 20)];
    [v setMenu: makeMenu()];
    ((void (*)(id, SEL, id))objc_msgSend)(v, @selector(setFont:), [NSFont systemFontOfSize: 13]);
    NSSize size = ((NSSize (*)(id, SEL, id))objc_msgSend)(v, @selector(sizeForMenuItems:), [[v menu] itemArray]);
    [v setFrameSize: size];
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(v, @selector(selectItemAtIndex:), selected);
    return v;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (NSClassFromString(@"NSSubmenuView") == Nil || NSClassFromString(@"NSPopUpView") == Nil) {
            printf("SKIP: not Darling's AppKit\n");
            return 77;
        }
        testView("menu", submenuView);
        testView("pop-up menu", popUpView);
        if (failures) { printf("FAILED (%d)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
