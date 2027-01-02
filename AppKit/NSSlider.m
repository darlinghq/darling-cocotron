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

#import <AppKit/NSSlider.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSSliderAccessory.h>
#import "NSWeakOwner.h"

@interface NSSliderCell (NSSliderOrientation)
- (void) _setOrientationFromFrame: (NSRect) frame;
@end

@interface NSSliderAccessory (NSSliderAccessoryInternal)
- (void) _performActionWithSlider: (NSSlider *) slider maximum: (BOOL) maximum;
- (NSSlider *) _actionSlider;
- (BOOL) _actionIsMaximum;
@end

@interface NSSliderCell (NSSliderVertical)
- (double) _neutralValue;
- (void) _setNeutralValue: (double) value;
- (void) _setVerticalForSize: (NSSize) size;
@end

@implementation NSSlider

- (NSTintProminence) tintProminence
{
    @synchronized(self) {
        return NS_EXTRA(NSControl, self)->_tintProminence;
    }
}

- (void) setTintProminence: (NSTintProminence) value
{
    @synchronized(self) {
        NS_EXTRA(NSControl, self)->_tintProminence = value;
    }
}

+ (Class) cellClass {
    Class registered = [self _registeredCellClassUpTo: [NSSlider class]];
    return registered != Nil ? registered : [NSSliderCell class];
}

+ (instancetype) sliderWithTarget: (id) target action: (SEL) action {
    return [self sliderWithValue: 0 minValue: 0 maxValue: 1 target: target action: action];
}

- (double) neutralValue {
    return [[self selectedCell] _neutralValue];
}

- (void) setNeutralValue: (double) value {
    [[self selectedCell] _setNeutralValue: value];
    [self setNeedsDisplay: YES];
}

- (NSSliderType) sliderType {
    return [[self selectedCell] sliderType];
}

- (void) setSliderType: (NSSliderType) type {
    [[self selectedCell] setSliderType: type];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

// Documented as returning nil and as having no effect
- (NSString *) title {
    return nil;
}

- (void) setTitle: (NSString *) title {
}

- (NSCell *) titleCell {
    return nil;
}

- (void) setTitleCell: (NSCell *) cell {
}

- (NSColor *) titleColor {
    return nil;
}

- (void) setTitleColor: (NSColor *) color {
}

- (NSFont *) titleFont {
    return nil;
}

- (void) setTitleFont: (NSFont *) font {
}

- (NSImage *) image {
    return nil;
}

- (void) setImage: (NSImage *) image {
}

- (NSColor *) trackFillColor {
    return [[self selectedCell] trackFillColor];
}

- (void) setTrackFillColor: (NSColor *) color {
    [[self selectedCell] setTrackFillColor: color];
    [self setNeedsDisplay: YES];
}

// Documented as a continuous horizontal slider with the given range, value, target and action.
// GUESS (not in the public documentation, not observed): the initial frame. A slider has no intrinsic length
// (see -intrinsicContentSize), so a caller that does not constrain the width needs one; 96 x 15 is the size
// Interface Builder gives a new horizontal slider.
+ (instancetype) sliderWithValue: (double) value minValue: (double) minValue maxValue: (double) maxValue target: (id) target action: (SEL) action {
    NSSlider *slider = [[[self alloc] initWithFrame: NSMakeRect(0, 0, 96, 15)] autorelease];
    [slider setMinValue: minValue];
    [slider setMaxValue: maxValue];
    [slider setDoubleValue: value];
    [slider setTarget: target];
    [slider setAction: action];
    [slider setContinuous: YES];
    return slider;
}

- initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) == nil)
        return nil;
    // A new slider reports its orientation before it is drawn (macOS 26.7.3): taller than wide is vertical.
    if ([[self cell] respondsToSelector: @selector(_setOrientationFromFrame:)])
        [[self cell] _setOrientationFromFrame: frame];
    return self;
}

// Sliders are flipped views on macOS 10.14.4 and 26.7.3; the cell mirrors its drawing to match.
- (BOOL) isFlipped {
    return YES;
}

// Like macOS, a slider knows whether it is vertical from its frame before it is first drawn.
- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    if ([[self cell] isKindOfClass: [NSSliderCell class]])
        [(NSSliderCell *) [self cell] _setVerticalForSize: size];
}

// QUIRK: the intrinsic size of a linear slider has no length and is 15, 13 or 12 points thick for the regular, small
// and mini control sizes (21, 18 or 15 with tick marks below and 22, 17 or 15 above a horizontal slider; 22, 18 or 15 right and 21, 17
// or 15 left of a vertical one);
// a circular slider's is 24 x 24 points (18 x 18 for the small size). Not documented. Evidence: black-box
// observation on macOS 10.14.4 (tier 2). Test: test_quirk_slider_cell_size in tests/appkit-small-controls-aqua.m
- (NSSize) intrinsicContentSize {
    NSSliderCell *cell = [self cell];
    NSControlSize size = [cell controlSize];
    int z = size == NSSmallControlSize ? 1 : (size == NSMiniControlSize ? 2 : 0);

    if (![cell isKindOfClass: [NSSliderCell class]])
        return [super intrinsicContentSize];
    if ([cell sliderType] == NSCircularSlider)
        return z == 1 ? NSMakeSize(18, 18) : NSMakeSize(24, 24);

    // [no tick marks, horizontal below, horizontal above, vertical right, vertical left][control size]
    static const CGFloat thickness[5][3] = {{15, 13, 12}, {21, 18, 15}, {22, 17, 15}, {22, 18, 15}, {21, 17, 15}};
    int t = [cell numberOfTickMarks] <= 0 ? 0 : ([cell tickMarkPosition] == NSTickMarkBelow ? 1 : 2);
    NSInteger orientation = [cell isVertical];
    BOOL vertical = orientation >= 0 ? orientation != 0 : NSHeight([self bounds]) > NSWidth([self bounds]);
    CGFloat t2 = thickness[vertical && t ? t + 2 : t][z];

    return vertical ? NSMakeSize(t2, NSViewNoIntrinsicMetric) : NSMakeSize(NSViewNoIntrinsicMetric, t2);
}

// A slider is the same size whatever its value, unless a subclass works out its own size or its cell is not
// a slider cell (the size then comes from the cell, which may follow the value). The intrinsic size is read through
// the method's implementation, so a category or swizzle that replaces -[NSSlider intrinsicContentSize] itself is
// not noticed; such a replacement has to invalidate the size on its own.
- (BOOL) _intrinsicContentSizeDependsOnValue {
    if (![[self selectedCell] isKindOfClass: [NSSliderCell class]])
        return YES;
    return [self methodForSelector: @selector(intrinsicContentSize)] !=
           [NSSlider instanceMethodForSelector: @selector(intrinsicContentSize)];
}

- (double) minValue {
    return [[self selectedCell] minValue];
}

- (double) maxValue {
    return [[self selectedCell] maxValue];
}

- (double) altIncrementValue {
    return [[self selectedCell] altIncrementValue];
}

- (NSInteger) numberOfTickMarks {
    return [[self selectedCell] numberOfTickMarks];
}

- (NSTickMarkPosition) tickMarkPosition {
    return [[self selectedCell] tickMarkPosition];
}

- (BOOL) allowsTickMarkValuesOnly {
    return [[self selectedCell] allowsTickMarkValuesOnly];
}

- (CGFloat) knobThickness {
    return [[self selectedCell] knobThickness];
}

- (void) setMinValue: (double) value {
    [[self selectedCell] setMinValue: value];
    [self setNeedsDisplay: YES];
}

- (void) setMaxValue: (double) value {
    [[self selectedCell] setMaxValue: value];
    [self setNeedsDisplay: YES];
}

- (void) setAltIncrementValue: (double) value {
    [[self selectedCell] setAltIncrementValue: value];
}

- (void) setNumberOfTickMarks: (NSInteger) value {
    [[self selectedCell] setNumberOfTickMarks: value];
    [self setNeedsDisplay: YES];
}

- (void) setTickMarkPosition: (NSTickMarkPosition) position {
    [[self selectedCell] setTickMarkPosition: position];
    [self setNeedsDisplay: YES];
}

- (void) setAllowsTickMarkValuesOnly: (BOOL) valuesOnly {
    [[self selectedCell] setAllowsTickMarkValuesOnly: valuesOnly];
}

- (void) setKnobThickness: (CGFloat) thickness {
    [[self selectedCell] setKnobThickness: thickness];
    [self setNeedsDisplay: YES];
}

- (NSInteger) isVertical {
    return [[self selectedCell] isVertical];
}

- (void) setVertical: (BOOL) vertical {
    [[self selectedCell] setVertical: vertical];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (NSInteger) indexOfTickMarkAtPoint: (NSPoint) point {
    return [[self selectedCell] indexOfTickMarkAtPoint: point];
}

- (double) tickMarkValueAtIndex: (NSInteger) index {
    return [[self selectedCell] tickMarkValueAtIndex: index];
}

- (double) closestTickMarkValueToValue: (double) value {
    return [[self selectedCell] closestTickMarkValueToValue: value];
}

- (NSRect) rectOfTickMarkAtIndex: (NSInteger) index {
    return [[self selectedCell] rectOfTickMarkAtIndex: index];
}

// See -[NSControl canBecomeKeyView].
- (BOOL) _tabsOnlyWithFullKeyboardAccess {
    return YES;
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (void) keyDown: (NSEvent *) event {
    [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

- (void) moveUp: (id) sender {
    [[self selectedCell] moveUp: sender];
    [self sendAction: [self action] to: [self target]];
    [self setNeedsDisplay: YES];
}

- (void) moveDown: (id) sender {
    [[self selectedCell] moveDown: sender];
    [self sendAction: [self action] to: [self target]];
    [self setNeedsDisplay: YES];
}

- (void) moveLeft: (id) sender {
    [[self selectedCell] moveLeft: sender];
    [self sendAction: [self action] to: [self target]];
    [self setNeedsDisplay: YES];
}

- (void) moveRight: (id) sender {
    [[self selectedCell] moveRight: sender];
    [self sendAction: [self action] to: [self target]];
    [self setNeedsDisplay: YES];
}

@end

@implementation NSSliderAccessory

+ (instancetype) accessoryWithImage: (NSImage *) image {
    NSSliderAccessory *accessory = [[[self alloc] init] autorelease];
    NS_EXTRA(NSSliderAccessory, accessory)->_image = [image retain];
    return accessory;
}

- (NSImage *) _image {
    return NS_EXTRA(NSSliderAccessory, self)->_image;
}

- (BOOL) isEnabled {
    return !NS_EXTRA(NSSliderAccessory, self)->_disabled;
}

- (void) setEnabled: (BOOL) enabled {
    NS_EXTRA(NSSliderAccessory, self)->_disabled = !enabled;
}

- (NSSliderAccessoryBehavior *) behavior {
    NSSliderAccessoryBehavior *behavior = NS_EXTRA(NSSliderAccessory, self)->_behavior;
    return behavior != nil ? behavior : [NSSliderAccessoryBehavior automaticBehavior];
}

- (void) setBehavior: (NSSliderAccessoryBehavior *) behavior {
    behavior = [behavior copy];
    [NS_EXTRA(NSSliderAccessory, self)->_behavior autorelease];
    NS_EXTRA(NSSliderAccessory, self)->_behavior = behavior;
}

- (NSSlider *) _actionSlider {
    return NS_EXTRA(NSSliderAccessory, self)->_actionSlider;
}

- (BOOL) _actionIsMaximum {
    return NS_EXTRA(NSSliderAccessory, self)->_actionIsMaximum;
}

// The slider and the end that -handleAction: works on are known only during the call.
- (void) _performActionWithSlider: (NSSlider *) slider maximum: (BOOL) maximum {
    if (![self isEnabled])
        return;
    [[self retain] autorelease];
    [[slider retain] autorelease];

    NSSlider *previous = NS_EXTRA(NSSliderAccessory, self)->_actionSlider;
    BOOL wasMaximum = NS_EXTRA(NSSliderAccessory, self)->_actionIsMaximum;
    NS_EXTRA(NSSliderAccessory, self)->_actionSlider = slider;
    NS_EXTRA(NSSliderAccessory, self)->_actionIsMaximum = maximum;
    @try {
        [[self behavior] handleAction: self];
    } @finally {
        NS_EXTRA(NSSliderAccessory, self)->_actionSlider = previous;
        NS_EXTRA(NSSliderAccessory, self)->_actionIsMaximum = wasMaximum;
    }
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) != nil && [coder allowsKeyedCoding]) {
        NS_EXTRA(NSSliderAccessory, self)->_image = [[coder decodeObjectForKey: @"NSImageContent"] retain];
        NS_EXTRA(NSSliderAccessory, self)->_behavior = [[coder decodeObjectForKey: @"NSSliderAccessoryBehavior"] retain];
        if ([coder containsValueForKey: @"NSEnabled"])
            [self setEnabled: [coder decodeBoolForKey: @"NSEnabled"]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: [self _image] forKey: @"NSImageContent"];
        [coder encodeObject: NS_EXTRA(NSSliderAccessory, self)->_behavior forKey: @"NSSliderAccessoryBehavior"];
        [coder encodeBool: [self isEnabled] forKey: @"NSEnabled"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSliderAccessory, self)) {
        [NS_EXTRA(NSSliderAccessory, self)->_image release];
        [NS_EXTRA(NSSliderAccessory, self)->_behavior release];
    }
    NS_EXTRA_FREE(NSSliderAccessory, self);
    [super dealloc];
}

@end

@implementation NSSliderAccessoryBehavior

enum {
    SliderAccessoryAutomatic,
    SliderAccessoryStep,
    SliderAccessoryReset,
    SliderAccessoryTarget,
    SliderAccessoryHandler
};

+ (NSSliderAccessoryBehavior *) _behaviorOfKind: (NSInteger) kind {
    NSSliderAccessoryBehavior *behavior = [[[self alloc] init] autorelease];
    NS_EXTRA(NSSliderAccessoryBehavior, behavior)->_kind = kind;
    return behavior;
}

+ (NSSliderAccessoryBehavior *) automaticBehavior {
    return [self _behaviorOfKind: SliderAccessoryAutomatic];
}

+ (NSSliderAccessoryBehavior *) valueResetBehavior {
    return [self _behaviorOfKind: SliderAccessoryReset];
}

+ (NSSliderAccessoryBehavior *) valueStepBehavior {
    return [self _behaviorOfKind: SliderAccessoryStep];
}

+ (NSSliderAccessoryBehavior *) behaviorWithTarget: (id) target action: (SEL) action {
    NSSliderAccessoryBehavior *behavior = [self _behaviorOfKind: SliderAccessoryTarget];
    storeWeakOwner(&NS_EXTRA(NSSliderAccessoryBehavior, behavior)->_target, target);
    NS_EXTRA(NSSliderAccessoryBehavior, behavior)->_action = action;
    return behavior;
}

#if __BLOCKS__
+ (NSSliderAccessoryBehavior *) behaviorWithHandler: (void (^)(NSSliderAccessory *sender)) handler {
    NSSliderAccessoryBehavior *behavior = [self _behaviorOfKind: SliderAccessoryHandler];
    NS_EXTRA(NSSliderAccessoryBehavior, behavior)->_handler = [handler copy];
    return behavior;
}
#endif

// Nothing changes after creation
- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) != nil && [coder allowsKeyedCoding]) {
        NSString *action = [coder decodeObjectForKey: @"NSAction"];

        NS_EXTRA(NSSliderAccessoryBehavior, self)->_kind = [coder decodeIntegerForKey: @"NSBehavior"];
        storeWeakOwner(&NS_EXTRA(NSSliderAccessoryBehavior, self)->_target, [coder decodeObjectForKey: @"NSTarget"]);
        if (action != nil)
            NS_EXTRA(NSSliderAccessoryBehavior, self)->_action = NSSelectorFromString(action);
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSInteger kind = NS_EXTRA(NSSliderAccessoryBehavior, self)->_kind;

    if (kind == SliderAccessoryHandler)
        [NSException raise: NSInternalInconsistencyException
                    format: @"A slider accessory behavior with a handler cannot be archived"];
    if ([coder allowsKeyedCoding]) {
        [coder encodeInteger: kind forKey: @"NSBehavior"];
        if (kind == SliderAccessoryTarget) {
            SEL action = NS_EXTRA(NSSliderAccessoryBehavior, self)->_action;

            [coder encodeConditionalObject: objc_loadWeak(&NS_EXTRA(NSSliderAccessoryBehavior, self)->_target)
                                    forKey: @"NSTarget"];
            if (action != NULL)
                [coder encodeObject: NSStringFromSelector(action) forKey: @"NSAction"];
        }
    }
}

- (void) handleAction: (NSSliderAccessory *) sender {
    switch (NS_EXTRA(NSSliderAccessoryBehavior, self)->_kind) {
        case SliderAccessoryTarget: {
            SEL action = NS_EXTRA(NSSliderAccessoryBehavior, self)->_action;
            if (action != NULL)
                [NSApp sendAction: action to: objc_loadWeak(&NS_EXTRA(NSSliderAccessoryBehavior, self)->_target) from: sender];
            return;
        }
#if __BLOCKS__
        case SliderAccessoryHandler: {
            void (^handler)(NSSliderAccessory *) = NS_EXTRA(NSSliderAccessoryBehavior, self)->_handler;
            if (handler != nil)
                handler(sender);
            return;
        }
#endif
        default:
            break;
    }

    NSSlider *slider = [sender _actionSlider];
    if (slider == nil)
        return;

    // The value associated with an accessory is the one at its end of the slider. The automatic behavior steps, as
    // documented for touch bar items.
    double end = [sender _actionIsMaximum] ? [slider maxValue] : [slider minValue];
    double value = [slider doubleValue];

    if (NS_EXTRA(NSSliderAccessoryBehavior, self)->_kind == SliderAccessoryReset) {
        value = end;
    } else {
        double step = [slider altIncrementValue];

        // GUESS (not in the public documentation, not observed): without an increment of its own, the slider moves
        // by a tenth of its range, so that the accessory does something.
        if (step <= 0)
            step = ([slider maxValue] - [slider minValue]) / 10;
        value = end > value ? MIN(end, value + step) : MAX(end, value - step);
    }
    [slider setDoubleValue: value];
    [slider sendAction: [slider action] to: [slider target]];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSliderAccessoryBehavior, self)) {
        storeWeakOwner(&NS_EXTRA(NSSliderAccessoryBehavior, self)->_target, nil);
#if __BLOCKS__
        [NS_EXTRA(NSSliderAccessoryBehavior, self)->_handler release];
#endif
    }
    NS_EXTRA_FREE(NSSliderAccessoryBehavior, self);
    [super dealloc];
}

@end
