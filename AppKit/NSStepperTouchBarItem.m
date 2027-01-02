/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSStepperTouchBarItem.h>

#import <AppKit/NSApplication.h>
#import <AppKit/NSStepper.h>
#import <AppKit/NSStackView.h>
#import <AppKit/NSTextField.h>
#import <objc/runtime.h>
#import "NSWeakOwner.h"

@implementation NSStepperTouchBarItem

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        _maxValue = 59.0;
        _minValue = 0.0;
        _increment = 1.0;
        _customizationLabel = @"";
    }
    return self;
}

+ (instancetype) stepperTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                         formatter: (NSFormatter *) formatter {
    NSStepperTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    item->_formatter = [formatter retain];
    return item;
}

#if __BLOCKS__
+ (instancetype) stepperTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                    drawingHandler: (void (^)(NSRect rect, double value)) drawingHandler {
    NSStepperTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    item->_drawingHandler = [drawingHandler copy];
    return item;
}
#endif

- (void) _updateStepperView {
    if (!NS_EXTRA_ALLOCATED(NSStepperTouchBarItem, self))
        return;

    NSStepper *stepper = NS_EXTRA(NSStepperTouchBarItem, self)->_stepper;
    [stepper setMinValue: _minValue];
    [stepper setMaxValue: MAX(_minValue, _maxValue)];
    [stepper setIncrement: _increment];
    [stepper setDoubleValue: _value];
    NSNumber *number = [NSNumber numberWithDouble: _value];
    NSString *label = [_formatter stringForObjectValue: number];
    [NS_EXTRA(NSStepperTouchBarItem, self)->_valueLabel setStringValue: label ?: [number stringValue]];
}

- (void) _stepperChanged: (NSStepper *) sender {
    [self setValue: [sender doubleValue]];
    if (_action != NULL)
        [NSApp sendAction: _action to: [self target] from: self];
}

- (NSView *) view {
    if (NS_EXTRA(NSStepperTouchBarItem, self)->_stepperView == nil) {
        NSStepper *stepper = [[NSStepper alloc] initWithFrame: NSMakeRect(0, 0, 16, 24)];
        [stepper setTarget: self];
        [stepper setAction: @selector(_stepperChanged:)];
        NSTextField *label = [[NSTextField labelWithString: @""] retain];
        NS_EXTRA(NSStepperTouchBarItem, self)->_stepper = stepper;
        NS_EXTRA(NSStepperTouchBarItem, self)->_valueLabel = label;
        NS_EXTRA(NSStepperTouchBarItem, self)->_stepperView =
            [[NSStackView stackViewWithViews: [NSArray arrayWithObjects: label, stepper, nil]] retain];
        [self _updateStepperView];
    }
    return NS_EXTRA(NSStepperTouchBarItem, self)->_stepperView;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding]) {
        _formatter = [[coder decodeObjectForKey: @"NSStepperTouchBarItemFormatterKey"] retain];
        _maxValue = [coder containsValueForKey: @"NSStepperTouchBarItemMaxValueKey"]
            ? [coder decodeDoubleForKey: @"NSStepperTouchBarItemMaxValueKey"] : 59.0;
        _minValue = [coder decodeDoubleForKey: @"NSStepperTouchBarItemMinValueKey"];
        _increment = [coder containsValueForKey: @"NSStepperTouchBarItemIncrementKey"]
            ? [coder decodeDoubleForKey: @"NSStepperTouchBarItemIncrementKey"] : 1.0;
        [self setValue: [coder decodeDoubleForKey: @"NSStepperTouchBarItemValueKey"]];
        [self setCustomizationLabel: [coder decodeObjectForKey: @"NSStepperTouchBarItemCustomizationLabelKey"]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: _formatter forKey: @"NSStepperTouchBarItemFormatterKey"];
        [coder encodeDouble: _maxValue forKey: @"NSStepperTouchBarItemMaxValueKey"];
        [coder encodeDouble: _minValue forKey: @"NSStepperTouchBarItemMinValueKey"];
        [coder encodeDouble: _increment forKey: @"NSStepperTouchBarItemIncrementKey"];
        [coder encodeDouble: _value forKey: @"NSStepperTouchBarItemValueKey"];
        [coder encodeObject: _customizationLabel forKey: @"NSStepperTouchBarItemCustomizationLabelKey"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSStepperTouchBarItem, self)) {
        [NS_EXTRA(NSStepperTouchBarItem, self)->_stepper setTarget: nil];
        [NS_EXTRA(NSStepperTouchBarItem, self)->_stepper release];
        [NS_EXTRA(NSStepperTouchBarItem, self)->_stepperView release];
        [NS_EXTRA(NSStepperTouchBarItem, self)->_valueLabel release];
    }
    NS_EXTRA_FREE(NSStepperTouchBarItem, self);
    storeWeakOwner(&_target, nil);
    [_formatter release];
    [_drawingHandler release];
    [_customizationLabel release];
    [super dealloc];
}

// The value always lies inside [minValue, maxValue] (the minimum wins if the range is inverted): setting it, and
// moving either end of the range, clamp it.
// Evidence: black-box observation on macOS 26.7.3 (tier 2): value -5 with minimum 0 reads 0; maximum 10 with value 30
// leaves 10; then minimum 20 leaves 20. Test: tests/appkit-stepper-touch-bar-item.m (test_quirk_value_is_clamped)
- (void) _clampValue {
    _value = MAX(_minValue, MIN(_maxValue, _value));
    [self _updateStepperView];
}

- (double) maxValue { return _maxValue; }
- (void) setMaxValue: (double) maxValue { _maxValue = maxValue; [self _clampValue]; }
- (double) minValue { return _minValue; }
- (void) setMinValue: (double) minValue { _minValue = minValue; [self _clampValue]; }
- (double) increment { return _increment; }
- (void) setIncrement: (double) increment {
    _increment = increment;
    [self _updateStepperView];
}

- (double) value { return _value; }
- (void) setValue: (double) value { _value = value; [self _clampValue]; }
- (id) target {
    return objc_loadWeak(&_target);
}

- (void) setTarget: (id) target {
    storeWeakOwner(&_target, target);
}

- (SEL) action { return _action; }
- (void) setAction: (SEL) action { _action = action; }

- (NSString *) customizationLabel {
    @synchronized (self) {
        return [[_customizationLabel retain] autorelease];
    }
}

- (void) setCustomizationLabel: (NSString *) label {
    // null_resettable: nil resets to the documented default, the empty string.
    NSString *copy = [(label != nil ? label : @"") copy];
    @synchronized (self) {
        [_customizationLabel release];
        _customizationLabel = copy;
    }
}

@end
