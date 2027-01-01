// Copyright (C) 2027 Lubos Dolezel
//
// The sizes of buttons with the square, recessed and round-rect bezels. test_quirk_square_bezel_sizes compares -cellSize, the
// intrinsic content size and the alignment insets with black-box measurements on macOS 10.14.4. The sizes are
// relative to the button's title, whose font differs between systems. A button without a bezel has no such size.
// No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void check(BOOL ok, const char *what, NSBezelStyle style, int size, NSSize value, NSSize expected) {
    printf("%s %s, style %d, control size %d: %gx%g (expected %gx%g)\n", ok ? "PASS" : "FAIL", what, (int) style, size, value.width,
           value.height, expected.width, expected.height);
    failures += !ok;
}

typedef struct {
    NSBezelStyle style;
    // added to the title's width alone, to it with the image over it, to an image alone and to both side by side
    CGFloat title, over, image, beside;
    // added to the height of the title, of the image and of both; fixed heights at the three control sizes
    CGFloat titleHeight, imageHeight, bothHeight, fixed[3];
    CGFloat top, left, bottom, right;
} Row;

static const Row rows[] = {
    {NSBezelStyleRegularSquare, 24, 14, 10, 20, 12, 10, 20, {0, 0, 0}, 2, 2, 3, 2},
    {NSBezelStyleShadowlessSquare, 10, 10, 6, 16, 8, 6, 14, {0, 0, 0}, 0, 0, 0, 0},
    {NSBezelStyleTexturedSquare, 8, 8, 4, 14, 6, 4, 12, {0, 18, 0}, 1, 1, 2, 1},
    {NSBezelStyleSmallSquare, 6, 6, 2, 12, 6, 4, 12, {0, 0, 0}, 1, 0, 1, 0},
    {NSBezelStyleRoundRect, 14, 14, 10, 20, 0, 0, 0, {19, 17, 15}, 0, 0, 1, 0},
    {NSBezelStyleRecessed, 14, 14, 10, 20, 0, 0, 0, {19, 17, 15}, 0, 0, 1, 0},
};

static NSButton *button(NSBezelStyle style, int size, NSString *title, CGFloat image, NSCellImagePosition position) {
    NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 32)] autorelease];

    [b setBezelStyle: style];
    [[b cell] setControlSize: size];
    [b setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]]];
    [b setTitle: title];
    if (image > 0)
        [b setImage: [[[NSImage alloc] initWithSize: NSMakeSize(image, image)] autorelease]];
    [b setImagePosition: position];
    return b;
}

static void expect(const char *what, const Row *row, int size, NSButton *b, CGFloat width, CGFloat height) {
    NSSize cell = [[b cell] cellSize], intrinsic = [b intrinsicContentSize], expected;

    if (row->fixed[size] > 0)
        height = row->fixed[size];
    expected = NSMakeSize(ceil(width), ceil(height));
    check(NSEqualSizes(cell, expected), what, row->style, size, cell, expected);

    expected.width -= row->left + row->right;
    expected.height -= row->top + row->bottom;
    check(NSEqualSizes(intrinsic, expected), "intrinsic size", row->style, size, intrinsic, expected);
}

static void test_quirk_square_bezel_sizes(void) {
    NSString *text = @"Cancel it";

    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        for (int size = 0; size < 3; size++) {
            Row row = rows[i];
            NSButton *b = button(row.style, size, text, 0, NSNoImage);
            NSSize title = [text sizeWithAttributes: [NSDictionary dictionaryWithObject: [b font] forKey: NSFontAttributeName]];
            NSEdgeInsets insets = [b alignmentRectInsets];

            // the small textured square button is 2 points narrower than the others
            if (row.style == NSBezelStyleTexturedSquare && size == 1) {
                row.title -= 2;
                row.over -= 2;
                row.image -= 2;
                row.beside -= 2;
            }
            check(insets.top == row.top && insets.left == row.left && insets.bottom == row.bottom && insets.right == row.right,
                  "insets (sums)", row.style, size, NSMakeSize(insets.left + insets.right, insets.top + insets.bottom),
                  NSMakeSize(row.left + row.right, row.top + row.bottom));
            expect("title", &row, size, b, title.width + row.title, title.height + row.titleHeight);
            [b sizeToFit];
            check(NSEqualSizes([b frame].size, [[b cell] cellSize]), "size that fits", row.style, size, [b frame].size,
                  [[b cell] cellSize]);

            // without an image: sized for one point if only the image is shown, else for the title
            expect("no image", &row, size, button(row.style, size, text, 0, NSImageOnly),
                   MAX(1 + row.image, row.bothHeight > 0 || size == 2 ? 0 : row.fixed[size] - 1), 1 + row.imageHeight);
            expect("title without its image", &row, size, button(row.style, size, text, 0, NSImageLeft), title.width + row.title,
                   title.height + row.titleHeight);
            expect("title without the image under it", &row, size, button(row.style, size, text, 0, NSImageOverlaps),
                   title.width + row.over, title.height + row.titleHeight);
            // wider than the title
            expect("wide image above", &row, size, button(row.style, size, text, 120, NSImageAbove), 120 + row.image,
                   title.height + 120 + row.bothHeight);
            expect("wide image under the title", &row, size, button(row.style, size, text, 120, NSImageOverlaps),
                   MAX(120 + row.image, title.width + row.over), 120 + row.imageHeight);

            for (CGFloat image = 16; image <= 32; image += 16) {
                CGFloat either = MAX(title.height + row.titleHeight, image + row.imageHeight);

                expect("image", &row, size, button(row.style, size, @"", image, NSImageOnly), image + row.image,
                       image + row.imageHeight);
                expect("image on the left", &row, size, button(row.style, size, text, image, NSImageLeft),
                       title.width + image + row.beside, either);
                expect("image on the right", &row, size, button(row.style, size, text, image, NSImageRight),
                       title.width + image + row.beside, either);
                expect("image above", &row, size, button(row.style, size, text, image, NSImageAbove),
                       row.bothHeight > 0 ? title.width + row.over : image + row.image, title.height + image + row.bothHeight);
                expect("image below", &row, size, button(row.style, size, text, image, NSImageBelow),
                       row.bothHeight > 0 ? title.width + row.over : image + row.image, title.height + image + row.bothHeight);
                expect("image under the title", &row, size, button(row.style, size, text, image, NSImageOverlaps),
                       title.width + row.over, either);
            }
        }
    }
}

static NSSize drawnImage;

@interface RecordingCell : NSButtonCell
@end
@implementation RecordingCell
- (void) drawImage: (NSImage *) image withFrame: (NSRect) frame inView: (NSView *) view {
    drawnImage = frame.size;
}
@end

// An image is not scaled down in a button that was sized for it (16 points, up to the height of the small recessed one).
static void test_image_keeps_its_size(void) {
    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        for (int size = 0; size < 2; size++) {
            for (int beside = 0; beside < 2; beside++) {
                NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 32)] autorelease];
                NSBitmapImageRep *rep;

                [b setCell: [[[RecordingCell alloc] initTextCell: beside ? @"Cancel it" : @""] autorelease]];
                [b setBordered: YES];
                [b setBezelStyle: rows[i].style];
                [[b cell] setControlSize: size];
                [b setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]]];
                [b setImage: [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease]];
                [b setImagePosition: beside ? NSImageLeft : NSImageOnly];
                [[b cell] setImageScaling: NSImageScaleProportionallyDown];
                [b sizeToFit];
                drawnImage = NSZeroSize;
                rep = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
                [b cacheDisplayInRect: [b bounds] toBitmapImageRep: rep];
                check(NSEqualSizes(drawnImage, NSMakeSize(16, 16)), beside ? "drawn image beside a title" : "drawn image",
                      rows[i].style, size, drawnImage, NSMakeSize(16, 16));
            }
        }
    }
}

static void test_without_bezel(void) {
    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        NSButton *b = button(rows[i].style, 0, @"Cancel it", 0, NSNoImage);
        NSEdgeInsets insets;

        [b setBordered: NO];
        insets = [b alignmentRectInsets];
        check(insets.top == 0 && insets.left == 0 && insets.bottom == 0 && insets.right == 0, "no insets without a bezel",
              rows[i].style, 0, NSMakeSize(insets.left + insets.right, insets.top + insets.bottom), NSZeroSize);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_quirk_square_bezel_sizes();
        test_image_keeps_its_size();
        test_without_bezel();
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
