/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSLevelIndicator.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSView.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSBezierPath.h>
#import <objc/runtime.h>

// NSCell.m
@interface NSCell (NSTrackableCells)
- (NSCellHitResult) _trackableHitForEvent: (NSEvent *) event inRect: (NSRect) frame ofView: (NSView *) view;
@end

@implementation NSLevelIndicatorCell

- (NSLevelIndicatorPlaceholderVisibility) _placeholderVisibility {
    return NS_EXTRA(NSLevelIndicatorCell, self)->_placeholderVisibility;
}

- (void) _setPlaceholderVisibility: (NSLevelIndicatorPlaceholderVisibility) visibility {
    NS_EXTRA(NSLevelIndicatorCell, self)->_placeholderVisibility = visibility;
}

- (BOOL) _drawsTieredCapacityLevels {
    return NS_EXTRA(NSLevelIndicatorCell, self)->_drawsTieredCapacityLevels;
}

- (void) _setDrawsTieredCapacityLevels: (BOOL) tiered {
    NS_EXTRA(NSLevelIndicatorCell, self)->_drawsTieredCapacityLevels = tiered;
}

// QUIRK: the colors read as the system green, yellow and red, in the rating style all as the secondary label color,
// until they are set. Documented is only that nil brings the default back. Evidence: black-box observation on macOS
// 10.14.4, 26.7.3 and 27.3 (tier 2). Test: test_quirk_level_indicator_default_colors in tests/appkit-controls-properties.m
- (NSColor *) _customFillColor {
    return NS_EXTRA_ALLOCATED(NSLevelIndicatorCell, self) ? NS_EXTRA(NSLevelIndicatorCell, self)->_fillColor : nil;
}

- (NSColor *) _fillColor {
    return [self _customFillColor] ?: (_style == NSRatingLevelIndicatorStyle ? [NSColor secondaryLabelColor] : [NSColor systemGreenColor]);
}

- (void) _setFillColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSLevelIndicatorCell, self)->_fillColor release];
    NS_EXTRA(NSLevelIndicatorCell, self)->_fillColor = color;
}

- (NSColor *) _customWarningFillColor {
    return NS_EXTRA_ALLOCATED(NSLevelIndicatorCell, self) ? NS_EXTRA(NSLevelIndicatorCell, self)->_warningFillColor : nil;
}

- (NSColor *) _warningFillColor {
    return [self _customWarningFillColor] ?: (_style == NSRatingLevelIndicatorStyle ? [NSColor secondaryLabelColor] : [NSColor systemYellowColor]);
}

- (void) _setWarningFillColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSLevelIndicatorCell, self)->_warningFillColor release];
    NS_EXTRA(NSLevelIndicatorCell, self)->_warningFillColor = color;
}

- (NSColor *) _customCriticalFillColor {
    return NS_EXTRA_ALLOCATED(NSLevelIndicatorCell, self) ? NS_EXTRA(NSLevelIndicatorCell, self)->_criticalFillColor : nil;
}

- (NSColor *) _criticalFillColor {
    return [self _customCriticalFillColor] ?: (_style == NSRatingLevelIndicatorStyle ? [NSColor secondaryLabelColor] : [NSColor systemRedColor]);
}

- (void) _setCriticalFillColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSLevelIndicatorCell, self)->_criticalFillColor release];
    NS_EXTRA(NSLevelIndicatorCell, self)->_criticalFillColor = color;
}

- (id) copyWithZone: (NSZone *) zone {
    NSLevelIndicatorCell *copy = [super copyWithZone: zone];
    NS_EXTRA_COPY(NSLevelIndicatorCell, copy, self);
    if (NS_EXTRA_ALLOCATED(NSLevelIndicatorCell, self)) {
        [NS_EXTRA(NSLevelIndicatorCell, copy)->_fillColor retain];
        [NS_EXTRA(NSLevelIndicatorCell, copy)->_warningFillColor retain];
        [NS_EXTRA(NSLevelIndicatorCell, copy)->_criticalFillColor retain];
    }
    [copy setRatingImage: [self ratingImage]];
    [copy setRatingPlaceholderImage: [self ratingPlaceholderImage]];
    return copy;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSLevelIndicatorCell, self)) {
        [NS_EXTRA(NSLevelIndicatorCell, self)->_fillColor release];
        [NS_EXTRA(NSLevelIndicatorCell, self)->_warningFillColor release];
        [NS_EXTRA(NSLevelIndicatorCell, self)->_criticalFillColor release];
    }
    NS_EXTRA_FREE(NSLevelIndicatorCell, self);
    [super dealloc];
}

// Keyed only: NSCell raises for any other coder. The value is the cell's contents.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeDouble: _minValue forKey: @"NSMinValue"];
    [coder encodeDouble: _maxValue forKey: @"NSMaxValue"];
    [coder encodeInt: _numberOfTickMarks forKey: @"NSNumberOfTickMarks"];
    [coder encodeInt: (int) _tickMarkPosition forKey: @"NSTickMarkPosition"];
    [coder encodeInt: (int) _style forKey: @"DarlingIndicatorStyle"];
    [coder encodeDouble: _warningValue forKey: @"DarlingWarningValue"];
    [coder encodeDouble: _criticalValue forKey: @"DarlingCriticalValue"];
    [coder encodeInt: _numberOfMajorTickMarks forKey: @"DarlingNumberOfMajorTickMarks"];
    [coder encodeInteger: [self _placeholderVisibility] forKey: @"NSLevelIndicatorPlaceholderVisibility"];
    [coder encodeBool: [self _drawsTieredCapacityLevels] forKey: @"NSLevelIndicatorTieredCapacity"];
    [coder encodeObject: [self _customFillColor] forKey: @"NSCustomFillColor"];
    [coder encodeObject: [self _customWarningFillColor] forKey: @"NSCustomWarningFillColor"];
    [coder encodeObject: [self _customCriticalFillColor] forKey: @"NSCustomCriticalFillColor"];
    [coder encodeObject: [self ratingImage] forKey: @"NSCustomRatingImage"];
    [coder encodeObject: [self ratingPlaceholderImage] forKey: @"NSCustomRatingPlaceholderImage"];
}

// An NSArchiver archive holds the value, minimum, maximum, warning and critical values, the
// numbers of tick marks and major tick marks, a flag word (bits 28-29 the style, bit 27 the
// tick marks above) and four more ints (two of unknown meaning, two unused).
- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        double value;
        int flags, unused[4];

        [coder decodeValuesOfObjCTypes: "dddddiiiiiii", &value, &_minValue, &_maxValue, &_warningValue,
                                        &_criticalValue, &_numberOfTickMarks, &_numberOfMajorTickMarks, &flags,
                                        &unused[0], &unused[1], &unused[2], &unused[3]];
        [NS_EXTRA(NSCell, self)->_objectValue release];
        NS_EXTRA(NSCell, self)->_objectValue = [[NSNumber numberWithDouble: value] retain];
        _style = ((unsigned) flags >> 28) & 3;
        _tickMarkPosition = ((unsigned) flags >> 27) & 1 ? NSTickMarkAbove : NSTickMarkBelow;
    } else {
        // a missing key reads as 0, what a decoded cell held before these were read
        // GUESS: that a nib names these NSMinValue, NSMaxValue, NSNumberOfTickMarks and NSTickMarkPosition
        _minValue = [coder decodeDoubleForKey: @"NSMinValue"];
        _maxValue = [coder decodeDoubleForKey: @"NSMaxValue"];
        _numberOfTickMarks = [coder decodeIntForKey: @"NSNumberOfTickMarks"];
        _tickMarkPosition = [coder decodeIntForKey: @"NSTickMarkPosition"];
        _style = [coder decodeIntForKey: @"DarlingIndicatorStyle"];
        _warningValue = [coder decodeDoubleForKey: @"DarlingWarningValue"];
        _criticalValue = [coder decodeDoubleForKey: @"DarlingCriticalValue"];
        _numberOfMajorTickMarks = [coder decodeIntForKey: @"DarlingNumberOfMajorTickMarks"];
        [self _setPlaceholderVisibility: [coder decodeIntegerForKey: @"NSLevelIndicatorPlaceholderVisibility"]];
        [self _setDrawsTieredCapacityLevels: [coder decodeBoolForKey: @"NSLevelIndicatorTieredCapacity"]];
        [self _setFillColor: [coder decodeObjectForKey: @"NSCustomFillColor"]];
        [self _setWarningFillColor: [coder decodeObjectForKey: @"NSCustomWarningFillColor"]];
        [self _setCriticalFillColor: [coder decodeObjectForKey: @"NSCustomCriticalFillColor"]];
        [self setRatingImage: [coder decodeObjectForKey: @"NSCustomRatingImage"]];
        [self setRatingPlaceholderImage: [coder decodeObjectForKey: @"NSCustomRatingPlaceholderImage"]];
    }
    return self;
}

// QUIRK: -init makes a discrete capacity indicator; the maximum is 100 for the relevancy and continuous capacity
// styles and 5 for the discrete capacity and rating styles, and the warning and critical values are 0. Not
// documented. Evidence: black-box observation on macOS 10.14.4 (tier 2),
// vd-upstream/mac-probes/aqua-small-controls-2.m. Test: test_quirk_level_indicator_defaults in
// tests/appkit-small-controls-aqua.m
- init {
    return [self initWithLevelIndicatorStyle: NSDiscreteCapacityLevelIndicatorStyle];
}

- initWithLevelIndicatorStyle: (NSLevelIndicatorStyle) style {
    [super init];
    _style = style;
    _minValue = 0;
    _maxValue = (_style == NSRelevancyLevelIndicatorStyle || _style == NSContinuousCapacityLevelIndicatorStyle) ? 100 : 5;
    _warningValue = 0;
    _criticalValue = 0;
    _numberOfTickMarks = 0;
    _numberOfMajorTickMarks = 0;
    _tickMarkPosition = NSTickMarkBelow;
    return self;
}

- (NSCellHitResult) hitTestForEvent: (NSEvent *) event inRect: (NSRect) frame ofView: (NSView *) view {
    return [self _trackableHitForEvent: event inRect: frame ofView: view];
}

// It takes no keys.
- (BOOL) acceptsFirstResponder {
    return NO;
}

- (NSLevelIndicatorStyle) levelIndicatorStyle {
    return _style;
}

- (double) minValue {
    return _minValue;
}

- (double) maxValue {
    return _maxValue;
}

- (double) warningValue {
    return _warningValue;
}

- (double) criticalValue {
    return _criticalValue;
}

- (NSInteger) numberOfTickMarks {
    return _numberOfTickMarks;
}

- (NSInteger) numberOfMajorTickMarks {
    return _numberOfMajorTickMarks;
}

- (NSTickMarkPosition) tickMarkPosition {
    return _tickMarkPosition;
}

- (void) setLevelIndicatorStyle: (NSLevelIndicatorStyle) style {
    _style = style;
}

- (void) setMinValue: (double) value {
    _minValue = value;
}

- (void) setMaxValue: (double) value {
    _maxValue = value;
}

- (void) setWarningValue: (double) value {
    _warningValue = value;
}

- (void) setCriticalValue: (double) value {
    _criticalValue = value;
}

- (void) setNumberOfTickMarks: (NSInteger) count {
    _numberOfTickMarks = (int) count;
}

- (void) setNumberOfMajorTickMarks: (NSInteger) count {
    _numberOfMajorTickMarks = (int) count;
}

- (void) setTickMarkPosition: (NSTickMarkPosition) position {
    _tickMarkPosition = position;
}

- (void) setImage: (NSImage *) image {
}

// The rating images are kept as associated objects: they are rarely set, and this keeps the instance layout of
// the cell, which the legacy ABI fixes, unchanged.
static char ratingImageKey, ratingPlaceholderImageKey;

// Not documented what the defaults are: both are nil in a new cell. Evidence: black-box observation on macOS
// 10.14.4 and 26.7.3 (tier 2). Test: test_quirk_rating_style in tests/appkit-level-indicator-styles.m
- (NSImage *) ratingImage {
    return objc_getAssociatedObject(self, &ratingImageKey);
}

- (void) setRatingImage: (NSImage *) image {
    objc_setAssociatedObject(self, &ratingImageKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSImage *) ratingPlaceholderImage {
    return objc_getAssociatedObject(self, &ratingPlaceholderImageKey);
}

- (void) setRatingPlaceholderImage: (NSImage *) image {
    objc_setAssociatedObject(self, &ratingPlaceholderImageKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// QUIRK: a rating indicator shows round(maximum - minimum) units in a row from the left edge of the cell, each
// 12 points square (or the size of the rating image when one is set), and a click on a unit makes its number
// (counted from the minimum) the value; positions past the last unit give the last one. Evidence: black-box
// observation on macOS 10.14.4 (tier 2). Test: test_quirk_rating_style in tests/appkit-level-indicator-styles.m
- (NSSize) _ratingUnitSize {
    NSImage *image = [self ratingImage];

    if (image != nil && [image size].width > 0 && [image size].height > 0)
        return [image size];
    return NSMakeSize(12, 12);
}

- (int) _ratingUnits {
    return MAX(0, (int) floor(_maxValue - _minValue + 0.5));
}

- (double) _ratingValueAtPoint: (NSPoint) point inRect: (NSRect) frame {
    int units = [self _ratingUnits];
    int unit = (int) floor((point.x - NSMinX(frame)) / [self _ratingUnitSize].width) + 1;

    return _minValue + MAX(1, MIN(units, unit));
}

- (double) tickMarkValueAtIndex: (NSInteger) index {
    if (_numberOfTickMarks <= 1)
        return _minValue;
    return _minValue + (_maxValue - _minValue) * index / (_numberOfTickMarks - 1);
}

- (NSRect) _rectOfTickMarkAtIndex: (NSInteger) index
                          inFrame: (NSRect) frame
                          flipped: (BOOL) flipped
                            major: (BOOL *) isMajor
{
    if (index < 0 || index >= _numberOfTickMarks)
        return NSZeroRect;
    if (_style != NSContinuousCapacityLevelIndicatorStyle &&
        _style != NSDiscreteCapacityLevelIndicatorStyle)
        return NSZeroRect;
    if (NSIsEmptyRect(frame))
        return NSZeroRect;

    BOOL major = NO;
    CGFloat x = _numberOfTickMarks > 1 ? floor(index * (NSWidth(frame) - 1) / (_numberOfTickMarks - 1))
                                       : floor(NSWidth(frame) / 2);

    if (_numberOfMajorTickMarks > 1 && _numberOfTickMarks > 1)
        major = (index * (_numberOfMajorTickMarks - 1)) % (_numberOfTickMarks - 1) == 0;
    else if (_numberOfMajorTickMarks == 1)
        major = index == _numberOfTickMarks / 2;

    if (isMajor != NULL)
        *isMajor = major;

    BOOL ticksAbove = _tickMarkPosition == NSTickMarkAbove;
    CGFloat length = major ? 6 : 3;
    CGFloat y = ticksAbove ? (major ? 0 : 1) : 16 + 2 + (major ? 0 : 1);
    return NSMakeRect(NSMinX(frame) + x,
                      flipped ? NSMinY(frame) + y : NSMaxY(frame) - y - length,
                      1, length);
}

- (NSRect) rectOfTickMarkAtIndex: (NSInteger) index {
    NSView *controlView = [self controlView];
    if (controlView == nil)
        return NSZeroRect;
    return [self _rectOfTickMarkAtIndex: index
                                inFrame: [controlView bounds]
                                flipped: [controlView isFlipped]
                                  major: NULL];
}

// QUIRK: the filled part is green, yellow from the warning value on and red from the critical value on, in the
// direction in which the critical value lies from the warning value (so both thresholds work downwards when the
// critical value is the smaller one); when the two are equal (as by default) it stays green. The colours are
// (54, 210, 66), (254, 206, 9) and (252, 44, 49). Not documented beyond the thresholds' existence. Evidence:
// black-box observation on macOS 10.14.4 (tier 2), vd-upstream/mac-probes/aqua-small-controls-2.m.
// Test: test_quirk_level_indicator_colors in tests/appkit-small-controls-aqua.m
- (NSColor *) _drawingColorForValue: (double) value {
    if (_criticalValue != _warningValue) {
        BOOL rising = _criticalValue > _warningValue;

        if (rising ? value >= _criticalValue : value <= _criticalValue)
            return [self _customCriticalFillColor] ?: [NSColor colorWithCalibratedRed: 252 / 255.0 green: 44 / 255.0 blue: 49 / 255.0 alpha: 1];
        if (rising ? value >= _warningValue : value <= _warningValue)
            return [self _customWarningFillColor] ?: [NSColor colorWithCalibratedRed: 254 / 255.0 green: 206 / 255.0 blue: 9 / 255.0 alpha: 1];
    }
    return [self _customFillColor] ?: [NSColor colorWithCalibratedRed: 54 / 255.0 green: 210 / 255.0 blue: 66 / 255.0 alpha: 1];
}

// QUIRK: -cellSize of a capacity indicator is 40000 x 18 points and of a relevancy indicator 40000 x 12. Not
// documented. Evidence: black-box observation on macOS 10.14.4 (tier 2). Test: test_quirk_level_indicator_defaults
// in tests/appkit-small-controls-aqua.m
- (NSSize) cellSize {
    if (_style == NSContinuousCapacityLevelIndicatorStyle || _style == NSDiscreteCapacityLevelIndicatorStyle)
        return NSMakeSize(40000, 18);
    if (_style == NSRelevancyLevelIndicatorStyle)
        return NSMakeSize(40000, 12);
    if (_style == NSRatingLevelIndicatorStyle) {
        NSSize unit = [self _ratingUnitSize];

        return NSMakeSize(unit.width * [self _ratingUnits], unit.height);
    }
    return [super cellSize];
}

// QUIRK: a relevancy indicator is a 12 point high strip centred in the cell, black at 10% (alpha 26/255), with
// the part up to round(width * fraction) drawn in columns of alternating strength, black at 55% (140/255) on the
// even columns counted from the left edge of the cell and 33% (83/255) on the odd ones. It looks the same in
// every control size and when disabled. Evidence: black-box renders of NSLevelIndicator on macOS 10.14.4 and
// 26.7.3 at 1x (tier 2). Test: test_quirk_relevancy_style in tests/appkit-level-indicator-styles.m
- (void) _drawRelevancyInFrame: (NSRect) frame fraction: (double) fraction flipped: (BOOL) flipped {
    CGFloat top = floor((NSHeight(frame) - 12) / 2);
    CGFloat y = flipped ? NSMinY(frame) + top : NSMaxY(frame) - top - 12;
    NSRect strip = NSMakeRect(NSMinX(frame), y, NSWidth(frame), 12);
    int filled = (int) floor(NSWidth(frame) * fraction + 0.5);

    // the stripes replace the strip, they are not drawn over it
    [[NSColor colorWithCalibratedWhite: 0 alpha: 26 / 255.0] setFill];
    NSRectFillUsingOperation(NSMakeRect(NSMinX(strip) + filled, y, NSWidth(strip) - filled, 12), NSCompositeSourceOver);
    for (int x = 0; x < filled; x++) {
        [[NSColor colorWithCalibratedWhite: 0 alpha: (x % 2 == 0 ? 140 : 83) / 255.0] setFill];
        NSRectFillUsingOperation(NSMakeRect(NSMinX(frame) + x, y, 1, 12), NSCompositeSourceOver);
    }
}

// QUIRK: the stars of a rating indicator are regular five-pointed stars in a 12 point square, vertically centred
// in the cell: centre (6, 6.93) from the square's top left corner, tips 6.17 from the centre, inner points
// 2.41 from it, black at 50% (127/255) when filled and 10% (25/255) when not. Units up to round(value - minimum)
// are filled. They look the same when disabled, editable or in another control size. Evidence: black-box renders
// of NSLevelIndicator on macOS 10.14.4 and 26.7.3 at 1x (tier 2), shape fitted to the coverage. A rating image
// and a placeholder image replace the filled and the empty stars when set (documented API).
// Test: test_quirk_rating_style in tests/appkit-level-indicator-styles.m
- (void) _drawRatingInFrame: (NSRect) frame flipped: (BOOL) flipped {
    NSSize unit = [self _ratingUnitSize];
    int units = [self _ratingUnits];
    int filled = (int) floor([self doubleValue] - _minValue + 0.5);
    CGFloat top = floor((NSHeight(frame) - unit.height) / 2);
    CGFloat y = flipped ? NSMinY(frame) + top : NSMaxY(frame) - top - unit.height;

    for (int i = 0; i < units; i++) {
        NSRect box = NSMakeRect(NSMinX(frame) + i * unit.width, y, unit.width, unit.height);
        NSImage *image = i < filled ? [self ratingImage] : [self ratingPlaceholderImage];

        NSLevelIndicatorPlaceholderVisibility visibility = [self _placeholderVisibility];
        if (i >= filled && visibility == NSLevelIndicatorPlaceholderVisibilityWhileEditing && ![self isHighlighted])
            continue;
        if (image != nil) {
            [image drawInRect: box fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1
               respectFlipped: YES hints: nil];
            continue;
        }
        if ([self ratingImage] != nil && visibility == NSLevelIndicatorPlaceholderVisibilityAutomatic)
            continue;
        NSBezierPath *star = [NSBezierPath bezierPath];

        for (int k = 0; k < 10; k++) {
            double angle = (-90 + 36 * k) * M_PI / 180, radius = k % 2 == 0 ? 6.17 : 2.41;
            CGFloat px = 6 + radius * cos(angle), py = 6.93 + radius * sin(angle);
            NSPoint point = NSMakePoint(NSMinX(box) + px, flipped ? NSMinY(box) + py : NSMaxY(box) - py);

            if (k == 0)
                [star moveToPoint: point];
            else
                [star lineToPoint: point];
        }
        [star closePath];
        [[NSColor colorWithCalibratedWhite: 0 alpha: (i < filled ? 127 : 25) / 255.0] setFill];
        [star fill];
    }
}

// QUIRK: a capacity indicator is a 16 point high bar along the top of the cell (each segment of a discrete one is
// a separate rounded rectangle, one per unit of the range), filled to the value; tick marks are below it, 2 points
// apart from it, at floor(i * (width - 1) / (count - 1)), major ones evenly among them. Not documented. Evidence:
// black-box renders of NSLevelIndicator on macOS 10.14.4 at 1x (tier 2), which also show that a disabled
// indicator looks the same. Tick marks above the bar were not observed and mirror this layout.
// Test: test_quirk_level_indicator in tests/appkit-small-controls-aqua.m
- (void) drawWithFrame: (NSRect) frame inView: (NSView *) controlView {
    NSGraphicsStyle *style = [controlView graphicsStyle];
    BOOL flipped = [controlView isFlipped];
    BOOL ticksAbove = _numberOfTickMarks > 0 && _tickMarkPosition == NSTickMarkAbove;
    double range = _maxValue - _minValue;
    double fraction = range > 0 ? ([self doubleValue] - _minValue) / range : 0;
    CGFloat barTop = ticksAbove ? NSHeight(frame) - 16 : 0;
    // rectangles from the top of the cell on the screen
#define FROM_TOP(x, y, w, h) NSMakeRect(NSMinX(frame) + (x), flipped ? NSMinY(frame) + (y) : NSMaxY(frame) - (y) - (h), (w), (h))
    NSRect bar = FROM_TOP(0, barTop, NSWidth(frame), 16);

    fraction = MAX(0, MIN(1, fraction));
    if (_style == NSContinuousCapacityLevelIndicatorStyle) {
        NSRect fill = bar;

        [style drawLevelIndicatorTrackInRect: bar];
        fill.size.width = round(NSWidth(bar) * fraction);
        if (NSWidth(fill) > 0) {
            double value = [self doubleValue];
            [style drawLevelIndicatorFillInRect: bar clipRect: fill
                                         color: [self _drawingColorForValue: [self _drawsTieredCapacityLevels] ? _minValue : value]];
            if ([self _drawsTieredCapacityLevels] && range > 0 && _criticalValue != _warningValue) {
                BOOL rising = _criticalValue > _warningValue;
                const double thresholds[] = { _warningValue, _criticalValue };
                for (int i = 0; i < 2; i++) {
                    CGFloat x = NSMinX(bar) + round(NSWidth(bar) * (thresholds[i] - _minValue) / range);
                    NSRect tier = rising ? NSMakeRect(x, NSMinY(bar), MAX(0, NSMaxX(fill) - x), NSHeight(bar))
                                         : NSMakeRect(NSMinX(bar), NSMinY(bar), MAX(0, x - NSMinX(bar)), NSHeight(bar));
                    tier = NSIntersectionRect(fill, tier);
                    if (!NSIsEmptyRect(tier))
                        [style drawLevelIndicatorFillInRect: bar clipRect: tier color: [self _drawingColorForValue: thresholds[i]]];
                }
            }
        }
    } else if (_style == NSDiscreteCapacityLevelIndicatorStyle) {
        int segments = (int) round(range);
        int filled = (int) round(fraction * segments);
        NSColor *color = [self _drawingColorForValue: [self doubleValue]];

        for (int i = 0; i < segments; i++) {
            CGFloat x0 = floor(i * NSWidth(frame) / segments), x1 = floor((i + 1) * NSWidth(frame) / segments);
            NSRect segment = FROM_TOP(x0, barTop, x1 - x0, 16);

            if (i < filled) {
                NSColor *segmentColor = [self _drawsTieredCapacityLevels]
                        ? [self _drawingColorForValue: _minValue + (i + 1) * range / segments] : color;
                [style drawLevelIndicatorFillInRect: segment clipRect: segment color: segmentColor];
            }
            else
                [style drawLevelIndicatorTrackInRect: segment];
        }
    } else if (_style == NSRelevancyLevelIndicatorStyle) {
        [self _drawRelevancyInFrame: frame fraction: fraction flipped: flipped];
        return;
    } else {
        [self _drawRatingInFrame: frame flipped: flipped];
        return;
    }

    for (int i = 0; i < _numberOfTickMarks; i++) {
        BOOL major = NO;
        NSRect tickRect = [self _rectOfTickMarkAtIndex: i
                                               inFrame: frame
                                               flipped: flipped
                                                 major: &major];
        if (!NSIsEmptyRect(tickRect))
            [style drawLevelIndicatorTickInRect: tickRect major: major];
    }
#undef FROM_TOP
}

@end
