// Copyright (C) 2027 Lubos Dolezel
//
// The size of a textured rounded button. Its bezel has a fixed height for each control size, and a button laid out with a
// smaller one shows it cut off at the top and the bottom. test_quirk_textured_rounded_size compares -cellSize, the
// intrinsic content size and the alignment insets with black-box measurements on macOS 10.14.4. A button without a
// bezel keeps the size of its title. No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void check(BOOL ok, const char *what, double value, double expected) {
    printf("%s %s: %g (expected %g)\n", ok ? "PASS" : "FAIL", what, value, expected);
    failures += !ok;
}

static NSButton *button(int size, NSString *title, CGFloat image, NSCellImagePosition position) {
    NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 32)] autorelease];

    [b setBezelStyle: NSTexturedRoundedBezelStyle];
    [[b cell] setControlSize: size];
    [b setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]]];
    [b setTitle: title];
    if (image > 0) {
        [b setImage: [[[NSImage alloc] initWithSize: NSMakeSize(image, image)] autorelease]];
        [b setImagePosition: position];
    }
    return b;
}

static void test_quirk_textured_rounded_size(void) {
    static const CGFloat heights[3] = {23, 19, 16}, padding[3] = {14, 12, 10};

    for (int size = 0; size < 3; size++) {
        NSButton *b = button(size, @"Cancel it", 0, NSNoImage);
        CGFloat title = [[b title] sizeWithAttributes: [NSDictionary dictionaryWithObject: [b font] forKey: NSFontAttributeName]].width;
        NSSize cell = [[b cell] cellSize], intrinsic = [b intrinsicContentSize];
        NSEdgeInsets insets = [b alignmentRectInsets];

        check(cell.height == heights[size], "height of the cell", cell.height, heights[size]);
        check(cell.width == ceil(title + padding[size]), "width of the cell", cell.width, ceil(title + padding[size]));
        check(intrinsic.height == heights[size] - 1, "intrinsic height", intrinsic.height, heights[size] - 1);
        check(insets.top == 0 && insets.left == 0 && insets.right == 0 && insets.bottom == 1, "bottom inset", insets.bottom, 1);
        [b sizeToFit];
        check(NSHeight([b frame]) == heights[size], "height that fits", NSHeight([b frame]), heights[size]);

        for (CGFloat image = 8; image <= 40; image += 16) {
            cell = [[button(size, @"", image, NSImageOnly) cell] cellSize];
            check(cell.width == image + padding[size] - 4, "width with an image only", cell.width, image + padding[size] - 4);
            check(cell.height == heights[size], "height with an image only", cell.height, heights[size]);
            cell = [[button(size, @"Cancel it", image, NSImageLeft) cell] cellSize];
            check(cell.width == ceil(title + image + padding[size] + 6), "width with image and title", cell.width,
                  ceil(title + image + padding[size] + 6));
        }
    }
}

static void test_without_bezel(void) {
    NSButton *b = button(0, @"Cancel it", 0, NSNoImage);

    [b setBordered: NO];
    check([[b cell] cellSize].height < 23, "without a bezel the height is the title's", [[b cell] cellSize].height, 17);
    check([b alignmentRectInsets].bottom == 0, "without a bezel there is no inset", [b alignmentRectInsets].bottom, 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_quirk_textured_rounded_size();
        test_without_bezel();
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
