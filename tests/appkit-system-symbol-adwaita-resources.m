// Copyright (C) 2026 Lubos Dolezel
//
// System symbols that the Adwaita symbolic icon theme (or, where it has none, Tabler Icons) has an equivalent for
// are drawn from the bundled SVG rather than from a drawing of our own: each name below must have its SVG in
// AppKit's SystemSymbols resources, and the symbol must render to a non-empty template image from it. The SVGs are
// unmodified files, so the check is that the resource is an SVG document (the licence texts sit next to them as
// COPYING.Adwaita and LICENSE.Tabler).
// Build: clang -framework AppKit appkit-system-symbol-adwaita-resources.m (no ARC, Darling's SDK headers)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

static const struct {
    const char *symbol;
    const char *svg;
} kSymbols[] = {
    { "arrow.right.to.line.compact", "go-last-symbolic" },
    { "arrow.up.to.line", "go-top-symbolic" },
    { "backward.end", "media-skip-backward-symbolic" },
    { "backward.end.fill", "media-skip-backward-symbolic" },
    { "backward.frame", "media-skip-backward-symbolic" },
    { "backward.frame.fill", "media-skip-backward-symbolic" },
    { "calendar", "x-office-calendar-symbolic" },
    { "camera", "camera-photo-symbolic" },
    { "camera.on.rectangle", "camera-photo-symbolic" },
    { "decrease.indent", "format-indent-less-symbolic" },
    { "ellipsis.circle.fill", "view-more-horizontal-symbolic" },
    { "forward.end", "media-skip-forward-symbolic" },
    { "forward.end.fill", "media-skip-forward-symbolic" },
    { "forward.frame", "media-skip-forward-symbolic" },
    { "forward.frame.fill", "media-skip-forward-symbolic" },
    { "headphones", "audio-headphones-symbolic" },
    { "house", "go-home-symbolic" },
    { "increase.indent", "format-indent-more-symbolic" },
    { "link.badge.plus", "insert-link-symbolic" },
    { "person.crop.circle.fill", "avatar-default-symbolic" },
    { "photo.on.rectangle", "image-x-generic-symbolic" },
    { "puzzlepiece.extension", "application-x-addon-symbolic" },
    { "record.circle.fill", "media-record-symbolic" },
    { "rectangle.righthalf.filled", "sidebar-show-right-symbolic" },
    { "rotate.left", "object-rotate-left-symbolic" },
    { "rotate.right", "object-rotate-right-symbolic" },
    { "shuffle", "media-playlist-shuffle-symbolic" },
    { "textformat.alt", "format-text-rich-symbolic" },
    { "alarm", "alarm-symbolic" },
    { "arrow.down", "tabler-arrow-down" },
    { "arrow.left", "tabler-arrow-left" },
    { "arrow.right", "tabler-arrow-right" },
    { "arrow.up", "tabler-arrow-up" },
    { "arrowshape.down", "tabler-arrow-big-down" },
    { "arrowshape.down.fill", "tabler-arrow-big-down-filled" },
    { "arrowshape.up", "tabler-arrow-big-up" },
    { "arrowshape.up.fill", "tabler-arrow-big-up-filled" },
    { "at", "tabler-at" },
    { "backward.fill", "media-seek-backward-symbolic" },
    { "bag", "tabler-shopping-bag" },
    { "battery.0", "tabler-battery" },
    { "battery.100", "battery-level-100-symbolic" },
    { "bell", "preferences-system-notifications-symbolic" },
    { "bell.fill", "tabler-bell-filled" },
    { "bell.slash", "notifications-disabled-symbolic" },
    { "bell.slash.fill", "notifications-disabled-symbolic" },
    { "camera.fill", "camera-photo-symbolic" },
    { "cart", "tabler-shopping-cart" },
    { "cart.fill", "tabler-shopping-cart-filled" },
    { "checkmark.square.fill", "checkbox-checked-symbolic" },
    { "cloud", "weather-overcast-symbolic" },
    { "cloud.fill", "tabler-cloud-filled" },
    { "desktopcomputer", "computer-symbolic" },
    { "display", "video-display-symbolic" },
    { "envelope.fill", "mail-unread-symbolic" },
    { "exclamationmark.circle", "tabler-alert-circle" },
    { "face.smiling", "face-smile-symbolic" },
    { "flag.fill", "emoji-flags-symbolic" },
    { "flame", "tabler-flame" },
    { "flame.fill", "tabler-flame-filled" },
    { "forward.fill", "media-seek-forward-symbolic" },
    { "gamecontroller", "input-gaming-symbolic" },
    { "gift", "tabler-gift" },
    { "gift.fill", "tabler-gift-filled" },
    { "hand.raised", "tabler-hand-stop" },
    { "hand.raised.fill", "tabler-hand-stop" },
    { "hand.thumbsdown", "tabler-thumb-down" },
    { "hand.thumbsdown.fill", "tabler-thumb-down-filled" },
    { "hand.thumbsup", "tabler-thumb-up" },
    { "hand.thumbsup.fill", "tabler-thumb-up-filled" },
    { "heart", "tabler-heart" },
    { "house.fill", "go-home-symbolic" },
    { "ipad", "computer-apple-ipad-symbolic" },
    { "iphone", "phone-apple-iphone-symbolic" },
    { "keyboard", "input-keyboard-symbolic" },
    { "leaf", "tabler-leaf" },
    { "lightbulb", "dialog-information-symbolic" },
    { "location.fill", "tabler-location-filled" },
    { "map", "tabler-map" },
    { "map.fill", "tabler-map-filled" },
    { "mappin", "mark-location-symbolic" },
    { "mic", "audio-input-microphone-symbolic" },
    { "mic.fill", "audio-input-microphone-symbolic" },
    { "mic.slash", "microphone-disabled-symbolic" },
    { "mic.slash.fill", "microphone-disabled-symbolic" },
    { "microphone", "audio-input-microphone-symbolic" },
    { "microphone.fill", "audio-input-microphone-symbolic" },
    { "microphone.slash", "microphone-disabled-symbolic" },
    { "microphone.slash.fill", "microphone-disabled-symbolic" },
    { "moon", "weather-clear-night-symbolic" },
    { "moon.fill", "tabler-moon-filled" },
    { "paperplane", "tabler-send" },
    { "paperplane.fill", "tabler-send-filled" },
    { "person", "avatar-default-symbolic" },
    { "person.2", "system-users-symbolic" },
    { "person.2.fill", "system-users-symbolic" },
    { "person.3", "tabler-users-group" },
    { "person.3.fill", "tabler-users-group" },
    { "person.badge.plus", "contact-new-symbolic" },
    { "person.fill", "avatar-default-symbolic" },
    { "phone", "call-start-symbolic" },
    { "phone.down", "call-stop-symbolic" },
    { "phone.down.fill", "call-stop-symbolic" },
    { "phone.fill", "call-start-symbolic" },
    { "photo.fill", "image-x-generic-symbolic" },
    { "photo.stack", "tabler-library-photo" },
    { "photo.stack.fill", "tabler-library-photo-filled" },
    { "pin.fill", "view-pin-symbolic" },
    { "pin.slash", "tabler-pinned-off" },
    { "power", "system-shutdown-symbolic" },
    { "qrcode", "tabler-qrcode" },
    { "questionmark", "tabler-question-mark" },
    { "repeat", "media-playlist-repeat-symbolic" },
    { "repeat.1", "media-playlist-repeat-song-symbolic" },
    { "scissors", "edit-cut-symbolic" },
    { "speaker.slash", "audio-volume-muted-symbolic" },
    { "speaker.slash.fill", "audio-volume-muted-symbolic" },
    { "speaker.wave.1", "audio-volume-low-symbolic" },
    { "speaker.wave.1.fill", "audio-volume-low-symbolic" },
    { "speaker.wave.2", "audio-volume-high-symbolic" },
    { "speaker.wave.2.fill", "audio-volume-high-symbolic" },
    { "speaker.wave.3", "audio-volume-high-symbolic" },
    { "speaker.wave.3.fill", "audio-volume-high-symbolic" },
    { "sun.max", "weather-clear-symbolic" },
    { "sun.max.fill", "display-brightness-symbolic" },
    { "trash.slash", "tabler-trash-off" },
    { "tv", "tv-symbolic" },
    { "video", "camera-video-symbolic" },
    { "video.fill", "camera-video-symbolic" },
    { "video.slash", "tabler-video-off" },
    { "video.slash.fill", "tabler-video-off" },
    { "wifi", "network-wireless-signal-excellent-symbolic" },
    { "wifi.slash", "network-wireless-disabled-symbolic" },
    { "gear", "emblem-system-symbolic" },
    { "gearshape", "emblem-system-symbolic" },
    { "gearshape.2", "emblem-system-symbolic" },
    { "gearshape.fill", "emblem-system-symbolic" },
};

static int inkedPixels(NSImage *image) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 32 pixelsHigh: 32
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 128 bitsPerPixel: 32] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor blackColor] set];
    [image drawInRect: NSMakeRect(0, 0, 32, 32) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    int ink = 0;
    for (int y = 0; y < 32; y++)
        for (int x = 0; x < 32; x++)
            if ([rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3] > 0)
                ink++;
    return ink;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSBundle *bundle = [NSBundle bundleForClass: [NSImage class]];
    for (size_t i = 0; i < sizeof(kSymbols) / sizeof(kSymbols[0]); i++) {
        NSString *svgName = [NSString stringWithUTF8String: kSymbols[i].svg];
        NSString *path = [bundle pathForResource: svgName ofType: @"svg" inDirectory: @"SystemSymbols"];
        CHECK(path != nil, "%s: no bundled SystemSymbols/%s.svg", kSymbols[i].symbol, kSymbols[i].svg);
        if (path != nil) {
            NSData *data = [NSData dataWithContentsOfFile: path];
            NSString *text = [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
            CHECK([text rangeOfString: @"<svg"].location != NSNotFound, "%s: %s.svg is not an SVG document",
                  kSymbols[i].symbol, kSymbols[i].svg);
        }
        NSImage *image = [NSImage imageWithSystemSymbolName: [NSString stringWithUTF8String: kSymbols[i].symbol]
                                   accessibilityDescription: nil];
        CHECK(image != nil, "%s: no image", kSymbols[i].symbol);
        if (image != nil) {
            CHECK([image isTemplate], "%s: not a template image", kSymbols[i].symbol);
            CHECK(inkedPixels(image) > 0, "%s: renders no ink", kSymbols[i].symbol);
        }
    }
    [pool drain];
    printf("system symbol svg resources: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
