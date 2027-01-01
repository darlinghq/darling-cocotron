/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * The parts of controls under DarkAqua that had the light look: field bezels, steppers, the combo box button, table
 * headers, scrollers, the text view, slider tracks and ticks, box titles, pop-up arrows, progress and level indicators,
 * the color well. Each control is drawn on a gray of 50 and single pixels are compared with macOS.
 *
 * The expected values (test_quirk_dark_parts) are black-box measurements on macOS 10.14.4 at 1x, see NSGraphicsStyle.m.
 * Under Aqua the same controls stay dark on light (test_light_parts); their exact values are in the *-aqua tests.
 *
 * No ARC. Needs a display. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <mach-o/dyld_priv.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
static CGFloat ground = 50;

@interface Ground : NSView
@end
@implementation Ground
- (BOOL) isFlipped {
    return YES;
}
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceWhite: ground / 255 alpha: 1] setFill];
    NSRectFill(rect);
}
@end

// Draws one image or header cell with the appearance of its superview.
@interface HeaderPart : NSView {
@public
    BOOL pressed;
}
@end
@implementation HeaderPart
- (BOOL) isFlipped {
    return YES;
}
- (void) drawRect: (NSRect) rect {
    NSTableHeaderCell *cell = [[[NSTableHeaderCell alloc] initTextCell: @""] autorelease];
    [cell setHighlighted: pressed];
    [cell drawWithFrame: [self bounds] inView: self];
}
@end

static Ground *root;
static NSBitmapImageRep *drawn;

static void draw(NSView *view, CGFloat width, CGFloat height) {
    while ([[root subviews] count])
        [[[root subviews] objectAtIndex: 0] removeFromSuperview];
    [view setFrame: NSMakeRect(10, 10, width, height)];
    [root addSubview: view];
    [drawn release];
    drawn = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 200 pixelsHigh: 150 bitsPerSample: 8
                                               samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
    [root cacheDisplayInRect: [root bounds] toBitmapImageRep: drawn];
}

// The gray at a point of the view, from its upper left corner.
static int at(int x, int y) {
    NSUInteger p[4] = {0};
    [drawn getPixel: p atX: 10 + x y: 10 + y];
    return (int) p[1];
}

static void check(const char *what, int value, int expected, int tolerance) {
    BOOL ok = abs(value - expected) <= tolerance;
    printf("%s %s: %d (expected %d)\n", ok ? "PASS" : "FAIL", what, value, expected);
    failures += !ok;
}

// The lightest and the darkest gray in a part of the view.
static void range(int x, int y, int w, int h, int *darkest, int *lightest) {
    *darkest = 255;
    *lightest = 0;
    for (int j = y; j < y + h; j++)
        for (int i = x; i < x + w; i++) {
            *darkest = MIN(*darkest, at(i, j));
            *lightest = MAX(*lightest, at(i, j));
        }
}

static void test_quirk_dark_parts(void) {
    int low, high;
    NSTextField *field = [[[NSTextField alloc] init] autorelease];

    draw(field, 60, 22);
    check("field top line", at(30, 0), 71, 3);
    check("field second row", at(30, 1), 56, 3);
    check("field inside", at(30, 11), 60, 3);
    check("field side", at(0, 11), 66, 3);
    check("field bottom line", at(30, 21), 82, 3);
    [field setEnabled: NO];
    draw(field, 60, 22);
    check("disabled field inside", at(30, 11), 54, 3);
    check("disabled field bottom line", at(30, 21), 64, 3);
    [field setEnabled: YES];
    [field setBackgroundColor: [NSColor colorWithDeviceRed: 1 green: 0.8 blue: 0 alpha: 1]];
    draw(field, 60, 22);
    check("own background inside", at(30, 11), 204, 3);
    check("own background, top line", at(30, 0), 71, 3);

    field = [[[NSTextField alloc] init] autorelease];
    [field setBezeled: NO];
    [field setBordered: YES];
    draw(field, 60, 22);
    check("line border", at(30, 0), 85, 3);
    check("inside a line border", at(30, 11), 30, 3);

    NSScrollView *scroll = [[[NSScrollView alloc] init] autorelease];
    [scroll setBorderType: NSBezelBorder];
    draw(scroll, 60, 40);
    check("scroll view bezel border", at(30, 0), 85, 2);
    check("scroll view inside", at(30, 20), 30, 2);
    [scroll setBorderType: NSLineBorder];
    draw(scroll, 60, 40);
    check("scroll view line border", at(30, 0), 85, 2);
    [scroll setBorderType: NSGrooveBorder];
    draw(scroll, 60, 40);
    check("scroll view groove, outer line", at(30, 0), 22, 2);
    check("scroll view groove, inner line", at(30, 1), 52, 2);

    NSSearchField *search = [[[NSSearchField alloc] init] autorelease];
    draw(search, 120, 22);
    check("search field inside", at(60, 11), 60, 3);
    range(4, 4, 16, 14, &low, &high);
    check("search glyph is light", high > 80, 1, 0);

    NSStepper *stepper = [[[NSStepper alloc] init] autorelease];
    draw(stepper, 19, 27);
    range(0, 0, 19, 27, &low, &high);
    check("stepper chevrons", high, 230, 25);
    check("stepper body", at(4, 11), 101, 3);

    NSComboBox *combo = [[[NSComboBox alloc] init] autorelease];
    draw(combo, 110, 26);
    check("combo box field", at(40, 13), 60, 3);
    NSRect button = NSMakeRect(90, 4, 16, 16);
    range(NSMinX(button), NSMinY(button), NSWidth(button), NSHeight(button), &low, &high);
    check("combo box chevron", high, 211, 30);
    check("combo box button", at(93, 8), 101, 4);

    HeaderPart *header = [[[HeaderPart alloc] init] autorelease];
    draw(header, 100, 26);
    check("header fill", at(50, 13), 45, 2);
    check("header top line", at(50, 0), 71, 2);
    check("header bottom line", at(50, 25), 71, 2);
    check("header separator", at(99, 13), 71, 2);
    check("header separator is inset", at(99, 2), 45, 2);
    header->pressed = YES;
    draw(header, 100, 26);
    check("pressed header", at(50, 13), 70, 2);

    NSScroller *scroller = [[[NSScroller alloc] initWithFrame: NSMakeRect(0, 0, 15, 120)] autorelease];
    [scroller setScrollerStyle: NSScrollerStyleLegacy];
    [scroller setKnobProportion: 0.4];
    [scroller setDoubleValue: 0];
    [scroller setEnabled: YES];
    draw(scroller, 15, 120);
    check("scroller track", at(2, 110), 42, 2);
    check("scroller near edge", at(0, 110), 61, 2);
    check("scroller far edge", at(14, 110), 44, 2);
    check("scroller knob", at(8, 20), 106, 3);

    NSSlider *slider = [[[NSSlider alloc] init] autorelease];
    [slider setNumberOfTickMarks: 5];
    [slider setMaxValue: 1];
    [slider setDoubleValue: 0];
    draw(slider, 100, 24);
    range(30, 0, 60, 24, &low, &high);
    check("slider track and ticks are light", low, 50, 2);
    check("slider track and ticks", high, 101, 4);

    NSBox *box = [[[NSBox alloc] init] autorelease];
    [box setTitle: @"IIIIIII"];
    draw(box, 120, 70);
    range(8, 0, 60, 14, &low, &high);
    check("box title is not dark", low, 50, 4);
    check("box title is light", high > 150, 1, 0);

    NSPopUpButton *popup = [[[NSPopUpButton alloc] init] autorelease];
    [popup setBordered: NO];
    [popup addItemWithTitle: @"x"];
    draw(popup, 90, 26);
    range(60, 0, 30, 26, &low, &high);
    check("pop-up arrows are not dark", low, 50, 2);
    check("pop-up arrows are light", high > 110, 1, 0);

    NSProgressIndicator *progress = [[[NSProgressIndicator alloc] init] autorelease];
    [progress setIndeterminate: NO];
    [progress setDoubleValue: 0];
    draw(progress, 100, 20);
    range(40, 0, 20, 20, &low, &high);
    check("progress track", high, 78, 4);
    check("progress track is not dark", low, 50, 2);
    progress = [[[NSProgressIndicator alloc] init] autorelease];
    [progress setStyle: NSProgressIndicatorSpinningStyle];
    draw(progress, 32, 32);
    range(0, 0, 32, 32, &low, &high);
    check("spinning indicator", high, 162, 6);
    check("spinning indicator is not dark", low, 50, 2);

    NSLevelIndicator *level = [[[NSLevelIndicator alloc] init] autorelease];
    [[level cell] setLevelIndicatorStyle: NSContinuousCapacityLevelIndicatorStyle];
    [level setMaxValue: 10];
    draw(level, 120, 18);
    check("level indicator track", at(60, 9), 70, 3);

    NSColorWell *well = [[[NSColorWell alloc] init] autorelease];
    draw(well, 50, 30);
    check("color well outline", at(25, 0), 101, 3);
    check("color well bezel", at(25, 3), 73, 4);

    // The default colors of a text view depend on the SDK the program was built with.
    NSTextView *text = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
    BOOL follows = dyld_get_program_sdk_version() >= 0x000a0e00;
    draw(text, 100, 60);
    check(follows ? "text view background" : "text view background, old SDK", at(50, 50), follows ? 30 : 255, 2);
    [text setString: @"HHHHHH"];
    draw(text, 100, 60);
    range(0, 0, 60, 20, &low, &high);
    check("text is readable on it", high - low > 150, 1, 0);
}

static void test_light_parts(void) {
    int low, high;

    ground = 236;
    draw([[[NSTextField alloc] init] autorelease], 60, 22);
    check("light: field inside", at(30, 11), 255, 0);
    check("light: field line", at(30, 0), 189, 3);
    draw([[[HeaderPart alloc] init] autorelease], 100, 26);
    check("light: header fill", at(50, 13), 255, 0);
    check("light: header line", at(50, 0), 214, 1);
    NSBox *box = [[[NSBox alloc] init] autorelease];
    [box setTitle: @"IIIIIII"];
    draw(box, 120, 70);
    range(8, 0, 60, 14, &low, &high);
    check("light: box title is dark", low < 100, 1, 0);
    draw([[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease], 100, 60);
    check("light: text view background", at(50, 50), 255, 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        root = [[[Ground alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
        [[window contentView] addSubview: root];
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        test_quirk_dark_parts();
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        test_light_parts();
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
