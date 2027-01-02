/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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
#import "NSViewLayoutInternal.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSProgressIndicator.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSProgress.h>
#import <Foundation/NSKeyValueObserving.h>
#import <objc/runtime.h>

static char progressIndicatorFontKey;
static char observedProgressKey;

// Observes the progress objects for all indicators. A progress may change on any thread while its indicator goes away;
// this object never does, so a notification on its way always has a receiver. The indicators are used on the main
// thread only.
@interface NSProgressIndicatorObserver : NSObject {
    CFMutableSetRef _indicators; // not retained: they remove themselves
    NSMutableSet *_changed;      // what the main thread will look at, guarded by this object
}
+ (NSProgressIndicatorObserver *) sharedObserver;
- (void) addIndicator: (NSProgressIndicator *) indicator ofProgress: (NSProgress *) progress;
- (void) removeIndicator: (NSProgressIndicator *) indicator ofProgress: (NSProgress *) progress;
@end

@interface NSProgressIndicator (ObservedProgress)
- (void) _applyObservedProgress;
@end

@implementation NSProgressIndicatorObserver

+ (NSProgressIndicatorObserver *) sharedObserver {
    static NSProgressIndicatorObserver *shared;

    @synchronized(self) {
        if (shared == nil)
            shared = [[self alloc] init];
    }
    return shared;
}

- (instancetype) init {
    if ((self = [super init]) != nil) {
        _indicators = CFSetCreateMutable(NULL, 0, NULL);
        _changed = [[NSMutableSet alloc] init];
    }
    return self;
}

- (void) addIndicator: (NSProgressIndicator *) indicator ofProgress: (NSProgress *) progress {
    CFSetAddValue(_indicators, indicator);
    [progress addObserver: self forKeyPath: @"fractionCompleted" options: 0 context: &observedProgressKey];
    [progress addObserver: self forKeyPath: @"indeterminate" options: 0 context: &observedProgressKey];
}

- (void) removeIndicator: (NSProgressIndicator *) indicator ofProgress: (NSProgress *) progress {
    [progress removeObserver: self forKeyPath: @"fractionCompleted" context: &observedProgressKey];
    [progress removeObserver: self forKeyPath: @"indeterminate" context: &observedProgressKey];
    CFSetRemoveValue(_indicators, indicator);
}

- (void) _update: (NSProgress *) progress {
    @synchronized(self) {
        [_changed removeObject: progress];
    }
    for (NSProgressIndicator *indicator in [[(NSSet *) _indicators allObjects] objectEnumerator]) {
        if ([indicator observedProgress] == progress)
            [indicator _applyObservedProgress];
    }
}

- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object
                         change: (NSDictionary *) change context: (void *) context {
    if ([NSThread isMainThread]) {
        [self _update: object];
        return;
    }

    BOOL waits;
    @synchronized(self) {
        waits = [_changed containsObject: object];
        if (!waits)
            [_changed addObject: object];
    }
    if (!waits)
        [self performSelectorOnMainThread: @selector(_update:) withObject: object waitUntilDone: NO];
}

@end

@implementation NSProgressIndicator

// A progress indicator hugs like a control (observed on macOS 10.14.4 and 26.7.3).
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return orientation == NSLayoutConstraintOrientationVertical ? NSLayoutPriorityDefaultHigh : NSLayoutPriorityDefaultLow;
}


// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    unsigned flags = _style == NSProgressIndicatorSpinningStyle ? 0x1000 : 0;
    flags |= _size == NSSmallControlSize ? 0x100 : 0;
    flags |= _displayWhenStopped ? 0 : 0x2000;
    flags |= _isIndeterminate ? 0x02 : 0;
    [coder encodeInt: flags forKey: @"NSpiFlags"];
    [coder encodeDouble: _minValue forKey: @"NSMinValue"];
    [coder encodeDouble: _maxValue forKey: @"NSMaxValue"];
    // Our keys, written for what is not the default: how an Apple archive holds these is not known
    if (_value != _minValue)
        [coder encodeDouble: _value forKey: @"DarlingValue"];
    if (_size == NSMiniControlSize)
        [coder encodeBool: YES forKey: @"DarlingMiniSize"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NSpiFlags"];

        _minValue = [keyed decodeDoubleForKey: @"NSMinValue"];
        _maxValue = [keyed decodeDoubleForKey: @"NSMaxValue"];
        _value = _minValue;
        _animationDelay = 5.0 / 60.0;
        _animationTimer = nil;
        _animationValue = 0;
        _style = (flags & 0x1000) ? NSProgressIndicatorSpinningStyle
                                  : NSProgressIndicatorBarStyle;
        _size = (flags & 0x100) ? NSSmallControlSize : NSRegularControlSize;
        _displayWhenStopped = (flags & 0x2000) ? NO : YES; // inverted
        _isBezeled = YES;
        _isIndeterminate = (flags & 0x02) ? YES : NO;
        _usesThreadedAnimation = NO;
        if ([keyed containsValueForKey: @"DarlingValue"])
            _value = [keyed decodeDoubleForKey: @"DarlingValue"];
        if ([keyed decodeBoolForKey: @"DarlingMiniSize"])
            _size = NSMiniControlSize;
    } else {
        NSInteger version = [coder versionForClassName: @"NSProgressIndicator"];
        char bezeled = 0, indeterminate = 0, sizeByte = 0;

        // The two flag bytes, the range (floats up to version 211, doubles after) and, from
        // version 219, a byte with the control size in bits 2-3 (its other bits have an
        // unknown meaning). The style, the displayed-when-stopped and threaded-animation
        // settings and the value are not archived: the value reads as the minimum.
        if (version <= 211) {
            float minValue, maxValue;
            [coder decodeValuesOfObjCTypes: "ccff", &bezeled, &indeterminate, &minValue, &maxValue];
            _minValue = minValue;
            _maxValue = maxValue;
        } else if (version <= 218) {
            [coder decodeValuesOfObjCTypes: "ccdd", &bezeled, &indeterminate, &_minValue, &_maxValue];
        } else {
            [coder decodeValuesOfObjCTypes: "ccddc", &bezeled, &indeterminate, &_minValue, &_maxValue, &sizeByte];
        }
        _isBezeled = bezeled != 0;
        _isIndeterminate = indeterminate != 0;
        _size = (sizeByte >> 2) & 3;
        _value = _minValue;
        _animationDelay = 5.0 / 60.0;
        _animationTimer = nil;
        _animationValue = 0;
        _style = NSProgressIndicatorBarStyle;
        _displayWhenStopped = YES;
        _usesThreadedAnimation = NO;
    }
    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    _value = 0;
    _minValue = 0;
    _maxValue = 100;
    _animationDelay = 5.0 / 60.0;
    _animationTimer = nil;
    _animationValue = 0;
    _style = NSProgressIndicatorBarStyle;
    _size = NSRegularControlSize;
    _tint = 0;
    // documented default: the indicator is shown while it is not animating
    _displayWhenStopped = YES;
    _isBezeled = YES;
    _isIndeterminate = YES;
    _usesThreadedAnimation = NO;

    return self;
}

- (void) _invalidateTimer {
    if (_animationTimer != nil) {
        [self willChangeValueForKey: @"animate"];
        [_animationTimer invalidate];
        [_animationTimer release];
        _animationTimer = nil;
        [self didChangeValueForKey: @"animate"];
    }
}

- (void) _buildTimer {
    if (_animationTimer == nil) {
        [self willChangeValueForKey: @"animate"];
        _animationTimer = [[NSTimer timerWithTimeInterval: _animationDelay
                                                   target: self
                                                 selector: @selector(animate:)
                                                 userInfo: nil
                                                  repeats: YES] retain];

        // FIXME: does it do this? Or does it add it to the current mode?
        // Apple's does work in a modal panel (right?)_
        [[NSRunLoop currentRunLoop] addTimer: _animationTimer
                                     forMode: NSDefaultRunLoopMode];
        [[NSRunLoop currentRunLoop] addTimer: _animationTimer
                                     forMode: NSModalPanelRunLoopMode];

        [self didChangeValueForKey: @"animate"];
    }
}

- (NSProgress *) observedProgress {
    return objc_getAssociatedObject(self, &observedProgressKey);
}

// A running progress is shown from 0 to 100.
- (void) _applyObservedProgress {
    NSProgress *progress = [self observedProgress];

    [self setIndeterminate: [progress isIndeterminate]];
    [self setMinValue: 0];
    [self setMaxValue: 100];
    [self setDoubleValue: [progress isIndeterminate] ? 0 : 100 * [progress fractionCompleted]];
}

- (void) setObservedProgress: (NSProgress *) progress {
    NSProgress *previous = [self observedProgress];
    if (previous == progress)
        return;

    NSProgressIndicatorObserver *observer = [NSProgressIndicatorObserver sharedObserver];
    if (previous != nil)
        [observer removeIndicator: self ofProgress: previous];
    objc_setAssociatedObject(self, &observedProgressKey, progress, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (progress != nil) {
        [observer addIndicator: self ofProgress: progress];
        [self _applyObservedProgress];
    }
}

- (void) dealloc {
    [self setObservedProgress: nil];
    [self _invalidateTimer];
    objc_setAssociatedObject(self, &progressIndicatorFontKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

// QUIRK: the spinning style is drawn at the size of its control size (32, 16 or 10 points square for the regular,
// small and mini sizes), centred in the view (rounded down), whatever the view's size. Not documented. Evidence:
// black-box renders of NSProgressIndicator on macOS 10.14.4 at 1x in 40 x 40 point views (tier 2).
// Test: test_quirk_spinner_size in tests/appkit-small-controls-aqua.m
- (NSRect) _spinnerRect {
    NSRect bounds = [self bounds];
    CGFloat side = _size == NSSmallControlSize ? 16 : (_size == NSMiniControlSize ? 10 : 32);
    CGFloat left = floor((NSWidth(bounds) - side) / 2), top = floor((NSHeight(bounds) - side) / 2);

    return NSMakeRect(NSMinX(bounds) + left, [self isFlipped] ? NSMinY(bounds) + top : NSMaxY(bounds) - top - side,
                      side, side);
}

- (void) drawIndeterminateCircular {
    // the leading spoke moves clockwise as the animation runs; at rest it is at the top
    NSInteger phase = [[self graphicsStyle] spinningProgressPhaseForAnimation: _animationValue];

    [[self graphicsStyle] drawSpinningProgressIndicatorInRect: [self _spinnerRect] phase: phase];
}

- (void) drawRect: (NSRect) clipRect {
    if (_style == NSProgressIndicatorBarStyle) {
        if (_isIndeterminate) {
            if ([self isDisplayedWhenStopped] || (_animationTimer != nil)) {
                [[self graphicsStyle]
                        drawProgressIndicatorIndeterminate: _bounds
                                                  clipRect: clipRect
                                                   bezeled: _isBezeled
                                                 animation: _animationValue];
            }
        } else {
            double value = (_value - _minValue) / (_maxValue - _minValue);

            [[self graphicsStyle] drawProgressIndicatorDeterminate: _bounds
                                                          clipRect: clipRect
                                                           bezeled: _isBezeled
                                                             value: value];
        }
    } else {
        if ([self isIndeterminate]) {
            if ([self isDisplayedWhenStopped] || (_animationTimer != nil)) {
                [self drawIndeterminateCircular];
            }
        } else {
            double range = _maxValue - _minValue;

            [[self graphicsStyle] drawSpinningProgressPieInRect: [self _spinnerRect]
                                                          value: range > 0 ? (_value - _minValue) / range : 0
                                                        flipped: [self isFlipped]];
        }
    }
}

- (NSProgressIndicatorStyle) style {
    return _style;
}

- (NSControlSize) controlSize {
    return _size;
}

- (NSControlTint) controlTint {
    return _tint;
}

- (BOOL) isDisplayedWhenStopped {
    return _displayWhenStopped;
}

- (BOOL) usesThreadedAnimation {
    return _usesThreadedAnimation;
}

- (double) minValue {
    return _minValue;
}

- (double) maxValue {
    return _maxValue;
}

- (double) doubleValue {
    return _value;
}

- (NSTimeInterval) animationDelay {
    return _animationDelay;
}

- (BOOL) isIndeterminate {
    return _isIndeterminate;
}

- (BOOL) isBezeled {
    return _isBezeled;
}

// Compatibility getter/setter; stored via OBJC_ASSOCIATION_RETAIN_NONATOMIC so the 0x90 i386 layout is unchanged.
- (NSFont *) font {
    return objc_getAssociatedObject(self, &progressIndicatorFontKey);
}

- (void) setStyle: (NSProgressIndicatorStyle) value {
    _style = value;
    [self invalidateIntrinsicContentSize];
    [self sizeToFit];
    [self setNeedsDisplay: YES];
}

- (void) setControlSize: (NSControlSize) value {
    _size = value;
    [self invalidateIntrinsicContentSize];
    [self sizeToFit];
    [self setNeedsDisplay: YES];
}

- (void) setControlTint: (NSControlTint) value {
    _tint = value;
    [self setNeedsDisplay: YES];
}

- (void) setDisplayedWhenStopped: (BOOL) value {
    _displayWhenStopped = value;
    [self setNeedsDisplay: YES];
}

- (void) setUsesThreadedAnimation: (BOOL) value {
    // This currently has no effect on the indicator - but no need to complain
    // about it
    _usesThreadedAnimation = value;
}

- (void) setMinValue: (double) value {
    _minValue = value;
    [self setNeedsDisplay: YES];
}

- (void) setMaxValue: (double) value {
    _maxValue = value;
    [self setNeedsDisplay: YES];
}

- (void) setDoubleValue: (double) value {
    if (value < _minValue)
        value = _minValue;
    if (value > _maxValue)
        value = _maxValue;

    _value = value;
    [self setNeedsDisplay: YES];
}

- (void) setAnimationDelay: (double) delay {
    _animationDelay = delay;
    // a stopped indicator stays stopped
    if (_animationTimer != nil) {
        [self _invalidateTimer];
        [self _buildTimer];
    }
}

- (void) setIndeterminate: (BOOL) flag {
    _isIndeterminate = flag;
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setBezeled: (BOOL) flag {
    _isBezeled = flag;
    [self setNeedsDisplay: YES];
}

- (void) setFont: (NSFont *) font {
    objc_setAssociatedObject(self, &progressIndicatorFontKey, font,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) incrementBy: (double) value {
    [self setDoubleValue: _value + value];
}

// QUIRK: a spinning indicator sizes itself to a square of 32, 16 or 10 points for the regular, small and mini
// control sizes. Not documented. Evidence: black-box observation on macOS 10.14.4 (tier 2) of the frame after
// -sizeToFit. Test: appkit-progress-aqua.m
- (void) sizeToFit {
    if (_style == NSProgressIndicatorSpinningStyle) {
        CGFloat side = _size == NSSmallControlSize ? 16 : (_size == NSMiniControlSize ? 10 : 32);

        [self setFrameSize: NSMakeSize(side, side)];
    }
}

// QUIRK: a bar has a natural height of 20 points, or 12 for the small and mini control sizes, and no natural width; a
// spinning indicator is the square of -sizeToFit, except that a determinate one is not smaller than 16 points. Not
// documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: appkit-progress-intrinsic-size.m
- (NSSize) intrinsicContentSize {
    BOOL isSmall = _size == NSSmallControlSize || _size == NSMiniControlSize;

    if (_style != NSProgressIndicatorSpinningStyle)
        return NSMakeSize(NSViewNoIntrinsicMetric, isSmall ? 12 : 20);
    CGFloat side = _size == NSMiniControlSize && _isIndeterminate ? 10 : (isSmall ? 16 : 32);
    return NSMakeSize(side, side);
}

- (void) _runThreadedAnimation: (id) arg {
    _endThreadedAnimation = NO;

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    [self _buildTimer];
    [self setNeedsDisplay: YES];

    BOOL isRunning = YES;
    do {
        isRunning =
                [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                         beforeDate: [NSDate distantFuture]];
    } while (isRunning && _endThreadedAnimation == NO);

    [self _invalidateTimer];

    [pool drain];
}

- (void) _stopThreadedAnimation {
    _endThreadedAnimation = YES;
}

- (void) startAnimation: sender {
    if (!_isIndeterminate)
        return;

    if (NO && _usesThreadedAnimation) {
        [NSThread detachNewThreadSelector: @selector(_runThreadedAnimation:)
                                 toTarget: self
                               withObject: nil];
    } else {
        [self _buildTimer];
        [self setNeedsDisplay: YES];
    }
}

- (void) stopAnimation: sender {

    if (!_isIndeterminate)
        return;

    if (NO && _usesThreadedAnimation) {
        [self _stopThreadedAnimation];
    } else {

        [self _invalidateTimer];
        [self setNeedsDisplay: YES];
    }
}

- (void) animate: sender {
    _animationValue = [[self graphicsStyle] progressAnimationAfter: _animationValue
                                                             width: [self bounds].size.width
                                                          spinning: _style == NSProgressIndicatorSpinningStyle];

    [self setNeedsDisplay: YES];
}

@end

@implementation NSProgressIndicator (Bindings)

- (BOOL) _animate {
    return _animationTimer != nil;
}

- (void) _setAnimate: (BOOL) animate {
    if (animate) {
        [self startAnimation: nil];
    } else {
        [self stopAnimation: nil];
    }
}

- _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"value"])
        return @"doubleValue";
    // the binding's name has no setter; key-value coding needs the property's name to reach -setIndeterminate:
    if ([binding isEqual: @"isIndeterminate"])
        return @"indeterminate";
    return [super _replacementKeyPathForBinding: binding];
}

@end
