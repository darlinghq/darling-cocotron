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

#import <AppKit/NSTouchBarItem.h>

@class NSFormatter, NSStepper, NSStackView, NSTextField;

NS_ASSUME_NONNULL_BEGIN

// Public API: macOS 10.15. Behaviour from the public NSStepperTouchBarItem.h header and documentation.
#define _NS_SIDE_NSStepperTouchBarItem 0, 1,
@interface NSStepperTouchBarItem : NSTouchBarItem {
    NSFormatter *_formatter;
#if __BLOCKS__
    void (^_drawingHandler)(NSRect rect, double value);
#else // the ppc slice is built without Blocks; the ivar keeps its size
    id _drawingHandler;
#endif
    double _maxValue;
    double _minValue;
    double _increment;
    double _value;
    id _target;
    SEL _action;
    NSString *_customizationLabel;
    NS_EXTRA_IVARS_BEGIN(NSStepperTouchBarItem)
        NSStepper *_stepper;
        NSStackView *_stepperView;
        NSTextField *_valueLabel;
    NS_SIDE_IVARS_END(NSStepperTouchBarItem)
}

+ (instancetype) stepperTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                         formatter: (NSFormatter *) formatter;
#if __BLOCKS__
+ (instancetype) stepperTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                    drawingHandler: (void (^)(NSRect rect, double value)) drawingHandler;
#endif

@property double maxValue;
@property double minValue;
@property double increment;
@property double value;
@property(weak, nullable) id target;
@property(nullable) SEL action;
@property(copy, null_resettable) NSString *customizationLabel;

@end

NS_ASSUME_NONNULL_END
