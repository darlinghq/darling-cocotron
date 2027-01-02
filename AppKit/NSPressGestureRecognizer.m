/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import "NSGestureRecognizer-Private.h"
#import <AppKit/NSPressGestureRecognizer.h>
#import "NSGestureState.h"
#import <limits.h>
#import <math.h>

@interface NSPressGestureRecognizer (PressTimer)
- (void) _pressTimerFired: (NSTimer *) timer;
@end

@interface NSPressGestureTimerTarget : NSObject {
    NSPressGestureRecognizer *_recognizer;
}

- (instancetype) initWithRecognizer: (NSPressGestureRecognizer *) recognizer;
- (void) timerFired: (NSTimer *) timer;
@end

@implementation NSPressGestureTimerTarget
- (instancetype) initWithRecognizer: (NSPressGestureRecognizer *) recognizer {
    if ((self = [super init]) != nil)
        _recognizer = recognizer;
    return self;
}

- (void) timerFired: (NSTimer *) timer {
    [_recognizer _pressTimerFired: timer];
}
@end

#define PRESS NS_EXTRA(NSPressGestureRecognizer, self)

@implementation NSPressGestureRecognizer

+ (unsigned int) _defaultDelayedEvents {
    return _NSGestureRecognizerDelaysPrimaryMouseButtonEvents;
}

- (NSTimeInterval) minimumPressDuration {
    if (!NS_EXTRA(NSPressGestureRecognizer, self)->_minimumPressDurationSet)
        return 0.5; // GUESS: the default is not documented
    return NS_EXTRA(NSPressGestureRecognizer, self)->_minimumPressDuration;
}

- (void) setMinimumPressDuration: (NSTimeInterval) duration {
    NS_EXTRA(NSPressGestureRecognizer, self)->_minimumPressDuration = duration;
    NS_EXTRA(NSPressGestureRecognizer, self)->_minimumPressDurationSet = YES;
}

// One touch until set, as macOS 10.14.4 to 27.3 have it. The mouse counts as one.
- (NSInteger) numberOfTouchesRequired {
    return PRESS->_numberOfTouchesRequiredSet ? PRESS->_numberOfTouchesRequired : 1;
}

- (void) setNumberOfTouchesRequired: (NSInteger) number {
    PRESS->_numberOfTouchesRequired = number;
    PRESS->_numberOfTouchesRequiredSet = YES;
}

// Documented as the distance that two clicks of a double click may be apart.
// QUIRK: that distance reads as 5 points. Evidence: black-box observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: test_quirk_gesture_defaults in tests/appkit-controls-properties.m
- (CGFloat) allowableMovement {
    return PRESS->_allowableMovementSet ? PRESS->_allowableMovement : 5.0;
}

- (void) setAllowableMovement: (CGFloat) movement {
    PRESS->_allowableMovement = movement;
    PRESS->_allowableMovementSet = YES;
}

- (NSUInteger) buttonMask {
    return PRESS->_buttonMaskSet ? PRESS->_buttonMask : 1;
}

- (void) setButtonMask: (NSUInteger) mask {
    [self reset];
    PRESS->_buttonMask = mask;
    PRESS->_buttonMaskSet = YES;
}

- (void) _invalidatePressTimer {
    [PRESS->_timer invalidate];
    [PRESS->_timer release];
    PRESS->_timer = nil;
}

- (void) reset {
    [self _invalidatePressTimer];
    PRESS->_pressedButtons = 0;
    [super reset];
}

- (void) setEnabled: (BOOL) enabled {
    [super setEnabled: enabled];
    if (!enabled)
        [self reset];
}

- (void) _setView: (NSView *) view {
    if (view != [self view]) {
        if (GestureStateIsActive((GestureState) [self state])) {
            [self setState: NSGestureRecognizerStateCancelled];
            [self _resetIfFinished];
        } else {
            [self reset];
        }
    }
    [super _setView: view];
}

- (void) _transitionWithInput: (GestureInput) input movementAllowed: (BOOL) allowsMovement {
    GestureState state = (GestureState) [self state];
    GestureState next = GesturePressTransition(state, input, allowsMovement);
    if (next != state || (next == GestureChanged && input == GestureMoving))
        [self setState: (NSGestureRecognizerState) next];
    if (GestureStateIsTerminal((GestureState) [self state]))
        [self _invalidatePressTimer];
}

- (void) _pressTimerFired: (NSTimer *) timer {
    if (timer != PRESS->_timer)
        return;

    [[self retain] autorelease];
    [self _invalidatePressTimer];
    if ([self isEnabled] && PRESS->_pressedButtons == [self buttonMask]) {
        [self _transitionWithInput: GestureStarting movementAllowed: YES];
        [self _resetIfFinished];
    }
}

static NSUInteger pressButtonBit(NSInteger button) {
    return button >= 0 && (NSUInteger) button < CHAR_BIT * sizeof(NSUInteger)
            ? (NSUInteger) 1 << button : 0;
}

- (void) _pressDown: (NSEvent *) event button: (NSInteger) button {
    NSUInteger bit = pressButtonBit(button) & [self buttonMask];
    // The mouse is a single touch.
    if (bit == 0 || ![self isEnabled] || [self numberOfTouchesRequired] > 1)
        return;

    if (PRESS->_pressedButtons == 0)
        PRESS->_startLocation = [event locationInWindow];
    PRESS->_pressedButtons |= bit;
    if (PRESS->_pressedButtons != [self buttonMask] || PRESS->_timer != nil ||
        [self state] != NSGestureRecognizerStatePossible)
        return;

    NSTimeInterval duration = [self minimumPressDuration];
    if (duration <= 0) {
        [self _transitionWithInput: GestureStarting movementAllowed: YES];
    } else if (isfinite(duration)) {
        if (PRESS->_timerTarget == nil)
            PRESS->_timerTarget = [[NSPressGestureTimerTarget alloc] initWithRecognizer: self];
        PRESS->_timer = [[NSTimer timerWithTimeInterval: duration target: PRESS->_timerTarget
                                              selector: @selector(timerFired:) userInfo: nil repeats: NO] retain];
        [[NSRunLoop currentRunLoop] addTimer: PRESS->_timer forMode: NSRunLoopCommonModes];
    }
}

- (BOOL) _movementAllowsPress: (NSEvent *) event {
    NSPoint location = [event locationInWindow];
    return hypot(location.x - PRESS->_startLocation.x, location.y - PRESS->_startLocation.y) <= [self allowableMovement];
}

- (void) _pressMoved: (NSEvent *) event {
    if (PRESS->_pressedButtons != 0)
        [self _transitionWithInput: GestureMoving movementAllowed: [self _movementAllowsPress: event]];
}

- (void) _pressUp: (NSEvent *) event button: (NSInteger) button {
    NSUInteger bit = pressButtonBit(button);
    if ((PRESS->_pressedButtons & bit) == 0)
        return;
    PRESS->_pressedButtons &= ~bit;
    [self _transitionWithInput: GestureStopping movementAllowed: [self _movementAllowsPress: event]];
}

- (void) mouseDown: (NSEvent *) event {
    [self _pressDown: event button: 0];
}

- (void) rightMouseDown: (NSEvent *) event {
    [self _pressDown: event button: 1];
}

- (void) otherMouseDown: (NSEvent *) event {
    [self _pressDown: event button: [event buttonNumber]];
}

- (void) mouseDragged: (NSEvent *) event {
    [self _pressMoved: event];
}

- (void) rightMouseDragged: (NSEvent *) event {
    [self _pressMoved: event];
}

- (void) otherMouseDragged: (NSEvent *) event {
    [self _pressMoved: event];
}

- (void) mouseUp: (NSEvent *) event {
    [self _pressUp: event button: 0];
}

- (void) rightMouseUp: (NSEvent *) event {
    [self _pressUp: event button: 1];
}

- (void) otherMouseUp: (NSEvent *) event {
    [self _pressUp: event button: [event buttonNumber]];
}

- (void) mouseCancelled: (NSEvent *) event {
    if (PRESS->_pressedButtons != 0)
        [self _transitionWithInput: GestureInterrupted movementAllowed: YES];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        if ([coder containsValueForKey: @"NSPressGestureRecognizer.minimumPressDuration"])
            [self setMinimumPressDuration: [coder decodeDoubleForKey: @"NSPressGestureRecognizer.minimumPressDuration"]];
        if ([coder containsValueForKey: @"NSPressGestureRecognizer.allowableMovement"])
            [self setAllowableMovement: [coder decodeDoubleForKey: @"NSPressGestureRecognizer.allowableMovement"]];
        if ([coder containsValueForKey: @"NSPressGestureRecognizer.buttonMask"])
            [self setButtonMask: [coder decodeIntegerForKey: @"NSPressGestureRecognizer.buttonMask"]];
        if ([coder containsValueForKey: @"NSPressGestureRecognizer.numberOfTouchesRequired"])
            [self setNumberOfTouchesRequired: [coder decodeIntegerForKey: @"NSPressGestureRecognizer.numberOfTouchesRequired"]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if (PRESS->_minimumPressDurationSet)
        [coder encodeDouble: [self minimumPressDuration] forKey: @"NSPressGestureRecognizer.minimumPressDuration"];
    if (PRESS->_allowableMovementSet)
        [coder encodeDouble: [self allowableMovement] forKey: @"NSPressGestureRecognizer.allowableMovement"];
    if (PRESS->_buttonMaskSet)
        [coder encodeInteger: [self buttonMask] forKey: @"NSPressGestureRecognizer.buttonMask"];
    if ([self numberOfTouchesRequired] != 1)
        [coder encodeInteger: [self numberOfTouchesRequired] forKey: @"NSPressGestureRecognizer.numberOfTouchesRequired"];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPressGestureRecognizer, self)) {
        [self _invalidatePressTimer];
        [PRESS->_timerTarget release];
    }
    NS_EXTRA_FREE(NSPressGestureRecognizer, self);
    [super dealloc];
}

@end
