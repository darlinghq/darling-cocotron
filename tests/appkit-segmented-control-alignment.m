// NSSegmentedControl has -setAlignment:forSegment: (macOS 10.13), and its cell answers the same two methods and the
// menu indicator ones, sharing one value with the control. A segment starts centered, -setAlignment: of the control
// does not change it, an index out of range reads as centered without an exception, and the alignment moves the label
// (an image moves with it, an image alone stays centered). QUIRK (black-box observation on macOS 26.7.3).
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

@interface NSSegmentedCell (Tested)
- (void)setAlignment:(NSTextAlignment)alignment forSegment:(NSInteger)segment;
- (NSTextAlignment)alignmentForSegment:(NSInteger)segment;
- (void)setShowsMenuIndicator:(BOOL)flag forSegment:(NSInteger)segment;
- (BOOL)showsMenuIndicatorForSegment:(NSInteger)segment;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSBitmapImageRep *render(NSSegmentStyle style, NSString *label, NSImage *image, NSTextAlignment alignment) {
    NSSegmentedControl *control = [[[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 240, 32)] autorelease];
    control.segmentCount = 1;
    control.segmentStyle = style;
    [control setWidth:200 forSegment:0];
    if (label != nil)
        [control setLabel:label forSegment:0];
    if (image != nil)
        [control setImage:image forSegment:0];
    [control setAlignment:alignment forSegment:0];
    NSBitmapImageRep *rep = [control bitmapImageRepForCachingDisplayInRect:control.bounds];
    [control cacheDisplayInRect:control.bounds toBitmapImageRep:rep];
    return rep;
}

// The mean x, as a fraction of the width, of the pixels that the label and image change.
static double ink(NSSegmentStyle style, NSString *label, NSImage *image, NSTextAlignment alignment) {
    NSBitmapImageRep *with = render(style, label, image, alignment), *blank = render(style, nil, nil, alignment);
    double sum = 0;
    long count = 0;
    for (NSInteger x = 0; x < with.pixelsWide; x++)
        for (NSInteger y = 0; y < with.pixelsHigh; y++) {
            NSUInteger a[5] = {0}, b[5] = {0};
            [with getPixel:a atX:x y:y];
            [blank getPixel:b atX:x y:y];
            if (memcmp(a, b, sizeof a) != 0) {
                sum += x;
                count++;
            }
        }
    return count > 0 ? sum / count / with.pixelsWide : -1;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = [[[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)] autorelease];
        NSSegmentedCell *cell = control.cell;
        control.segmentCount = 2;
        CHECK([control alignmentForSegment:0] == NSTextAlignmentCenter);
        [control setAlignment:NSTextAlignmentRight forSegment:1];
        CHECK([control alignmentForSegment:1] == NSTextAlignmentRight && [control alignmentForSegment:0] == NSTextAlignmentCenter);
        CHECK([cell alignmentForSegment:1] == NSTextAlignmentRight);
        [cell setAlignment:NSTextAlignmentLeft forSegment:0];
        CHECK([control alignmentForSegment:0] == NSTextAlignmentLeft);
        control.alignment = NSTextAlignmentLeft;
        CHECK([control alignmentForSegment:1] == NSTextAlignmentRight);
        control.segmentCount = 3;
        CHECK([control alignmentForSegment:2] == NSTextAlignmentCenter && [control alignmentForSegment:1] == NSTextAlignmentRight);
        CHECK([control alignmentForSegment:7] == NSTextAlignmentCenter);
        CHECK([control alignmentForSegment:-1] == NSTextAlignmentCenter);
        [control setAlignment:NSTextAlignmentRight forSegment:7];
        CHECK(control.segmentCount == 3 && [control alignmentForSegment:2] == NSTextAlignmentCenter);

        CHECK(![cell showsMenuIndicatorForSegment:1]);
        [cell setShowsMenuIndicator:YES forSegment:1];
        CHECK([control showsMenuIndicatorForSegment:1] && ![control showsMenuIndicatorForSegment:0]);
        [control setShowsMenuIndicator:YES forSegment:0];
        CHECK([cell showsMenuIndicatorForSegment:0]);

        NSImage *image = [NSImage imageWithSize:NSMakeSize(10, 10) flipped:NO drawingHandler:^BOOL(NSRect r) {
            [[NSColor redColor] set];
            NSRectFill(r);
            return YES;
        }];
        NSSegmentStyle styles[] = { NSSegmentStyleRounded, NSSegmentStyleTexturedRounded, NSSegmentStyleRoundRect };
        for (int i = 0; i < 3; i++) {
            NSImage *images[] = { nil, image };
            for (int j = 0; j < 2; j++) {
                double left = ink(styles[i], @"WW", images[j], NSTextAlignmentLeft);
                double center = ink(styles[i], @"WW", images[j], NSTextAlignmentCenter);
                double right = ink(styles[i], @"WW", images[j], NSTextAlignmentRight);
                CHECK(left > 0 && left < 0.3 && center > 0.4 && center < 0.6 && right > 0.7);
                if (!(left > 0 && left < 0.3 && center > 0.4 && center < 0.6 && right > 0.7))
                    printf("style %d image %d: %f %f %f\n", (int)styles[i], j, left, center, right);
            }
        }
        double alone = ink(NSSegmentStyleRounded, nil, image, NSTextAlignmentLeft);
        CHECK(alone > 0.4 && alone < 0.6);
    }
    if (failures == 0)
        printf("PASS: NSSegmentedControl alignment\n");
    return failures ? 1 : 0;
}
