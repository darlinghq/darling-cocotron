// Copyright (C) 2026 Lubos Dolezel
//
// A borderless window with a shadow gets the window system's edge line: one pixel along its outer edge, grey 185 in
// the light appearance and 19 in the dark one (read from screen images of menus and of a borderless window with a
// shadow on macOS 10.14.4 over white, black-box), with the corners of a menu window rounded. A borderless window
// without a shadow gets none, and so does one with a shadow that is not opaque and has no outline of its own. The
// line is drawn by the platform window into the window's backing when it flushes, on X11 and Wayland alike (QUIRK-
// tagged in -[NSWindow _drawShadowEdgeIntoContext:size:scale:], test_quirk_window_shadow_edge), so the test shows the
// windows and reads back the backing they flushed. Menu windows take the appearance of their menu. Needs a window
// server.
#import <AppKit/AppKit.h>
#import "../AppKit/NSMenu.subproj/NSMenuWindow.h"
#import "../AppKit/NSPopUpWindow.h"
#include <stdio.h>
#include <stdlib.h>
#import <AppKit/NSDisplay.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface NSWindow (VDTestBacking)
- (CGContextRef) cgContext;
@end

typedef struct { const uint8_t *data; size_t stride, w, h; } Backing;

// The green channel of a backing pixel; x and y count from a corner, which one does not matter for a window whose
// edges are alike, so y is taken from the top row, and flipY reads from the bottom row instead.
static int grayAt(Backing b, long x, long y, BOOL flipY) {
    if (flipY)
        y = (long) b.h - 1 - y;
    return b.data[y * b.stride + x * 4 + 1];
}

static void show(NSWindow *window) {
    [window orderFront: nil];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.7]];
    [window display];
    [window flushWindow];
}

static BOOL backing(NSWindow *window, Backing *b) {
    CGContextRef c = [window cgContext];

    if (c == NULL || CGBitmapContextGetData(c) == NULL)
        return NO;
    b->data = CGBitmapContextGetData(c);
    b->stride = CGBitmapContextGetBytesPerRow(c);
    b->w = CGBitmapContextGetWidth(c);
    b->h = CGBitmapContextGetHeight(c);
    return YES;
}

// edge < 0: the window has no line, and material is what the edge pixels are.
static void checkWindow(NSWindow *window, int edge, int material, BOOL rounded, const char *what) {
    Backing b;

    show(window);
    if (!backing(window, &b)) {
        failures++;
        printf("FAIL: %s: no backing to read\n", what);
        return;
    }
    for (int flip = 0; flip < 2; flip++) {
        BOOL f = flip;
        int expected = edge >= 0 ? edge : material;
        CHECK(abs(grayAt(b, 0, b.h / 2, f) - expected) <= 3, "%s: left edge %d, expected %d", what, grayAt(b, 0, b.h / 2, f), expected);
        CHECK(abs(grayAt(b, b.w - 1, b.h / 2, f) - expected) <= 3, "%s: right edge %d, expected %d", what, grayAt(b, b.w - 1, b.h / 2, f), expected);
        CHECK(abs(grayAt(b, b.w / 2, 0, f) - expected) <= 3, "%s: edge row %d, expected %d", what, grayAt(b, b.w / 2, 0, f), expected);
        if (edge >= 0) {
            // the line is one pixel wide
            CHECK(abs(grayAt(b, 1, b.h / 2, f) - material) <= 3, "%s: pixel inside the line %d, expected %d", what, grayAt(b, 1, b.h / 2, f), material);
            CHECK(abs(grayAt(b, b.w / 2, 1, f) - material) <= 3, "%s: row inside the line %d, expected %d", what, grayAt(b, b.w / 2, 1, f), material);
        }
        if (rounded) {
            // outside the rounded corner nothing is drawn: not the line, and not the material
            int corner = grayAt(b, 0, 0, f);
            CHECK(abs(corner - edge) > 8 && abs(corner - material) > 8, "%s: corner pixel %d is drawn", what, corner);
            if (edge >= 0) {
                // the line is one pixel wide in the corner too: the steps of a circle of 5 pixels in radius
                static const char *const steps[6] = {"...###", ".##+++", ".#++++", "#+++++", "#+++++", "#+++++"};
                for (int y = 0; y < 6; y++)
                    for (int x = 0; x < 6; x++) {
                        int left = grayAt(b, x, y, f), right = grayAt(b, b.w - 1 - x, y, f);
                        int wanted = steps[y][x] == '#' ? edge : steps[y][x] == '+' ? material : 0;
                        CHECK(abs(left - wanted) <= 3, "%s: corner pixel %d,%d is %d, expected %d", what, x, y, left, wanted);
                        CHECK(abs(right - wanted) <= 3, "%s: right corner pixel %d,%d is %d, expected %d", what, x, y, right, wanted);
                    }
            }
        }
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // DARLING_APPKIT_BACKEND names the backend under test; AppKit falls back to X11 silently when it cannot reach a
        // compositor, which must not pass as the other backend
        const char *wanted = getenv("DARLING_APPKIT_BACKEND");
        NSString *display = NSStringFromClass([[NSDisplay currentDisplay] class]);
        printf("display %s\n", [display UTF8String]);
        if (wanted != NULL && [display rangeOfString: [NSString stringWithUTF8String: wanted] options: NSCaseInsensitiveSearch].location == NSNotFound) {
            printf("SKIP: the display is %s, not %s\n", [display UTF8String], wanted);
            return 0;
        }
        for (int dark = 0; dark < 2; dark++) {
            NSAppearance *appearance = dark ? [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua] : nil;
            int edge = dark ? 19 : 185, material = dark ? 55 : 246;
            NSMenu *menu = [[NSMenu alloc] initWithTitle: @"T"];

            [menu setAutoenablesItems: NO];
            [menu addItemWithTitle: @"First" action: @selector(self) keyEquivalent: @""];
            [menu addItemWithTitle: @"Second" action: @selector(self) keyEquivalent: @""];
            [menu setAppearance: appearance];

            NSMenuWindow *window = [[NSMenuWindow alloc] initWithMenu: menu];
            [window setReleasedWhenClosed: NO];
            checkWindow(window, edge, material, YES, dark ? "menu, dark" : "menu, light");

            NSPopUpWindow *popup = [[NSPopUpWindow alloc] initWithFrame: NSMakeRect(300, 300, 120, 60)];
            [popup setReleasedWhenClosed: NO];
            [popup setMenu: menu];
            checkWindow(popup, edge, material, YES, dark ? "pop-up, dark" : "pop-up, light");

            // a plain borderless window with a shadow has the line, square; the appearance is the window's own
            NSWindow *plain = [[NSWindow alloc] initWithContentRect: NSMakeRect(500, 300, 120, 80)
                                                          styleMask: NSWindowStyleMaskBorderless
                                                            backing: NSBackingStoreBuffered
                                                              defer: NO];
            [plain setReleasedWhenClosed: NO];
            [plain setBackgroundColor: [NSColor colorWithSRGBRed: material / 255.0 green: material / 255.0 blue: material / 255.0 alpha: 1]];
            [plain setAppearance: appearance];
            [plain setHasShadow: YES];
            checkWindow(plain, edge, material, NO, dark ? "borderless with shadow, dark" : "borderless with shadow, light");

            // without a shadow it has none
            [plain setHasShadow: NO];
            [plain setFrameOrigin: NSMakePoint(700, 300)];
            [plain setContentSize: NSMakeSize(121, 80)];
            checkWindow(plain, -1, material, NO, dark ? "borderless without shadow, dark" : "borderless without shadow, light");

            // a window that is not opaque and has a shadow follows the alpha of its content, as a splash screen or HUD
            // with an irregular shape does on macOS (a clear window with a filled circle shows no rectangular edge), so
            // no line is drawn around a rectangle that is not its outline
            NSWindow *clear = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 500, 120, 80)
                                                          styleMask: NSWindowStyleMaskBorderless
                                                            backing: NSBackingStoreBuffered
                                                              defer: NO];
            [clear setReleasedWhenClosed: NO];
            [clear setOpaque: NO];
            [clear setBackgroundColor: [NSColor clearColor]];
            [clear setAppearance: appearance];
            [clear setHasShadow: YES];
            show(clear);
            Backing cb;
            if (backing(clear, &cb)) {
                int e = grayAt(cb, 0, cb.h / 2, NO), t = grayAt(cb, cb.w / 2, 0, NO);
                CHECK(abs(e - edge) > 8 && abs(t - edge) > 8, "clear shadowed window, %s: edge pixels %d and %d look like the line", dark ? "dark" : "light", e, t);
            } else {
                failures++;
                printf("FAIL: clear shadowed window: no backing to read\n");
            }
            [window close]; [popup close]; [plain close]; [clear close];
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
