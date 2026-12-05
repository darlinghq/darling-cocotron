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

#import <AppKit/NSEvent_gesture.h>

@implementation NSEvent_gesture

- (instancetype) initWithType: (NSEventType) type
                     location: (NSPoint) location
                modifierFlags: (NSEventModifierFlags) modifierFlags
                       window: (NSWindow *) window
                        phase: (NSEventPhase) phase
                magnification: (CGFloat) magnification
                     rotation: (float) rotation
{
    if (type != NSEventTypeMagnify && type != NSEventTypeRotate) {
        Class cls = [self class];
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s]: not a gesture event type: %lu", cls, sel_getName(_cmd),
                            (unsigned long) type];
    }
    self = [super initWithType: type location: location modifierFlags: modifierFlags window: window];
    if (self != nil) {
        _phase = phase;
        _magnification = magnification;
        _rotation = rotation;
    }
    return self;
}

- (NSEventPhase) phase {
    return _phase;
}

- (CGFloat) magnification {
    return _magnification;
}

- (float) rotation {
    return _rotation;
}

@end
