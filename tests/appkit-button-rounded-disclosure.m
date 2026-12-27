// Copyright (C) 2026 Lubos Dolezel
//
// The button of the rounded (push) disclosure bezel style, without title and image, shows a chevron in its middle that
// points down while the button is off and up while it is on (black-box render, macOS 26.7.3).
#import <AppKit/AppKit.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The dark pixels of the middle of the rendered button: the first and last row (from the top) in the column at the
// horizontal centre, and in the columns 4 points to the left of it
static BOOL darkRows(NSBitmapImageRep *rep, NSInteger x, CGFloat scale, NSInteger *first, NSInteger *last)
{
    *first = -1;
    for (NSInteger y = 4 * scale; y < [rep pixelsHigh] - 4 * scale; y++) {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if ([c alphaComponent] > 0.5 && [c redComponent] < 0.5 && [c greenComponent] < 0.5 && [c blueComponent] < 0.5) {
            if (*first < 0)
                *first = y;
            *last = y;
        }
    }
    return *first >= 0;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 60, 40)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(10, 8, 25, 23)];
        [button setBezelStyle: (NSBezelStyle) 14];
        [button setButtonType: NSPushOnPushOffButton];
        [button setTitle: @""];
        [[window contentView] addSubview: button];

        for (int on = 0; on <= 1; on++) {
            [button setState: on];
            NSBitmapImageRep *rep = [button bitmapImageRepForCachingDisplayInRect: [button bounds]];
            [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
            CGFloat scale = [rep pixelsWide] / [button bounds].size.width;
            NSInteger top, bottom, sideTop, sideBottom;
            BOOL middle = darkRows(rep, [rep pixelsWide] / 2, scale, &top, &bottom);
            BOOL side = darkRows(rep, [rep pixelsWide] / 2 - 4 * scale, scale, &sideTop, &sideBottom);
            CHECK(middle && side);
            if (middle && side) {
                if (on)
                    CHECK(top < sideTop);
                else
                    CHECK(bottom > sideBottom);
            }
        }
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
