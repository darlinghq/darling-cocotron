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
// CFLAGS: -framework AppKit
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

static BOOL clearAt(NSBitmapImageRep *rep, int x, int y) {
    return [rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3] <= 40;
}

static BOOL sameBitmap(NSBitmapImageRep *a, NSBitmapImageRep *b) {
    return a != nil && b != nil && memcmp([a bitmapData], [b bitmapData], 32 * [a bytesPerRow]) == 0;
}

// Every one of these names has a picture of its own kind, in a circle or with a badge where the name says so.
static const char *const kNames[] = {
    "alarm", "arrow.down", "arrow.left", "arrow.right", "arrow.up", "arrowshape.down", "arrowshape.down.circle",
    "arrowshape.down.circle.fill", "arrowshape.down.fill", "arrowshape.up", "arrowshape.up.circle",
    "arrowshape.up.circle.fill", "arrowshape.up.fill", "at", "at.circle", "at.circle.fill", "backward.fill",
    "bag", "battery.0", "battery.100", "bell", "bell.circle", "bell.circle.fill", "bell.fill", "bell.slash",
    "bell.slash.fill", "bolt.fill", "camera.fill", "cart", "cart.fill", "checkmark.circle.fill",
    "checkmark.square.fill", "cloud", "cloud.fill", "desktopcomputer", "display", "envelope.fill",
    "exclamationmark.circle", "face.smiling", "flag.fill", "flame", "flame.fill", "forward.fill",
    "gamecontroller", "gear.badge", "gift", "gift.fill", "hand.raised", "hand.raised.circle",
    "hand.raised.circle.fill", "hand.raised.fill", "hand.thumbsdown", "hand.thumbsdown.fill", "hand.thumbsup",
    "hand.thumbsup.fill", "heart", "heart.circle", "heart.circle.fill", "house.fill", "ipad", "iphone",
    "keyboard", "leaf", "lightbulb", "location.fill", "map", "map.fill", "mappin", "mic", "mic.circle",
    "mic.circle.fill", "mic.fill", "mic.slash", "mic.slash.fill", "microphone", "microphone.circle",
    "microphone.circle.fill", "microphone.fill", "microphone.slash", "microphone.slash.fill",
    "minus.circle.fill", "moon", "moon.fill", "paperplane", "paperplane.fill", "person", "person.2",
    "person.2.fill", "person.3", "person.3.fill", "person.badge.plus", "person.circle", "person.circle.fill",
    "person.fill", "phone", "phone.circle", "phone.circle.fill", "phone.down", "phone.down.circle",
    "phone.down.circle.fill", "phone.down.fill", "phone.fill", "photo.fill", "photo.stack", "photo.stack.fill",
    "pin.fill", "pin.slash", "plus.circle.fill", "power", "qrcode", "questionmark", "repeat", "repeat.1",
    "scissors", "speaker.slash", "speaker.slash.fill", "speaker.wave.1", "speaker.wave.1.fill",
    "speaker.wave.2", "speaker.wave.2.circle", "speaker.wave.2.circle.fill", "speaker.wave.2.fill",
    "speaker.wave.3", "speaker.wave.3.fill", "sun.max", "sun.max.fill", "trash.slash", "tv", "video",
    "video.circle", "video.circle.fill", "video.fill", "video.slash", "video.slash.fill", "wifi", "wifi.slash",
};

// The second round of names, checked the same way.
static const char *const kMoreNames[] = {
    "accessibility", "accessibility.fill", "airplane", "airplane.arrival", "airplane.circle", "airplane.circle.fill",
    "airplane.departure", "ant", "ant.fill", "antenna.radiowaves.left.and.right.slash", "app", "app.background.dotted",
    "app.badge", "app.badge.checkmark", "app.badge.checkmark.fill", "app.badge.fill", "app.fill", "archivebox.fill",
    "arrow.2.circlepath", "arrow.2.circlepath.circle", "arrow.2.circlepath.circle.fill", "arrow.2.squarepath",
    "arrow.backward", "arrow.backward.circle", "arrow.backward.circle.fill", "arrow.clockwise.circle",
    "arrow.clockwise.circle.fill", "arrow.clockwise.icloud", "arrow.counterclockwise.circle",
    "arrow.counterclockwise.circle.fill", "arrow.down.circle.fill", "arrow.down.right.and.arrow.up.left",
    "arrow.forward", "arrow.forward.circle", "arrow.forward.circle.fill", "arrow.left.and.right", "arrow.left.circle",
    "arrow.left.circle.fill", "arrow.right.circle", "arrow.right.circle.fill", "arrow.triangle.2.circlepath",
    "arrow.triangle.2.circlepath.camera", "arrow.triangle.2.circlepath.camera.fill",
    "arrow.triangle.2.circlepath.circle", "arrow.triangle.2.circlepath.circle.fill",
    "arrow.triangle.2.circlepath.icloud", "arrow.triangle.turn.up.right.circle",
    "arrow.triangle.turn.up.right.circle.fill", "arrow.triangle.turn.up.right.diamond",
    "arrow.triangle.turn.up.right.diamond.fill", "arrow.trianglehead.2.clockwise",
    "arrow.trianglehead.2.clockwise.circle", "arrow.trianglehead.2.clockwise.circle.fill",
    "arrow.trianglehead.2.clockwise.rotate.90.circle", "arrow.trianglehead.2.clockwise.rotate.90.circle.fill",
    "arrow.turn.up.left", "arrow.turn.up.right", "arrow.up.and.down", "arrow.up.arrow.down.circle",
    "arrow.up.arrow.down.circle.fill", "arrow.up.backward.and.arrow.down.forward", "arrow.up.forward",
    "arrow.up.forward.square.fill", "arrow.up.left.and.arrow.down.right", "arrow.up.right.and.arrow.down.left",
    "arrow.uturn.down", "arrow.uturn.forward", "arrow.uturn.left", "arrow.uturn.right", "backward", "backward.circle",
    "backward.circle.fill", "bag", "bag.circle", "bag.circle.fill", "bag.fill", "battery.0percent", "battery.100",
    "battery.100.bolt", "battery.100percent", "battery.100percent.bolt", "battery.25", "battery.25percent",
    "battery.50", "battery.50percent", "battery.75", "battery.75percent", "bell.slash.fill", "bicycle", "bolt",
    "bolt.badge.a", "bolt.badge.a.fill", "bolt.circle", "bolt.circle.fill", "bolt.fill", "bolt.slash",
    "bolt.slash.fill", "book.closed.fill", "bookmark.circle", "bookmark.circle.fill", "bookmark.fill",
    "bookmark.slash", "bookmark.slash.fill", "brain", "briefcase", "briefcase.circle", "briefcase.circle.fill",
    "briefcase.fill", "bubble", "bubble.fill", "bubble.left", "bubble.left.and.text.bubble.right",
    "bubble.left.and.text.bubble.right.fill", "bubble.left.fill", "bubble.right", "bubble.right.fill", "building",
    "building.columns.fill", "bus", "bus.fill", "calendar.badge.checkmark", "calendar.badge.clock",
    "calendar.badge.exclamationmark", "calendar.badge.minus", "calendar.badge.plus", "calendar.circle",
    "calendar.circle.fill", "camera.fill", "character", "character.bubble", "character.bubble.fill",
    "character.cursor.ibeam", "chart.bar.doc.horizontal", "chart.line.downtrend.xyaxis", "chart.line.uptrend.xyaxis",
    "chart.xyaxis.line", "checkmark.bubble", "checkmark.bubble.fill", "checkmark.circle",
    "checkmark.circle.badge.questionmark", "checkmark.circle.badge.xmark", "checkmark.message",
    "checkmark.message.fill", "checkmark.seal.fill", "checkmark.shield", "checkmark.shield.fill",
    "chevron.backward.circle", "chevron.backward.circle.fill", "chevron.compact.down", "chevron.compact.left",
    "chevron.compact.up", "chevron.down.circle", "chevron.down.circle.fill", "chevron.forward.circle",
    "chevron.forward.circle.fill", "chevron.left.circle", "chevron.left.circle.fill",
    "chevron.left.forwardslash.chevron.right", "chevron.left.slash.chevron.right", "chevron.right.circle",
    "chevron.right.circle.fill", "chevron.up.chevron.down", "chevron.up.circle", "chevron.up.circle.fill",
    "circle.grid.3x3", "circle.grid.3x3.fill", "clock.arrow.circlepath",
    "clock.arrow.trianglehead.counterclockwise.rotate.90", "clock.badge.checkmark", "cpu", "crop", "cross",
    "cross.circle", "cross.circle.fill", "cross.fill", "crown", "crown.fill", "doc.badge.ellipsis", "doc.fill",
    "doc.plaintext.fill", "doc.text.fill", "document.fill", "dollarsign", "dollarsign.arrow.circlepath",
    "dollarsign.circle", "dollarsign.circle.fill", "dot.radiowaves.left.and.right", "dot.radiowaves.right", "drop",
    "drop.fill", "ear", "ellipsis.bubble", "ellipsis.bubble.fill", "ellipsis.circle", "ellipsis.circle.fill",
    "ellipsis.message", "ellipsis.message.fill", "envelope.circle", "envelope.circle.fill", "envelope.open.fill",
    "exclamationmark.bubble", "exclamationmark.bubble.fill", "exclamationmark.circle.fill", "exclamationmark.message",
    "exclamationmark.message.fill", "exclamationmark.shield", "exclamationmark.shield.fill", "eye.circle",
    "eye.circle.fill", "eye.fill", "face.smiling.fill", "face.smiling.inverse", "faceid", "figure.american.football",
    "figure.child.and.lock", "figure.martial.arts", "figure.outdoor.cycle", "figure.pool.swim",
    "figure.skiing.downhill", "figure.snowboarding", "figure.strengthtraining.traditional", "figure.table.tennis",
    "film", "film.fill", "fork.knife", "fork.knife.circle", "fork.knife.circle.fill", "forward", "forward.circle",
    "forward.circle.fill", "function", "globe.americas", "globe.americas.fill", "globe.europe.africa",
    "globe.europe.africa.fill", "graduationcap", "graduationcap.fill", "hand.point.up.left", "hand.point.up.left.fill",
    "hand.raised.fill", "hand.raised.slash", "hand.raised.slash.fill", "hand.wave", "hand.wave.fill", "heart.slash",
    "heart.slash.fill", "heart.text.square", "hourglass", "hourglass.bottomhalf.filled", "house.fill", "icloud",
    "icloud.and.arrow.down", "icloud.and.arrow.down.fill", "icloud.and.arrow.up", "icloud.and.arrow.up.fill",
    "icloud.fill", "icloud.slash", "icloud.slash.fill", "infinity", "inset.filled.rectangle.and.person.filled",
    "inset.filled.rectangle.and.person.filled.slash", "ipad.and.arrow.forward", "iphone.and.arrow.forward",
    "iphone.and.arrow.forward.inward", "iphone.and.arrow.forward.outward", "iphone.gen1.and.arrow.left",
    "iphone.radiowaves.left.and.right", "key", "key.circle", "key.circle.fill", "key.slash", "ladybug", "ladybug.fill",
    "laptopcomputer.and.iphone", "lasso", "line.3.horizontal.decrease.circle.fill", "line.horizontal.3", "link.circle",
    "link.circle.fill", "list.bullet.clipboard", "list.bullet.clipboard.fill", "list.number", "location.circle",
    "location.circle.fill", "location.north", "location.north.circle", "location.north.circle.fill",
    "location.north.fill", "location.north.line", "location.north.line.fill", "location.viewfinder",
    "macwindow.on.rectangle", "megaphone", "megaphone.fill", "message", "message.badge", "message.badge.fill",
    "message.badge.filled.fill", "message.circle", "message.circle.fill", "message.fill", "minus.circle", "mug",
    "mug.fill", "music.note", "music.note.circle", "music.note.circle.fill", "nosign", "paintpalette",
    "paintpalette.fill", "pencil.line", "percent", "person.2.badge.plus", "person.2.badge.plus.fill",
    "person.2.crop.square.stack", "person.and.background.dotted", "person.badge.clock", "person.badge.key",
    "person.badge.minus", "person.badge.plus.fill", "person.badge.shield.checkmark",
    "person.crop.circle.badge.checkmark", "person.crop.circle.badge.clock", "person.crop.circle.badge.exclamationmark",
    "person.crop.circle.badge.minus", "person.crop.circle.badge.plus", "person.crop.circle.badge.xmark",
    "person.crop.rectangle", "person.crop.rectangle.fill", "person.crop.rectangle.stack", "person.crop.square",
    "person.crop.square.fill", "person.fill.badge.minus", "person.fill.badge.plus", "person.fill.checkmark",
    "person.fill.questionmark", "person.fill.viewfinder", "person.fill.xmark", "person.slash", "person.slash.fill",
    "person.text.rectangle", "person.text.rectangle.fill", "phone.arrow.down.left", "phone.arrow.down.left.fill",
    "phone.arrow.up.right", "phone.arrow.up.right.fill", "phone.bubble", "phone.bubble.fill", "phone.bubble.left",
    "phone.bubble.left.fill", "photo.badge.plus", "photo.fill", "photo.on.rectangle.fill", "pills", "pills.fill",
    "pin.slash.fill", "pip", "play.circle", "play.circle.fill", "play.square.stack", "plus.circle",
    "plus.forwardslash.minus", "qrcode.viewfinder", "questionmark.bubble", "questionmark.bubble.fill",
    "questionmark.circle.fill", "questionmark.message", "questionmark.message.fill", "quote.opening",
    "rectangle.and.text.magnifyingglass", "rectangle.inset.filled.and.person.filled", "rectangle.on.rectangle",
    "rectangle.on.rectangle.angled", "rectangle.on.rectangle.fill", "rectangle.portrait.and.arrow.forward",
    "rectangle.portrait.and.arrow.forward.fill", "rectangle.portrait.and.arrow.right",
    "rectangle.portrait.and.arrow.right.fill", "rectangle.ratio.16.to.9", "rectangle.ratio.9.to.16", "rectangle.stack",
    "rectangle.stack.fill", "rectangle.stack.person.crop", "rosette", "scanner", "scanner.fill", "seal", "seal.fill",
    "shield", "shield.checkered", "shield.fill", "shield.lefthalf.filled", "shield.pattern.checkered", "shield.slash",
    "shield.slash.fill", "signature", "slider.horizontal.3", "sparkle", "sparkle.fill", "sparkle.magnifyingglass",
    "speaker", "speaker.circle", "speaker.circle.fill", "speaker.fill", "speaker.wave.2", "speaker.wave.2.circle",
    "speaker.wave.2.circle.fill", "speaker.wave.2.fill", "speaker.wave.3", "speaker.wave.3.fill", "square",
    "square.2.layers.3d", "square.2.layers.3d.fill", "square.and.arrow.down.on.square",
    "square.and.arrow.up.on.square", "square.fill", "square.fill.on.square.fill", "square.grid.2x2.fill",
    "square.on.square", "star", "star.circle", "star.circle.fill", "star.fill", "star.leadinghalf.filled",
    "star.slash", "star.slash.fill", "stopwatch", "stopwatch.fill", "storefront", "strikethrough", "tag.fill",
    "text.aligncenter", "text.alignright", "text.bubble", "text.bubble.fill", "text.document.fill",
    "text.magnifyingglass", "text.page.fill", "theatermasks", "theatermasks.fill", "thermometer", "thermometer.medium",
    "ticket", "ticket.fill", "timer", "timer.circle", "timer.circle.fill", "touchid", "tram", "tram.fill",
    "tram.fill.tunnel", "translate", "trash.fill", "tray.and.arrow.up", "tray.and.arrow.up.fill", "trophy",
    "trophy.fill", "umbrella", "umbrella.fill", "video", "video.badge.plus", "video.circle", "video.circle.fill",
    "video.fill", "video.fill.badge.plus", "video.slash.fill", "wand.and.rays", "waveform.badge.exclamationmark",
    "waveform.path.ecg", "wifi.exclamationmark", "xmark.circle", "xmark.square", "xmark.square.fill",
    "info", "arrow.down.left", "arrow.down.right", "arrow.up.left",
};

// The number of pixels with alpha above 100.
static int ink(NSBitmapImageRep *rep) {
    int count = 0;
    for (int y = 0; y < 32; y++)
        for (int x = 0; x < 32; x++)
            if ([rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3] > 100)
                count++;
    return count;
}

// An unsuffixed name is an outline and .fill is filled, so the filled one has more ink.
static void checkStyles(void) {
    static const char *const outlines[] = {
        "star", "bolt", "key", "video", "bookmark", "camera", "house", "photo", "trash", "hand.raised", "bell.slash",
        "heart", "cross", "crown", "shield", "briefcase", "bubble", "drop", "mug", "square", "app", "accessibility",
        "school", "bus",
    };
    static const char *const filled[] = {
        "star.fill", "bolt.fill", "key.fill", "video.fill", "bookmark.fill", "camera.fill", "house.fill",
        "photo.fill", "trash.fill", "hand.raised.fill", "bell.slash.fill", "heart.fill", "cross.fill", "crown.fill",
        "shield.fill", "briefcase.fill", "bubble.fill", "drop.fill", "mug.fill", "square.fill", "app.fill",
        "accessibility.fill", "graduationcap.fill", "bus.fill",
    };
    for (size_t i = 0; i < sizeof(filled) / sizeof(filled[0]); i++) {
        const char *name = strcmp(outlines[i], "school") == 0 ? "graduationcap" : outlines[i];
        NSBitmapImageRep *line = render([NSString stringWithUTF8String: name]);
        NSBitmapImageRep *solid = render([NSString stringWithUTF8String: filled[i]]);
        if (line == nil || solid == nil || ink(solid) <= ink(line)) {
            fprintf(stderr, "FAIL %s is not more solid than %s (%d, %d)\n", filled[i], name,
                    solid ? ink(solid) : -1, line ? ink(line) : -1);
            failures++;
        }
    }
    // The middle of the outline star is clear.
    NSBitmapImageRep *star = render(@"star");
    CHECK(star != nil && clearAround(star, 16, 17));
    CHECK(!sameBitmap(render(@"speaker.wave.2"), render(@"speaker.wave.3")));
    CHECK(!sameBitmap(render(@"speaker"), render(@"speaker.wave.1")));
    CHECK(sameBitmap(render(@"arrow.2.circlepath"), render(@"arrow.trianglehead.2.clockwise.rotate.90")));

    // Batteries lie flat: nothing near the top and bottom, ink towards the left and right.
    for (NSString *name in @[ @"battery.0", @"battery.50", @"battery.100" ]) {
        NSBitmapImageRep *rep = render(name);
        CHECK(rep != nil);
        if (rep != nil) {
            CHECK(clearAround(rep, 16, 2) && clearAround(rep, 16, 29));
        }
    }
    // The camera of video points to the right like that of video.slash: its lens is narrower than the body, so the
    // top right corner of the icon is clear and the top left one inked.
    NSBitmapImageRep *video = render(@"video.fill");
    CHECK(video != nil && !clearAt(video, 8, 10) && clearAround(video, 27, 7));
}

// Points with ink, then points without, in the 32 x 32 bitmap (x, y from the top left).
static void checkRedrawnNames(void) {
    static const struct {
        const char *name;
        int ink[4][2];
        int clear[3][2];
    } shapes[] = {
        // Two chevrons that point right.
        { "chevron.right.2", { {14, 16}, {26, 16}, {10, 12}, {22, 20} }, { {19, 16}, {7, 16}, {16, 5} } },
        // Two arrows that make a ring.
        { "arrow.2.circlepath", { {24, 8}, {6, 23}, {16, 5}, {16, 26} }, { {16, 16}, {28, 14}, {3, 17} } },
        // The letter i in a ring, and cut out of a filled circle.
        { "info.circle", { {16, 9}, {16, 20}, {3, 16}, {16, 2} }, { {9, 16}, {23, 16}, {10, 10} } },
        { "info.circle.fill", { {8, 16}, {24, 16}, {16, 25}, {16, 4} }, { {16, 18}, {16, 16}, {2, 2} } },
        { "info", { {16, 5}, {16, 20}, {12, 27}, {20, 27} }, { {16, 9}, {6, 16}, {26, 16} } },
        // A check mark without a box.
        { "checkmark", { {12, 22}, {22, 11}, {6, 18}, {24, 8} }, { {16, 3}, {3, 9}, {16, 29} } },
        // Diagonal arrows: the head at one corner, the shaft to the opposite one.
        { "arrow.up.right", { {15, 9}, {23, 18}, {9, 22}, {17, 15} }, { {10, 14}, {16, 25}, {6, 6} } },
        { "arrow.up.left", { {16, 9}, {8, 18}, {22, 22}, {14, 15} }, { {21, 14}, {15, 25}, {26, 6} } },
        { "arrow.down.right", { {15, 22}, {23, 13}, {9, 9}, {17, 16} }, { {10, 17}, {16, 6}, {6, 25} } },
        { "arrow.down.left", { {16, 22}, {8, 13}, {22, 9}, {14, 16} }, { {21, 17}, {15, 6}, {26, 25} } },
        // A slanted key.
        { "key", { {20, 5}, {12, 23}, {25, 9}, {18, 19} }, { {8, 8}, {24, 24}, {20, 9} } },
        // A single note: nothing where the second one of a pair would be.
        { "music.note", { {16, 4}, {12, 24}, {23, 11}, {16, 16} }, { {8, 8}, {6, 16}, {26, 24} } },
        // An arrow towards the top left in a ring.
        { "arrow.up.left.circle", { {12, 17}, {19, 19}, {17, 12}, {2, 16} }, { {22, 11}, {11, 22}, {23, 16} } },
        // A curve from a point at the top left to one at the bottom right.
        { "point.topleft.down.curvedto.point.bottomright.up", { {7, 6}, {25, 25}, {16, 16}, {8, 13} },
          { {25, 6}, {6, 25}, {16, 6} } },
        // Two speaker cabinets with a gap between them.
        { "hifispeaker.2", { {2, 16}, {29, 16}, {8, 10}, {23, 18} }, { {16, 16}, {8, 21}, {8, 15} } },
        // A bell with a wave on each side.
        { "bell.and.waves.left.and.right", { {16, 7}, {16, 18}, {3, 15}, {28, 15} }, { {16, 13}, {16, 2}, {16, 28} } },
        // A bin: handle, lid, a rib and the bottom.
        { "trash", { {16, 2}, {3, 6}, {12, 18}, {16, 28} }, { {16, 5}, {16, 18}, {3, 18} } },
        // A sheet with the pencil's tip inside it.
        { "square.and.pencil", { {3, 15}, {25, 24}, {12, 19}, {14, 28} }, { {9, 10}, {16, 24}, {29, 22} } },
        // A clip with its short loop in the lower part of the long one.
        { "paperclip", { {8, 15}, {23, 15}, {14, 2}, {16, 24} }, { {16, 15}, {13, 7}, {28, 15} } },
        // Two eyes over a smile that hangs down in the middle.
        { "face.smiling", { {16, 2}, {2, 15}, {11, 13}, {16, 22} }, { {16, 17}, {16, 13}, {2, 2} } },
        // Two eyes over an open mouth, flat on top.
        { "emoji.face.grinning", { {11, 13}, {2, 15}, {16, 17}, {16, 24} }, { {16, 20}, {16, 13}, {2, 2} } },
        // A capital A: apex, crossbar and feet.
        { "textformat", { {16, 6}, {16, 18}, {6, 24}, {26, 24} }, { {16, 12}, {16, 24}, {6, 6} } },
        // A calculator: its sides, the display and a key, with gaps below the display and between keys.
        { "calculator", { {5, 16}, {26, 16}, {16, 8}, {16, 25} }, { {16, 12}, {13, 25}, {2, 16} } },
        // Its outer columns and all three rows of keys.
        { "calculator", { {10, 16}, {21, 16}, {10, 20}, {16, 25} }, { {13, 20}, {18, 16}, {2, 2} } },
        // Three rings that overlap.
        { "camera.filters", { {16, 3}, {3, 20}, {28, 20}, {16, 26} }, { {16, 8}, {8, 20}, {2, 4} } },
        // An arrow towards the top left in a ring, and cut out of a filled circle.
        { "arrow.up.backward.circle", { {12, 17}, {19, 19}, {17, 12}, {2, 16} }, { {22, 11}, {11, 22}, {23, 16} } },
        { "arrow.up.backward.circle.fill", { {22, 11}, {11, 22}, {23, 16}, {16, 3} }, { {13, 12}, {16, 16}, {19, 19} } },
        // Two pause bars cut out of a filled circle.
        { "pause.circle.fill", { {16, 16}, {16, 3}, {4, 16}, {27, 16} }, { {13, 16}, {19, 16}, {2, 2} } },
        // A curve between two points, asked for by its filled name.
        { "point.fill.topleft.down.curvedto.point.fill.bottomright.up", { {7, 6}, {25, 25}, {16, 16}, {8, 13} },
          { {25, 6}, {6, 25}, {16, 6} } },
    };
    for (size_t i = 0; i < sizeof(shapes) / sizeof(shapes[0]); i++) {
        NSBitmapImageRep *rep = render([NSString stringWithUTF8String: shapes[i].name]);
        if (rep == nil) {
            fprintf(stderr, "FAIL %s: no image\n", shapes[i].name);
            failures++;
            continue;
        }
        for (int p = 0; p < 7; p++) {
            const int *point = p < 4 ? shapes[i].ink[p] : shapes[i].clear[p - 4];
            if (p < 4 ? clearAt(rep, point[0], point[1]) : !clearAt(rep, point[0], point[1])) {
                fprintf(stderr, "FAIL %s: expected %s at (%d, %d)\n", shapes[i].name, p < 4 ? "ink" : "no ink",
                        point[0], point[1]);
                failures++;
            }
        }
    }
    CHECK(!sameBitmap(render(@"arrow.up.left.circle"), render(@"arrow.up.left")));
    CHECK(!sameBitmap(render(@"bell.and.waves.left.and.right"), render(@"bell")));
    CHECK(!sameBitmap(render(@"arrow.up.backward.circle"), render(@"arrow.up.backward.circle.fill")));
}

static void checkSymbolNames(void) {
    for (size_t i = 0; i < sizeof(kNames) / sizeof(kNames[0]); i++) {
        NSString *name = [NSString stringWithUTF8String: kNames[i]];
        NSBitmapImageRep *rep = render(name);
        int count = rep != nil ? ink(rep) : 0;
        // Neither empty nor a filled square.
        if (count < 20 || count > 900) {
            fprintf(stderr, "FAIL symbol %s: %d inked pixels\n", kNames[i], count);
            failures++;
        }
    }
    CHECK(render(@"no.such.symbol") == nil);
    CHECK(render(@"phone.circle.no.such") == nil);

    for (size_t i = 0; i < sizeof(kMoreNames) / sizeof(kMoreNames[0]); i++) {
        NSBitmapImageRep *rep = render([NSString stringWithUTF8String: kMoreNames[i]]);
        int count = rep != nil ? ink(rep) : 0;
        // A thin chevron or a filled square has little or much ink, but never none or all of it.
        if (count < 12 || count > 960) {
            fprintf(stderr, "FAIL symbol %s: %d inked pixels\n", kMoreNames[i], count);
            failures++;
        }
    }
    checkStyles();
    checkRedrawnNames();
    CHECK(render(@"key.no.such") == nil);
    CHECK(render(@"arrow") == nil);

    // Partners that share a picture, and names that must not.
    CHECK(sameBitmap(render(@"mic"), render(@"microphone")));
    CHECK(sameBitmap(render(@"mic.slash"), render(@"microphone.slash.fill")));
    CHECK(sameBitmap(render(@"phone"), render(@"phone.fill")));
    CHECK(!sameBitmap(render(@"phone"), render(@"phone.down")));
    CHECK(!sameBitmap(render(@"video"), render(@"video.slash")));
    CHECK(!sameBitmap(render(@"bell"), render(@"bell.slash")));
    CHECK(!sameBitmap(render(@"heart"), render(@"heart.fill")));
    CHECK(!sameBitmap(render(@"arrowshape.up"), render(@"arrowshape.down")));

    // In a circle: ink at the middle of each side of the ring, clear corners.
    NSBitmapImageRep *ring = render(@"phone.circle");
    if (ring != nil) {
        CHECK(!clearAt(ring, 16, 2) && !clearAt(ring, 16, 29) && !clearAt(ring, 2, 16) && !clearAt(ring, 29, 16));
        CHECK(clearAround(ring, 3, 3) && clearAround(ring, 28, 28));
        CHECK(!sameBitmap(ring, render(@"phone.circle.fill")));
    }
    // A filled circle with the icon cut out of it.
    NSBitmapImageRep *disc = render(@"plus.circle.fill");
    if (disc != nil) {
        CHECK(!clearAt(disc, 16, 3) && !clearAt(disc, 10, 10) && !clearAt(disc, 22, 22));
        CHECK(clearAt(disc, 16, 16) && clearAround(disc, 2, 2));
    }
    // The gear with a dot on its top right.
    NSBitmapImageRep *badge = render(@"gear.badge");
    if (badge != nil) {
        CHECK(!clearAt(badge, 25, 6) && !sameBitmap(badge, render(@"gear")));
    }
    // The block arrows point the way they say: narrow at the tip, wide behind it.
    NSBitmapImageRep *up = render(@"arrowshape.up.fill");
    if (up != nil) {
        CHECK(!clearAt(up, 16, 6) && clearAt(up, 6, 6) && clearAt(up, 26, 6));
    }
}

// The share of the symbol's image at a point size that it inks, or -1 when there is no picture, it is empty, or it
// touches the edge.
static double inkShare(NSString *name, CGFloat pointSize) {
    NSImage *image = [[NSImage imageWithSystemSymbolName: name accessibilityDescription: nil]
            imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithPointSize: pointSize
                                                                                        weight: NSFontWeightRegular]];
    if (image == nil)
        return -1;
    int n = (int) [image size].width;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: n pixelsHigh: n
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 4 * n bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor blackColor] set];
    [image drawInRect: NSMakeRect(0, 0, n, n) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    double sum = 0;
    for (int y = 0; y < n; y++)
        for (int x = 0; x < n; x++) {
            int alpha = [rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3];
            if ((x == 0 || y == 0 || x == n - 1 || y == n - 1) && alpha > 64)
                return -1;
            sum += alpha / 255.0;
        }
    return sum > 0 ? sum / (n * n) : -1;
}

// Toolbar symbols are as light as the folder and the archive box beside them: between 0.45 and 1.15 times their
// mean ink share. pencil.line and text.quote still come from the icon theme and show that the limit rejects it.
// A host rendering of these drawings and theme files gave 0.52 to 1.05 for ours and 1.23 to 1.40 for the theme's at
// 13 and 32 points. Around 24 points the neighbours' two-pixel lines weigh so much that the theme's pass too.
static void checkLineWeight(void) {
    static const char *const light[] = {
        "trash", "square.and.pencil", "paperclip", "face.smiling", "textformat", "textformat.alt", "textformat.size",
        "emoji.face.grinning", "rectangle.and.paperclip", "textformat.characters",
    };
    static const char *const themed[] = { "pencil.line", "text.quote" };
    static const int sizes[] = { 13, 32 }; // one-pixel and two-pixel lines
    for (size_t s = 0; s < sizeof(sizes) / sizeof(sizes[0]); s++) {
        int n = sizes[s];
        double folder = inkShare(@"folder", n), box = inkShare(@"archivebox", n);
        CHECK(folder > 0 && box > 0);
        double mean = (folder + box) / 2;
        for (size_t i = 0; i < sizeof(light) / sizeof(light[0]); i++) {
            double ratio = inkShare([NSString stringWithUTF8String: light[i]], n) / mean;
            if (ratio < 0.45 || ratio > 1.15) {
                fprintf(stderr, "FAIL %s at %d points: ink %.2f times that of its neighbours\n", light[i], n, ratio);
                failures++;
            }
        }
        for (size_t i = 0; i < sizeof(themed) / sizeof(themed[0]); i++) {
            NSImage *image = [NSImage imageWithSystemSymbolName: [NSString stringWithUTF8String: themed[i]]
                                       accessibilityDescription: nil];
            double ratio = inkShare([NSString stringWithUTF8String: themed[i]], n) / mean;
            // -1 for a picture that reaches the edge is a rejection as well.
            CHECK(image != nil && (ratio > 1.15 || ratio < 0));
        }
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    checkSymbolNames();
    checkLineWeight();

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

    // A filled square with the sign of the Command key left out: the middle of the sign is part of the square.
    NSBitmapImageRep *command = render(@"command.square.fill");
    CHECK(command != nil);
    if (command != nil) {
        CHECK(inkAround(command, 16, 16));
        CHECK(inkAround(command, 16, 4) && inkAround(command, 4, 16) && inkAround(command, 28, 16) && inkAround(command, 16, 28));
        int clear = 0;
        for (int y = 6; y < 26; y++)
            for (int x = 6; x < 26; x++)
                clear += clearAt(command, x, y);
        CHECK(clear >= 16);
    }

    // A filled rectangle below two lines, with clear corners at the top.
    NSBitmapImageRep *stack = render(@"square.stack.fill");
    CHECK(stack != nil);
    if (stack != nil) {
        CHECK(inkAround(stack, 16, 20) && inkAround(stack, 8, 20) && inkAround(stack, 24, 20) && inkAround(stack, 16, 27));
        CHECK(inkAround(stack, 16, 4) && inkAround(stack, 16, 8));
        CHECK(clearAt(stack, 16, 10) && clearAround(stack, 3, 3) && clearAround(stack, 28, 3));
    }

    for (NSString *name in @[ @"list.triangle", @"person.crop.circle" ])
        CHECK([[NSImage imageWithSystemSymbolName: name accessibilityDescription: nil] isTemplate]);

    // Three lines, each with a triangle before it.
    NSBitmapImageRep *list = render(@"list.triangle");
    CHECK(list != nil);
    if (list != nil) {
        for (int y = 7; y <= 25; y += 9)
            CHECK(inkAround(list, 5, y) && inkAround(list, 22, y) && clearAt(list, 10, y));
        CHECK(clearAt(list, 5, 11) && clearAround(list, 22, 11) && clearAt(list, 5, 20) && clearAround(list, 22, 21));
    }

    // A head and shoulders in a circle, with room between them.
    NSBitmapImageRep *person = render(@"person.crop.circle");
    CHECK(person != nil);
    if (person != nil) {
        CHECK(inkAround(person, 16, 4) && inkAround(person, 4, 16) && inkAround(person, 28, 16) && inkAround(person, 16, 28));
        CHECK(!clearAt(person, 16, 13) && !clearAt(person, 16, 24) && clearAt(person, 16, 18));
        CHECK(clearAround(person, 8, 11) && clearAround(person, 24, 11) && clearAround(person, 3, 3) && clearAround(person, 28, 28));
    }

    for (NSString *name in @[ @"pencil.tip.crop.circle", @"rectangle.and.pencil.and.ellipsis", @"1.magnifyingglass",
                              @"circle.rectangle.filled.pattern.diagonalline" ])
        CHECK([[NSImage imageWithSystemSymbolName: name accessibilityDescription: nil] isTemplate]);

    // A circle and a rectangle, hatched: ink on the outlines and the stripes, single clear pixels between stripes.
    NSBitmapImageRep *hatched = render(@"circle.rectangle.filled.pattern.diagonalline");
    CHECK(hatched != nil);
    if (hatched != nil) {
        CHECK(inkAround(hatched, 3, 11) && inkAround(hatched, 28, 20));
        CHECK(!clearAt(hatched, 7, 8) && !clearAt(hatched, 12, 11) && !clearAt(hatched, 21, 18));
        CHECK(clearAt(hatched, 10, 9) && clearAt(hatched, 21, 21) && clearAt(hatched, 20, 15));
        CHECK(clearAround(hatched, 26, 6) && clearAround(hatched, 6, 25));
    }

    // The marks cut out of the filled shapes are thin: check single pixels in them, and ink beside them.
    NSBitmapImageRep *arrowDisc = render(@"arrow.up.circle.fill"), *warning = render(@"exclamationmark.triangle.fill");
    CHECK(arrowDisc != nil && clearAt(arrowDisc, 15, 17) && clearAt(arrowDisc, 16, 20) && !clearAt(arrowDisc, 11, 20));
    CHECK(warning != nil && clearAt(warning, 15, 14) && clearAt(warning, 16, 14) && !clearAt(warning, 12, 18));
    // Reply to all has a second head before the arrow; the way forward is the way back mirrored.
    CHECK(!sameBitmap(render(@"arrowshape.turn.up.backward"), render(@"arrowshape.turn.up.backward.2")));
    CHECK(!sameBitmap(render(@"arrowshape.turn.up.backward"), render(@"arrowshape.turn.up.forward")));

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
        // Adwaita has no filled terminal, so terminal.fill is drawn with the same icon.
        CHECK(sameBitmap(terminal, render(@"terminal.fill")));
    }

    // Darling's own drawings of names an application asks for (not Apple's artwork, not an observation of it).
    // The checks pin where the 32 x 32 bitmap has ink and where it has none (the drawing is inset by three pixels).

    // The symbols that Keka 1.6.8 uses for its settings and its password field.
    NSBitmapImageRep *heart = render(@"heart.fill"), *key = render(@"key.fill"), *zipper = render(@"doc.zipper"),
                     *dial = render(@"speedometer"), *shut = render(@"lock.fill"), *open = render(@"lock.open.fill");
    CHECK(heart != nil && key != nil && zipper != nil && dial != nil && shut != nil && open != nil);
    if (heart != nil) {
        CHECK(!clearAt(heart, 16, 16) && !clearAt(heart, 8, 9) && !clearAt(heart, 24, 9) && inkAround(heart, 16, 26));
        CHECK(clearAt(heart, 16, 4) && clearAround(heart, 4, 26) && clearAround(heart, 27, 26));
    }
    // "key.fill" is a Tabler icon that lies like the one of "key": head up and to the right.
    if (key != nil) {
        CHECK(!clearAt(key, 20, 7) && !clearAt(key, 10, 23));
        CHECK(clearAround(key, 8, 8) && clearAround(key, 24, 24));
    }
    if (zipper != nil) {
        CHECK(inkAround(zipper, 6, 16) && inkAround(zipper, 26, 20) && !clearAt(zipper, 16, 7) && !clearAt(zipper, 16, 21));
        CHECK(clearAround(zipper, 11, 16) && clearAround(zipper, 28, 4));
    }
    if (dial != nil) {
        CHECK(inkAround(dial, 16, 3) && inkAround(dial, 3, 16) && !clearAt(dial, 16, 18) && !clearAt(dial, 19, 14));
        CHECK(clearAround(dial, 12, 14) && clearAround(dial, 16, 24) && clearAround(dial, 2, 2));
    }
    if (shut != nil) {
        CHECK(!clearAt(shut, 16, 22) && inkAround(shut, 16, 4) && clearAt(shut, 16, 12));
        CHECK(!clearAt(shut, 10, 12) && !clearAt(shut, 21, 12));
    }
    if (open != nil) {
        CHECK(!clearAt(open, 10, 12) && clearAround(open, 21, 12));
    }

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
    // checklist, tablecells, tablecells.badge.ellipsis and waveform were observed to give a non-nil template image
    // on macOS 26.1 (arm64), where an unknown name gives nil. Their points are taken from 16 x 16 alpha maps of those
    // images (a map cell is 2 x 2 pixels of this bitmap): an ink point is one whose 5 x 5 block touches a cell with
    // alpha above 100, a clear point one whose 3 x 3 block touches only clear cells. The clear points also keep one
    // pixel from any ink of Darling's own drawing. The ellipsis dots are too small at this size for a clear point, so
    // they are not tested.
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
        { "square.stack.3d.down.right", 3, 3, { {28, 20}, {8, 4}, {4, 10}, {6, 26}, {20, 18}, {28, 4} } },
        { "plus.square.on.square", 3, 2, { {28, 20}, {20, 16}, {17, 20}, {13, 15}, {6, 26} } },
        { "rectangle.on.rectangle.slash", 2, 2, { {16, 16}, {4, 10}, {22, 26}, {6, 12} } },
        { "text.document", 3, 2, { {16, 10}, {16, 16}, {16, 21}, {16, 24}, {3, 16} } },
        { "textformat.size.larger", 4, 2, { {21, 5}, {14, 26}, {8, 15}, {21, 19}, {5, 5}, {13, 6} } },
        { "textformat.size.smaller", 3, 2, { {11, 5}, {24, 16}, {4, 26}, {25, 5}, {16, 6} } },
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
        { "xmark.circle.fill", 3, 2, { {16, 9}, {6, 16}, {26, 16}, {16, 16}, {4, 4} } },
        { "location", 4, 2, { {16, 11}, {22, 16}, {16, 21}, {10, 16}, {6, 26}, {26, 26} } },
        { "applewatch", 6, 2, { {16, 8}, {9, 16}, {12, 5}, {20, 5}, {12, 27}, {20, 27}, {16, 5}, {16, 16} } },
        { "laptopcomputer", 2, 2, { {16, 5}, {16, 22}, {16, 14}, {6, 26} } },
        { "checkmark.diamond", 3, 2, { {16, 4}, {28, 16}, {18, 16}, {6, 6}, {26, 26} } },
        { "checkmark.seal", 3, 2, { {4, 16}, {28, 16}, {18, 16}, {4, 4}, {22, 22} } },
        { "xmark.diamond", 3, 2, { {16, 4}, {16, 16}, {12, 12}, {6, 6}, {26, 26} } },
        { "xmark.seal", 3, 2, { {4, 16}, {16, 16}, {12, 12}, {4, 4}, {16, 8} } },
        { "macwindow", 3, 2, { {16, 10}, {3, 20}, {16, 28}, {16, 20}, {8, 6} } },
        { "tray", 4, 3, { {16, 26}, {3, 22}, {16, 20}, {16, 7}, {16, 12}, {8, 22}, {4, 4} } },
        { "archivebox", 5, 3, { {16, 5}, {16, 18}, {16, 26}, {16, 13}, {5, 22}, {16, 9}, {16, 22}, {16, 30} } },
        { "creditcard", 3, 3, { {16, 13}, {4, 16}, {8, 21}, {22, 19}, {16, 3}, {16, 17} } },
        { "chart.bar", 5, 3, { {16, 17}, {8, 21}, {24, 20}, {16, 27}, {16, 10}, {8, 8}, {24, 8}, {8, 14} } },
        { "camera.viewfinder", 6, 3, { {3, 3}, {28, 28}, {28, 3}, {3, 28}, {20, 16}, {16, 11}, {16, 16}, {16, 5}, {8, 16} } },
        { "playpause", 3, 4, { {7, 16}, {20, 16}, {27, 16}, {24, 3}, {3, 3}, {11, 26}, {11, 5} } },
        { "appearance", 3, 4, { {24, 16}, {3, 16}, {16, 3}, {8, 16}, {28, 28}, {25, 2}, {13, 7} } },
        { "arrow.right.and.smalltarget", 4, 6, { {8, 16}, {24, 16}, {21, 10}, {16, 16}, {16, 6}, {16, 26}, {24, 26}, {4, 8}, {16, 11}, {28, 23} } },
        { "bolt.horizontal", 3, 6, { {16, 15}, {8, 17}, {20, 14}, {4, 4}, {28, 28}, {8, 10}, {24, 22}, {13, 7}, {28, 17} } },
        { "bubbles.and.sparkles", 6, 5, { {10, 2}, {3, 12}, {10, 22}, {25, 7}, {25, 19}, {7, 26}, {10, 12}, {14, 28}, {26, 2}, {22, 2}, {15, 6} } },
        { "car", 4, 7, { {16, 7}, {3, 17}, {10, 24}, {22, 24}, {16, 12}, {4, 6}, {16, 28}, {16, 17}, {8, 4}, {13, 11}, {8, 5} } },
        { "character.textbox", 4, 3, { {16, 5}, {11, 19}, {20, 12}, {20, 18}, {6, 12}, {23, 9}, {4, 2} } },
        { "doc.text.magnifyingglass", 4, 6, { {3, 12}, {8, 9}, {8, 14}, {26, 18}, {10, 20}, {24, 5}, {8, 29}, {24, 4}, {6, 6}, {12, 6} } },
        { "document.viewfinder.fill", 4, 6, { {3, 3}, {28, 28}, {16, 16}, {16, 12}, {16, 4}, {4, 16}, {8, 8}, {27, 16}, {25, 25}, {6, 6} } },
        { "filemenu.and.selection", 5, 5, { {16, 3}, {3, 16}, {16, 9}, {16, 13}, {16, 20}, {16, 16}, {24, 13}, {24, 16}, {1, 1}, {7, 6} } },
        { "memorychip", 4, 6, { {8, 16}, {12, 4}, {3, 12}, {26, 18}, {16, 16}, {16, 12}, {23, 4}, {4, 4}, {11, 11}, {9, 2} } },
        { "metal", 4, 6, { {4, 16}, {10, 15}, {16, 14}, {16, 3}, {14, 22}, {16, 22}, {2, 2}, {16, 9}, {18, 8}, {7, 2} } },
        { "paintbrush.pointed", 4, 7, { {14, 18}, {24, 6}, {8, 24}, {28, 3}, {4, 4}, {28, 28}, {8, 8}, {24, 24}, {26, 16}, {3, 23}, {19, 21} } },
        { "radar", 3, 3, { {3, 16}, {16, 28}, {22, 10}, {6, 16}, {15, 25}, {28, 28} } },
        { "slider.horizontal.below.square.fill.and.square", 4, 5, { {8, 10}, {28, 10}, {10, 22}, {16, 22}, {24, 10}, {22, 10}, {16, 28}, {16, 26}, {25, 12} } },
        { "square.resize", 4, 5, { {16, 16}, {3, 16}, {20, 12}, {10, 20}, {8, 8}, {24, 24}, {7, 6}, {12, 12}, {24, 7} } },
        { "switch.2", 4, 6, { {3, 8}, {24, 8}, {6, 24}, {16, 13}, {10, 8}, {18, 24}, {16, 10}, {30, 30}, {7, 7}, {17, 6} } },
        { "checklist", 3, 2, { {22, 8}, {22, 23}, {4, 24}, {22, 16}, {26, 28} } },
        { "tablecells", 3, 2, { {16, 16}, {8, 12}, {3, 16}, {9, 16}, {22, 7} } },
        { "waveform", 3, 2, { {13, 16}, {13, 5}, {21, 9}, {5, 5}, {17, 27} } },
        { "tablecells.badge.ellipsis", 3, 3, { {3, 12}, {13, 8}, {23, 27}, {28, 4}, {8, 29}, {8, 21} } },
        { "pencil.tip.crop.circle", 6, 4, { {3, 16}, {16, 3}, {16, 29}, {16, 11}, {11, 22}, {21, 22}, {7, 16}, {16, 23}, {25, 16}, {16, 5} } },
        { "rectangle.and.pencil.and.ellipsis", 7, 4, { {3, 18}, {12, 26}, {25, 23}, {22, 11}, {8, 21}, {13, 21}, {18, 21}, {10, 15}, {10, 5}, {28, 26}, {18, 6} } },
        { "1.magnifyingglass", 4, 4, { {3, 13}, {13, 3}, {25, 25}, {13, 13}, {19, 13}, {8, 16}, {28, 4}, {5, 27} } },
        { "arrow.up.circle.fill", 5, 4, { {5, 9}, {26, 22}, {9, 26}, {22, 5}, {13, 16}, {15, 11}, {3, 3}, {28, 28}, {3, 28} } },
        { "arrowshape.turn.up.backward", 5, 5, { {3, 12}, {28, 27}, {21, 11}, {13, 22}, {12, 4}, {15, 15}, {3, 3}, {25, 28}, {28, 3}, {9, 13} } },
        { "arrowshape.turn.up.backward.2", 5, 5, { {8, 5}, {28, 27}, {23, 11}, {9, 21}, {3, 13}, {15, 15}, {3, 3}, {25, 28}, {28, 3}, {12, 3} } },
        { "arrowshape.turn.up.forward", 5, 4, { {5, 15}, {28, 12}, {18, 22}, {18, 3}, {3, 27}, {15, 15}, {3, 3}, {28, 28}, {28, 3} } },
        { "bell.slash", 5, 4, { {3, 3}, {28, 28}, {7, 24}, {22, 9}, {11, 12}, {13, 18}, {3, 8}, {23, 28}, {28, 3} } },
        { "envelope.and.arrow.3.down", 5, 4, { {3, 3}, {25, 28}, {28, 3}, {4, 25}, {16, 16}, {15, 14}, {5, 8}, {28, 22}, {11, 23} } },
        { "exclamationmark", 5, 4, { {14, 4}, {16, 28}, {15, 16}, {17, 10}, {16, 20}, {12, 15}, {3, 3}, {28, 28}, {3, 28} } },
        { "exclamationmark.2", 5, 4, { {9, 3}, {21, 28}, {22, 12}, {9, 19}, {11, 28}, {15, 15}, {3, 3}, {28, 28}, {3, 28} } },
        { "exclamationmark.triangle.fill", 5, 4, { {15, 5}, {27, 26}, {4, 26}, {15, 20}, {20, 13}, {8, 13}, {3, 3}, {28, 22}, {23, 3} } },
        { "moon.circle", 5, 4, { {5, 7}, {26, 24}, {7, 26}, {24, 5}, {14, 16}, {16, 14}, {3, 3}, {28, 28}, {3, 28} } },
        { "moon.circle.fill", 5, 4, { {5, 9}, {26, 22}, {9, 26}, {22, 5}, {15, 15}, {13, 17}, {3, 3}, {28, 28}, {3, 28} } },
        { "xmark.bin", 5, 4, { {3, 6}, {24, 28}, {28, 6}, {7, 23}, {18, 15}, {15, 12}, {3, 3}, {28, 28}, {3, 28} } },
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
    // Names drawn with Adwaita icons (an equivalent icon exists there, so it is used instead of a drawing of our
    // own). Same row layout as above: ink points, then clear points.
    static const struct {
        const char *name;
        int inkCount, clearCount;
        int points[8][2];
    } adwaitaShapes[] = {
        { "checkmark.square", 1, 1, { {16, 2}, {8, 8} } },                                  // checkbox-checked
        { "clock", 3, 2, { {16, 2}, {18, 16}, {10, 11}, {20, 22}, {2, 2} } },               // preferences-system-time
        { "doc.on.doc", 2, 3, { {2, 8}, {20, 28}, {8, 6}, {20, 20}, {26, 4} } },            // edit-copy
        { "document.on.clipboard", 3, 2, { {16, 2}, {3, 16}, {28, 16}, {16, 16}, {7, 9} } }, // edit-paste
        { "folder.badge.plus", 3, 3, { {2, 16}, {24, 23}, {24, 29}, {14, 16}, {28, 28}, {28, 2} } }, // folder-new
        { "square.grid.3x3", 3, 2, { {8, 8}, {16, 16}, {24, 24}, {12, 12}, {2, 2} } },      // view-app-grid
        { "italic", 2, 2, { {16, 6}, {8, 22}, {14, 20}, {4, 4} } },                         // format-text-italic
        { "underline", 3, 2, { {16, 27}, {16, 12}, {24, 10}, {16, 18}, {2, 16} } },         // format-text-underline
        { "text.alignleft", 3, 2, { {16, 3}, {10, 11}, {28, 19}, {28, 11}, {16, 8} } },     // format-justify-left
        { "target", 3, 2, { {16, 15}, {2, 15}, {16, 2}, {16, 10}, {4, 4} } },               // find-location
        { "lock.open", 3, 3, { {16, 24}, {10, 6}, {21, 12}, {16, 8}, {4, 8}, {10, 13} } },  // changes-allow
        { "document", 3, 2, { {5, 16}, {27, 16}, {16, 28}, {16, 16}, {28, 4} } },           // text-x-generic
        { "shippingbox", 4, 3, { {16, 9}, {3, 16}, {16, 28}, {16, 12}, {9, 9}, {22, 17}, {16, 23} } }, // package-x-generic
        { "finder", 6, 0, { {16, 3}, {3, 16}, {28, 16}, {16, 9}, {16, 19}, {16, 29} } },             // system-file-manager
        { "appstore", 3, 3, { {16, 20}, {12, 8}, {20, 14}, {16, 4}, {3, 20}, {26, 8} } },              // system-software-install
        { "arrow.down.left.and.arrow.up.right", 4, 3, { {28, 2}, {3, 28}, {22, 10}, {10, 22}, {16, 16}, {4, 4}, {28, 28} } }, // view-fullscreen
    };
    for (size_t i = 0; i < sizeof(adwaitaShapes) / sizeof(adwaitaShapes[0]); i++) {
        NSBitmapImageRep *rep = render([NSString stringWithUTF8String: adwaitaShapes[i].name]);
        if (rep == nil) {
            fprintf(stderr, "FAIL %s: no image\n", adwaitaShapes[i].name);
            failures++;
            continue;
        }
        for (int p = 0; p < adwaitaShapes[i].inkCount + adwaitaShapes[i].clearCount; p++) {
            BOOL inked = p < adwaitaShapes[i].inkCount;
            int x = adwaitaShapes[i].points[p][0], y = adwaitaShapes[i].points[p][1];
            if (inked ? !inkAround(rep, x, y) : !clearAround(rep, x, y)) {
                fprintf(stderr, "FAIL %s: expected %s at (%d, %d)\n", adwaitaShapes[i].name, inked ? "ink" : "no ink", x, y);
                failures++;
            }
        }
    }
    CHECK(!sameBitmap(render(@"checkmark.square"), render(@"checkmark")));
    CHECK(sameBitmap(render(@"doc.on.doc"), render(@"document.on.document")));
    CHECK(sameBitmap(render(@"plus.square.on.square"), render(@"plus.rectangle.on.rectangle")));
    CHECK(!sameBitmap(render(@"arrow.up.circle"), render(@"arrow.up.circle.dotted")));
    CHECK(!sameBitmap(render(@"arrow.down.circle"), render(@"arrow.down.circle.dotted")));
    CHECK(!sameBitmap(render(@"folder.fill"), render(@"folder")));
    // A plain document is a blank page, a text document a page with lines; neither is the "new document" glyph
    // (darlinghq/darling#3439: file rows drew doc.badge.plus's page with a plus).
    CHECK(sameBitmap(render(@"doc"), render(@"document")));
    CHECK(!sameBitmap(render(@"doc"), render(@"doc.badge.plus")));
    CHECK(sameBitmap(render(@"doc.text"), render(@"text.document")));
    CHECK(sameBitmap(render(@"doc.plaintext"), render(@"text.document")));
    CHECK(sameBitmap(render(@"text.page"), render(@"text.document")));
    CHECK(!sameBitmap(render(@"doc.text"), render(@"doc")));
    // The file manager icon has narrow gaps between its drawers: check single pixels there.
    NSBitmapImageRep *finder = render(@"finder");
    CHECK(finder != nil && clearAt(finder, 16, 7) && clearAt(finder, 16, 17) && clearAt(finder, 6, 12));
    CHECK(sameBitmap(render(@"appstore.app.fill"), render(@"appstore")));

    // Each name below is drawn with the same glyph as the existing name listed beside it. macwindow.badge.plus has
    // none to compare with and is only checked to give an image.
    static const char *const variants[][2] = {
        { "chevron.backward", "chevron.left" }, { "chevron.forward", "chevron.right" },
        { "sidebar.leading", "sidebar.left" }, { "sidebar.trailing", "sidebar.right" },
        { "uiwindow.split.2x1", "rectangle.split.3x1" },
        { "arrow.uturn.backward", "arrow.counterclockwise" }, { "bold", "bold.italic.underline" },
        { "list.dash", "list" }, { "pause.fill", "pause" }, { "play.fill", "play" }, { "stop.fill", "stop" },
        { "doc.badge.plus", "text.append" }, { "line.3.horizontal.decrease.circle", "line.3.horizontal.decrease" },
        { "line.horizontal.3.decrease.circle", "line.3.horizontal.decrease" },
        { "line.horizontal.3.decrease.circle.fill", "line.3.horizontal.decrease" },
        { "macwindow.badge.plus", NULL },
        { "magnifyingglass.circle", "magnifyingglass" },
        { "eye", "eyeglasses" }, { "arrow.up.forward.square", "arrow.up.right.square" },
        { "arrow.up.forward.app.fill", "arrow.up.forward.app" }, { "gearshape.2", "gearshape" },
        { "chevron.compact.right", "chevron.right" }, { "arrow.trianglehead.2.clockwise.rotate.90", "arrow.2.circlepath" },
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

    // A circle outline has ink around its rim and is clear at the centre and corners; circle.fill is solid inside.
    NSBitmapImageRep *circleOutline = render(@"circle");
    CHECK(circleOutline != nil);
    if (circleOutline != nil) {
        CHECK(clearAround(circleOutline, 16, 16));
        CHECK(inkAround(circleOutline, 16, 5) && inkAround(circleOutline, 16, 27));
        CHECK(inkAround(circleOutline, 5, 16) && inkAround(circleOutline, 27, 16));
        CHECK(clearAround(circleOutline, 4, 4) && clearAround(circleOutline, 27, 27));
    }
    NSBitmapImageRep *circleFill = render(@"circle.fill");
    CHECK(circleFill != nil);
    if (circleFill != nil) {
        CHECK(inkAround(circleFill, 16, 16));
        CHECK(inkAround(circleFill, 16, 8) && inkAround(circleFill, 16, 24));
        CHECK(inkAround(circleFill, 8, 16) && inkAround(circleFill, 24, 16));
        CHECK(clearAround(circleFill, 4, 4) && clearAround(circleFill, 27, 27));
    }
    CHECK(!sameBitmap(circleOutline, circleFill));

    // A search field of an application shows magnifyingglass.circle (a public SF Symbols name) and the Swift initializer
    // is failable, so nil would be fatal in an application that unwraps it: it is an image, a template one.
    NSImage *circle = [NSImage imageWithSystemSymbolName: @"magnifyingglass.circle" accessibilityDescription: @"search"];
    CHECK(circle != nil);
    CHECK([circle isTemplate]);

    // largecircle.fill.circle (a public SF Symbols name): a disc inside a ring, so neither circle nor circle.fill
    NSBitmapImageRep *large = render(@"largecircle.fill.circle");
    CHECK(large != nil);
    if (large) {
        CHECK(inkAround(large, 16, 16));
        CHECK(clearAround(large, 3, 3) && clearAround(large, 28, 28));
        CHECK(!sameBitmap(large, render(@"circle")) && !sameBitmap(large, render(@"circle.fill")));
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
