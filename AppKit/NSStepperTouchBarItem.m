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

// The stepper control and its Touch Bar rendering do not exist here; the item stores its value
// range, target/action, label, and the formatter or drawing handler it was created with.
// Defaults come from the public NSStepperTouchBarItem.h and documentation: maxValue 59.0, minValue 0.0,
// increment 1.0, customizationLabel empty string. Neither documents a default for value, so it is left
// at the zero the allocation gives it (inside the default range).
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

- (void) dealloc {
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
}

- (double) maxValue { return _maxValue; }
- (void) setMaxValue: (double) maxValue { _maxValue = maxValue; [self _clampValue]; }
- (double) minValue { return _minValue; }
- (void) setMinValue: (double) minValue { _minValue = minValue; [self _clampValue]; }
- (double) increment { return _increment; }
- (void) setIncrement: (double) increment { _increment = increment; }
- (double) value { return _value; }
- (void) setValue: (double) value { _value = value; [self _clampValue]; }
- (id) target { return _target; }
- (void) setTarget: (id) target { _target = target; }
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
