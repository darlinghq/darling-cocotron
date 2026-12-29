// Copyright (C) 2026 Lubos Dolezel
//
// -[NSImage initWithIconRef:]: a 32 point image with representations of several sizes that draws the icon; NULL raises.
// Prints PASS, or the failures with a non-zero status. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        printf("FAIL %s\n", what);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        IconRef icon = NULL;
        expect(GetIconRef(kOnSystemDisk, kSystemIconsCreator, kGenericDocumentIcon, &icon) == noErr, "GetIconRef");
        NSImage *image = [[NSImage alloc] initWithIconRef: icon];
        ReleaseIconRef(icon);
        expect(image != nil, "an image");
        expect([image size].width == 32 && [image size].height == 32, "32 points");
        BOOL small = NO, large = NO;
        for (NSImageRep *rep in [image representations]) {
            small |= [rep size].width <= 32;
            large |= [rep size].width >= 128;
        }
        expect(small && large, "representations of several sizes");

        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                pixelsWide: 32 pixelsHigh: 32 bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: bitmap]];
        [image drawInRect: NSMakeRect(0, 0, 32, 32) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver
                 fraction: 1];
        [NSGraphicsContext restoreGraphicsState];
        NSUInteger opaque = 0;
        for (int y = 0; y < 32; y++)
            for (int x = 0; x < 32; x++)
                opaque += [bitmap bitmapData][y * [bitmap bytesPerRow] + x * 4 + 3] > 128;
        expect(opaque > 100 && opaque < 1024, "the icon is drawn");

        BOOL raised = NO;
        @try {
            [[NSImage alloc] initWithIconRef: NULL];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqualToString: NSInternalInconsistencyException];
        }
        expect(raised, "NULL raises");

        printf("%s\n", failures ? "FAILED" : "PASS: appkit-image-iconref");
    }
    return failures != 0;
}
