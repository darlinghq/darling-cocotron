// Copyright (C) 2026 Lubos Dolezel
//
// The frame of a sheet is the window background with a faint hairline at its edge. It has no raised button bevel, which
// drew black on two sides only, and nothing on the others. The window's frame view is drawn with the sheet border type
// that attaching a sheet gives it, its content hidden so that only the frame shows. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSWindow (SheetFrameTest)
- (NSView *) _backgroundView;
@end
@interface NSView (SheetFrameTest)
- (void) setWindowBorderType: (int) type;
@end

static double gray(NSBitmapImageRep *rep, int x, int y) {
    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return [c redComponent];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSDocModalWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *frame = [window _backgroundView];
        CHECK(frame != nil);
        [[window contentView] setHidden: YES];
        [frame setWindowBorderType: 1];   // NSWindowSheetBorderType (NSThemeFrame.h: no border 0, sheet 1, tool tip 2)

        NSBitmapImageRep *rep = [frame bitmapImageRepForCachingDisplayInRect: [frame bounds]];
        [frame cacheDisplayInRect: [frame bounds] toBitmapImageRep: rep];
        int w = (int) [rep pixelsWide], h = (int) [rep pixelsHigh];
        int px = w / (int) [frame bounds].size.width;   // device pixels per point
        double inside = gray(rep, w / 2, h / 2);
        CHECK(inside > 0.8);
        // all four edges alike, a hairline, not black
        int edges[4][2] = {{0, h / 2}, {w - 1, h / 2}, {w / 2, 0}, {w / 2, h - 1}};
        for (int i = 0; i < 4; i++) {
            double e = gray(rep, edges[i][0], edges[i][1]);
            CHECK(e < inside - 0.05);
            CHECK(e > 0.4);
        }
        // one point wide
        CHECK(gray(rep, w - 1 - px, h / 2) > inside - 0.02);
        CHECK(gray(rep, w / 2, h - 1 - px) > inside - 0.02);
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
