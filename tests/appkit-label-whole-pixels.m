// CFLAGS: -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A label's intrinsic size, fitting size and size to fit are whole pixels, not below what its text needs, so that a
// label given exactly one of them stays on one line. Passes on macOS 26.7.3 (scale 1).
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static BOOL whole(CGFloat value, CGFloat scale)
{
    return fabs(value * scale - round(value * scale)) < 0.001;
}

static void expect(NSString *string, const char *what, BOOL ok)
{
    if (!ok) {
        printf("FAIL %s: %s\n", [string UTF8String], what);
        failures++;
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 100)
                styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
        CGFloat scale = [window backingScaleFactor];
        for (NSString *string in @[ @"a longer text here", @"10:01:01", @"x", @"Play from the beginning" ]) {
            NSTextField *label = [NSTextField labelWithString: string];
            [[window contentView] addSubview: label];
            NSSize cell = [[label cell] cellSize];
            NSSize intrinsic = [label intrinsicContentSize], fitting = [label fittingSize];
            NSEdgeInsets insets = [label alignmentRectInsets];
            expect(string, "intrinsic width in whole pixels", whole(intrinsic.width, scale));
            expect(string, "intrinsic width holds the text",
                  intrinsic.width + insets.left + insets.right >= cell.width - 0.001);
            expect(string, "fitting width in whole pixels", whole(fitting.width, scale));
            expect(string, "fitting width holds the text", fitting.width >= cell.width - 0.001);
            [label sizeToFit];
            NSSize frame = [label frame].size;
            expect(string, "size to fit in whole pixels", whole(frame.width, scale) && whole(frame.height, scale));
            expect(string, "size to fit holds the text", frame.width >= cell.width - 0.001);
            NSSize laidOut = [[label cell] cellSizeForBounds: NSMakeRect(0, 0, frame.width, 1000)];
            expect(string, "one line at its own width", laidOut.height <= cell.height + 0.001);
        }
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures ? 1 : 0;
}
