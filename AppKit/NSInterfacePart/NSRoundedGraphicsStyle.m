// Copyright (C) 2026 Darling Developers
//
// The look of macOS 27, which the user can choose instead of the default one (see +[NSGraphicsStyle styleForView:]).
// It draws the controls that the evidence below shows; what it does not override looks as in the default look.

#import "NSGraphicsStyleInternal.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorSpace.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPopUpButtonCell.h>
#import <AppKit/NSWindow.h>
#include <math.h>

@implementation NSRoundedGraphicsStyle
@end

/* QUIRK: how the controls look on macOS 27 is not documented. Evidence, for everything below that says "macOS 27":
   renders of the stock controls on macOS 27.0.1 at 2x, in the light and the dark appearance, that others have
   published (the reference pictures of the open source project iamcgn/swiftui-web), measured pixel by pixel
   (tier 2). What says "macOS 27.3" is a black-box observation of the stock NSButton, NSSlider and other controls there
   (tier 2), drawn with -cacheDisplayInRect:toBitmapImageRep: in a window that is not the key window.
   The published pictures have a transparent background, so the colours below are the inks themselves and not the result on
   some window. An ink is black in the light and white in the dark appearance; its level is an alpha of 255. What
   those pictures do not show is marked GUESS. */
static NSColor *NSAquaInk(CGFloat level) {
    return [NSColor colorWithCalibratedWhite: NSAquaDrawsDark() ? 1 : 0 alpha: level / 255.0];
}

enum {
    NSAquaFillLevel = 20,         // a button, a pop-up button, a stepper
    NSAquaDisabledFillLevel = 10,
    NSAquaSelectedFillLevel = 50, // GUESS: also a pressed control
    NSAquaTrackLevel = 25,        // the track of a switch, an empty check box, a level indicator
    NSAquaInactiveOnLevel = 36,   // a switch or a check box that is on, in a window that is not the key window
    NSAquaTextLevel = 216,        // titles and glyphs
    NSAquaDisabledTextLevel = 73,
};

/* The colour moved `amount` closer to the ink, with its opacity multiplied by `alpha`. */
static NSColor *NSAquaMixInk(NSColor *color, CGFloat amount, CGFloat alpha) {
    NSColor *rgb = [color colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    CGFloat ink = NSAquaDrawsDark() ? 1 : 0;

    if (rgb == nil)
        return color;
    return [NSColor colorWithCalibratedRed: [rgb redComponent] + (ink - [rgb redComponent]) * amount
                                     green: [rgb greenComponent] + (ink - [rgb greenComponent]) * amount
                                      blue: [rgb blueComponent] + (ink - [rgb blueComponent]) * amount
                                     alpha: [rgb alphaComponent] * alpha];
}

/* Check boxes and radio buttons have the accent colour 2.4% closer to the ink, (0,120,249) and (6,126,255) in the dark appearance. */
static NSColor *NSAquaToggleAccent(BOOL pressed) {
    // GUESS: a pressed accent colour is 20% closer to the ink, as WebKit draws it on macOS
    return NSAquaMixInk([NSColor controlAccentColor], pressed ? 0.2 : 0.024, 1);
}

static NSBezierPath *NSAquaRoundedPath(NSRect rect, CGFloat radius) {
    radius = MAX(0, MIN(radius, MIN(NSWidth(rect), NSHeight(rect)) / 2));
    return [NSBezierPath bezierPathWithRoundedRect: rect xRadius: radius yRadius: radius];
}

/* The corner radius of a control of a height: 4, 5 and 6 points for the mini, small and regular sizes (16, 20 and
   24 points high). */
static CGFloat NSAquaCornerRadius(CGFloat height) {
    return MIN(height / 2, height <= 16 ? 4 : (height <= 20 ? 5 : 6));
}

/* Fills the ring between a rounded rectangle and the same one `width` points further in. */
static void NSAquaFillRing(NSRect rect, CGFloat radius, CGFloat width, NSColor *color) {
    NSBezierPath *ring = NSAquaRoundedPath(rect, radius);

    if (NSWidth(rect) <= 2 * width || NSHeight(rect) <= 2 * width)
        return;
    [ring appendBezierPath: NSAquaRoundedPath(NSInsetRect(rect, width, width), MAX(0, radius - width))];
    [ring setWindingRule: NSEvenOddWindingRule];
    [color setFill];
    [ring fill];
}

/* A chevron whose tip is at `tip` and whose arms end `half` to each side, `rise` above it (below it for a negative
   value). */
static void NSAquaAddChevron(NSBezierPath *path, NSPoint tip, CGFloat half, CGFloat rise) {
    [path moveToPoint: NSMakePoint(tip.x - half, tip.y + rise)];
    [path lineToPoint: tip];
    [path lineToPoint: NSMakePoint(tip.x + half, tip.y + rise)];
}

static void NSAquaStrokeGlyph(NSBezierPath *path, CGFloat width, NSColor *color) {
    [color setStroke];
    [path setLineWidth: width];
    [path setLineCapStyle: NSRoundLineCapStyle];
    [path setLineJoinStyle: NSRoundLineJoinStyle];
    [path stroke];
}

/* The white capsule of a switch with its soft shadow, one point below it. In the dark appearance the
   capsule is an 87% white and the shadow is stronger. The shadow is only drawn outside the capsule, in steps: the
   alpha at a point is the sum of the steps that reach it. */
static void NSAquaDrawCapsuleKnob(NSRect rect, CGFloat strength, BOOL flipped) {
    static const CGFloat spreads[5] = {4, 3.25, 2.5, 1.75, 1}, levels[5] = {1.5, 2, 2, 3, 6};
    BOOL dark = NSAquaDrawsDark();
    CGFloat radius = MIN(NSWidth(rect), NSHeight(rect)) / 2;
    NSBezierPath *knob = NSAquaRoundedPath(rect, radius);

    for (int i = 0; i < 5; i++) {
        NSRect reach = NSOffsetRect(NSInsetRect(rect, -spreads[i], -spreads[i]), 0, flipped ? 1 : -1);
        NSBezierPath *ring = NSAquaRoundedPath(reach, radius + spreads[i]);

        [ring appendBezierPath: knob];
        [ring setWindingRule: NSEvenOddWindingRule];
        [[NSColor colorWithCalibratedWhite: 0 alpha: levels[i] / 255.0 * strength * (dark ? 1.6 : 1)] setFill];
        [ring fill];
    }
    [[NSColor colorWithCalibratedWhite: dark ? 0.87 : 1 alpha: strength] setFill];
    [knob fill];
}

@implementation NSRoundedGraphicsStyle (NSColorWell)

// macOS 27: a colour well is a capsule: a ring 2.5 points wide in an ink of 22 and inside it a capsule in the colour. The
// caller clips the swatch to -colorWellSwatchPathInRect:. GUESS: a well without a border is the swatch alone with a line of
// 1 point around it, and the ring of an active well is the accent colour. Test: test_quirk_color_well in
// tests/appkit-rounded-small-controls.m
- (NSRect) drawColorWellBorderInRect: (NSRect) rect
                             enabled: (BOOL) enabled
                            bordered: (BOOL) bordered
                              active: (BOOL) active
{
    CGFloat width = bordered ? 2.5 : 1;

    NSAquaFillRing(rect, NSHeight(rect) / 2, width,
                   active && bordered ? NSAquaToggleAccent(NO) : NSAquaInk(enabled ? 22 : 11));
    return NSInsetRect(rect, width, width);
}

- (NSBezierPath *) colorWellSwatchPathInRect: (NSRect) rect {
    return NSAquaRoundedPath(rect, NSHeight(rect) / 2);
}

@end

@implementation NSRoundedGraphicsStyle (NSProgressIndicator)

// macOS 27: the bar is a capsule 8 points high, centred in the view and inset 1 point from its left and right edges. The track
// is an ink of 15 (20 in the dark appearance) with a half point line inside its edge that brings it to 32 (30). The fill is a
// capsule of its own width in the accent colour, a gray of 170 in a window that is not active. An indeterminate bar is the
// track with a piece of the fill that travels along it. Test: appkit-rounded-progress.m
static const CGFloat NSAquaProgressBarHeight = 8;

static NSRect NSAquaProgressBarRect(NSRect rect) {
    return NSMakeRect(NSMinX(rect) + 1, round(NSMidY(rect) - NSAquaProgressBarHeight / 2),
                      NSWidth(rect) - 2, NSAquaProgressBarHeight);
}

static void NSAquaDrawProgressFill(NSRect bar, NSRect fill, BOOL active) {
    [NSGraphicsContext saveGraphicsState];
    [NSAquaRoundedPath(bar, NSHeight(bar) / 2) addClip];
    [(active ? NSAquaToggleAccent(NO) : [NSColor colorWithCalibratedWhite: 170 / 255.0 alpha: 1]) setFill];
    [NSAquaRoundedPath(fill, NSHeight(fill) / 2) fill];
    [NSGraphicsContext restoreGraphicsState];
}

static void NSAquaDrawProgressTrack(NSRect bar) {
    BOOL dark = NSAquaDrawsDark();

    [NSAquaInk(dark ? 20 : 15) setFill];
    [NSAquaRoundedPath(bar, NSHeight(bar) / 2) fill];
    NSAquaFillRing(bar, NSHeight(bar) / 2, 0.5, NSAquaInk(dark ? 11 : 18));
}

- (void) drawProgressIndicatorIndeterminate: (NSRect) rect
                                   clipRect: (NSRect) clipRect
                                    bezeled: (BOOL) bezeled
                                  animation: (double) animation
{
    NSRect bar = NSAquaProgressBarRect(rect);

    // GUESS: the piece is 40% of the bar long. It enters at the left edge and leaves at the right one; at rest it is in the
    // middle.
    CGFloat length = NSWidth(bar) * 0.4, travel = NSWidth(bar) + length;
    CGFloat x = fmod(animation + 0.5, 1) * travel - length;
    BOOL active = [_view window] == nil || [[_view window] isKeyWindow];

    NSAquaDrawProgressTrack(bar);
    NSAquaDrawProgressFill(bar, NSMakeRect(NSMinX(bar) + x, NSMinY(bar), length, NSHeight(bar)), active);
}

- (void) drawProgressIndicatorDeterminate: (NSRect) rect
                                 clipRect: (NSRect) clipRect
                                  bezeled: (BOOL) bezeled
                                    value: (double) value
{
    NSRect bar = NSAquaProgressBarRect(rect);
    NSRect fill = bar;
    BOOL active = [_view window] == nil || [[_view window] isKeyWindow];

    value = MAX(0, MIN(1, value));
    // QUIRK: the filled part ends at floor(view width * fraction) counted from the left edge of the view (the
    // bar itself starts 1 point in), so it is floor(width * fraction) - 1 points wide, never negative and at
    // most the bar's width: nothing is drawn below about 1/width, a full value fills the bar,
    // and no thin sliver is drawn (the product is taken with a 1e-6 tolerance: 58 percent of 100 points is
    // 58, not 57). Not documented. Evidence: black-box renders of NSProgressIndicator at
    // 1x on macOS 10.14.4 (tier 2), the number of blue columns for every value 0 to 100 of a 0 to 100 range in
    // views 20, 37, 60, 100 and 200 points wide (vd-upstream/mac-probes/aqua-leftovers-progress-3.m); the bars of
    // macOS 27.0.1 with 30, 40, 50, 60 and 70 percent of 120 and 280 points end at the same places.
    // Test: test_quirk_progress_bar_fill in tests/appkit-rounded-progress-bar-fill.m
    fill.size.width = MAX(0, MIN(NSWidth(bar), floor(NSWidth(rect) * value + 1e-6) - 1));
    NSAquaDrawProgressTrack(bar);
    if (NSWidth(fill) > 0)
        NSAquaDrawProgressFill(bar, fill, active);
}

@end

@implementation NSRoundedGraphicsStyle (NSTableView)

static void NSRoundedHeaderFill(NSRect rect, NSColor *color) {
    [color setFill];
    NSRectFillUsingOperation(rect, NSCompositeSourceOver);
}

// macOS 27: the header and its empty remainder share the table background and a
// one-point bottom rule. The separators stop a fifth of the height from each end.
// QUIRK: each separator occupies the last point of its column, including the last
// column. Evidence: black-box renders of NSTableHeaderView on macOS 10.14.4 at 1x
// (tier 2, vd-upstream/mac-probes/aqua-table-header*.m).
// Tests: test_quirk_header_lines, test_quirk_pressed_cell and test_dark_header in appkit-rounded-table-header.m
- (void) drawTableViewHeaderInRect: (NSRect) rect
                       highlighted: (BOOL) highlighted
{
    [self drawTableViewCornerInRect: rect];
    if (highlighted && NSHeight(rect) > 1) {
        // GUESS: retain the 35/255 pressed shading and hidden separator of the
        // 10.14.4 renders, extending the highlight up to the bottom rule.
        BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
        NSRoundedHeaderFill(NSMakeRect(NSMinX(rect), NSMinY(rect) + (flipped ? 0 : 1),
                                     NSWidth(rect), NSHeight(rect) - 1), NSAquaInk(35));
    } else if (NSHeight(rect) > 8 && NSWidth(rect) >= 1) {
        NSRect separator = NSMakeRect(NSMaxX(rect) - 1, NSMinY(rect), 1, NSHeight(rect));
        NSRoundedHeaderFill(NSInsetRect(separator, 0, floor(NSHeight(rect) / 5)), NSAquaInk(26));
    }
}

// The empty space right of the last column and the corner over a legacy scroller
// have no separator. Test: test_quirk_corner_view in appkit-rounded-table-header.m
- (void) drawTableViewCornerInRect: (NSRect) rect {
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];

    NSRoundedHeaderFill(rect, [NSColor controlBackgroundColor]);
    NSRoundedHeaderFill(NSMakeRect(NSMinX(rect), flipped ? NSMaxY(rect) - 1 : NSMinY(rect),
                                 NSWidth(rect), 1), NSAquaInk(26));
}

// QUIRK: an indicator image set with -[NSTableView setIndicatorImage:inTableColumn:] is drawn as it is, except a
// template image, whose coverage is drawn in black at half opacity. Evidence: black-box renders on macOS 10.14.4
// (tier 2): an opaque 9 x 9 template image draws (128,128,128) over the white header, a red or blue one that is
// not a template draws red or blue, NSAscendingSortIndicator draws its chevron half as dark as on its own.
// GUESS: use white ink at the same strength for templates on the dark background.
// Test: appkit-rounded-table-header.m (test_quirk_indicator_image, test_dark_header)
static void NSRoundedDrawIndicator(NSImage *image, NSRect rect, CGFloat opacity) {
    if (![image isTemplate]) {
        [image drawInRect: rect
                 fromRect: NSZeroRect
                operation: NSCompositeSourceOver
                 fraction: 1.0
           respectFlipped: YES
                    hints: nil];
        return;
    }

    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextSaveGState(context);
    CGContextBeginTransparencyLayerWithRect(context, rect, NULL);
    [image drawInRect: rect
             fromRect: NSZeroRect
            operation: NSCompositeSourceOver
             fraction: 1.0
       respectFlipped: YES
                hints: nil];
    [NSAquaInk(255 * opacity) setFill];
    NSRectFillUsingOperation(rect, NSCompositeSourceIn);
    CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
}

- (void) drawTableViewHeaderIndicatorImage: (NSImage *) image inRect: (NSRect) rect {
    NSRoundedDrawIndicator(image, rect, 0.5);
}

// The primary sort chevron has the full strength.
- (void) drawSortIndicatorImage: (NSImage *) image inRect: (NSRect) rect {
    NSRoundedDrawIndicator(image, rect, 1);
}

@end

@implementation NSRoundedGraphicsStyle (NSComboBox)

- (void) drawComboBoxButtonInRect: (NSRect) rect
                          enabled: (BOOL) enabled
                         bordered: (BOOL) bordered
                          pressed: (BOOL) pressed
{
    // GUESS: use the stepper's shading for the inset button and a single
    // down chevron. Test: test_combo_box_button in appkit-rounded-small-controls.m.
    NSRect body = NSInsetRect(rect, 3, 3);

    // the button of a disabled combo box is dimmed (macOS 27.3)
    if ([_view isKindOfClass: [NSControl class]] && ![(NSControl *) _view isEnabled])
        enabled = NO;
    if (NSWidth(body) < 4 || NSHeight(body) < 4)
        return;

    if (bordered || (enabled && pressed)) {
        CGFloat level = !enabled ? NSAquaDisabledFillLevel : (pressed ? NSAquaSelectedFillLevel : NSAquaFillLevel);
        [NSAquaInk(level) setFill];
        [NSAquaRoundedPath(body, NSAquaCornerRadius(NSHeight(rect)) - 2) fill];
    }

    CGFloat half = MIN(3.5, NSWidth(body) / 4);
    CGFloat down = [[NSGraphicsContext currentContext] isFlipped] ? 1 : -1;
    NSBezierPath *chevron = [NSBezierPath bezierPath];
    NSAquaAddChevron(chevron, NSMakePoint(NSMidX(body), NSMidY(body) + down * half / 2), half, -down * half);
    NSAquaStrokeGlyph(chevron, 1.5, enabled ? [NSColor controlTextColor] : NSAquaInk(NSAquaDisabledTextLevel));
}

@end

@implementation NSRoundedGraphicsStyle (NSTextField)

// macOS 27: both bezel styles use the same one-point line. Disabling
// the field dims its text. See appkit-rounded-textfield.m and appkit-rounded-toolbar-controls.m.
static NSColor *textFieldOutlineColor(void) {
    return NSAquaInk(NSAquaDrawsDark() ? 23 : 38);
}

static NSBezierPath *textFieldBezelPath(NSRect rect, CGFloat inset) {
    if (NSWidth(rect) <= 2 * inset || NSHeight(rect) <= 2 * inset)
        return nil;
    return NSAquaRoundedPath(NSInsetRect(rect, inset, inset), NSAquaCornerRadius(NSHeight(rect)) - inset);
}

- (void) _drawBezelInRect: (NSRect) rect background: (NSColor *) background {
    // Keep the translucent outline over the parent, outside the fill.
    [background setFill];
    [textFieldBezelPath(rect, 1) fill];
    NSAquaFillRing(rect, NSAquaCornerRadius(NSHeight(rect)), 1, textFieldOutlineColor());
}

// GUESS: a scroll view uses the field's outline ink but keeps square corners.
- (void) drawTextFieldOutlineInRect: (NSRect) rect enabled: (BOOL) enabled {
    NSAquaFillRing(rect, 0, 1, textFieldOutlineColor());
}

- (void) drawTextFieldBorderInRect: (NSRect) rect bezeledNotLine: (BOOL) bezeledNotLine enabled: (BOOL) enabled {
    if (bezeledNotLine)
        [self _drawBezelInRect: rect background: [NSColor textBackgroundColor]];
    else // GUESS: plain line borders use secondary ink in both appearances.
        NSAquaFillRing(rect, 0, 1, NSAquaInk(128));
}

- (void) drawRoundedTextFieldBezelInRect: (NSRect) rect radius: (CGFloat) radius enabled: (BOOL) enabled {
    [self _drawBezelInRect: rect background: [NSColor textBackgroundColor]];
}

// The bezel has the usual background already, and a square bezel keeps it: on macOS 27.3 a text field with that bezel and a
// background colour of its own (yellow) shows the usual one, in both appearances, so its text stays readable. Test:
// test_quirk_field_bezels in tests/appkit-rounded-toolbar-controls.m
// GUESS: a search field does the same, and the background colour of a rounded bezel shows. It keeps a margin of one point inside the line and the shape of
// the bezel: a rectangle would cover the corners and, for a search field, extend beyond a bezel centred in a tall frame.
- (void) drawTextFieldBackground: (NSColor *) color
                         inFrame: (NSRect) frame
                       bezelRect: (NSRect) bezel
                         rounded: (BOOL) rounded
{
    if (!rounded || [color isEqual: [NSColor textBackgroundColor]])
        return;
    [color setFill];
    [textFieldBezelPath(bezel, 2) fill];
}

- (NSBezierPath *) textFieldFocusRingPathInRect: (NSRect) bezel {
    return textFieldBezelPath(bezel, 0);
}

// GUESS: the text-style picker shares the macOS 27 text field bezel.
- (void) drawDatePickerBezelInRect: (NSRect) rect background: (NSColor *) background enabled: (BOOL) enabled {
    [self _drawBezelInRect: rect background: background];
}

@end

@implementation NSRoundedGraphicsStyle (NSTabView)


// macOS 27: the box below the tabs is an ink of 8 with a half point line of 10 and a 4.5 point radius. The tab strip
// and a segmented control are the same: a rounded strip filled like a button, the selected segment another rounded
// rectangle over its whole height that brings the ink to 50, and a line between two segments that are both not
// selected. No part takes the accent colour or changes in a window that is not active.
// Tests: appkit-rounded-tabview.m, appkit-rounded-segmented.m, appkit-rounded-dark-segmented-tabs.m
- (void) drawTabViewBoxInRect: (NSRect) rect {
    [NSAquaInk(8) setFill];
    [NSAquaRoundedPath(rect, 4.5) fill];
    NSAquaFillRing(rect, 4.5, 0.5, NSAquaInk(10));
}

- (void) drawTabStripInRect: (NSRect) rect enabled: (BOOL) enabled {
    [NSAquaInk(enabled ? NSAquaFillLevel : NSAquaDisabledFillLevel) setFill];
    [NSAquaRoundedPath(rect, NSAquaCornerRadius(NSHeight(rect))) fill];
}

- (void) drawSelectedTabInRect: (NSRect) rect stripRect: (NSRect) stripRect active: (BOOL) active enabled: (BOOL) enabled {
    // over the strip: 1 - (1 - 50/255) / (1 - 20/255)
    [NSAquaInk(enabled ? 32.6 : 16) setFill];
    [NSAquaRoundedPath(rect, NSAquaCornerRadius(NSHeight(rect))) fill];
}

- (void) drawTabDividerInRect: (NSRect) rect {
    // an ink of 75 with the strip under it, a quarter of the strip's height shorter at each end; rect is already a
    // point shorter there
    NSRect line = NSInsetRect(rect, 0, -1);

    [NSAquaInk(60) setFill];
    NSRectFillUsingOperation(NSInsetRect(line, 0, floor(NSHeight(line) / 4)), NSCompositeSourceOver);
}

- (void) drawSegmentsInRect: (NSRect) rect
                     widths: (const CGFloat *) widths
                   selected: (const BOOL *) selected
                      count: (NSInteger) count
                     active: (BOOL) active
                    enabled: (BOOL) enabled
{
    CGFloat x = NSMinX(rect);

    [self drawTabStripInRect: rect enabled: enabled];
    for (NSInteger i = 0; i < count; x += widths[i++]) {
        if (selected[i])
            [self drawSelectedTabInRect: NSMakeRect(x, NSMinY(rect), widths[i], NSHeight(rect))
                              stripRect: rect
                                 active: active
                                enabled: enabled];
        else if (i > 0 && !selected[i - 1])
            [self drawTabDividerInRect: NSMakeRect(x, NSMinY(rect) + 1, 1, NSHeight(rect) - 2)];
    }
}

// The selected segment has no accent colour, so its label looks like the others.
- (NSColor *) segmentColorWhenSelected: (BOOL) selected active: (BOOL) active enabled: (BOOL) enabled forImage: (BOOL) forImage {
    if (forImage)
        return NSAquaInk(255 * (enabled ? 0.85 : 0.35));
    return enabled ? [NSColor controlTextColor] : [NSColor disabledControlTextColor];
}

- (NSColor *) tabLabelColorWhenSelected: (BOOL) selected active: (BOOL) active {
    return [NSColor controlTextColor];
}

// GUESS: a textured segmented control is drawn like the others.
- (void) drawTexturedSegmentsInRect: (NSRect) rect
                             square: (BOOL) square
                             widths: (const CGFloat *) widths
                           selected: (const BOOL *) selected
                              count: (NSInteger) count
                            enabled: (BOOL) enabled
                            flipped: (BOOL) flipped
                        controlSize: (NSControlSize) controlSize
{
    [self drawSegmentsInRect: rect widths: widths selected: selected count: count active: YES enabled: enabled];
}

- (NSRect) texturedSegmentLabelRectForRect: (NSRect) rect flipped: (BOOL) flipped {
    return rect;
}

- (NSColor *) texturedSegmentColorWhenSelected: (BOOL) selected enabled: (BOOL) enabled {
    return enabled ? [NSColor controlTextColor] : [NSColor disabledControlTextColor];
}

@end

@implementation NSRoundedGraphicsStyle (NSToggle)

// macOS 27: flat rounded check box / circle radio button in translucent ink when off and accent colour when on or mixed
// (macOS 27.3: an ink of 36 with a mark in an ink of 222 in a window that is not the key window), with white marks (disabled
// ink when disabled). Compact sizes remain 14, 12, 10 (check box)
// and 16, 14, 10 (radio). Test: appkit-rounded-button.m

static NSBezierPath *NSAquaToggleBoxPath(NSRect box, BOOL radio) {
    return NSAquaRoundedPath(box, radio ? NSWidth(box) / 2 : NSWidth(box) * 5 / 16);
}

static void NSRoundedDrawToggle(NSRect rect, BOOL radio, NSInteger state, BOOL highlighted, BOOL enabled, BOOL active,
                                NSControlSize controlSize)
{
    CGFloat size = NSAquaToggleBoxSize(radio, controlSize), scale = size / 16;
    NSRect box = NSAquaSnapToDevicePixels([[NSGraphicsContext currentContext] graphicsPort],
                                          NSAquaToggleBoxRect(rect, radio, controlSize));
    BOOL marked = state != NSOffState;
    // a disabled button shows no pressed look
    BOOL pressed = highlighted && enabled;

    if (marked && enabled && active)
        [NSAquaToggleAccent(pressed) setFill];
    else if (marked && enabled)
        [NSAquaInk(pressed ? NSAquaSelectedFillLevel : NSAquaInactiveOnLevel) setFill];
    else if (enabled)
        [NSAquaInk(pressed ? NSAquaSelectedFillLevel : NSAquaTrackLevel) setFill];
    else
        [NSAquaInk(marked ? 18 : 13) setFill];
    [NSAquaToggleBoxPath(box, radio) fill];
    if (!marked)
        return;

    NSColor *mark = !enabled ? NSAquaInk(NSAquaDisabledTextLevel) : (active ? [NSColor whiteColor] : NSAquaInk(222));
    NSBezierPath *path = [NSBezierPath bezierPath];

    if (state == NSMixedState) {
        CGFloat length = 8 * scale;
        NSRect bar = NSAquaSnapToDevicePixels([[NSGraphicsContext currentContext] graphicsPort],
                                              NSMakeRect(NSMidX(box) - length / 2, NSMidY(box) - 1, length, 2));

        [mark setFill];
        [NSAquaRoundedPath(bar, 1) fill];
    } else if (radio) {
        CGFloat r = 2.75 * scale;

        [mark setFill];
        [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(NSMidX(box) - r, NSMidY(box) - r, 2 * r, 2 * r)] fill];
    } else {
        [path moveToPoint: NSMakePoint(NSMinX(box) + 4 * scale, NSMaxY(box) - 8.1 * scale)];
        [path lineToPoint: NSMakePoint(NSMinX(box) + 7.2 * scale, NSMaxY(box) - 11.6 * scale)];
        [path lineToPoint: NSMakePoint(NSMinX(box) + 11.9 * scale, NSMaxY(box) - 4 * scale)];
        NSAquaStrokeGlyph(path, 2.1 * scale, mark);
    }
}

// The finished images are cached by their accent colour.
static unsigned NSRoundedToggleVariant(void) {
    NSColor *accent = [[NSColor controlAccentColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];

    return (unsigned) lround([accent redComponent] * 255) << 16 | (unsigned) lround([accent greenComponent] * 255) << 8 |
           (unsigned) lround([accent blueComponent] * 255);
}

- (void) drawCheckBoxInRect: (NSRect) rect
                      state: (NSInteger) state
                highlighted: (BOOL) highlighted
                    enabled: (BOOL) enabled
                     active: (BOOL) active
                controlSize: (NSControlSize) controlSize
{
    NSAquaDrawToggleWith(NSRoundedDrawToggle, NSRoundedToggleVariant(), rect, NO, state, highlighted, enabled, active, controlSize);
}

- (void) drawRadioButtonInRect: (NSRect) rect
                         state: (NSInteger) state
                   highlighted: (BOOL) highlighted
                       enabled: (BOOL) enabled
                        active: (BOOL) active
                   controlSize: (NSControlSize) controlSize
{
    NSAquaDrawToggleWith(NSRoundedDrawToggle, NSRoundedToggleVariant(), rect, YES, state, highlighted, enabled, active, controlSize);
}

- (NSBezierPath *) toggleBoxPathInRect: (NSRect) rect radio: (BOOL) radio controlSize: (NSControlSize) controlSize {
    return NSAquaToggleBoxPath(NSAquaToggleBoxRect(rect, radio, controlSize), radio);
}

// macOS 27: the track of a switch is a capsule, the accent colour when it is on and an ink of 25 when it is off (on, in a
// window that is not active, 36), with a white capsule as its knob that is 2 points inside the track and 32 of 54 points
// of its length (21 of 36 at the mini size, 1.5 points inside).
// GUESS: a disabled switch is drawn at half strength. Test: appkit-rounded-switch-look.m
- (void) drawSwitchInRect: (NSRect) track on: (BOOL) on enabled: (BOOL) enabled active: (BOOL) active flipped: (BOOL) flipped {
    CGFloat strength = enabled ? 1 : 0.5, height = NSHeight(track), inset = height < 18 ? 1.5 : 2;
    NSRect knob = NSInsetRect(track, inset, inset);

    knob.size.width = MAX(NSHeight(knob), round(NSWidth(track) * 0.59));
    if (on)
        knob.origin.x = NSMaxX(track) - inset - NSWidth(knob);
    [(on && active ? NSAquaMixInk([NSColor controlAccentColor], 0, strength)
                   : NSAquaInk((on ? NSAquaInactiveOnLevel : NSAquaTrackLevel) * strength)) setFill];
    [NSAquaRoundedPath(track, height / 2) fill];
    [NSGraphicsContext saveGraphicsState];
    // a disabled knob is translucent: only its own colour shows over the track
    NSAquaDrawCapsuleKnob(knob, enabled ? 1 : 0.6, flipped);
    [NSGraphicsContext restoreGraphicsState];
}

@end

@implementation NSRoundedGraphicsStyle (NSPushButton)

// macOS 27: a push button is a flat rounded rectangle without an outline or a shadow. A plain one is an ink of 20 (10 when
// disabled); a prominent one, the default button of the active window and a button that is on, has the accent colour, or
// its own bezel colour, and a white title; disabled that colour is at 69% (176 of 255). The large control sizes are
// capsules. macOS 27.3: no button has a colour in a window that is not the key window, one that is on is an ink of 32.
// GUESS: pressed, the ink is 50 and a colour is 20% closer to the ink, as WebKit draws it on macOS.
// Test: appkit-rounded-button.m
- (void) drawPushButtonInRect: (NSRect) rect
                    defaulted: (BOOL) defaulted
                      pressed: (BOOL) pressed
                           on: (BOOL) on
                      enabled: (BOOL) enabled
                       active: (BOOL) active
                   bezelColor: (NSColor *) color
                  controlSize: (NSControlSize) controlSize
{
    BOOL capsule = controlSize == NSControlSizeLarge || controlSize == NSControlSizeExtraLarge;

    if (NSWidth(rect) < 2 || NSHeight(rect) < 4)
        return;
    pressed = pressed && enabled;
    if (active && (defaulted || on || color != nil))
        [NSAquaMixInk(color != nil ? color : [NSColor controlAccentColor], pressed ? 0.2 : 0, enabled ? 1 : 176 / 255.0) setFill];
    else
        [NSAquaInk(!enabled ? NSAquaDisabledFillLevel
                            : (pressed ? NSAquaSelectedFillLevel : (on ? 32 : NSAquaFillLevel))) setFill];
    [NSAquaRoundedPath(rect, capsule ? NSHeight(rect) / 2 : NSAquaCornerRadius(NSHeight(rect))) fill];
}

- (CGFloat) roundedPushBezelHeightForControlSize: (NSControlSize) controlSize {
    // the heights that -cellSize gives the large sizes (macOS 26.7.3, appkit-button-metrics-events.m)
    if (controlSize == NSControlSizeLarge)
        return 28;
    if (controlSize == NSControlSizeExtraLarge)
        return 36;
    return [super roundedPushBezelHeightForControlSize: controlSize];
}

- (NSBezierPath *) pushButtonFocusRingPathInRect: (NSRect) rect
                                         flipped: (BOOL) flipped
                                     controlSize: (NSControlSize) controlSize
{
    BOOL capsule = controlSize == NSControlSizeLarge || controlSize == NSControlSizeExtraLarge;

    return NSAquaRoundedPath(rect, capsule ? NSHeight(rect) / 2 : NSAquaCornerRadius(NSHeight(rect)));
}

- (BOOL) drawSquareButtonBezelInRect: (NSRect) rect pressed: (BOOL) pressed on: (BOOL) on enabled: (BOOL) enabled {
    [self drawTexturedBezelInRect: rect square: YES pressed: pressed on: on enabled: enabled controlSize: NSRegularControlSize];
    return YES;
}

static CGFloat linearChannel(CGFloat c) {
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}

// Choose whichever of black and white has better contrast on an arbitrary tint.
// https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html
static NSColor *buttonInkForTint(NSColor *tint) {
    NSColor *rgb = [tint colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    if (rgb == nil)
        return [NSColor controlTextColor];
    if ([rgb alphaComponent] < 1)
        rgb = [rgb blendedColorWithFraction: 1 - [rgb alphaComponent] ofColor: [NSColor windowBackgroundColor]] ?: rgb;
    CGFloat l = 0.2126 * linearChannel([rgb redComponent]) + 0.7152 * linearChannel([rgb greenComponent])
              + 0.0722 * linearChannel([rgb blueComponent]);
    return (l + 0.05) / 0.05 > 1.05 / (l + 0.05) ? [NSColor blackColor] : [NSColor whiteColor];
}

// The colour of what is drawn on the bezel of a rounded push button that is filled with a colour, nil for a plain one.
static NSColor *filledButtonInk(NSButtonCell *cell, NSView *view) {
    if (![cell isBordered] || [cell bezelStyle] != NSRoundedBezelStyle || [cell isKindOfClass: [NSPopUpButtonCell class]] ||
        ![[view window] isKeyWindow])
        return nil;

    NSColor *color = [cell _roundedButtonBezelColorInView: view];
    if (color != nil) {
        BOOL pressed = [cell isEnabled] && [cell _aquaBezelPressed];

        return buttonInkForTint(NSAquaMixInk(color, pressed ? 0.2 : 0, [cell isEnabled] ? 1 : 176 / 255.0));
    }
    if ([[view window] defaultButtonCell] == cell || [cell _pushBezelOn])
        return [NSColor whiteColor];
    return nil;
}

- (NSColor *) titleColorForButtonCell: (NSButtonCell *) cell inView: (NSView *) view hasImage: (BOOL) hasImage {
    NSColor *ink = filledButtonInk(cell, view);

    return ink == nil || [cell isEnabled] ? ink : [ink colorWithAlphaComponent: 0.5];
}

- (NSColor *) templateImageColorForButtonCell: (NSButtonCell *) cell inView: (NSView *) view {
    return filledButtonInk(cell, view) ?: NSAquaInk(255 * 0.8);
}

@end

@implementation NSRoundedGraphicsStyle (NSPopUpButton)

// The chevrons of a pop-up button, up over down, or the one down chevron of a pull-down button, near the right edge.
// macOS 27, for the mini, small, regular and large sizes: they are 4.75, 4.75, 7 and 7.75 points wide, end 7, 9, 10.5
// and 11.5 points before the edge, are 2.5 (mini and small) or 3.5 points high, start about 1.4 and 2.3 points from the
// middle and are drawn with a line of 1.25 or 1.5 points. A pull-down chevron is half as wide as it is high.
static void NSAquaDrawPopUpChevrons(NSRect body, BOOL pullsDown, BOOL enabled, NSControlSize controlSize) {
    BOOL small = controlSize == NSSmallControlSize || controlSize == NSMiniControlSize;
    CGFloat half = small ? 2.4 : 3.5, rise = small ? 2.5 : 3.5, gap = small ? 1.4 : 2.3;
    CGFloat trailing = controlSize == NSMiniControlSize ? 7 : (controlSize == NSSmallControlSize ? 9 : 10.5);
    CGFloat x = NSMaxX(body) - trailing - half, y = NSMidY(body);
    NSBezierPath *chevrons = [NSBezierPath bezierPath];

    if (pullsDown)
        NSAquaAddChevron(chevrons, NSMakePoint(x, y - rise / 2), half, rise);
    else {
        NSAquaAddChevron(chevrons, NSMakePoint(x, y + gap + rise), half, -rise);
        NSAquaAddChevron(chevrons, NSMakePoint(x, y - gap - rise), half, rise);
    }
    NSAquaStrokeGlyph(chevrons, small ? 1.25 : 1.5, NSAquaInk(enabled ? NSAquaTextLevel : NSAquaDisabledTextLevel));
}

// macOS 27: a pop-up or pull-down button is a push button with its chevrons; there is no coloured cap.
// Test: appkit-rounded-popup.m
- (void) drawPopUpButtonInRect: (NSRect) rect
                     pullsDown: (BOOL) pullsDown
                       pressed: (BOOL) pressed
                       enabled: (BOOL) enabled
                        active: (BOOL) active
                   controlSize: (NSControlSize) controlSize
{
    [self drawPushButtonInRect: rect defaulted: NO pressed: pressed on: NO enabled: enabled active: active bezelColor: nil
                   controlSize: controlSize];
    NSAquaDrawPopUpChevrons(rect, pullsDown, enabled, controlSize);
}

- (BOOL) drawPopUpArrowsInRect: (NSRect) rect
                     pullsDown: (BOOL) pullsDown
                       enabled: (BOOL) enabled
                   controlSize: (NSControlSize) controlSize
{
    NSRect body = rect;

    body.size.width += controlSize == NSMiniControlSize ? 3 : 4;
    NSAquaDrawPopUpChevrons(body, pullsDown, enabled, controlSize);
    return YES;
}

@end

@implementation NSRoundedGraphicsStyle (NSBox)

// macOS 27: a group box is an ink of 8 without an outline and with a radius of 12 points. Test: appkit-rounded-box.m
- (void) drawAquaBoxInRect: (NSRect) rect {
    [NSAquaInk(8) setFill];
    [NSAquaRoundedPath(rect, 12) fill];
}

- (NSColor *) boxTitleColor {
    return [NSColor controlTextColor];
}

@end

@implementation NSRoundedGraphicsStyle (NSSearchField)

// QUIRK: search glyph geometry from macOS 10.14.4 at 1x (tier 2),
// probes aqua-toolbar.m and aqua-toolbar-2.m. Test: test_quirk_search_glyphs
// in appkit-rounded-toolbar-controls.m.

- (void) drawSearchGlyphInRect: (NSRect) rect controlSize: (NSControlSize) controlSize {
    // the radius of the ring (to the middle of its line), how far its centre is above the middle of the rect,
    // and how far the end of the handle is from the centre, for the regular, small and mini sizes
    static const CGFloat radii[3] = {4.5, 3.5, 2.5}, raise[3] = {1, 0.5, 0.5}, reach[3] = {9.4, 8.1, 5.5};
    int index = NSAquaSizeIndex(controlSize);
    // "down" is the direction of increasing y when looking at the glyph: +1 in a flipped coordinate system
    CGFloat down = [[NSGraphicsContext currentContext] isFlipped] ? 1 : -1;
    CGFloat r = radii[index];
    NSPoint center = NSMakePoint(NSMinX(rect) + 7, NSMidY(rect) - down * raise[index]);
    NSBezierPath *glass = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(center.x - r, center.y - r, 2 * r, 2 * r)];
    NSBezierPath *handle = [NSBezierPath bezierPath];
    CGFloat start = (r + 0.5) * M_SQRT1_2, end = reach[index] * M_SQRT1_2;

    // GUESS: mirror the light glyph opacities in the dark appearance.
    [NSAquaInk(0.7 * 255) setStroke];
    [glass setLineWidth: 1];
    [glass stroke];
    [handle moveToPoint: NSMakePoint(center.x + start, center.y + down * start)];
    [handle lineToPoint: NSMakePoint(center.x + end, center.y + down * end)];
    [handle setLineWidth: index == 0 ? 1.5 : 1.2];
    [handle setLineCapStyle: NSButtLineCapStyle];
    [handle stroke];
}

- (void) drawSearchCancelGlyphInRect: (NSRect) rect controlSize: (NSControlSize) controlSize {
    static const CGFloat diameters[3] = {14, 11, 9};
    int index = NSAquaSizeIndex(controlSize);
    CGFloat d = MIN(diameters[index], MIN(NSWidth(rect), NSHeight(rect)));
    NSRect disc = NSMakeRect(NSMidX(rect) - d / 2, NSMidY(rect) - d / 2, d, d);
    NSBezierPath *cross = [NSBezierPath bezierPath];
    CGFloat r = d * 3 / 14;

    [NSAquaInk(0.5 * 255) setFill];
    [[NSBezierPath bezierPathWithOvalInRect: disc] fill];
    [cross moveToPoint: NSMakePoint(NSMidX(disc) - r, NSMidY(disc) - r)];
    [cross lineToPoint: NSMakePoint(NSMidX(disc) + r, NSMidY(disc) + r)];
    [cross moveToPoint: NSMakePoint(NSMidX(disc) - r, NSMidY(disc) + r)];
    [cross lineToPoint: NSMakePoint(NSMidX(disc) + r, NSMidY(disc) - r)];
    [[NSColor textBackgroundColor] setStroke];
    [cross setLineWidth: MAX(1, 1.25 * d / 14)];
    [cross setLineCapStyle: NSButtLineCapStyle];
    [cross stroke];
}

@end

@implementation NSRoundedGraphicsStyle (NSTexturedControls)

// GUESS: the published pictures of macOS 27 show no textured, recessed or round-rect button. They are drawn from the same
// inks as a push button: a textured and a round-rect button is a push button of its own height, its on state the selected
// segment; a recessed button uses the same translucent ink, with 36 in its on state.
// Known difference: on macOS 27.3 the bezels of textured buttons are white with a faint outline, and a small square button
// keeps a rectangular bezel with a gradient.
// Tests: appkit-rounded-toolbar-controls.m, appkit-rounded-recessed-pulldown-controls.m
- (void) drawTexturedBezelInRect: (NSRect) rect
                          square: (BOOL) square
                         pressed: (BOOL) pressed
                              on: (BOOL) on
                         enabled: (BOOL) enabled
                     controlSize: (NSControlSize) controlSize
{
    if (NSWidth(rect) < 2 || NSHeight(rect) < 4)
        return;
    [NSAquaInk(!enabled ? NSAquaDisabledFillLevel : (pressed || on ? NSAquaSelectedFillLevel : NSAquaFillLevel)) setFill];
    [NSAquaRoundedPath(rect, NSAquaCornerRadius(NSHeight(rect))) fill];
}

- (void) drawRoundRectBezelInRect: (NSRect) rect filled: (BOOL) filled enabled: (BOOL) enabled {
    [self drawTexturedBezelInRect: rect square: NO pressed: NO on: filled enabled: enabled controlSize: NSRegularControlSize];
}

- (void) drawRecessedBezelInRect: (NSRect) rect pressed: (BOOL) pressed on: (BOOL) on controlSize: (NSControlSize) controlSize {
    [NSAquaInk(pressed ? NSAquaSelectedFillLevel : (on ? 36 : NSAquaFillLevel)) setFill];
    [NSAquaRoundedPath(rect, NSAquaCornerRadius(NSHeight(rect))) fill];
}

// QUIRK: a textured pop-up button shows two dark chevrons (up over down) near its right edge and a pull-down one
// down chevron, in the colour of the title (black at 65%, 30% disabled), on the textured bezel. The chevrons are
// centred 8.5, 7.5 and 6.5 points from the right edge (regular, small, mini), 6 points wide (4 for a mini pop-up),
// 3 points high (2), and 2.5, 1.5 and 2 points above and below the middle; a pull-down chevron is centred on the
// middle. Not documented. Evidence: black-box renders of NSPopUpButton with the textured rounded bezel style on
// macOS 10.14.4 at 1x (tier 2), probe mac-probes/aqua-toolbar.m of the research notes.
// Test: appkit-rounded-toolbar-controls.m (test_quirk_textured_popup)
- (void) drawTexturedPopUpArrowsInRect: (NSRect) rect
                             pullsDown: (BOOL) pullsDown
                               enabled: (BOOL) enabled
                           controlSize: (NSControlSize) controlSize
{
    // closer to the edge than in a push button, because the room the title leaves for them is smaller
    NSRect body = rect;

    body.size.width += controlSize == NSMiniControlSize ? 3 : 4;
    NSAquaDrawPopUpChevrons(body, pullsDown, enabled, controlSize == NSRegularControlSize ? NSSmallControlSize : controlSize);
}

@end

@implementation NSRoundedGraphicsStyle (NSSlider)

// macOS 27: the track of a slider is 6 points thick with round ends, an ink of 25, and the accent colour from the minimum to
// the knob, an ink of 37 when it is disabled (macOS 27.3: 58 in a window that is not the key window). The knob is a white capsule,
// 20 points along the slider and 16 across it, also in a disabled slider; tick marks are dots of 2 points in an ink of 52.
// Test: appkit-rounded-slider.m, test_quirk_slider_* in tests/appkit-rounded-small-controls.m
- (void) drawAquaSliderTrackInRect: (NSRect) rect fillRect: (NSRect) fillRect enabled: (BOOL) enabled active: (BOOL) active {
    CGFloat radius = MIN(NSWidth(rect), NSHeight(rect)) / 2;
    BOOL filled = NSWidth(fillRect) > 0 && NSHeight(fillRect) > 0;

    if (filled) {
        // the two parts do not lie over each other
        [NSGraphicsContext saveGraphicsState];
        NSBezierPath *rest = [NSBezierPath bezierPathWithRect: NSInsetRect(rect, -1, -1)];
        [rest appendBezierPathWithRect: fillRect];
        [rest setWindingRule: NSEvenOddWindingRule];
        [rest addClip];
    }
    [NSAquaInk(enabled ? NSAquaTrackLevel : 13) setFill];
    [NSAquaRoundedPath(rect, radius) fill];
    if (!filled)
        return;
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext saveGraphicsState];
    [NSBezierPath clipRect: fillRect];
    [(enabled ? (active ? NSAquaToggleAccent(NO) : NSAquaInk(58)) : NSAquaInk(37)) setFill];
    [NSAquaRoundedPath(rect, radius) fill];
    [NSGraphicsContext restoreGraphicsState];
}

- (void) drawAquaSliderKnobInRect: (NSRect) rect
                         pointing: (NSInteger) pointing
                          enabled: (BOOL) enabled
                          flipped: (BOOL) flipped
{
    NSAquaDrawCapsuleKnob(rect, 1, flipped);
}

// GUESS: the small knob is 15 x 12 points and the mini one 13 x 10, on a track 4 points thick.
- (NSAquaSliderGeometry) sliderGeometryForControlSize: (NSControlSize) controlSize
                                             vertical: (BOOL) vertical
                                            tickMarks: (NSInteger) tickMarks
{
    // index: [vertical][tickMarks][control size]
    static const CGFloat knobTop[2][3][3] = {{{1, 1, 1}, {1, 1, 1}, {6, 5, 4}}, {{1, 1, 2}, {1, 1, 1}, {6, 5, 4}}};
    static const CGFloat trackTop[2][3][3] = {{{6, 5, 4}, {6, 5, 4}, {11, 9, 7}}, {{6, 5, 5}, {6, 5, 4}, {11, 9, 7}}};
    static const CGFloat tickTop[2][3][3] = {{{0, 0, 0}, {19, 14, 11}, {2, 2, 1}}, {{0, 0, 0}, {18, 13, 10}, {2, 2, 1}}};
    static const CGFloat widths[3] = {20, 15, 13}, lengths[3] = {16, 12, 10};
    int z = NSAquaSizeIndex(controlSize), v = vertical ? 1 : 0;
    NSAquaSliderGeometry g;

    g.knobWidth = widths[z];
    g.knobLength = lengths[z];
    g.trackThickness = z == 0 ? 6 : 4;
    g.knobTop = knobTop[v][tickMarks][z];
    g.trackTop = trackTop[v][tickMarks][z];
    g.tickTop = tickTop[v][tickMarks][z];
    g.tickLength = 2;
    g.tickWidth = 2;
    // macOS 27.3. Test: appkit-rounded-slider.m
    g.fillsWithTickMarks = YES;
    return g;
}

- (void) drawAquaSliderTickInRect: (NSRect) rect {
    [NSAquaInk(52) setFill];
    [NSAquaRoundedPath(rect, MIN(NSWidth(rect), NSHeight(rect)) / 2) fill];
}

// GUESS: a circular slider is a disc like the knob of a linear slider with a dot for its value.
// Test: test_quirk_circular_slider in tests/appkit-rounded-small-controls.m
- (void) drawAquaCircularSliderInRect: (NSRect) rect knobRect: (NSRect) knobRect enabled: (BOOL) enabled flipped: (BOOL) flipped {
    NSAquaDrawCapsuleKnob(rect, 1, flipped);
    [[NSColor colorWithCalibratedWhite: 0 alpha: enabled ? 0.55 : 0.25] setFill];
    [[NSBezierPath bezierPathWithOvalInRect: knobRect] fill];
}

@end

@implementation NSRoundedGraphicsStyle (NSStepper)

// macOS 27: a stepper is one rounded rectangle, an ink of 20 (10 when disabled) with a radius of a quarter of its height, a line of
// 52 across its middle that ends 3 points (2 at the mini size) before its sides, and two chevrons in an ink of 137, 55% of
// its width (11 of 20 points) wide and nearly half as high, with a line 1.5 points wide.
// GUESS: a pressed half has an ink of 50. Test: test_quirk_stepper in tests/appkit-rounded-small-controls.m
- (void) drawAquaStepperInRect: (NSRect) rect
                   controlSize: (NSControlSize) controlSize
                       enabled: (BOOL) enabled
                 upHighlighted: (BOOL) upHighlighted
               downHighlighted: (BOOL) downHighlighted
{
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
    CGFloat w = NSWidth(rect), h = NSHeight(rect), down = flipped ? 1 : -1;
    CGFloat inset = controlSize == NSMiniControlSize ? 2 : 3;
    CGFloat half = MIN(w * 0.275, h * 0.2), rise = half * 0.9;
    // the line lies on whole points
    NSRect line = NSMakeRect(NSMinX(rect) + inset, floor(NSMidY(rect)), w - 2 * inset, 1);
    NSBezierPath *body = NSAquaRoundedPath(rect, MIN(NSAquaCornerRadius(h), w / 2.6));
    NSBezierPath *chevrons = [NSBezierPath bezierPath];

    [NSAquaInk(enabled ? NSAquaFillLevel : NSAquaDisabledFillLevel) setFill];
    [body fill];
    if (enabled && (upHighlighted || downHighlighted)) {
        BOOL lower = upHighlighted == flipped; // the half with the smaller y
        NSRect part = NSMakeRect(NSMinX(rect), lower ? NSMinY(rect) : NSMidY(rect), w, h / 2);

        [NSGraphicsContext saveGraphicsState];
        [NSBezierPath clipRect: part];
        [NSAquaInk(32.6) setFill];
        [body fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    [NSAquaInk((enabled ? 35 : 20)) setFill];
    NSRectFillUsingOperation(line, NSCompositeSourceOver);
    for (int i = 0; i < 2; i++) {
        CGFloat side = i == 0 ? -down : down; // up is against the direction of down
        CGFloat middle = NSMidY(rect) + side * h * 0.25;

        NSAquaAddChevron(chevrons, NSMakePoint(NSMidX(rect), middle + side * rise / 2), half, -side * rise);
    }
    NSAquaStrokeGlyph(chevrons, MIN(1.5, w / 11), NSAquaInk(enabled ? 137 : NSAquaDisabledTextLevel));
}

@end

@implementation NSRoundedGraphicsStyle (NSProgressSpinner)

// macOS 27: a spinning indicator has 8 spokes with round ends, 4 points wide and 10 long at the 32 point size, that end at the
// edge of the square. The leading one is an ink of 70 and each one behind it is 9 less. A determinate one is a ring 5 points
// wide in an ink of 13 with an arc of 70, clockwise from the top. (It was 12 spokes and a wedge before macOS 11.)
// Test: test_quirk_spinning_indicator in tests/appkit-rounded-small-controls.m
- (void) drawSpinningProgressIndicatorInRect: (NSRect) rect phase: (NSInteger) phase {
    CGFloat side = MIN(NSWidth(rect), NSHeight(rect)), unit = side / 32;
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];

    for (int i = 0; i < 8; i++) {
        // the spoke `i` steps clockwise from the top; those behind the leading one are fainter
        int behind = (int) (((phase - i) % 8 + 8) % 8);
        double angle = i * M_PI / 4;
        CGFloat dx = sin(angle), dy = cos(angle) * (flipped ? -1 : 1);
        NSPoint centre = NSMakePoint(NSMidX(rect), NSMidY(rect));
        NSBezierPath *spoke = [NSBezierPath bezierPath];

        [spoke moveToPoint: NSMakePoint(centre.x + dx * 8 * unit, centre.y + dy * 8 * unit)];
        [spoke lineToPoint: NSMakePoint(centre.x + dx * 14 * unit, centre.y + dy * 14 * unit)];
        NSAquaStrokeGlyph(spoke, 4 * unit, NSAquaInk((70 - 8.9 * behind) * (NSAquaDrawsDark() ? 1.6 : 1)));
    }
}

- (NSInteger) spinningProgressPhaseForAnimation: (double) animation {
    NSInteger phase = (NSInteger) floor(animation * 8 + 1e-9) % 8;

    return phase < 0 ? phase + 8 : phase;
}

// GUESS: at the documented default animationDelay of 5/60 s
// (https://developer.apple.com/documentation/appkit/nsprogressindicator/animationdelay), a spinning indicator advances by
// one of its 8 spokes per step (2/3 s per turn) and an indeterminate bar crosses one cycle in 18 steps (1.5 s per cycle),
// independent of the width of the view. A fixed step keeps -setAnimationDelay: slowing or speeding the animation.
// Test: appkit-rounded-progress-animation-timing.m
- (double) progressAnimationAfter: (double) animation width: (CGFloat) width spinning: (BOOL) spinning {
    animation += spinning ? 1.0 / 8.0 : 1.0 / 18.0;
    if (animation >= 1.0 - 1e-9)
        animation -= floor(animation + 1e-9);
    return MAX(animation, 0.0);
}

- (void) drawSpinningProgressPieInRect: (NSRect) rect value: (double) value flipped: (BOOL) flipped {
    CGFloat side = MIN(NSWidth(rect), NSHeight(rect)), width = side * 5 / 32, r = (side - width) / 2;
    NSPoint centre = NSMakePoint(NSMidX(rect), NSMidY(rect));

    value = MAX(0, MIN(1, value));
    for (int part = 0; part < 2; part++) {
        double end = part == 0 ? 1 : value;
        NSBezierPath *arc = [NSBezierPath bezierPath];

        if (end <= 0)
            continue;
        if (end >= 1)
            [arc appendBezierPathWithOvalInRect: NSMakeRect(centre.x - r, centre.y - r, 2 * r, 2 * r)];
        else // angles grow clockwise on the screen in a flipped coordinate system
            [arc appendBezierPathWithArcWithCenter: centre radius: r startAngle: flipped ? -90 : 90
                                          endAngle: flipped ? -90 + 360 * end : 90 - 360 * end clockwise: !flipped];
        NSAquaStrokeGlyph(arc, width, NSAquaInk(part == 0 ? 13 : (NSAquaDrawsDark() ? 160 : 70)));
    }
}

@end

@implementation NSRoundedGraphicsStyle (NSLevelIndicator)

// macOS 27: a level is a flat colour, 2 points round, over a track in an ink of 25. Test: test_quirk_level_indicator in tests/appkit-rounded-small-controls.m
- (void) drawLevelIndicatorTrackInRect: (NSRect) rect {
    if (NSWidth(rect) <= 0 || NSHeight(rect) <= 0)
        return;
    [NSAquaInk(NSAquaTrackLevel) setFill];
    [NSAquaRoundedPath(rect, 2) fill];
}

- (void) drawLevelIndicatorFillInRect: (NSRect) rect clipRect: (NSRect) clipRect color: (NSColor *) color {
    if (NSWidth(clipRect) <= 0 || NSHeight(clipRect) <= 0)
        return;
    [NSGraphicsContext saveGraphicsState];
    [NSBezierPath clipRect: clipRect];
    [color setFill];
    [NSAquaRoundedPath(rect, 2) fill];
    [NSGraphicsContext restoreGraphicsState];
}

- (void) drawLevelIndicatorTickInRect: (NSRect) rect major: (BOOL) major {
    [NSAquaInk(major ? 128 : 75) setFill];
    NSRectFillUsingOperation(rect, NSCompositeSourceOver);
}

@end
