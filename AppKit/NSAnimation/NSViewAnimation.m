/* Copyright (c) 2007 Christopher J. W. Lloyd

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
#import <AppKit/NSView.h>
#import <AppKit/NSViewAnimation.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>
#import <objc/runtime.h>

NSString *const NSViewAnimationStartFrameKey = @"NSViewAnimationStartFrameKey";
NSString *const NSViewAnimationEndFrameKey = @"NSViewAnimationEndFrameKey";
NSString *const NSViewAnimationTargetKey = @"NSViewAnimationTargetKey";
NSString *const NSViewAnimationEffectKey = @"NSViewAnimationEffectKey";

NSString *const NSViewAnimationFadeInEffect = @"NSViewAnimationFadeInEffect";
NSString *const NSViewAnimationFadeOutEffect = @"NSViewAnimationFadeOutEffect";

static char _resolvedAnimationsKey;

@implementation NSViewAnimation

- initWithViewAnimations: (NSArray *) animations {
    // default is 0.5
    [super initWithDuration: 0.5 animationCurve: NSAnimationEaseInOut];
    _animations = [animations retain];
    return self;
}

- (void) dealloc {
    [_animations release];
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSViewAnimation *result = [super copyWithZone: zone];

    result->_animations = [_animations copy];

    return result;
}

- (void) _forgetResolvedAnimations {
    objc_setAssociatedObject(self, &_resolvedAnimationsKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSArray *) viewAnimations {
    return _animations;
}

- (void) setViewAnimations: (NSArray *) animations {
    animations = [animations retain];
    [_animations release];
    _animations = animations;
    [self _forgetResolvedAnimations];
}

// Fills in the frames an animation left out: both default to the frame the
// target has when the animation starts.
- (NSArray *) _resolvedAnimations {
    NSArray *resolved = objc_getAssociatedObject(self, &_resolvedAnimationsKey);
    if (resolved != nil)
        return resolved;

    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *info in _animations) {
        id target = [info objectForKey: NSViewAnimationTargetKey];
        if (target == nil)
            continue;

        NSMutableDictionary *copy = [[info mutableCopy] autorelease];
        NSValue *frame = [NSValue valueWithRect: [target frame]];
        if ([copy objectForKey: NSViewAnimationStartFrameKey] == nil)
            [copy setObject: frame forKey: NSViewAnimationStartFrameKey];
        if ([copy objectForKey: NSViewAnimationEndFrameKey] == nil)
            [copy setObject: frame forKey: NSViewAnimationEndFrameKey];
        [result addObject: copy];
    }

    objc_setAssociatedObject(self, &_resolvedAnimationsKey, result,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

- (void) startAnimation {
    if (![self isAnimating]) {
        [self _forgetResolvedAnimations];
        [self _resolvedAnimations];
    }
    [super startAnimation];
}

// Stopping a view animation early leaves the views where it would have ended.
- (void) stopAnimation {
    if ([self isAnimating] && [self currentProgress] < 1.0)
        [self setCurrentProgress: 1.0];
    [super stopAnimation];
}

- (void) setCurrentProgress: (NSAnimationProgress) progress {
    [super setCurrentProgress: progress];

    BOOL isFinalFrame = (progress >= 1.0) ? YES : NO;
    CGFloat value = isFinalFrame ? 1.0 : [self currentValue];

    for (NSDictionary *info in [self _resolvedAnimations]) {
        id target = [info objectForKey: NSViewAnimationTargetKey];
        NSRect startRect =
                [[info objectForKey: NSViewAnimationStartFrameKey] rectValue];
        NSRect endRect =
                [[info objectForKey: NSViewAnimationEndFrameKey] rectValue];
        NSString *effect = [info objectForKey: NSViewAnimationEffectKey];
        BOOL isView = [target isKindOfClass: [NSView class]];

        if (!NSEqualRects(startRect, endRect)) {
            NSRect rect = endRect;

            if (!isFinalFrame) {
                rect.origin.x = round(startRect.origin.x +
                        (endRect.origin.x - startRect.origin.x) * value);
                rect.origin.y = round(startRect.origin.y +
                        (endRect.origin.y - startRect.origin.y) * value);
                rect.size.width = round(startRect.size.width +
                        (endRect.size.width - startRect.size.width) * value);
                rect.size.height = round(startRect.size.height +
                        (endRect.size.height - startRect.size.height) * value);
            }

            if (isView)
                [target setFrame: rect];
            else
                [target setFrame: rect display: YES];
        }

        if ([effect isEqualToString: NSViewAnimationFadeInEffect]) {
            if (isView) {
                if (progress > 0)
                    [target setHidden: NO];
            } else {
                [target setAlphaValue: value];
                if (progress > 0)
                    [target orderFront: nil];
            }
        } else if ([effect isEqualToString: NSViewAnimationFadeOutEffect]) {
            if (isView) {
                if (isFinalFrame)
                    [target setHidden: YES];
            } else {
                [target setAlphaValue: 1.0 - value];
                if (isFinalFrame)
                    [target orderOut: nil];
            }
        }

        if (isView)
            [[target superview] setNeedsDisplay: YES];
    }
}

@end
