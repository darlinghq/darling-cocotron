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

    // terminal and apple.terminal are drawn with Adwaita's utilities-terminal-symbolic, which fills the bitmap: a frame
    // with a prompt chevron and a cursor bar inside.
    NSBitmapImageRep *terminal = render(@"terminal");
    CHECK(terminal != nil);
    if (terminal != nil) {
        CHECK(inkAround(terminal, 16, 2));     // top of the frame
        CHECK(inkAround(terminal, 2, 16));     // left side of the frame
        CHECK(inkAround(terminal, 10, 16));    // the chevron
        CHECK(inkAround(terminal, 17, 20));    // the cursor bar
        CHECK(clearAround(terminal, 16, 8));
        CHECK(clearAround(terminal, 23, 14));
        CHECK(sameBitmap(terminal, render(@"apple.terminal")));
    }

    // Darling's own drawings of names an application asks for (not Apple's artwork, not an observation of it).
    // The checks pin where the 32 x 32 bitmap has ink and where it has none (the drawing is inset by three pixels).

    NSBitmapImageRep *compass = render(@"safari");
    CHECK(compass != nil);
    if (compass != nil) {
        CHECK(inkAround(compass, 16, 16));
        CHECK(inkAround(compass, 16, 4));
        CHECK(clearAround(compass, 8, 16));
        CHECK(clearAround(compass, 2, 2));
    }

    NSBitmapImageRep *columns = render(@"building.columns");
    CHECK(columns != nil);
    if (columns != nil) {
        CHECK(inkAround(columns, 16, 5));
        CHECK(inkAround(columns, 8, 16));
        CHECK(inkAround(columns, 16, 25));
        CHECK(inkAround(columns, 19, 16));
        CHECK(inkAround(columns, 24, 16));
        CHECK(clearAround(columns, 10, 18));   // between the first two columns
        CHECK(clearAround(columns, 16, 7));    // inside the pediment
    }

    NSBitmapImageRep *laptop = render(@"macbook.and.vision.pro");
    CHECK(laptop != nil);
    if (laptop != nil) {
        CHECK(inkAround(laptop, 16, 6));
        CHECK(inkAround(laptop, 10, 22));
        CHECK(inkAround(laptop, 24, 26));
        CHECK(clearAround(laptop, 16, 12));
        CHECK(clearAround(laptop, 8, 26));
        CHECK(clearAround(laptop, 2, 2));
    }

    // Names Darling draws itself for an application that asks for them (not Apple's artwork). Each row lists the
    // points where the 32 x 32 bitmap has ink, then the points where it has none (the drawing is inset by three
    // pixels); coordinates are (x, y) from the top left.
    static const struct {
        const char *name;
        int inkCount, clearCount;
        int points[11][2];
    } shapes[] = {
        { "inset.filled.righthalf.rectangle", 2, 1, { {24, 16}, {4, 16}, {10, 16} } },
        { "inset.filled.bottomhalf.rectangle", 2, 1, { {16, 23}, {16, 4}, {16, 9} } },
        { "inset.filled.bottomthird.square", 2, 1, { {16, 24}, {16, 4}, {16, 12} } },
        { "rectangle.topthird.inset.filled", 2, 1, { {16, 8}, {16, 28}, {16, 22} } },
        { "inset.filled.lefthalf.topright.bottomright.rectangle", 3, 2, { {9, 16}, {23, 16}, {4, 16}, {23, 9}, {23, 23} } },
        { "rectangle", 2, 2, { {16, 8}, {4, 16}, {16, 16}, {16, 3} } },
        { "rectangle.grid.1x2", 2, 2, { {16, 16}, {16, 8}, {16, 12}, {16, 3} } },
        { "tabbar.top.rectangle", 3, 1, { {16, 13}, {11, 10}, {16, 24}, {16, 20} } },
        { "square.dashed", 4, 1, { {4, 16}, {28, 16}, {16, 4}, {16, 28}, {16, 16} } },
        { "square.grid.3x3", 4, 2, { {12, 16}, {20, 16}, {16, 12}, {16, 20}, {7, 7}, {16, 16} } },
        { "square.stack.3d.down.right", 3, 3, { {28, 20}, {8, 4}, {4, 10}, {6, 26}, {20, 18}, {28, 4} } },
        { "doc.on.doc", 3, 3, { {28, 20}, {8, 4}, {4, 10}, {6, 26}, {20, 18}, {28, 4} } },
        { "plus.square.on.square", 3, 2, { {28, 20}, {20, 16}, {17, 20}, {13, 15}, {6, 26} } },
        { "rectangle.on.rectangle.slash", 2, 2, { {16, 16}, {4, 10}, {22, 26}, {6, 12} } },
        { "document", 2, 1, { {16, 4}, {7, 16}, {16, 16} } },
        { "text.document", 3, 2, { {16, 10}, {16, 16}, {16, 21}, {16, 24}, {3, 16} } },
        { "document.on.clipboard", 3, 2, { {16, 4}, {7, 16}, {24, 16}, {16, 16}, {3, 16} } },
        { "italic", 3, 2, { {16, 15}, {12, 26}, {20, 6}, {8, 15}, {8, 3} } },
        { "underline", 4, 2, { {9, 10}, {22, 10}, {16, 21}, {16, 27}, {16, 10}, {16, 24} } },
        { "textformat.size.larger", 4, 2, { {21, 5}, {14, 26}, {8, 15}, {21, 19}, {5, 5}, {13, 6} } },
        { "textformat.size.smaller", 3, 2, { {11, 5}, {24, 16}, {4, 26}, {25, 5}, {16, 6} } },
        { "text.alignleft", 3, 2, { {25, 7}, {10, 13}, {25, 19}, {26, 13}, {26, 25} } },
        { "align.horizontal.left", 3, 1, { {20, 10}, {14, 21}, {3, 16}, {26, 21} } },
        { "number", 4, 2, { {12, 5}, {20, 27}, {5, 20}, {26, 12}, {16, 16}, {5, 5} } },
        { "arrow.left.arrow.right", 4, 2, { {16, 11}, {16, 21}, {26, 8}, {6, 24}, {16, 16}, {26, 26} } },
        { "arrow.up.arrow.down", 4, 2, { {11, 16}, {21, 16}, {8, 6}, {24, 26}, {16, 16}, {26, 6} } },
        { "arrow.turn.down.right", 3, 2, { {5, 12}, {16, 21}, {24, 19}, {16, 8}, {26, 6} } },
        { "arrow.turn.right.down", 3, 2, { {10, 6}, {21, 16}, {18, 24}, {10, 16}, {5, 26} } },
        { "arrow.turn.down.left", 3, 2, { {26, 12}, {16, 21}, {8, 19}, {16, 8}, {5, 6} } },
        { "arrow.up.circle", 4, 2, { {4, 16}, {28, 16}, {16, 16}, {13, 12}, {10, 10}, {4, 4} } },
        { "arrow.down.circle", 4, 2, { {4, 16}, {28, 16}, {16, 16}, {13, 20}, {10, 10}, {4, 4} } },
        { "arrow.down.to.line", 3, 3, { {16, 10}, {12, 17}, {16, 27}, {6, 6}, {28, 17}, {26, 12} } },
        { "folder.fill", 2, 1, { {16, 20}, {16, 16}, {26, 5} } },
        { "folder.badge.plus", 3, 2, { {16, 17}, {13, 19}, {4, 18}, {24, 19}, {26, 5} } },
        { "xmark.circle.fill", 3, 2, { {16, 9}, {6, 16}, {26, 16}, {16, 16}, {4, 4} } },
        { "clock", 4, 2, { {16, 11}, {19, 17}, {4, 16}, {28, 16}, {10, 16}, {22, 10} } },
        { "lock.open", 4, 2, { {16, 28}, {7, 22}, {11, 12}, {16, 4}, {23, 10}, {16, 10} } },
        { "target", 3, 2, { {4, 16}, {9, 16}, {16, 16}, {6, 12}, {4, 4} } },
        { "location", 4, 2, { {16, 11}, {22, 16}, {16, 21}, {10, 16}, {6, 26}, {26, 26} } },
        { "applewatch", 6, 2, { {16, 8}, {9, 16}, {12, 5}, {20, 5}, {12, 27}, {20, 27}, {16, 5}, {16, 16} } },
        { "laptopcomputer", 2, 2, { {16, 5}, {16, 22}, {16, 14}, {6, 26} } },
        { "checkmark.square", 3, 2, { {4, 16}, {13, 19}, {18, 16}, {24, 24}, {16, 8} } },
        { "checkmark.diamond", 3, 2, { {16, 4}, {28, 16}, {18, 16}, {6, 6}, {26, 26} } },
        { "checkmark.seal", 3, 2, { {4, 16}, {28, 16}, {18, 16}, {4, 4}, {22, 22} } },
        { "xmark.diamond", 3, 2, { {16, 4}, {16, 16}, {12, 12}, {6, 6}, {26, 26} } },
        { "xmark.seal", 3, 2, { {4, 16}, {16, 16}, {12, 12}, {4, 4}, {16, 8} } },
        { "macwindow", 3, 2, { {16, 10}, {3, 20}, {16, 28}, {16, 20}, {8, 6} } },
        { "tray", 4, 3, { {16, 26}, {3, 22}, {16, 20}, {16, 7}, {16, 12}, {8, 22}, {4, 4} } },
        { "archivebox", 5, 3, { {16, 5}, {16, 18}, {16, 26}, {16, 13}, {5, 22}, {16, 9}, {16, 22}, {16, 30} } },
        { "shippingbox", 5, 3, { {16, 16}, {16, 26}, {8, 8}, {10, 13}, {16, 22}, {10, 20}, {22, 20}, {4, 4} } },
        { "bolt", 2, 5, { {16, 16}, {14, 25}, {4, 4}, {28, 28}, {5, 24}, {11, 8}, {22, 24} } },
        { "creditcard", 3, 3, { {16, 13}, {4, 16}, {8, 21}, {22, 19}, {16, 3}, {16, 17} } },
        { "chart.bar", 5, 3, { {16, 17}, {8, 21}, {24, 20}, {16, 27}, {16, 10}, {8, 8}, {24, 8}, {8, 14} } },
        { "camera.viewfinder", 6, 3, { {3, 3}, {28, 28}, {28, 3}, {3, 28}, {20, 16}, {16, 11}, {16, 16}, {16, 5}, {8, 16} } },
        { "playpause", 3, 4, { {7, 16}, {20, 16}, {27, 16}, {24, 3}, {3, 3}, {11, 26}, {11, 5} } },
        { "appearance", 3, 4, { {24, 16}, {3, 16}, {16, 3}, {8, 16}, {28, 28}, {25, 2}, {13, 7} } },
        { "appstore", 4, 5, { {3, 16}, {16, 3}, {15, 11}, {16, 18}, {7, 16}, {22, 10}, {16, 22}, {1, 1}, {7, 6} } },
        { "appstore.app.fill", 4, 3, { {5, 16}, {15, 16}, {16, 22}, {16, 4}, {16, 9}, {1, 1}, {29, 2} } },
        { "arrow.down.left.and.arrow.up.right", 4, 7, { {16, 16}, {24, 5}, {5, 26}, {22, 10}, {5, 5}, {27, 27}, {8, 16}, {24, 22}, {18, 8}, {8, 17}, {29, 2} } },
        { "arrow.right.and.smalltarget", 4, 6, { {8, 16}, {24, 16}, {21, 10}, {16, 16}, {16, 6}, {16, 26}, {24, 26}, {4, 8}, {16, 11}, {28, 23} } },
        { "bolt.horizontal", 3, 6, { {16, 15}, {8, 17}, {20, 14}, {4, 4}, {28, 28}, {8, 10}, {24, 22}, {13, 7}, {28, 17} } },
        { "bubbles.and.sparkles", 6, 5, { {10, 2}, {3, 12}, {10, 22}, {25, 7}, {25, 19}, {7, 26}, {10, 12}, {14, 28}, {26, 2}, {22, 2}, {15, 6} } },
        { "car", 4, 7, { {16, 7}, {3, 17}, {10, 24}, {22, 24}, {16, 12}, {4, 6}, {16, 28}, {16, 17}, {8, 4}, {13, 11}, {8, 5} } },
        { "character.textbox", 4, 3, { {16, 5}, {11, 19}, {20, 12}, {20, 18}, {6, 12}, {23, 9}, {4, 2} } },
        { "doc.text.magnifyingglass", 4, 6, { {3, 12}, {8, 9}, {8, 14}, {26, 18}, {10, 20}, {24, 5}, {8, 29}, {24, 4}, {6, 6}, {12, 6} } },
        { "document.viewfinder.fill", 4, 6, { {3, 3}, {28, 28}, {16, 16}, {16, 12}, {16, 4}, {4, 16}, {8, 8}, {27, 16}, {25, 25}, {6, 6} } },
        { "filemenu.and.selection", 5, 5, { {16, 3}, {3, 16}, {16, 9}, {16, 13}, {16, 20}, {16, 16}, {24, 13}, {24, 16}, {1, 1}, {7, 6} } },
        { "finder", 4, 5, { {3, 16}, {10, 14}, {21, 14}, {16, 23}, {16, 14}, {16, 8}, {16, 19}, {1, 1}, {7, 6} } },
        { "memorychip", 4, 6, { {8, 16}, {12, 4}, {3, 12}, {26, 18}, {16, 16}, {16, 12}, {23, 4}, {4, 4}, {11, 11}, {9, 2} } },
        { "metal", 4, 6, { {4, 16}, {10, 15}, {16, 14}, {16, 3}, {14, 22}, {16, 22}, {2, 2}, {16, 9}, {18, 8}, {7, 2} } },
        { "paintbrush.pointed", 4, 7, { {14, 18}, {24, 6}, {8, 24}, {28, 3}, {4, 4}, {28, 28}, {8, 8}, {24, 24}, {26, 16}, {3, 23}, {19, 21} } },
        { "radar", 3, 3, { {3, 16}, {16, 28}, {22, 10}, {6, 16}, {15, 25}, {28, 28} } },
        { "slider.horizontal.below.square.fill.and.square", 4, 5, { {8, 10}, {28, 10}, {10, 22}, {16, 22}, {24, 10}, {22, 10}, {16, 28}, {16, 26}, {25, 12} } },
        { "square.resize", 4, 5, { {16, 16}, {3, 16}, {20, 12}, {10, 20}, {8, 8}, {24, 24}, {7, 6}, {12, 12}, {24, 7} } },
        { "switch.2", 4, 6, { {3, 8}, {24, 8}, {6, 24}, {16, 13}, {10, 8}, {18, 24}, {16, 10}, {30, 30}, {7, 7}, {17, 6} } },
    };
    for (size_t i = 0; i < sizeof(shapes) / sizeof(shapes[0]); i++) {
        NSBitmapImageRep *rep = render([NSString stringWithUTF8String: shapes[i].name]);
        if (rep == nil) {
            fprintf(stderr, "FAIL %s: no image\n", shapes[i].name);
            failures++;
            continue;
        }
        for (int p = 0; p < shapes[i].inkCount + shapes[i].clearCount; p++) {
            BOOL inked = p < shapes[i].inkCount;
            int x = shapes[i].points[p][0], y = shapes[i].points[p][1];
            if (inked ? !inkAround(rep, x, y) : !clearAround(rep, x, y)) {
                fprintf(stderr, "FAIL %s: expected %s at (%d, %d)\n", shapes[i].name, inked ? "ink" : "no ink", x, y);
                failures++;
            }
        }
    }
    CHECK(sameBitmap(render(@"doc.on.doc"), render(@"document.on.document")));
    CHECK(sameBitmap(render(@"plus.square.on.square"), render(@"plus.rectangle.on.rectangle")));
    CHECK(!sameBitmap(render(@"arrow.up.circle"), render(@"arrow.up.circle.dotted")));
    CHECK(!sameBitmap(render(@"arrow.down.circle"), render(@"arrow.down.circle.dotted")));
    CHECK(!sameBitmap(render(@"folder.fill"), render(@"folder")));
    CHECK(!sameBitmap(render(@"appstore.app.fill"), render(@"appstore")));

    // Each name below is drawn with the same glyph as the existing name listed beside it. macwindow.badge.plus has
    // none to compare with and is only checked to give an image.
    static const char *const variants[][2] = {
        { "chevron.backward", "chevron.left" }, { "chevron.forward", "chevron.right" },
        { "sidebar.leading", "sidebar.left" }, { "sidebar.trailing", "sidebar.right" },
        { "uiwindow.split.2x1", "rectangle.split.3x1" },
        { "arrow.uturn.backward", "arrow.counterclockwise" }, { "bold", "bold.italic.underline" },
        { "list.dash", "list" }, { "pause.fill", "pause" }, { "play.fill", "play" }, { "stop.fill", "stop" },
        { "doc.badge.plus", "doc" }, { "line.3.horizontal.decrease.circle", "line.3.horizontal.decrease" },
        { "macwindow.badge.plus", NULL },
        { "eye", "eyeglasses" }, { "arrow.up.forward.square", "arrow.up.right.square" },
        { "arrow.up.forward.app.fill", "arrow.up.forward.app" }, { "gearshape.2", "gearshape" },
        { "chevron.compact.right", "chevron.right" }, { "arrow.trianglehead.2.clockwise.rotate.90", "arrow.clockwise" },
        { "square.and.arrow.down", "tray.and.arrow.down" }, { "text.book.closed", "book.closed" },
        { "slider.horizontal.below.square.filled.and.square", "slider.horizontal.below.square.fill.and.square" },
    };
    for (size_t i = 0; i < sizeof(variants) / sizeof(variants[0]); i++) {
        NSBitmapImageRep *named = render([NSString stringWithUTF8String: variants[i][0]]);
        CHECK(named != nil);
        if (variants[i][1] != NULL) {
            NSBitmapImageRep *sibling = render([NSString stringWithUTF8String: variants[i][1]]);
            CHECK(sibling != nil);
            CHECK(sameBitmap(named, sibling));
        }
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
