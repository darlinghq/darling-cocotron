/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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
#import <AppKit/NSClickGestureRecognizer.h>
#import "NSStubForwarding-Private.h"
#import <AppKit/NSEvent.h>
#import <AppKit/NSView.h>
#import <Foundation/NSKeyedArchiver.h>

#define EXTRA NS_EXTRA(NSClickGestureRecognizer, self)

// The buttons as NSEvent numbers them (0 is the primary one), which is how
// buttonMask has a bit for each.
static NSUInteger bitOfButton(NSInteger button) {
    return button >= 0 && button < (NSInteger) (sizeof(NSUInteger) * 8) ? (NSUInteger) 1 << button : 0;
}

@implementation NSClickGestureRecognizer

+ (unsigned int) _defaultDelayedEvents {
    return _NSGestureRecognizerDelaysPrimaryMouseButtonEvents;
}

- (instancetype) initWithTarget: (id) target action: (SEL) action {
    if ((self = [super initWithTarget: target action: action]))
        EXTRA->_buttonMask = 1;
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder])) {
        EXTRA->_buttonMask = 1;
        if ([coder containsValueForKey: @"NSClickGestureRecognizer.buttonMask"])
            EXTRA->_buttonMask = [coder decodeIntegerForKey: @"NSClickGestureRecognizer.buttonMask"];
        if ([coder containsValueForKey: @"NSClickGestureRecognizer.numberOfClicksRequired"])
            [self setNumberOfClicksRequired: [coder decodeIntegerForKey: @"NSClickGestureRecognizer.numberOfClicksRequired"]];
        if ([coder containsValueForKey: @"NSClickGestureRecognizer.numberOfTouchesRequired"])
            [self setNumberOfTouchesRequired: [coder decodeIntegerForKey: @"NSClickGestureRecognizer.numberOfTouchesRequired"]];
    }
    return self;
}

// QUIRK: only values other than the defaults are archived, under these keys.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-click-gesture-recognizer.m.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if (EXTRA->_buttonMask != 1)
        [coder encodeInteger: EXTRA->_buttonMask forKey: @"NSClickGestureRecognizer.buttonMask"];
    if ([self numberOfTouchesRequired] != 1)
        [coder encodeInteger: [self numberOfTouchesRequired] forKey: @"NSClickGestureRecognizer.numberOfTouchesRequired"];
    if ([self numberOfClicksRequired] != 1)
        [coder encodeInteger: [self numberOfClicksRequired] forKey: @"NSClickGestureRecognizer.numberOfClicksRequired"];
}

- (void) dealloc {
    NS_EXTRA_FREE(NSClickGestureRecognizer, self);
    [super dealloc];
}

// One touch until set, as macOS 10.14.4 to 27.3 have it. The mouse counts as one.
- (NSInteger) numberOfTouchesRequired {
    return EXTRA->_numberOfTouchesRequiredSet ? EXTRA->_numberOfTouchesRequired : 1;
}

- (void) setNumberOfTouchesRequired: (NSInteger) number {
    EXTRA->_numberOfTouchesRequired = number;
    EXTRA->_numberOfTouchesRequiredSet = YES;
}

- (NSUInteger) buttonMask {
    return EXTRA->_buttonMask;
}

- (void) setButtonMask: (NSUInteger) mask {
    if (mask != EXTRA->_buttonMask)
        EXTRA->_pressedButtons = 0;
    EXTRA->_buttonMask = mask;
}

// A press does not outlast these.
- (void) setEnabled: (BOOL) enabled {
    [super setEnabled: enabled];
    if (!enabled)
        EXTRA->_pressedButtons = 0;
}

- (void) _setView: (NSView *) view {
    [super _setView: view];
    EXTRA->_pressedButtons = 0;
}

- (NSInteger) numberOfClicksRequired {
    if (!NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequiredSet)
        return 1;
    return NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequired;
}

- (void) setNumberOfClicksRequired: (NSInteger) count {
    NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequired = count;
    NS_EXTRA(NSClickGestureRecognizer, self)->_numberOfClicksRequiredSet = YES;
}

// QUIRK: a click ends when the last button of the mask goes up, after all of
// them were down at the same time. It is none if the pointer was more than 5
// points away in between, or if it took too long, and leaving the view does
// not matter. Only clicks that follow each other count together: the first of
// them has the click count 1, and the next click after an action begins anew.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-click-gesture-recognizer.m.
// GUESS: a click with the secondary button is one for the mask 2, as the
// documentation says; macOS did not recognize the posted events of the probe.
// GUESS: the time is that of a double click (1.5 seconds are too long), and
// the distance is a straight line (5 points are a click, 7 are none).
- (void) _buttonDown: (NSEvent *) event button: (NSInteger) button {
    NSUInteger bit = bitOfButton(button) & EXTRA->_buttonMask;
    // The mouse is a single touch.
    if (bit == 0 || [self numberOfTouchesRequired] > 1)
        return;
    if (EXTRA->_pressedButtons == 0 || (EXTRA->_pressedButtons & bit) != 0) {
        EXTRA->_pressedButtons = 0;
        EXTRA->_hadAllButtons = NO;
        EXTRA->_startLocation = [event locationInWindow];
        EXTRA->_startTime = [event timestamp];
        if ([event clickCount] <= 1)
            EXTRA->_clicks = 0;
    }
    EXTRA->_pressedButtons |= bit;
    if (EXTRA->_pressedButtons == EXTRA->_buttonMask)
        EXTRA->_hadAllButtons = YES;
}

- (void) _pointerMoved: (NSEvent *) event {
    NSPoint location = [event locationInWindow];
    if (hypot(location.x - EXTRA->_startLocation.x, location.y - EXTRA->_startLocation.y) > 5) {
        EXTRA->_pressedButtons = 0;
        EXTRA->_clicks = 0;
    }
}

// QUIRK: when the same click also ends a double click for another recognizer
// of the view, only that one acts.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-click-gesture-recognizer.m.
- (BOOL) _isPartOfLongerClick {
    for (NSClickGestureRecognizer *other in [[self view] gestureRecognizers]) {
        if (![other isKindOfClass: [NSClickGestureRecognizer class]] || ![other isEnabled] || [other buttonMask] != EXTRA->_buttonMask ||
            [other numberOfClicksRequired] <= [self numberOfClicksRequired])
            continue;
        // It has had the event already, or is about to get it.
        if ([other state] == NSGestureRecognizerStateEnded || (NS_EXTRA(NSClickGestureRecognizer, other)->_pressedButtons != 0 &&
            NS_EXTRA(NSClickGestureRecognizer, other)->_clicks + 1 == [other numberOfClicksRequired]))
            return YES;
    }
    return NO;
}

- (void) _buttonUp: (NSEvent *) event button: (NSInteger) button {
    [self _pointerMoved: event];
    NSUInteger bit = bitOfButton(button);
    if ((EXTRA->_pressedButtons & bit) == 0)
        return;
    EXTRA->_pressedButtons &= ~bit;
    if (EXTRA->_pressedButtons != 0 || !EXTRA->_hadAllButtons)
        return;
    if ([event timestamp] - EXTRA->_startTime > [NSEvent doubleClickInterval]) {
        EXTRA->_clicks = 0;
        return;
    }
    if (++EXTRA->_clicks < [self numberOfClicksRequired])
        return;
    EXTRA->_clicks = 0;
    if (![self _isPartOfLongerClick])
        [self setState: NSGestureRecognizerStateEnded];
}

- (void) mouseDown: (NSEvent *) event {
    [self _buttonDown: event button: 0];
}

- (void) rightMouseDown: (NSEvent *) event {
    [self _buttonDown: event button: 1];
}

- (void) otherMouseDown: (NSEvent *) event {
    [self _buttonDown: event button: [event buttonNumber]];
}

- (void) mouseDragged: (NSEvent *) event {
    [self _pointerMoved: event];
}

- (void) rightMouseDragged: (NSEvent *) event {
    [self _pointerMoved: event];
}

- (void) otherMouseDragged: (NSEvent *) event {
    [self _pointerMoved: event];
}

- (void) mouseUp: (NSEvent *) event {
    [self _buttonUp: event button: 0];
}

- (void) rightMouseUp: (NSEvent *) event {
    [self _buttonUp: event button: 1];
}

- (void) otherMouseUp: (NSEvent *) event {
    [self _buttonUp: event button: [event buttonNumber]];
}

NS_STUB_FORWARDING

@end
