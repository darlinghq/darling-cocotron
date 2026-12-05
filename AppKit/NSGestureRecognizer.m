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

#import <AppKit/NSGestureRecognizer.h>
#import <AppKit/NSView.h>
#import <AppKit/NSEvent.h>

/*
 * Not part of the public API on macOS 10.10 but present in every later AppKit.
 * Xcode 10 links against it unconditionally, and a missing class symbol is a hard
 * dlopen() failure (it's a non-lazy reference), so it has to exist here as well.
 */
@interface NSImmediateActionGestureRecognizer : NSGestureRecognizer {
    id _animationController;
}
@property(assign) id animationController;
@end

@implementation NSGestureRecognizer

- (void) setRecognizesOnMouseDown: (BOOL) flag {
    // The X11 backend recognizes clicks when the button goes up.
}

- (instancetype)initWithTarget:(id)target action:(SEL)action
{
    if ((self = [super init]) != nil) {
        _target = target;
        _action = action;
        _enabled = YES;
        _state = NSGestureRecognizerStatePossible;
    }
    return self;
}

- (instancetype)init
{
    return [self initWithTarget:nil action:NULL];
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [self initWithTarget:nil action:NULL]) != nil) {
        if ([coder allowsKeyedCoding]) {
            if ([coder containsValueForKey:@"NSGestureRecognizerEnabled"])
                _enabled = [coder decodeBoolForKey:@"NSGestureRecognizerEnabled"];
            _delaysPrimaryMouseButtonEvents = [coder decodeBoolForKey:@"NSGestureRecognizerDelaysPrimaryMouseButtonEvents"];
            _delaysSecondaryMouseButtonEvents = [coder decodeBoolForKey:@"NSGestureRecognizerDelaysSecondaryMouseButtonEvents"];
            _delaysOtherMouseButtonEvents = [coder decodeBoolForKey:@"NSGestureRecognizerDelaysOtherMouseButtonEvents"];
            _delaysKeyEvents = [coder decodeBoolForKey:@"NSGestureRecognizerDelaysKeyEvents"];
            _delaysMagnificationEvents = [coder decodeBoolForKey:@"NSGestureRecognizerDelaysMagnificationEvents"];
            _delaysRotationEvents = [coder decodeBoolForKey:@"NSGestureRecognizerDelaysRotationEvents"];
            _allowedTouchTypes = [coder decodeIntegerForKey:@"NSGestureRecognizerAllowedTouchTypes"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder
{
    if ([coder allowsKeyedCoding]) {
        [coder encodeBool:_enabled forKey:@"NSGestureRecognizerEnabled"];
        [coder encodeBool:_delaysPrimaryMouseButtonEvents forKey:@"NSGestureRecognizerDelaysPrimaryMouseButtonEvents"];
        [coder encodeBool:_delaysSecondaryMouseButtonEvents forKey:@"NSGestureRecognizerDelaysSecondaryMouseButtonEvents"];
        [coder encodeBool:_delaysOtherMouseButtonEvents forKey:@"NSGestureRecognizerDelaysOtherMouseButtonEvents"];
        [coder encodeBool:_delaysKeyEvents forKey:@"NSGestureRecognizerDelaysKeyEvents"];
        [coder encodeBool:_delaysMagnificationEvents forKey:@"NSGestureRecognizerDelaysMagnificationEvents"];
        [coder encodeBool:_delaysRotationEvents forKey:@"NSGestureRecognizerDelaysRotationEvents"];
        [coder encodeInteger:_allowedTouchTypes forKey:@"NSGestureRecognizerAllowedTouchTypes"];
    }
}

- (void)dealloc
{
    [_lastEvent release];
    [super dealloc];
}

- (id)target { return _target; }
- (void)setTarget:(id)target { _target = target; }
- (SEL)action { return _action; }
- (void)setAction:(SEL)action { _action = action; }
- (NSGestureRecognizerState)state { return _state; }
- (void)setState:(NSGestureRecognizerState)state
{
    NSGestureRecognizerState previous = _state;
    if (state == NSGestureRecognizerStateBegan || (state == NSGestureRecognizerStateEnded &&
                                                   previous == NSGestureRecognizerStatePossible)) {
        // Transition out of Possible: give the delegate a chance to veto.
        if (previous == NSGestureRecognizerStatePossible && [_delegate respondsToSelector:@selector(gestureRecognizerShouldBegin:)] &&
            ![_delegate gestureRecognizerShouldBegin:self]) {
            _state = NSGestureRecognizerStateFailed;
            return;
        }
    }
    _state = state;
    if ((state == NSGestureRecognizerStateBegan || state == NSGestureRecognizerStateChanged ||
         state == NSGestureRecognizerStateEnded) && _action != NULL && _target != nil &&
        [_target respondsToSelector:_action])
        [_target performSelector:_action withObject:self];
}
- (id<NSGestureRecognizerDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSGestureRecognizerDelegate>)delegate { _delegate = delegate; }
- (BOOL)isEnabled { return _enabled; }

- (void)setEnabled:(BOOL)enabled
{
    if (_enabled == enabled)
        return;
    _enabled = enabled;
    if (!enabled) {
        // A disabled recognizer is cancelled if it is in the middle of a gesture.
        if (_state == NSGestureRecognizerStateBegan || _state == NSGestureRecognizerStateChanged)
            _state = NSGestureRecognizerStateCancelled;
        [self reset];
    }
}

- (NSView *)view { return _view; }
- (void)_setView:(NSView *)view { _view = view; }

- (BOOL)delaysPrimaryMouseButtonEvents { return _delaysPrimaryMouseButtonEvents; }
- (void)setDelaysPrimaryMouseButtonEvents:(BOOL)value { _delaysPrimaryMouseButtonEvents = value; }
- (BOOL)delaysSecondaryMouseButtonEvents { return _delaysSecondaryMouseButtonEvents; }
- (void)setDelaysSecondaryMouseButtonEvents:(BOOL)value { _delaysSecondaryMouseButtonEvents = value; }
- (BOOL)delaysOtherMouseButtonEvents { return _delaysOtherMouseButtonEvents; }
- (void)setDelaysOtherMouseButtonEvents:(BOOL)value { _delaysOtherMouseButtonEvents = value; }
- (BOOL)delaysKeyEvents { return _delaysKeyEvents; }
- (void)setDelaysKeyEvents:(BOOL)value { _delaysKeyEvents = value; }
- (BOOL)delaysMagnificationEvents { return _delaysMagnificationEvents; }
- (void)setDelaysMagnificationEvents:(BOOL)value { _delaysMagnificationEvents = value; }
- (BOOL)delaysRotationEvents { return _delaysRotationEvents; }
- (void)setDelaysRotationEvents:(BOOL)value { _delaysRotationEvents = value; }
- (NSUInteger)allowedTouchTypes { return _allowedTouchTypes; }
- (void)setAllowedTouchTypes:(NSUInteger)value { _allowedTouchTypes = value; }

/* Whether a recognizer that has just recognized an event of the given button
   (0 primary, 1 secondary, other) keeps it from the view. */
- (BOOL)_delaysEventsForButton:(NSInteger)button
{
    if (button == 0)
        return [self delaysPrimaryMouseButtonEvents];
    if (button == 1)
        return [self delaysSecondaryMouseButtonEvents];
    return [self delaysOtherMouseButtonEvents];
}

- (void)_noteEvent:(NSEvent *)event
{
    if (event != _lastEvent) {
        [_lastEvent release];
        _lastEvent = [event retain];
    }
}

- (NSPoint)locationInView:(NSView *)view
{
    NSPoint location = _lastEvent ? [_lastEvent locationInWindow] : NSZeroPoint;
    if (view != nil)
        return [view convertPoint:location fromView:nil];
    return location;
}

- (void)reset
{
    _state = NSGestureRecognizerStatePossible;
    [_lastEvent release];
    _lastEvent = nil;
}

- (void)mouseDown:(NSEvent *)event { [self _noteEvent:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self _noteEvent:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self _noteEvent:event]; }
- (void)mouseUp:(NSEvent *)event { [self _noteEvent:event]; }
- (void)rightMouseUp:(NSEvent *)event { [self _noteEvent:event]; }
- (void)otherMouseUp:(NSEvent *)event { [self _noteEvent:event]; }
- (void)mouseDragged:(NSEvent *)event { [self _noteEvent:event]; }
- (void)rightMouseDragged:(NSEvent *)event { [self _noteEvent:event]; }
- (void)otherMouseDragged:(NSEvent *)event { [self _noteEvent:event]; }
- (void)keyDown:(NSEvent *)event { }
- (void)keyUp:(NSEvent *)event { }
- (void)flagsChanged:(NSEvent *)event { }
- (void)tabletPoint:(NSEvent *)event { }
- (void)magnifyWithEvent:(NSEvent *)event { }
- (void)rotateWithEvent:(NSEvent *)event { }
- (void)pressureChangeWithEvent:(NSEvent *)event { }
- (void)touchesBeganWithEvent:(NSEvent *)event { }
- (void)touchesMovedWithEvent:(NSEvent *)event { }
- (void)touchesEndedWithEvent:(NSEvent *)event { }
- (void)touchesCancelledWithEvent:(NSEvent *)event { }

@end

@implementation NSRotationGestureRecognizer

- (CGFloat)rotation { return _rotation; }
- (void)setRotation:(CGFloat)rotation { _rotation = rotation; }
- (CGFloat)rotationInDegrees { return _rotation * 180.0 / M_PI; }
- (void)setRotationInDegrees:(CGFloat)degrees { _rotation = degrees * M_PI / 180.0; }

- (void)reset
{
    _rotation = 0;
    [super reset];
}

- (void)rotateWithEvent:(NSEvent *)event
{
    // NSEvent.rotation is in degrees; accumulate it while the gesture is in progress.
    if ([event respondsToSelector:@selector(rotation)])
        _rotation += [(id)event rotation] * M_PI / 180.0;
}

@end

@implementation NSMagnificationGestureRecognizer

- (CGFloat)magnification { return _magnification; }
- (void)setMagnification:(CGFloat)magnification { _magnification = magnification; }

- (void)reset
{
    _magnification = 0;
    [super reset];
}

- (BOOL)_delaysEventsForButton:(NSInteger)button
{
    return [self delaysMagnificationEvents];
}

- (void)magnifyWithEvent:(NSEvent *)event
{
    [self _noteEvent:event];
    if (_state == NSGestureRecognizerStateFailed)
        return;
    NSEventPhase phase = [event phase];
    _magnification += [event magnification];
    if (phase & NSEventPhaseBegan || (phase == NSEventPhaseNone && _state == NSGestureRecognizerStatePossible))
        [self setState:NSGestureRecognizerStateBegan];
    else if (phase & NSEventPhaseEnded)
        [self setState:_state == NSGestureRecognizerStatePossible ? NSGestureRecognizerStateFailed
                                                                   : NSGestureRecognizerStateEnded];
    else if (phase & NSEventPhaseCancelled)
        [self setState:NSGestureRecognizerStateCancelled];
    else if (_state == NSGestureRecognizerStatePossible)
        [self setState:NSGestureRecognizerStateBegan];
    else
        [self setState:NSGestureRecognizerStateChanged];
}

@end

// Force clicks never come from an X11 pointer, so the action never starts.
@implementation NSImmediateActionGestureRecognizer
@synthesize animationController = _animationController;
@end
