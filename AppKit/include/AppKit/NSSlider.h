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

#import <AppKit/NSControl.h>
#import <AppKit/NSSliderCell.h>

NS_ASSUME_NONNULL_BEGIN

@class NSSliderAccessory;

@interface NSSlider : NSControl

+ (instancetype) sliderWithTarget: (nullable id) target action: (nullable SEL) action API_AVAILABLE(macos(10.12));
+ (instancetype) sliderWithValue: (double) value minValue: (double) minValue maxValue: (double) maxValue target: (nullable id) target action: (nullable SEL) action API_AVAILABLE(macos(10.12));

@property(nonatomic) double minValue;
@property(nonatomic) double maxValue;
@property(nonatomic) double altIncrementValue;
@property(nonatomic) double neutralValue API_AVAILABLE(macos(26.0));
@property(nonatomic) NSSliderType sliderType API_AVAILABLE(macos(10.10));
@property(nullable, nonatomic, copy) NSColor *trackFillColor API_AVAILABLE(macos(10.12.2));

@property(nonatomic) NSInteger numberOfTickMarks;
@property(nonatomic) NSTickMarkPosition tickMarkPosition;
@property(nonatomic) BOOL allowsTickMarkValuesOnly;
@property(nonatomic) CGFloat knobThickness;
@property(nonatomic) NSTintProminence tintProminence API_AVAILABLE(macos(26.0));



- (NSInteger) isVertical;
- (void) setVertical: (BOOL) vertical API_AVAILABLE(macos(10.12));

- (NSInteger) indexOfTickMarkAtPoint: (NSPoint) point;

- (double) tickMarkValueAtIndex: (NSInteger) index;
- (double) closestTickMarkValueToValue: (double) value;

- (NSRect) rectOfTickMarkAtIndex: (NSInteger) index;

- (BOOL) acceptsFirstMouse: (nullable NSEvent *) event;

@end

// Without effect or result since 10.0
@interface NSSlider (NSSliderDeprecated)
- (null_unspecified NSCell *) titleCell API_DEPRECATED("has returned nil since 10.0", macos(10.0, 10.9));
- (void) setTitleCell: (null_unspecified NSCell *) cell API_DEPRECATED("had no effect since 10.0", macos(10.0, 10.9));
- (null_unspecified NSColor *) titleColor API_DEPRECATED("has returned nil since 10.0", macos(10.0, 10.9));
- (void) setTitleColor: (null_unspecified NSColor *) color API_DEPRECATED("had no effect since 10.0", macos(10.0, 10.9));
- (null_unspecified NSFont *) titleFont API_DEPRECATED("has returned nil since 10.0", macos(10.0, 10.9));
- (void) setTitleFont: (null_unspecified NSFont *) font API_DEPRECATED("had no effect since 10.0", macos(10.0, 10.9));
- (null_unspecified NSString *) title API_DEPRECATED("has returned nil since 10.0", macos(10.0, 10.9));
- (void) setTitle: (null_unspecified NSString *) title API_DEPRECATED("had no effect since 10.0", macos(10.0, 10.9));
- (null_unspecified NSImage *) image API_DEPRECATED("has returned nil since 10.0", macos(10.0, 10.9));
- (void) setImage: (null_unspecified NSImage *) image API_DEPRECATED("had no effect since 10.0", macos(10.0, 10.9));
@end

NS_ASSUME_NONNULL_END
