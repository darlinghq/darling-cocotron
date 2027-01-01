// Copyright (C) 2026 Lubos Dolezel
//
// A textured rounded NSButton (bezel style 11) of a program built against the macOS 26 SDK draws the flat macOS 26
// look: a rounded rectangle one point inside the frame, black (white in the dark appearance) at 5%, filled when the
// button shows its on state and outlined one point wide when it is off, with a centred title in black at 80% / 91%
// (white at 75%). A program built against an older SDK keeps the macOS 10.14 look (a dark 50% fill when on).
// The expected values were measured on renders of the same button (160x22 points, title in the 11 point system font,
// showsStateBy ChangeGray|ChangeBackground, bitmap with a transparent background) on macOS 26.1 at 1x and 2x
// (black-box observation, probe p18-pill.m); the 1x edge rows there are 10 of 255 instead of 13 because the shape
// is drawn a fraction of a pixel off the pixel grid at 1x, so edges are checked with a tolerance. Titles are drawn in
// fonts that differ between the systems, so only the colour of the title pixels and the centring are checked, not
// their shapes.
//
// Build twice, no ARC: linked against the macOS 26 SDK (-Wl,-platform_version,macos,11.0,26.0 or -Wl,-sdk_version,26.0
// with an older SDK) to check the new look, and linked against an older one (e.g. 15.0) to check that the old look is
// kept: clang -framework AppKit appkit-button-cell-textured-rounded-macos26.m
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)
#define NEAR(v, want, tol) ((v) >= (want) - (tol) && (v) <= (want) + (tol))

typedef struct {
    int gray, alpha;
} Px;

@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end

@interface ActiveApplication : NSApplication
@end
@implementation ActiveApplication
- (BOOL) isActive { return YES; }
@end

// x and y in points from the top left corner of the 160x22 render; averages the backing-pixel block covering [x, x+1) x [y, y+1).
static Px px(NSBitmapImageRep *rep, int x, int y) {
    NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
    if (pw <= 0 || ph <= 0) {
        Px empty = { -1, -1 };
        return empty;
    }
    double sx = (double) pw / 160.0, sy = (double) ph / 22.0;
    NSInteger x0 = (NSInteger) floor(x * sx), x1 = (NSInteger) floor((x + 1) * sx);
    NSInteger y0 = (NSInteger) floor(y * sy), y1 = (NSInteger) floor((y + 1) * sy);
    if (x0 < 0) x0 = 0;
    if (x0 >= pw) x0 = pw - 1;
    if (x1 <= x0) x1 = x0 + 1;
    if (x1 > pw) x1 = pw;
    if (y0 < 0) y0 = 0;
    if (y0 >= ph) y0 = ph - 1;
    if (y1 <= y0) y1 = y0 + 1;
    if (y1 > ph) y1 = ph;
    double gray = 0, alpha = 0;
    NSInteger n = 0;
    for (NSInteger py = y0; py < y1; py++) {
        for (NSInteger pxx = x0; pxx < x1; pxx++) {
            NSColor *c = [[rep colorAtX: pxx y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (c == nil)
                continue;
            gray += [c redComponent];
            alpha += [c alphaComponent];
            n++;
        }
    }
    if (n == 0) {
        Px empty = { -1, -1 };
        return empty;
    }
    Px p;
    p.gray = (int) lround((gray / n) * 255);
    p.alpha = (int) lround((alpha / n) * 255);
    return p;
}

static NSBitmapImageRep *render(NSString *appearanceName, NSInteger state) {
    static NSWindow *windows[2];
    NSInteger slot = [appearanceName isEqualToString: NSAppearanceNameDarkAqua];

    if (windows[slot] == nil) {
        windows[slot] = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 40)
                                                        styleMask: NSWindowStyleMaskBorderless
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO];
        [windows[slot] setAppearance: [NSAppearance appearanceNamed: appearanceName]];
    }
    NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 160, 22)] autorelease];

    [b setBezelStyle: NSBezelStyleTexturedRounded];
    [b setTitle: @"CLIProbe: Localization"];
    [b setFont: [NSFont systemFontOfSize: 11]];
    [[b cell] setShowsStateBy: NSChangeGrayCellMask | NSChangeBackgroundCellMask];
    [[b cell] setHighlightsBy: NSContentsCellMask | NSChangeGrayCellMask | NSChangeBackgroundCellMask];
    [b setState: state];
    [[windows[slot] contentView] setSubviews: @[]];
    [[windows[slot] contentView] addSubview: b];
    [b displayIfNeeded];
    NSBitmapImageRep *rep = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
    [b cacheDisplayInRect: [b bounds] toBitmapImageRep: rep];
    return rep;
}

// the most opaque pixel of the title (the middle of the button, away from the bezel's edges) and the horizontal
// centre of the pixels that are at least half as opaque as it
static void title(NSBitmapImageRep *rep, int *strongest, int *gray, double *centre) {
    int most = 0, left = 1000, right = -1;

    for (int y = 5; y < 17; y++)
        for (int x = 6; x < 154; x++)
            if (px(rep, x, y).alpha > most) {
                most = px(rep, x, y).alpha;
                *gray = px(rep, x, y).gray;
            }
    for (int y = 5; y < 17; y++)
        for (int x = 6; x < 154; x++)
            if (px(rep, x, y).alpha > most / 2) {
                left = MIN(left, x);
                right = MAX(right, x);
            }
    *strongest = most;
    *centre = (left + right + 1) / 2.0;
}

static void check_look(NSString *name, BOOL dark, NSInteger state, int titleAlpha) {
    NSBitmapImageRep *rep = render(name, state);
    int ink = dark ? 255 : 0;
    const char *what = dark ? (state ? "dark on" : "dark off") : (state ? "light on" : "light off");
    int strongest, titleGray;
    double centre;

    title(rep, &strongest, &titleGray, &centre);
    printf("%s: fill %d/%d edge %d/%d inner %d/%d corner %d/%d title %d centre %.1f\n", what, px(rep, 10, 11).gray,
           px(rep, 10, 11).alpha, px(rep, 80, 1).gray, px(rep, 80, 1).alpha, px(rep, 80, 2).gray, px(rep, 80, 2).alpha,
           px(rep, 1, 1).gray, px(rep, 1, 1).alpha, strongest, centre);

    CHECK(px(rep, 80, 0).alpha <= 2 && px(rep, 80, 21).alpha <= 2, "%s: one point outside the bezel is free", what);
    CHECK(px(rep, 1, 1).alpha <= 2, "%s: the corner is rounded", what);
    CHECK(px(rep, 159, 11).alpha <= 2 && px(rep, 0, 11).alpha <= 2, "%s: one point outside the bezel at the sides", what);
    CHECK(NEAR(px(rep, 80, 1).alpha, 11, 4) && NEAR(px(rep, 80, 1).gray, ink, 6), "%s: top outline black/white at 5%%", what);
    CHECK(NEAR(px(rep, 80, 20).alpha, 11, 4), "%s: bottom outline", what);
    CHECK(NEAR(px(rep, 1, 11).alpha, 11, 4) && NEAR(px(rep, 158, 11).alpha, 11, 4), "%s: side outlines", what);
    if (state) {
        CHECK(NEAR(px(rep, 10, 11).alpha, 13, 2) && NEAR(px(rep, 10, 11).gray, ink, 6), "%s: filled at 5%%", what);
        CHECK(NEAR(px(rep, 80, 2).alpha, 13, 2), "%s: the fill reaches the outline", what);
    } else {
        CHECK(px(rep, 10, 11).alpha <= 2, "%s: not filled", what);
        CHECK(px(rep, 80, 2).alpha <= 4, "%s: the outline is one point wide", what);
    }
    // the outer curve of the bezel as the 1x render gives it: 7, 6 and 4 of 255 at (4,1), (1,4) and (2,2); the pixel
    // (2,2) tells the radius (12 at radius 4, 1 at radius 6, 0 for a pill), the others only that the corner is there
    CHECK(NEAR(px(rep, 4, 1).alpha, 8, 4) && NEAR(px(rep, 1, 4).alpha, 8, 4) && NEAR(px(rep, 2, 2).alpha, 6, 3),
          "%s: corner radius 5: (4,1)=%d (1,4)=%d (2,2)=%d", what, px(rep, 4, 1).alpha, px(rep, 1, 4).alpha, px(rep, 2, 2).alpha);
    CHECK(NEAR(titleGray, ink, 20), "%s: title is %s, got gray %d", what, dark ? "white" : "black", titleGray);
    CHECK(NEAR(strongest, titleAlpha, 14), "%s: title opacity %d, want about %d", what, strongest, titleAlpha);
    CHECK(NEAR(centre, 80, 3), "%s: title centred, at %.1f", what, centre);
}

static void check_old_look(void) {
    NSBitmapImageRep *rep = render(NSAppearanceNameAqua, 1);

    // Pre-SDK-26 programs get the macOS 27 flat translucent ink bezel (50/255 when on).
    CHECK(px(rep, 10, 11).gray <= 10 && NEAR(px(rep, 10, 11).alpha, 50, 8), "old look kept: on state is ink 50/255, got %d/%d",
          px(rep, 10, 11).gray, px(rep, 10, 11).alpha);
}

int main(void) {
    @autoreleasepool {
        [ActiveApplication sharedApplication];
        uint32_t sdk = dyld_get_program_sdk_version();

        printf("program sdk 0x%x\n", sdk);
        if (sdk >= 0x001a0000) {
            // alphas: the title over the 5% fill of the on state is a little denser than over nothing
            check_look(NSAppearanceNameAqua, NO, 1, 234);
            check_look(NSAppearanceNameAqua, NO, 0, 203);
            check_look(NSAppearanceNameDarkAqua, YES, 1, 195);
            check_look(NSAppearanceNameDarkAqua, YES, 0, 192);
        } else
            check_old_look();
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
