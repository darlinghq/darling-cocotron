// The hash marks of a horizontal NSRulerView are all in controlShadowColor, also those drawn after a label, and the
// shortest ones are present. Needs a window server (for the system colour), but no window: a 200x16 ruler in inches
// (72 points) is drawn into a bitmap. Its marks are 1 wide, stand on y = 0 (the bottom row) and are 8, 4, 1 and 1 high.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 200
            pixelsHigh: 16 bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
            colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 800 bitsPerPixel: 32] autorelease];
        NSRulerView *ruler = [[[NSRulerView alloc] initWithScrollView: nil
                                                          orientation: NSHorizontalRuler] autorelease];
        [ruler setFrame: NSMakeRect(0, 0, 200, 16)];

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
        [[NSColor whiteColor] setFill];
        NSRectFill(NSMakeRect(0, 0, 200, 16));
        [ruler drawHashMarksAndLabelsInRect: [ruler bounds]];
        // a reference pixel in the top right corner, away from all marks and labels
        [[NSColor controlShadowColor] setFill];
        NSRectFill(NSMakeRect(199, 15, 1, 1));
        [[NSGraphicsContext currentContext] flushGraphics];
        [NSGraphicsContext restoreGraphicsState];

        const unsigned char *data = [rep bitmapData];
        const unsigned char *shadow = data + 199 * 4;
        if (shadow[0] < 32 || shadow[0] > 223) {
            fprintf(stderr, "FAIL: controlShadowColor cannot be told from black or white\n");
            failures++;
        }
        static const struct {
            const char *name;
            int x, row;
        } marks[] = {
            {"major mark after label 0", 72, 9},
            {"half inch mark", 36, 13},
            {"quarter inch mark", 18, 15},
            {"first eighth inch mark", 9, 15},
            {"eighth inch mark after label 1", 81, 15},
        };
        for (size_t i = 0; i < sizeof(marks) / sizeof(marks[0]); i++) {
            const unsigned char *p = data + marks[i].row * [rep bytesPerRow] + marks[i].x * 4;
            if (memcmp(p, shadow, 4) != 0) {
                fprintf(stderr, "FAIL %s: %02x%02x%02x%02x, expected %02x%02x%02x%02x\n", marks[i].name, p[0], p[1],
                        p[2], p[3], shadow[0], shadow[1], shadow[2], shadow[3]);
                failures++;
            }
        }
    }
    if (failures != 0) {
        printf("ruler mark color: FAIL (%d)\n", failures);
        return 1;
    }
    printf("ruler mark color: PASS\n");
    return 0;
}
