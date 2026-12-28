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

#import <AppKit/NSActionCell.h>
#import <AppKit/AppKitIvarLayout.h>

typedef NS_ENUM(NSUInteger, NSTickMarkPosition) {
    NSTickMarkPositionBelow = 0,
    NSTickMarkPositionAbove = 1,
    NSTickMarkPositionLeading = NSTickMarkPositionAbove,
    NSTickMarkPositionTrailing = NSTickMarkPositionBelow,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSTickMarkBelow = NSTickMarkPositionBelow,
    NSTickMarkAbove = NSTickMarkPositionAbove,
    NSTickMarkLeft = NSTickMarkPositionLeading,
    NSTickMarkRight = NSTickMarkPositionTrailing,
};

typedef NS_ENUM(NSUInteger, NSSliderType) {
    NSSliderTypeLinear = 0,
    NSSliderTypeCircular = 1,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSLinearSlider = NSSliderTypeLinear,
    NSCircularSlider = NSSliderTypeCircular,
};

@interface NSSliderCell : NSActionCell {
    NSSliderType _type;
    double _minValue;
    double _maxValue;
    double _altIncrementValue;
    NSInteger _isVertical;
    NSRect _lastRect;

    int _numberOfTickMarks;
    NSTickMarkPosition _tickMarkPosition;
    BOOL _allowsTickMarkValuesOnly;
    NS_LEGACY_IVAR_PAD(_NSSliderCellReserved, 8)
}

- (NSSliderType) sliderType;

- (double) minValue;
- (double) maxValue;
- (double) altIncrementValue;

- (NSInteger) numberOfTickMarks;
- (NSTickMarkPosition) tickMarkPosition;
- (BOOL) allowsTickMarkValuesOnly;
- (CGFloat) knobThickness;

- (void) setSliderType: (NSSliderType) value;

- (void) setMinValue: (double) minValue;
- (void) setMaxValue: (double) maxValue;
- (void) setAltIncrementValue: (double) value;

- (void) setNumberOfTickMarks: (NSInteger) number;
- (void) setTickMarkPosition: (NSTickMarkPosition) position;
- (void) setAllowsTickMarkValuesOnly: (BOOL) valuesOnly;
- (void) setKnobThickness: (CGFloat) thickness;

- (NSInteger) isVertical;
- (void) setVertical: (BOOL) vertical API_AVAILABLE(macos(10.12));

- (NSInteger) indexOfTickMarkAtPoint: (NSPoint) point;

- (double) tickMarkValueAtIndex: (NSInteger) index;
- (void) drawTickMarks;
- (double) closestTickMarkValueToValue: (double) value;

- (NSRect) trackRect;

- (NSRect) rectOfTickMarkAtIndex: (NSInteger) index;

- (void) drawBarInside: (NSRect) frame flipped: (BOOL) isFlipped;
- (NSRect) knobRectFlipped: (BOOL) flipped;
- (NSRect) barRectFlipped: (BOOL) flipped;
- (void) drawKnob;
- (void) drawKnob: (NSRect) rect;

@end
