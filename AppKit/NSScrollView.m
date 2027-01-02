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
#import <math.h>
#import <objc/runtime.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSRulerView.h>
#import <AppKit/NSScrollView.h>
#import "NSWindowFullSizeContent.h"
#import <AppKit/NSScroller.h>

@interface _NSScrollViewFloatingSubviewsContainerView : NSView {
    NSScrollView *_scrollView;
}
- (instancetype) initWithScrollView: (NSScrollView *) scrollView;
- (void) _clearScrollView;
@end

@implementation _NSScrollViewFloatingSubviewsContainerView
- (instancetype) initWithScrollView: (NSScrollView *) scrollView {
    self = [super initWithFrame: [[scrollView contentView] frame]];
    if (self != nil) {
        _scrollView = scrollView;
        [self setClipsToBounds: YES];
        [self setAutoresizesSubviews: NO];
    }
    return self;
}
- (void) _clearScrollView {
    _scrollView = nil;
}
- (BOOL) isFlipped {
    return [[_scrollView contentView] isFlipped];
}
- (NSView *) hitTest: (NSPoint) point {
    NSView *hit = [super hitTest: point];
    return hit == self ? nil : hit;
}
@end
#import <AppKit/NSTableCornerView.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import "NSTextInspectorBarView.h"
#include <pthread.h>

NSString *const NSScrollViewDidEndLiveScrollNotification =
        @"NSScrollViewDidEndLiveScrollNotification";
NSString *const NSScrollViewWillStartLiveScrollNotification =
        @"NSScrollViewWillStartLiveScrollNotification";
NSString *const NSScrollViewDidLiveScrollNotification =
        @"NSScrollViewDidLiveScrollNotification";
NSString *const NSScrollViewWillStartLiveMagnifyNotification =
        @"NSScrollViewWillStartLiveMagnifyNotification";
NSString *const NSScrollViewDidEndLiveMagnifyNotification =
        @"NSScrollViewDidEndLiveMagnifyNotification";

// The smallest minMagnification the scroll view accepts.
static const CGFloat NSScrollViewMinimumMagnificationFloor = 0.0001;

// Smooth scrolling. A wheel step eases to its place instead of jumping there, and a touchpad scrolls with the fingers
// and coasts on when they leave. DARLING_APPKIT_SMOOTH_SCROLL=0 keeps the immediate scrolling of a step.
// GUESS: all the numbers below are what feels like macOS on a touchpad and a wheel; the documentation gives none. They can
// be changed with environment variables, so that they can be tuned by hand without a build:
//   DARLING_APPKIT_SCROLL_TOUCHPAD_GAIN (5.25)  points scrolled by a point of finger movement
//   DARLING_APPKIT_SCROLL_TOUCHPAD_ACCEL (1)    up to 1 + this times as many when the fingers move fast
//   DARLING_APPKIT_SCROLL_WHEEL_GAIN (2.1)      times the lines of a wheel notch
//   DARLING_APPKIT_SCROLL_WHEEL_ACCEL (1)       steps in quick succession scroll up to 1 + 2 * this times as far
//   DARLING_APPKIT_SCROLL_WHEEL_TAU_MS (55)     the distance left of a wheel step shrinks by e in this time
//   DARLING_APPKIT_SCROLL_MOMENTUM_TAU_MS (450) the speed of a flick shrinks by e in this time
// A value that is not a number of at least zero is reported and ignored.
typedef struct {
    CGFloat touchpadGain, touchpadAccel, wheelGain, wheelAccel;
    NSTimeInterval wheelTau, momentumTau;
} NSScrollViewTuning;

static double NSScrollViewTune(const char *name, double fallback) {
    const char *value = getenv(name);
    if (value == NULL)
        return fallback;
    char *end = NULL;
    double number = strtod(value, &end);
    if (end == value || *end != '\0' || !isfinite(number) || number < 0) {
        NSLog(@"NSScrollView: ignoring %s=%s, which is not a number of at least zero", name, value);
        return fallback;
    }
    return number;
}

static NSScrollViewTuning scrollViewTuning;
static pthread_once_t NSScrollViewTuningInUseOnce = PTHREAD_ONCE_INIT;

static void NSScrollViewTuningInUseInit(void) {
    scrollViewTuning.touchpadGain = NSScrollViewTune("DARLING_APPKIT_SCROLL_TOUCHPAD_GAIN", 5.25);
    scrollViewTuning.touchpadAccel = NSScrollViewTune("DARLING_APPKIT_SCROLL_TOUCHPAD_ACCEL", 1.0);
    scrollViewTuning.wheelGain = NSScrollViewTune("DARLING_APPKIT_SCROLL_WHEEL_GAIN", 2.1);
    scrollViewTuning.wheelAccel = NSScrollViewTune("DARLING_APPKIT_SCROLL_WHEEL_ACCEL", 1.0);
    scrollViewTuning.wheelTau = NSScrollViewTune("DARLING_APPKIT_SCROLL_WHEEL_TAU_MS", 55) / 1000.0;
    scrollViewTuning.momentumTau = NSScrollViewTune("DARLING_APPKIT_SCROLL_MOMENTUM_TAU_MS", 450) / 1000.0;
}

static const NSScrollViewTuning *NSScrollViewTuningInUse(void) {
    pthread_once(&NSScrollViewTuningInUseOnce, NSScrollViewTuningInUseInit);
    return &scrollViewTuning;
}

// A touchpad scrolls the most per point of movement at this many points of movement a second.
static const CGFloat NSScrollViewTouchpadFullSpeed = 1500;
// Wheel steps that follow each other within this time count as one streak.
static const NSTimeInterval NSScrollViewWheelStreakSeconds = 0.15;

static const char NSScrollViewMotionKey;

// The state of the smooth scrolling of one scroll view: the exact origin it is at (the clip view may snap to device
// pixels, so the origin is kept here), where a wheel animates to, the speed a touchpad flick coasts at, and the timer
// that moves it.
@interface NSScrollViewMotion : NSObject {
@public
    NSScrollView *scrollView; // not retained: the scroll view stops this and clears it in -dealloc
    NSTimer *timer;
    NSTimeInterval lastTick;
    NSPoint position;
    NSPoint target;
    NSPoint velocity; // points per second
    NSTimeInterval lastPreciseTime;
    NSTimeInterval lastWheelTime;
    int wheelStreak;
    int mode;         // 0 still, 1 a wheel step animating to target, 2 coasting after a touchpad flick
    NSTimeInterval sampleTime[8];
    NSPoint sampleDelta[8];
    int sampleCount;
}
- (void) stop;
@end

@interface NSScrollView (NSScrollViewMotionInternal)
- (void) _motionTick: (NSScrollViewMotion *) motion;
- (void) _scrollWheelImmediately: (NSEvent *) event;
- (void) _didLiveScrollFromOrigin: (NSPoint) origin;
@end

// Declared before the first use: a compiler that does not look ahead in the implementation takes a method it has not
// seen yet for one that returns an object, not a rectangle.
@interface NSScrollView (NSScrollViewFindBarInternal)
- (NSRect) _borderInsetBounds;
- (NSRect) headerClipViewFrame;
@end

@implementation NSScrollViewMotion
- (void) stop {
    [timer invalidate];
    timer = nil;
    mode = 0;
    velocity = NSZeroPoint;
}
- (void) tick: (NSTimer *) aTimer {
    [scrollView _motionTick: self];
}
@end

@interface NSScrollView ()
+ (NSSize) _frameSizeForContentSize: (NSSize) contentSize horizontalScrollerLength: (CGFloat) horizontalScrollerLength verticalScrollerLength: (CGFloat) verticalScrollerLength borderType: (NSBorderType) borderType;
+ (CGFloat) _legacyThicknessOfScrollerClass: (Class) scrollerClass controlSize: (NSControlSize) controlSize scrollerStyle: (NSScrollerStyle) scrollerStyle;
+ (NSSize) _contentSizeForFrameSize: (NSSize) frameSize horizontalScrollerLength: (CGFloat) horizontalScrollerLength verticalScrollerLength: (CGFloat) verticalScrollerLength borderType: (NSBorderType) borderType;
@end

@interface NSScroller (NSScrollViewDirection)
- (void) _setHorizontalInScrollView: (BOOL) horizontal;
@end

@interface NSView (NSScrollViewDisplayPass)
- (void) _displayIfNeededWithoutViewWillDraw;
@end

// QUIRK: -_setAllowsContentUnderLegacyScrollers: is private; Preview sends it while its window loads. Only the name is
// known (from runtime observation). GUESS from the name: with YES, legacy scrollers take no space from the clip view
// and lie on top of the content. Default NO. Test: tests/appkit-scroll-view-content-under-legacy-scrollers.m
@interface NSScrollView (NSScrollViewContentUnderScrollers)
- (void) _setAllowsContentUnderLegacyScrollers: (BOOL) flag;
@end

// QUIRK: -setAutoforwardsScrollWheelEvents: is sent by Xcode to its scroll views but is in no public header.
// The name is from runtime observation and the semantics are inferred: whether wheel events the scroll view
// cannot use are forwarded up the responder chain. It is only stored for the getter; Darling's wheel
// handling does not read it. Test: tests/appkit-scroll-view-autoforwards-wheel-events.m
@interface NSScrollView ()
@property BOOL autoforwardsScrollWheelEvents;
@end

// QUIRK: -setDelegate: is sent by Xcode's source editor to its scroll view as that view enters a window; no public
// header has it. The name is from runtime observation (unrecognized selector). What AppKit tells such a delegate is
// unknown, so it is only kept for the getter, not retained, and is sent nothing.
// Test: tests/appkit-scroll-view-delegate.m
@interface NSScrollView ()
@property(assign) id delegate;
@end

@implementation NSScrollView

NS_EXTRA_SYNTHESIZE_ASSIGN(NSScrollView, autoforwardsScrollWheelEvents, _autoforwardsScrollWheelEvents, BOOL, autoforwardsScrollWheelEvents, setAutoforwardsScrollWheelEvents:)

NS_EXTRA_SYNTHESIZE_ASSIGN(NSScrollView, delegate, _delegate, id, delegate, setDelegate:)

NS_EXTRA_SYNTHESIZE_ASSIGN(NSScrollView, horizontalScrollElasticity, _horizontalScrollElasticity, NSScrollElasticity, horizontalScrollElasticity, setHorizontalScrollElasticity:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSScrollView, verticalScrollElasticity, _verticalScrollElasticity, NSScrollElasticity, verticalScrollElasticity, setVerticalScrollElasticity:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSScrollView, usesPredominantAxisScrolling, _usesPredominantAxisScrolling, BOOL, usesPredominantAxisScrolling, setUsesPredominantAxisScrolling:)

static Class _rulerViewClass = nil;

+ (void) initialize {
    if (self == [NSScrollView class]) {
        _rulerViewClass = [NSRulerView class];
    }
}

+ (NSSize) frameSizeForContentSize: (NSSize) contentSize
             hasHorizontalScroller: (BOOL) hasHorizontalScroller
               hasVerticalScroller: (BOOL) hasVerticalScroller
                        borderType: (NSBorderType) borderType
{

    return [self _frameSizeForContentSize: contentSize
                 horizontalScrollerLength: hasHorizontalScroller ? [NSScroller scrollerWidth] : 0
                   verticalScrollerLength: hasVerticalScroller ? [NSScroller scrollerWidth] : 0
                               borderType: borderType];
}

+ (NSSize) _frameSizeForContentSize: (NSSize) contentSize
           horizontalScrollerLength: (CGFloat) horizontalScrollerLength
             verticalScrollerLength: (CGFloat) verticalScrollerLength
                         borderType: (NSBorderType) borderType
{
    contentSize.height += horizontalScrollerLength;
    contentSize.width += verticalScrollerLength;

    switch (borderType) {
    case NSNoBorder:
        break;

    case NSLineBorder:
        contentSize.height += 1;
        contentSize.width += 1;
        break;

    case NSBezelBorder:
        contentSize.height += 2;
        contentSize.width += 2;
        break;

    case NSGrooveBorder:
        contentSize.height += 2;
        contentSize.width += 2;
        break;
    }

    return contentSize;
}

+ (NSSize) frameSizeForContentSize: (NSSize) cSize
           horizontalScrollerClass: (Class) horizontalScrollerClass
             verticalScrollerClass: (Class) verticalScrollerClass
                        borderType: (NSBorderType) type
                       controlSize: (NSControlSize) controlSize
                     scrollerStyle: (NSScrollerStyle) scrollerStyle
{
    return [self _frameSizeForContentSize: cSize
                 horizontalScrollerLength: [self _legacyThicknessOfScrollerClass: horizontalScrollerClass
                                                                     controlSize: controlSize
                                                                   scrollerStyle: scrollerStyle]
                   verticalScrollerLength: [self _legacyThicknessOfScrollerClass: verticalScrollerClass
                                                                     controlSize: controlSize
                                                                   scrollerStyle: scrollerStyle]
                               borderType: type];
}

// The room a scroller of this class takes from the content: as wide as its class makes it for the
// control size when the scroller style is legacy, none for an overlay scroller or no scroller class.
+ (CGFloat) _legacyThicknessOfScrollerClass: (Class) scrollerClass
                                controlSize: (NSControlSize) controlSize
                              scrollerStyle: (NSScrollerStyle) scrollerStyle
{
    if (scrollerClass == Nil || scrollerStyle != NSScrollerStyleLegacy)
        return 0;
    return [scrollerClass scrollerWidthForControlSize: controlSize scrollerStyle: NSScrollerStyleLegacy];
}

+ (NSSize) contentSizeForFrameSize: (NSSize) frameSize
             hasHorizontalScroller: (BOOL) hasHorizontalScroller
               hasVerticalScroller: (BOOL) hasVerticalScroller
                        borderType: (NSBorderType) borderType
{

    return [self _contentSizeForFrameSize: frameSize
                 horizontalScrollerLength: hasHorizontalScroller ? [NSScroller scrollerWidth] : 0
                   verticalScrollerLength: hasVerticalScroller ? [NSScroller scrollerWidth] : 0
                               borderType: borderType];
}

+ (NSSize) _contentSizeForFrameSize: (NSSize) frameSize
           horizontalScrollerLength: (CGFloat) horizontalScrollerLength
             verticalScrollerLength: (CGFloat) verticalScrollerLength
                         borderType: (NSBorderType) borderType
{
    frameSize.height -= horizontalScrollerLength;
    frameSize.width -= verticalScrollerLength;

    switch (borderType) {
    case NSNoBorder:
        break;

    case NSLineBorder:
        frameSize.height -= 1;
        frameSize.width -= 1;
        break;

    case NSBezelBorder:
        frameSize.height -= 2;
        frameSize.width -= 2;
        break;

    case NSGrooveBorder:
        frameSize.height -= 2;
        frameSize.width -= 2;
        break;
    }

    return frameSize;
}

+ (NSSize) contentSizeForFrameSize: (NSSize) fSize
           horizontalScrollerClass: (Class) horizontalScrollerClass
             verticalScrollerClass: (Class) verticalScrollerClass
                        borderType: (NSBorderType) type
                       controlSize: (NSControlSize) controlSize
                     scrollerStyle: (NSScrollerStyle) scrollerStyle
{
    return [self _contentSizeForFrameSize: fSize
                 horizontalScrollerLength: [self _legacyThicknessOfScrollerClass: horizontalScrollerClass
                                                                     controlSize: controlSize
                                                                   scrollerStyle: scrollerStyle]
                   verticalScrollerLength: [self _legacyThicknessOfScrollerClass: verticalScrollerClass
                                                                     controlSize: controlSize
                                                                   scrollerStyle: scrollerStyle]
                               borderType: type];
}

+ (void) setRulerViewClass: (Class) class {
    _rulerViewClass = class;
}

+ (Class) rulerViewClass {
    return _rulerViewClass;
}

// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    // Rulers are left out of the subviews: -initWithCoder: does not adopt them, so a decoded one would stay as a stray view
    NSMutableArray *subviews = _subviews;
    NSMutableArray *archived = [subviews mutableCopy];
    NSRulerView *horizontalRuler = NS_EXTRA(NSScrollView, self)->_horizontalRuler;
    NSRulerView *verticalRuler = NS_EXTRA(NSScrollView, self)->_verticalRuler;
    if (horizontalRuler != nil)
        [archived removeObjectIdenticalTo: horizontalRuler];
    if (verticalRuler != nil)
        [archived removeObjectIdenticalTo: verticalRuler];
    _subviews = archived;
    @try {
        [super encodeWithCoder: coder];
    } @finally {
        _subviews = subviews;
        [archived release];
    }

    unsigned flags = NS_EXTRA(NSScrollView, self)->_borderType & 0x03;
    flags |= NS_EXTRA(NSScrollView, self)->_hasVerticalScroller ? 0x10 : 0;
    flags |= NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller ? 0x20 : 0;
    flags |= NS_EXTRA(NSScrollView, self)->_autohidesScrollers ? 0x200 : 0;
    flags |= NS_EXTRA(NSScrollView, self)->_usesPredominantAxisScrolling ? 0x10000 : 0;
    [coder encodeInt: flags forKey: @"NSsFlags"];
    [coder encodeObject: _clipView forKey: @"NSContentView"];
    [coder encodeObject: _verticalScroller forKey: @"NSVScroller"];
    [coder encodeObject: _horizontalScroller forKey: @"NSHScroller"];
    [coder encodeObject: _headerClipView forKey: @"NSHeaderClipView"];
    [coder encodeObject: _cornerView forKey: @"NSCornerView"];
    NSSwappedFloat amounts[4] = {
        NSSwapHostFloatToBig(NS_EXTRA(NSScrollView, self)->_horizontalPageScroll),
        NSSwapHostFloatToBig(NS_EXTRA(NSScrollView, self)->_verticalPageScroll),
        NSSwapHostFloatToBig(NS_EXTRA(NSScrollView, self)->_horizontalLineScroll),
        NSSwapHostFloatToBig(NS_EXTRA(NSScrollView, self)->_verticalLineScroll),
    };
    [coder encodeBytes: (const uint8_t *) amounts length: sizeof(amounts) forKey: @"NSScrollAmts"];
    [coder encodeDouble: NS_EXTRA(NSScrollView, self)->_magnification forKey: @"NSMagnification"];
    [coder encodeDouble: NS_EXTRA(NSScrollView, self)->_minMagnification forKey: @"NSMinMagnification"];
    [coder encodeDouble: NS_EXTRA(NSScrollView, self)->_maxMagnification forKey: @"NSMaxMagnification"];
}

static NSScrollerStyle effectiveScrollerStyleForScroller(NSScroller *scroller, NSScrollerStyle style) {
    if (style == NSScrollerStyleOverlay && scroller != nil &&
        ![[scroller class] isCompatibleWithOverlayScrollers])
        return NSScrollerStyleLegacy;
    return style;
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NSsFlags"];

        NS_EXTRA(NSScrollView, self)->_hasVerticalScroller = (flags & 0x10) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller = (flags & 0x20) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_autohidesScrollers = (flags & 0x200) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_borderType = flags & 0x03;
        NS_EXTRA(NSScrollView, self)->_usesPredominantAxisScrolling = (flags & 0x10000) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_scrollerStyle = [NSScroller preferredScrollerStyle];
        _clipView = [[keyed decodeObjectForKey: @"NSContentView"] retain];
        _verticalScroller = [[keyed decodeObjectForKey: @"NSVScroller"] retain];
        _horizontalScroller =
                [[keyed decodeObjectForKey: @"NSHScroller"] retain];
        [_verticalScroller _setHorizontalInScrollView: NO];
        [_horizontalScroller _setHorizontalInScrollView: YES];
        [_verticalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_verticalScroller, [self scrollerStyle])];
        [_horizontalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_horizontalScroller, [self scrollerStyle])];
        [_verticalScroller setTarget: self];
        [_verticalScroller setAction: @selector(_verticalScroll:)];
        [_horizontalScroller setTarget: self];
        [_horizontalScroller setAction: @selector(_horizontalScroll:)];
        _headerClipView =
                [[keyed decodeObjectForKey: @"NSHeaderClipView"] retain];
        _cornerView = [[keyed decodeObjectForKey: @"NSCornerView"] retain];
        NS_EXTRA(NSScrollView, self)->_backgroundColor = [[NSColor controlBackgroundColor] copy];

        BOOL copyOnScroll = (flags & 0x80) ? YES : NO;
        if (copyOnScroll) {
            NS_EXTRA(NSScrollView, self)->_drawsBackground = YES;
            [_clipView setDrawsBackground: YES];
            [_clipView setCopiesOnScroll: YES];
        } else {
            NS_EXTRA(NSScrollView, self)->_drawsBackground = [_clipView drawsBackground];
        }

        NS_EXTRA(NSScrollView, self)->_magnification = 1.0;
        NS_EXTRA(NSScrollView, self)->_minMagnification = 0.25;
        NS_EXTRA(NSScrollView, self)->_maxMagnification = 4.0;
        if ([keyed containsValueForKey: @"NSMinMagnification"] && [keyed containsValueForKey: @"NSMaxMagnification"]) {
            CGFloat minimum = [keyed decodeDoubleForKey: @"NSMinMagnification"];
            CGFloat maximum = [keyed decodeDoubleForKey: @"NSMaxMagnification"];

            if (minimum >= NSScrollViewMinimumMagnificationFloor && maximum >= minimum) {
                NS_EXTRA(NSScrollView, self)->_minMagnification = minimum;
                NS_EXTRA(NSScrollView, self)->_maxMagnification = maximum;
            }
        }
        if ([keyed containsValueForKey: @"NSMagnification"]) {
            CGFloat value = [keyed decodeDoubleForKey: @"NSMagnification"];

            if (value > 0)
                NS_EXTRA(NSScrollView, self)->_magnification = value;
        }

        NS_EXTRA(NSScrollView, self)->_verticalLineScroll = 10.0; // the default value in IB is 10
        NS_EXTRA(NSScrollView, self)->_verticalPageScroll = 10.0;
        NS_EXTRA(NSScrollView, self)->_horizontalLineScroll = 10.0;
        NS_EXTRA(NSScrollView, self)->_verticalLineScroll = 10.0;
        // Four floats as bytes, stored inline in the archive (not an object).
        NSUInteger amountsLength = 0;
        const uint8_t *amountBytes =
                [keyed decodeBytesForKey: @"NSScrollAmts"
                          returnedLength: &amountsLength];
        if (amountsLength == 4 * sizeof(NSSwappedFloat)) {
            NSSwappedFloat amts[4];
            memcpy(amts, amountBytes, sizeof(amts));
            NS_EXTRA(NSScrollView, self)->_horizontalPageScroll = NSSwapBigFloatToHost(amts[0]);
            NS_EXTRA(NSScrollView, self)->_verticalPageScroll = NSSwapBigFloatToHost(amts[1]);
            NS_EXTRA(NSScrollView, self)->_horizontalLineScroll = NSSwapBigFloatToHost(amts[2]);
            NS_EXTRA(NSScrollView, self)->_verticalLineScroll = NSSwapBigFloatToHost(amts[3]);
        }
    } else {
        // Layouts per class version as recorded from Mac archives, with the same grouping
        // of the decode calls. The objects are the vertical scroller, the horizontal
        // scroller and the content clip view (all versions), then, from 42, the header
        // clip view and the corner view. The scroll amounts are two floats (page and line,
        // used for both directions) up to version 225 and four floats from 226 (horizontal
        // page, vertical page, horizontal line, vertical line). The flag word holds the
        // vertical scroller in bit 31, the horizontal scroller in bit 30, a not-dynamic
        // scrolling bit in 27, the border type in 25-26 and the auto-hide bit in 15; the
        // other bits (rulers, find bar position, bits 28-29) are not used here.
        NSInteger version = [coder versionForClassName: @"NSScrollView"];
        id vScroller = nil, hScroller = nil, content = nil, headerClip = nil, corner = nil;
        float hPage = 10, vPage = 10, hLine = 10, vLine = 10;
        unsigned flags = 0;

        if (version >= 42) {
            vScroller = [[coder decodeObject] retain];
            hScroller = [[coder decodeObject] retain];
            content = [[coder decodeObject] retain];
            headerClip = [[coder decodeObject] retain];
            corner = [[coder decodeObject] retain];
            if (version >= 226) {
                [coder decodeValuesOfObjCTypes: "ffffi", &hPage, &vPage, &hLine, &vLine, &flags];
            } else {
                [coder decodeValuesOfObjCTypes: "ffi", &hPage, &hLine, &flags];
                vPage = hPage;
                vLine = hLine;
            }
        } else if (version == 41) {
            vScroller = [[coder decodeObject] retain];
            hScroller = [[coder decodeObject] retain];
            content = [[coder decodeObject] retain];
            [coder decodeValuesOfObjCTypes: "ffi", &hPage, &hLine, &flags];
            vPage = hPage;
            vLine = hLine;
        } else if (version >= 17) {
            vScroller = [[coder decodeObject] retain];
            hScroller = [[coder decodeObject] retain];
            content = [[coder decodeObject] retain];
            [coder decodeValuesOfObjCTypes: "ff", &hPage, &hLine];
            vPage = hPage;
            vLine = hLine;
            // Seven separate bytes: vertical scroller, horizontal scroller, two of unknown
            // meaning, not-dynamic scrolling, border type, one of unknown meaning.
            char bytes[7];
            for (int i = 0; i < 7; i++) {
                bytes[i] = 0;
                [coder decodeValuesOfObjCTypes: "c", &bytes[i]];
            }
            flags = (bytes[0] ? 0x80000000u : 0) | (bytes[1] ? 0x40000000u : 0) | (bytes[4] ? 0x08000000u : 0) |
                    (((unsigned) bytes[5] & 3) << 25);
        } else {
            short flagsHigh = 0;
            id unknownObject = nil;
            float unknownFloats[4];

            if (version == 0) {
                // A fourth object, of unknown meaning, and after the flags four more floats.
                [coder decodeValuesOfObjCTypes: "@@@@ffs", &vScroller, &hScroller, &content, &unknownObject, &hPage,
                                                &hLine, &flagsHigh];
                [coder decodeValuesOfObjCTypes: "ffff", &unknownFloats[0], &unknownFloats[1], &unknownFloats[2],
                                                &unknownFloats[3]];
                [unknownObject release];
            } else {
                [coder decodeValuesOfObjCTypes: "@@@ffs", &vScroller, &hScroller, &content, &hPage, &hLine, &flagsHigh];
            }
            vPage = hPage;
            vLine = hLine;
            // The short holds the upper half of the flag word.
            flags = ((unsigned) (unsigned short) flagsHigh) << 16;
        }

        _clipView = [content isKindOfClass: [NSClipView class]] ? content : nil;
        if (_clipView == nil)
            [content release];
        _verticalScroller = [vScroller isKindOfClass: [NSScroller class]] ? vScroller : nil;
        if (_verticalScroller == nil)
            [vScroller release];
        _horizontalScroller = [hScroller isKindOfClass: [NSScroller class]] ? hScroller : nil;
        if (_horizontalScroller == nil)
            [hScroller release];
        _headerClipView = [headerClip isKindOfClass: [NSClipView class]] ? headerClip : nil;
        if (_headerClipView == nil)
            [headerClip release];
        _cornerView = [corner isKindOfClass: [NSView class]] ? corner : nil;
        if (_cornerView == nil)
            [corner release];

        NS_EXTRA(NSScrollView, self)->_scrollerStyle = [NSScroller preferredScrollerStyle];
        [_verticalScroller _setHorizontalInScrollView: NO];
        [_horizontalScroller _setHorizontalInScrollView: YES];
        [_verticalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_verticalScroller, [self scrollerStyle])];
        [_horizontalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_horizontalScroller, [self scrollerStyle])];
        [_verticalScroller setTarget: self];
        [_verticalScroller setAction: @selector(_verticalScroll:)];
        [_horizontalScroller setTarget: self];
        [_horizontalScroller setAction: @selector(_horizontalScroll:)];

        NS_EXTRA(NSScrollView, self)->_hasVerticalScroller = (flags & 0x80000000) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller = (flags & 0x40000000) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_scrollsDynamically = (flags & 0x08000000) ? NO : YES;
        NS_EXTRA(NSScrollView, self)->_borderType = (flags >> 25) & 3;
        // These archives have no bit for it known here; keep the default of a new scroll view.
        NS_EXTRA(NSScrollView, self)->_usesPredominantAxisScrolling = YES;
        NS_EXTRA(NSScrollView, self)->_autohidesScrollers = (flags & 0x8000) ? YES : NO;
        NS_EXTRA(NSScrollView, self)->_horizontalPageScroll = hPage;
        NS_EXTRA(NSScrollView, self)->_verticalPageScroll = vPage;
        NS_EXTRA(NSScrollView, self)->_horizontalLineScroll = hLine;
        NS_EXTRA(NSScrollView, self)->_verticalLineScroll = vLine;
        NS_EXTRA(NSScrollView, self)->_backgroundColor = [[NSColor controlBackgroundColor] copy];
        NS_EXTRA(NSScrollView, self)->_drawsBackground = [_clipView drawsBackground];
        [self tile];
    }

    return self;
}

- (void) postAwakeFromNib {
    if (!NS_EXTRA(NSScrollView, self)->_hasVerticalScroller)
        [_verticalScroller removeFromSuperview];
    if (!NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller)
        [_horizontalScroller removeFromSuperview];
}

- (_NSTextInspectorBarView *) _inspectorBarView {
    return (_NSTextInspectorBarView *) NS_EXTRA(NSScrollView, self)->_inspectorBarView;
}

// A text view's formatting bar lies above everything else in the scroll view.
- (void) _setInspectorBarView: (_NSTextInspectorBarView *) bar {
    NSView *old = NS_EXTRA(NSScrollView, self)->_inspectorBarView;

    if (bar == old)
        return;
    NS_EXTRA(NSScrollView, self)->_inspectorBarView = [bar retain];
    [old removeFromSuperview];
    [old release];
    if (bar != nil)
        [self addSubview: bar];
    [self tile];
}

// How much room the find bar takes while it is shown: its frame's height.
- (CGFloat) _findBarHeight {
    NSView *bar = NS_EXTRA(NSScrollView, self)->_findBarView;

    // The bar of a finder that is gone is no longer in the view.
    return NS_EXTRA(NSScrollView, self)->_findBarVisible && [bar superview] == self ? [bar frame].size.height : 0;
}

// Above the horizontal ruler and below the content the bar is cut off the area everything else is laid out in.
// Above the content it is only cut off the area of the content, by the methods that place it.
- (CGFloat) _findBarHeightAboveContent {
    return NS_EXTRA(NSScrollView, self)->_findBarPosition == NSScrollViewFindBarPositionAboveContent
            ? [self _findBarHeight] : 0;
}

// A header view, a horizontal ruler or a find bar at the top of the scroll view starts below the title bar and the
// toolbar that cover the top of the scroll view, and the content below it. Without one the content reaches under them
// and has a content inset instead.
// Not followed: on macOS 26.7.3 the content reaches under them also with a header view.
- (BOOL) _hasViewAboveContent {
    return [self _headerView] != nil || ([self rulersVisible] && [self hasHorizontalRuler]) ||
           NS_EXTRA(NSScrollView, self)->_inspectorBarView != nil ||
           ([self _findBarHeight] > 0 &&
            NS_EXTRA(NSScrollView, self)->_findBarPosition != NSScrollViewFindBarPositionBelowContent);
}

- (NSRect) _boundsBelowTitlebar {
    NSRect bounds = [self _borderInsetBounds];
    CGFloat covered = NS_EXTRA(NSScrollView, self)->_automaticTopInset;

    if (covered > 0 && [self _hasViewAboveContent]) {
        covered = MIN(covered, bounds.size.height);
        bounds.origin.y += covered;
        bounds.size.height -= covered;
    }
    if (NS_EXTRA(NSScrollView, self)->_inspectorBarView != nil) {
        CGFloat height = MIN([_NSTextInspectorBarView barHeight], bounds.size.height);
        bounds.origin.y += height;
        bounds.size.height -= height;
    }
    return bounds;
}

// The top content inset that the vertical scroller and its value take into account.
// GUESS: only once the insets were automatic; a program that sets them in another window keeps what it has had here.
- (CGFloat) _topInsetForScroller {
    return NS_EXTRA(NSScrollView, self)->_followsContentInsets ? [_clipView contentInsets].top : 0;
}

// QUIRK: the automatic content insets are the safe area of the scroll view, a change moves the content with them, and the
// vertical scroller starts below the inset. Insets that the program sets meanwhile stay until the safe area changes.
// The documentation only says that the insets are set for a scroll view in a window with full-size content. Evidence:
// black-box observation on macOS 26.7.3 x86_64 (tier 2) for programs built with the macOS 15 and 26 SDKs.
// GUESS: a scroll view in the document of another one has none.
// Test: tests/appkit-window-full-size-content-toolbar.m
- (void) _updateAutomaticContentInsets {
    if (![self automaticallyAdjustsContentInsets])
        return;

    CGFloat covered = [[self window] _contentCoverHeight] > 0 && [[self superview] enclosingScrollView] == nil
            ? MAX(0, [self safeAreaInsets].top) : 0;
    CGFloat contentInset = covered > 0 && ![self _hasViewAboveContent] ? covered : 0;
    CGFloat oldInset = NS_EXTRA(NSScrollView, self)->_automaticTopContentInset;

    if (covered == NS_EXTRA(NSScrollView, self)->_automaticTopInset && contentInset == oldInset)
        return;
    NS_EXTRA(NSScrollView, self)->_automaticTopInset = covered;
    NS_EXTRA(NSScrollView, self)->_automaticTopContentInset = contentInset;
    if (contentInset != oldInset) {
        NSEdgeInsets insets = [_clipView contentInsets];
        CGFloat change = contentInset - insets.top;
        NSPoint origin = [_clipView bounds].origin;

        insets.top = contentInset;
        NS_EXTRA(NSScrollView, self)->_followsContentInsets = YES;
        [_clipView setContentInsets: insets];
        if ([_clipView isFlipped])
            [_clipView scrollToPoint: [_clipView constrainScrollPoint: NSMakePoint(origin.x, origin.y - change)]];
    }
    [self tile];
}

- (BOOL) _hasContentScrolledUnderTopInset {
    CGFloat inset = [self _topInsetForScroller];
    NSView *document = [self documentView];

    if (inset <= 0 || document == nil)
        return NO;

    NSRect visible = [_clipView bounds];

    return [_clipView isFlipped] ? NSMinY(visible) + inset > NSMinY([document frame]) + 0.5
                                 : NSMaxY(visible) - inset < NSMaxY([document frame]) - 0.5;
}

- (NSRect) findBarFrame {
    NSRect bounds = [self _boundsBelowTitlebar];
    CGFloat height = [self _findBarHeight];

    switch (NS_EXTRA(NSScrollView, self)->_findBarPosition) {
    case NSScrollViewFindBarPositionAboveHorizontalRuler:
        break;
    case NSScrollViewFindBarPositionAboveContent:
        if ([self rulersVisible] && [self hasHorizontalRuler])
            bounds.origin.y += [NS_EXTRA(NSScrollView, self)->_horizontalRuler requiredThickness];
        if ([self _headerView] != nil)
            bounds.origin.y += [self headerClipViewFrame].size.height;
        break;
    case NSScrollViewFindBarPositionBelowContent:
        bounds.origin.y = NSMaxY(bounds) - height;
        break;
    }
    bounds.size.height = height;

    return bounds;
}

- (NSRect) insetBounds {
    NSRect bounds = [self _boundsBelowTitlebar];
    CGFloat height = [self _findBarHeight];

    switch (NS_EXTRA(NSScrollView, self)->_findBarPosition) {
    case NSScrollViewFindBarPositionAboveHorizontalRuler:
        bounds.origin.y += height;
        bounds.size.height -= height;
        break;
    case NSScrollViewFindBarPositionAboveContent:
        break;
    case NSScrollViewFindBarPositionBelowContent:
        bounds.size.height -= height;
        break;
    }

    return bounds;
}

- (NSRect) _borderInsetBounds {
    NSRect bounds = [self bounds];

    switch (NS_EXTRA(NSScrollView, self)->_borderType) {
    case NSNoBorder:
        break;

    case NSLineBorder:
        bounds = NSInsetRect(bounds, 1, 1);
        break;

    case NSBezelBorder:
        bounds = NSInsetRect(bounds, 1, 1);
        break;

    case NSGrooveBorder:
        bounds = NSInsetRect(bounds, 2, 2);
        break;
    }

    return bounds;
}

- (NSView *) _headerView {
    NSView *document = [self documentView];

    if ([document respondsToSelector: @selector(headerView)])
        return [document performSelector: @selector(headerView)];

    return nil;
}

- (NSView *) _cornerView {
    id document = [self documentView];

    if ([document respondsToSelector: @selector(cornerView)])
        return [document performSelector: @selector(cornerView)];

    return nil;
}

// The thickness of a scroller as tiled: the width its control size gives it in
// the scroll view's scroller style, from the scroller's own class so that a subclass can
// override +scrollerWidthForControlSize:scrollerStyle: (GoPro Player's timeline uses a
// scroller that takes no space this way).
- (CGFloat) _thicknessOfScroller: (NSScroller *) scroller {
    // A scroll view with no scroller yet (a corner view next to one it has not made) keeps the standard width.
    Class scrollerClass = scroller != nil ? [scroller class] : [NSScroller class];

    return [scrollerClass scrollerWidthForControlSize: [scroller controlSize]
                                        scrollerStyle: [self scrollerStyle]];
}

// The space a scroller takes from the content: its thickness for a visible
// legacy scroller, none for an overlay scroller, which is drawn over the
// content, as AppKit documents for NSScrollerStyleOverlay.
- (CGFloat) _layoutWidthOfVerticalScroller {
    if (![self hasVerticalScroller] || [_verticalScroller isHidden] || [self scrollerStyle] == NSScrollerStyleOverlay)
        return 0;
    return [self _thicknessOfScroller: _verticalScroller];
}

- (CGFloat) _layoutWidthOfHorizontalScroller {
    if (![self hasHorizontalScroller] || [_horizontalScroller isHidden] ||
        [self scrollerStyle] == NSScrollerStyleOverlay)
        return 0;
    return [self _thicknessOfScroller: _horizontalScroller];
}

- (NSRect) headerClipViewFrame {
    NSView *headerView = [self _headerView];

    if (headerView == nil)
        return NSZeroRect;

    NSRect result = [self insetBounds];
    result.size.height = [headerView bounds].size.height;
    result.size.width -= [self _layoutWidthOfVerticalScroller];

    return result;
}

- (NSRect) cornerViewFrame {
    NSView *headerView = [self _headerView];

    if (headerView == nil)
        return NSZeroRect;

    // QUIRK: the corner view starts where the vertical scroller does and is
    // one point wider than the scroller (16 points next to a regular legacy
    // scroller, 12 next to a small one, 17 next to a regular overlay one), so
    // it reaches one point past the scroll view's edge. Not documented.
    // Evidence: black-box observation on macOS 10.14.4 (tier 2), probe
    // mac-probes/aqua-metric-followups-2.m of the research notes.
    // Test: appkit-scroll-view-scroller-width.m (test_quirk_corner_view_frame)
    NSRect bounds = [self insetBounds];
    CGFloat thickness = [self _thicknessOfScroller: _verticalScroller];
    NSRect frame;
    frame.origin.x = NSMaxX(bounds) - thickness;
    frame.origin.y = bounds.origin.y;
    frame.size.width = thickness + 1;
    frame.size.height = [headerView bounds].size.height;

    return frame;
}

- (NSRect) horizontalRulerFrame {
    NSRect result = [self insetBounds];

    result.size.height = [NS_EXTRA(NSScrollView, self)->_horizontalRuler requiredThickness];

    // The horizontal ruler spans the entire width of the scrollview

    return result;
}

- (NSRect) verticalRulerFrame {
    NSRect result = [self insetBounds];

    result.origin.y += [self _findBarHeightAboveContent];
    result.size.height -= [self _findBarHeightAboveContent];
    result.size.width = [NS_EXTRA(NSScrollView, self)->_verticalRuler requiredThickness];
    if ([self rulersVisible] && [self hasHorizontalRuler]) {
        // The vertical ruler is positioned below the horizontal ruler
        result.origin.y += [NS_EXTRA(NSScrollView, self)->_horizontalRuler requiredThickness];
        result.size.height -= [NS_EXTRA(NSScrollView, self)->_horizontalRuler requiredThickness];
    }

    return result;
}

- (NSRect) clipViewFrame {
    NSRect bounds = [self insetBounds];
    NSRect result;

    result.origin.x = bounds.origin.x;
    result.origin.y = bounds.origin.y;

    // The scrollers keep their places (they use the same widths against each other) while the content goes under them.
    BOOL under = NS_EXTRA(NSScrollView, self)->_allowsContentUnderLegacyScrollers;

    result.size.width = bounds.size.width - (under ? 0 : [self _layoutWidthOfVerticalScroller]);
    if ([self rulersVisible] && [self hasVerticalRuler]) {
        result.origin.x += [self verticalRulerFrame].size.width;
        result.size.width -= [self verticalRulerFrame].size.width;
    }

    result.size.height = bounds.size.height - (under ? 0 : [self _layoutWidthOfHorizontalScroller]);
    if ([self rulersVisible] && [self hasHorizontalRuler]) {
        result.origin.y += [self horizontalRulerFrame].size.height;
        result.size.height -= [self horizontalRulerFrame].size.height;
    }

    if ([self _headerView] != nil) {
        result.origin.y += [self headerClipViewFrame].size.height;
        result.size.height -= [self headerClipViewFrame].size.height;
    }
    result.origin.y += [self _findBarHeightAboveContent];
    result.size.height -= [self _findBarHeightAboveContent];

    return result;
}

- (NSRect) verticalScrollerFrame {
    NSRect bounds = [self insetBounds];
    NSRect result;
    NSEdgeInsets insets = NS_EXTRA(NSScrollView, self)->_scrollerInsets;

    CGFloat thickness = [self _thicknessOfScroller: _verticalScroller];

    result.origin.x = NSMaxX(bounds) - thickness - insets.right;
    insets.top += [self _topInsetForScroller];
    result.origin.y = bounds.origin.y + insets.top;
    result.size.width = thickness;
    result.size.height = bounds.size.height - insets.top - insets.bottom - [self _layoutWidthOfHorizontalScroller];

    if ([self _headerView] != nil) {
        result.origin.y += [self headerClipViewFrame].size.height;
        result.size.height -= [self headerClipViewFrame].size.height;
    }
    if ([self rulersVisible] && [self hasHorizontalRuler]) {
        result.origin.y += [NS_EXTRA(NSScrollView, self)->_horizontalRuler requiredThickness];
        result.size.height -= [NS_EXTRA(NSScrollView, self)->_horizontalRuler requiredThickness];
    }
    result.origin.y += [self _findBarHeightAboveContent];
    result.size.height -= [self _findBarHeightAboveContent];
    if (!(result.size.height >= 0))
        result.size.height = 0;

    return result;
}

- (NSRect) horizontalScrollerFrame {
    NSRect bounds = [self insetBounds];
    NSRect result;
    NSEdgeInsets insets = NS_EXTRA(NSScrollView, self)->_scrollerInsets;

    CGFloat thickness = [self _thicknessOfScroller: _horizontalScroller];

    result.origin.x = bounds.origin.x + insets.left;
    result.origin.y = NSMaxY(bounds) - thickness - insets.bottom;
    result.size.width = bounds.size.width - insets.left - insets.right - [self _layoutWidthOfVerticalScroller];
    result.size.height = thickness;

    if ([self rulersVisible] && [self hasVerticalRuler]) {
        result.origin.x += [NS_EXTRA(NSScrollView, self)->_verticalRuler requiredThickness];
        result.size.width -= [NS_EXTRA(NSScrollView, self)->_verticalRuler requiredThickness];
    }
    if (!(result.size.width >= 0))
        result.size.width = 0;

    return result;
}

- (void) createVerticalScrollerIfNeeded {
    if (_verticalScroller == nil) {
        _verticalScroller = [[NSScroller alloc]
                initWithFrame: [self verticalScrollerFrame]];
        [_verticalScroller _setHorizontalInScrollView: NO];
        [_verticalScroller setScrollerStyle: [self scrollerStyle]];
        [_verticalScroller setKnobStyle: [self scrollerKnobStyle]];
        [_verticalScroller
                setAutoresizingMask: NSViewMinXMargin | NSViewHeightSizable];
        [_verticalScroller setTarget: self];
        [_verticalScroller setAction: @selector(_verticalScroll:)];
    }
}

- (void) createHorizontalScrollerIfNeeded {
    if (_horizontalScroller == nil) {
        _horizontalScroller = [[NSScroller alloc]
                initWithFrame: [self horizontalScrollerFrame]];
        [_horizontalScroller _setHorizontalInScrollView: YES];
        [_horizontalScroller setScrollerStyle: [self scrollerStyle]];
        [_horizontalScroller setKnobStyle: [self scrollerKnobStyle]];
        [_horizontalScroller
                setAutoresizingMask: NSViewMaxYMargin | NSViewWidthSizable];
        [_horizontalScroller setTarget: self];
        [_horizontalScroller setAction: @selector(_horizontalScroll:)];
    }
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];

    _clipView = [[NSClipView alloc] initWithFrame: [self clipViewFrame]];
    [_clipView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

    NS_EXTRA(NSScrollView, self)->_hasVerticalScroller = NO;
    NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller = NO;
    NS_EXTRA(NSScrollView, self)->_drawsBackground = YES;
    NS_EXTRA(NSScrollView, self)->_borderType = NSNoBorder;
    NS_EXTRA(NSScrollView, self)->_scrollerStyle = [NSScroller preferredScrollerStyle];
    NS_EXTRA(NSScrollView, self)->_usesPredominantAxisScrolling = YES;
    NS_EXTRA(NSScrollView, self)->_backgroundColor = [[NSColor controlBackgroundColor] copy];
    NS_EXTRA(NSScrollView, self)->_magnification = 1.0;
    NS_EXTRA(NSScrollView, self)->_minMagnification = 0.25;
    NS_EXTRA(NSScrollView, self)->_maxMagnification = 4.0;

    // QUIRK: a scroll view made in code has a line scroll of 10 points on both axes (a page scroll of 10
    // too), as an archived one does. Not documented. Evidence: black-box observation of
    // -[NSScrollView initWithFrame:] on macOS 10.14.4 and 26.7.3 (tier 2). With 1, a wheel notch
    // scrolled 3 points and a scroller arrow click 1.
    // Test: appkit-scrollview-scroll-wheel (test_default_line_scroll)
    [self setLineScroll: 10.0];
    [self setPageScroll: 10.0]; // entirely arbitrary
    [self setAutoresizesSubviews: YES];

    [self addSubview: _clipView];

    return self;
}

- (void) setAllowedPocketEdges: (NSInteger) allowedPocketEdges {
    NS_EXTRA(NSScrollView, self)->_allowedPocketEdges = allowedPocketEdges;
}

- (NSInteger) allowedPocketEdges {
    return NS_EXTRA(NSScrollView, self)->_allowedPocketEdges;
}

- (void) setHasBottomShadow: (BOOL) flag {
    NS_EXTRA(NSScrollView, self)->_hasBottomShadow = flag;
}

- (BOOL) hasBottomShadow {
    return NS_EXTRA(NSScrollView, self)->_hasBottomShadow;
}

- (void) dealloc {
    NSScrollViewMotion *motion = objc_getAssociatedObject(self, &NSScrollViewMotionKey);
    if (motion != nil) {
        [motion stop];
        motion->scrollView = nil;
    }
    [_clipView release];
    [_verticalScroller release];
    [_horizontalScroller release];
    [_headerClipView release];
    [_cornerView release];
    [(_NSScrollViewFloatingSubviewsContainerView *) NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer _clearScrollView];
    [NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer release];
    [(_NSScrollViewFloatingSubviewsContainerView *) NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer _clearScrollView];
    [NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer release];
    [NS_EXTRA(NSScrollView, self)->_horizontalRuler release];
    [NS_EXTRA(NSScrollView, self)->_verticalRuler release];
    [NS_EXTRA(NSScrollView, self)->_backgroundColor release];
    [NS_EXTRA(NSScrollView, self)->_findBarView release];
    [NS_EXTRA(NSScrollView, self)->_inspectorBarView release];
    NS_EXTRA_FREE(NSScrollView, self);
    [super dealloc];
}

- (BOOL) isOpaque {
    return [self drawsBackground];
}

- (BOOL) isFlipped {
    return YES;
}

- (NSSize) contentSize {
    return [_clipView frame].size;
}

- (void) createHeaderAndCornerViewsIfNeeded {

    if ([self _headerView] == nil) {
        [_headerClipView removeFromSuperview];
        [_headerClipView autorelease];
        _headerClipView = nil;
    } else if ([self _headerView] != nil && _headerClipView == nil) {
        _headerClipView =
                [[NSClipView alloc] initWithFrame: [self headerClipViewFrame]];
        [_headerClipView setDocumentView: [self _headerView]];

        [self addSubview: _headerClipView];
        [_headerClipView
                setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [_headerClipView setAutoresizesSubviews: YES];
    }

    if ([self _cornerView] == nil) {
        [_cornerView removeFromSuperview];
        [_cornerView release];
        _cornerView = nil;
    } else if ([self _cornerView] != nil && _cornerView == nil) {
        // Use the document corner view - and it's a retained property
        _cornerView = [[self _cornerView] retain];
        [self addSubview: _cornerView];
    }
}

- (void) createRulerViewsIfNeeded {
    if (NS_EXTRA(NSScrollView, self)->_rulersVisible) {
        if (NS_EXTRA(NSScrollView, self)->_hasHorizontalRuler) {
            if (NS_EXTRA(NSScrollView, self)->_horizontalRuler == nil)
                NS_EXTRA(NSScrollView, self)->_horizontalRuler = [[[[self class] rulerViewClass] alloc]
                        initWithScrollView: self
                               orientation: NSHorizontalRuler];

            if ([NS_EXTRA(NSScrollView, self)->_horizontalRuler superview] == nil)
                [self addSubview: NS_EXTRA(NSScrollView, self)->_horizontalRuler];
        } else if ([NS_EXTRA(NSScrollView, self)->_horizontalRuler superview] != nil) {
            [NS_EXTRA(NSScrollView, self)->_horizontalRuler removeFromSuperview];
        }
        if (NS_EXTRA(NSScrollView, self)->_hasVerticalRuler) {
            if (NS_EXTRA(NSScrollView, self)->_verticalRuler == nil)
                NS_EXTRA(NSScrollView, self)->_verticalRuler = [[[[self class] rulerViewClass] alloc]
                        initWithScrollView: self
                               orientation: NSVerticalRuler];

            if ([NS_EXTRA(NSScrollView, self)->_verticalRuler superview] == nil)
                [self addSubview: NS_EXTRA(NSScrollView, self)->_verticalRuler];
        } else if ([NS_EXTRA(NSScrollView, self)->_verticalRuler superview] != nil) {
            [NS_EXTRA(NSScrollView, self)->_verticalRuler removeFromSuperview];
        }
    } else {
        if ([NS_EXTRA(NSScrollView, self)->_horizontalRuler superview] != nil)
            [NS_EXTRA(NSScrollView, self)->_horizontalRuler removeFromSuperview];
        if ([NS_EXTRA(NSScrollView, self)->_verticalRuler superview] != nil)
            [NS_EXTRA(NSScrollView, self)->_verticalRuler removeFromSuperview];
    }
}

- documentView {
    return [_clipView documentView];
}

- (NSClipView *) contentView {
    return _clipView;
}

- (NSRect) documentVisibleRect {
    return [_clipView documentVisibleRect];
}

- (BOOL) drawsBackground {
    return [_clipView drawsBackground];
}

- (NSColor *) backgroundColor {
    return [_clipView backgroundColor];
}

- (NSBorderType) borderType {
    return NS_EXTRA(NSScrollView, self)->_borderType;
}

- (NSScroller *) verticalScroller {
    return _verticalScroller;
}

- (NSScroller *) horizontalScroller {
    return _horizontalScroller;
}

- (NSRulerView *) verticalRulerView {
    return NS_EXTRA(NSScrollView, self)->_verticalRuler;
}

- (void) setVerticalRulerView: (NSRulerView *) ruler {
    ruler = [ruler retain];
    if (NS_EXTRA(NSScrollView, self)->_verticalRuler) {
        [NS_EXTRA(NSScrollView, self)->_verticalRuler removeFromSuperview];
        [NS_EXTRA(NSScrollView, self)->_verticalRuler release];
    }
    NS_EXTRA(NSScrollView, self)->_verticalRuler = ruler;
    if (NS_EXTRA(NSScrollView, self)->_verticalRuler) {
        [NS_EXTRA(NSScrollView, self)->_verticalRuler setScrollView: self];
        [NS_EXTRA(NSScrollView, self)->_verticalRuler setOrientation: NSVerticalRuler];
        [self addSubview: NS_EXTRA(NSScrollView, self)->_verticalRuler];
    }
    NS_EXTRA(NSScrollView, self)->_hasVerticalRuler = NS_EXTRA(NSScrollView, self)->_verticalRuler != nil;
    [self tile];
}

- (void) setHorizontalRulerView: (NSRulerView *) ruler {
    ruler = [ruler retain];
    if (NS_EXTRA(NSScrollView, self)->_horizontalRuler) {
        [NS_EXTRA(NSScrollView, self)->_horizontalRuler removeFromSuperview];
        [NS_EXTRA(NSScrollView, self)->_horizontalRuler release];
    }
    NS_EXTRA(NSScrollView, self)->_horizontalRuler = ruler;
    if (NS_EXTRA(NSScrollView, self)->_horizontalRuler) {
        [NS_EXTRA(NSScrollView, self)->_horizontalRuler setScrollView: self];
        [NS_EXTRA(NSScrollView, self)->_horizontalRuler setOrientation: NSHorizontalRuler];
        [self addSubview: NS_EXTRA(NSScrollView, self)->_horizontalRuler];
    }
    NS_EXTRA(NSScrollView, self)->_hasHorizontalRuler = NS_EXTRA(NSScrollView, self)->_horizontalRuler != nil;
    [self tile];
}

- (NSRulerView *) horizontalRulerView {
    return NS_EXTRA(NSScrollView, self)->_horizontalRuler;
}

- (BOOL) hasVerticalScroller {
    return NS_EXTRA(NSScrollView, self)->_hasVerticalScroller;
}

- (BOOL) hasHorizontalScroller {
    return NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller;
}

- (BOOL) hasVerticalRuler {
    return NS_EXTRA(NSScrollView, self)->_hasVerticalRuler;
}

- (BOOL) hasHorizontalRuler {
    return NS_EXTRA(NSScrollView, self)->_hasHorizontalRuler;
}

- (BOOL) rulersVisible {
    return NS_EXTRA(NSScrollView, self)->_rulersVisible;
}

- (CGFloat) verticalLineScroll {
    return NS_EXTRA(NSScrollView, self)->_verticalLineScroll;
}

- (CGFloat) horizontalLineScroll {
    return NS_EXTRA(NSScrollView, self)->_horizontalLineScroll;
}

- (CGFloat) verticalPageScroll {
    return NS_EXTRA(NSScrollView, self)->_verticalPageScroll;
}

- (CGFloat) horizontalPageScroll {
    return NS_EXTRA(NSScrollView, self)->_horizontalPageScroll;
}

- (CGFloat) lineScroll {
    return [self verticalLineScroll];
}

- (CGFloat) pageScroll {
    return [self verticalPageScroll];
}

- (BOOL) scrollsDynamically {
    return NS_EXTRA(NSScrollView, self)->_scrollsDynamically;
}

- (BOOL) autohidesScrollers {
    return NS_EXTRA(NSScrollView, self)->_autohidesScrollers;
}

- (NSCursor *) documentCursor {
    return NS_EXTRA(NSScrollView, self)->_documentCursor;
}

- (CGFloat) magnification {
    return NS_EXTRA(NSScrollView, self)->_magnification;
}

- (CGFloat) minMagnification {
    return NS_EXTRA(NSScrollView, self)->_minMagnification;
}

- (CGFloat) maxMagnification {
    return NS_EXTRA(NSScrollView, self)->_maxMagnification;
}

- (BOOL) allowsMagnification {
    return NS_EXTRA(NSScrollView, self)->_allowsMagnification;
}

- (void) setDocumentView: (NSView *) view {
    [_clipView setDocumentView: view];
    // Lays out the header, corner and scrollers for the new document; -tile reflects the clip view.
    [self tile];
}

// The scrollers have to be later subviews than a clip view that reaches under them, and than the floating
// subview containers above it.
- (void) _moveClipViewUnderScrollers {
    NSArray *subviews = [self subviews];
    // NSNotFound, of a scroller that is not a subview, is larger than every index.
    NSUInteger scroller = MIN([subviews indexOfObjectIdenticalTo: _verticalScroller],
                              [subviews indexOfObjectIdenticalTo: _horizontalScroller]);
    NSView *horizontal = NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer;
    NSView *vertical = NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer;
    NSUInteger top = 0;

    if (scroller == NSNotFound)
        return;
    for (NSView *view in subviews)
        if (view == _clipView || view == horizontal || view == vertical)
            top = [subviews indexOfObjectIdenticalTo: view];
    if (top < scroller)
        return;
    [self addSubview: _clipView positioned: NSWindowBelow relativeTo: nil];
    if (horizontal != nil)
        [self addSubview: horizontal positioned: NSWindowAbove relativeTo: _clipView];
    if (vertical != nil)
        [self addSubview: vertical positioned: NSWindowAbove relativeTo: _clipView];
}

- (BOOL) _isDirtyUnderScrollers: (NSView *) view {
    return view != nil && ([view needsDisplay] || NS_EXTRA(NSView, view)->_hasDescendantNeedsDisplay);
}

// An opaque clip or document view is redrawn on its own, over the legacy scrollers that lie on it, so they are drawn
// again after it. Marking them for display instead does not do that: a scroller that is not opaque is drawn with its
// display root, before the content.
- (void) _displayIfNeededWithoutViewWillDraw {
    BOOL redraw = NS_EXTRA(NSScrollView, self)->_allowsContentUnderLegacyScrollers &&
                  [self scrollerStyle] == NSScrollerStyleLegacy &&
                  ([self _isDirtyUnderScrollers: _clipView] ||
                   [self _isDirtyUnderScrollers: NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer] ||
                   [self _isDirtyUnderScrollers: NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer]);

    [super _displayIfNeededWithoutViewWillDraw];
    if (!redraw)
        return;
    if ([_verticalScroller superview] == self && ![_verticalScroller isHidden])
        [_verticalScroller displayRectIgnoringOpacity: [_verticalScroller bounds]];
    if ([_horizontalScroller superview] == self && ![_horizontalScroller isHidden])
        [_horizontalScroller displayRectIgnoringOpacity: [_horizontalScroller bounds]];
}

- (void) _setAllowsContentUnderLegacyScrollers: (BOOL) flag {
    flag = flag ? YES : NO;
    if (NS_EXTRA(NSScrollView, self)->_allowsContentUnderLegacyScrollers == flag)
        return;
    NS_EXTRA(NSScrollView, self)->_allowsContentUnderLegacyScrollers = flag;
    if (flag)
        [self _moveClipViewUnderScrollers];
    [self tile];
    [self setNeedsDisplay: YES];
}

- (void) setContentView: (NSClipView *) clipView {
    BOOL oldDrawsBackground = [self drawsBackground];
    NSColor *oldBackgroundColor = [[[self backgroundColor] retain] autorelease];

    if (_clipView != clipView) {
        [_clipView removeFromSuperview];
        [_clipView autorelease];

        _clipView = [clipView retain];
        if (_clipView != nil) {
            [self addSubview: _clipView];
            if (NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer != nil)
                [self addSubview: NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer
                      positioned: NSWindowAbove
                      relativeTo: _clipView];
            if (NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer != nil)
                [self addSubview: NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer
                      positioned: NSWindowAbove
                      relativeTo: _clipView];
            [_clipView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
            [_clipView setAutoresizesSubviews: YES];
            if (NS_EXTRA(NSScrollView, self)->_allowsContentUnderLegacyScrollers)
                [self _moveClipViewUnderScrollers];
        }
    }

    BOOL newDrawsBackground = [_clipView drawsBackground];
    NSColor *newBackgroundColor = [_clipView backgroundColor];

    [self tile];

    BOOL colorChanged = (oldBackgroundColor != newBackgroundColor) &&
                        ![oldBackgroundColor isEqual: newBackgroundColor];
    if (oldDrawsBackground != newDrawsBackground || colorChanged)
        [self setNeedsDisplay: YES];
}

- (void) setDrawsBackground: (BOOL) value {
    [_clipView setDrawsBackground: value];
    if (!value)
        [_clipView setCopiesOnScroll: NO];
    [self setNeedsDisplay: YES];
}

- (void) setBackgroundColor: (NSColor *) color {
    [_clipView setBackgroundColor: color];
    [self setNeedsDisplay: YES];
}

- (void) setBorderType: (NSBorderType) borderType {
    if (NS_EXTRA(NSScrollView, self)->_borderType != borderType) {
        NS_EXTRA(NSScrollView, self)->_borderType = borderType;
        [self tile];
    }
}

- (void) setVerticalScroller: (NSScroller *) scroller {
    scroller = [scroller retain];
    [_verticalScroller removeFromSuperview];
    [_verticalScroller release];
    _verticalScroller = scroller;
    [_verticalScroller _setHorizontalInScrollView: NO];
    [_verticalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_verticalScroller, [self scrollerStyle])];
    [_verticalScroller setKnobStyle: [self scrollerKnobStyle]];
    [_verticalScroller setTarget: self];
    [_verticalScroller setAction: @selector(_verticalScroll:)];

    if (NS_EXTRA(NSScrollView, self)->_hasVerticalScroller)
        [self addSubview: _verticalScroller];

    [self tile];
}

- (NSScrollerKnobStyle) scrollerKnobStyle {
    return NS_EXTRA(NSScrollView, self)->_scrollerKnobStyle;
}

- (void) setScrollerKnobStyle: (NSScrollerKnobStyle) knobStyle {
    NS_EXTRA(NSScrollView, self)->_scrollerKnobStyle = knobStyle;
    [_verticalScroller setKnobStyle: knobStyle];
    [_horizontalScroller setKnobStyle: knobStyle];
}

- (NSScrollerStyle) scrollerStyle {
    return NS_EXTRA(NSScrollView, self)->_scrollerStyle;
}

// Keep overlay visibility separate from scrolling geometry and the legacy scroller layout.
- (void) _updateTransientOverlayScrollers {
    if (![self _usesTransientOverlayScrollers])
        return;
    BOOL flashing = NS_EXTRA(NSScrollView, self)->_overlayScrollersAreFlashing;
    if ([self hasVerticalScroller])
        [_verticalScroller setHidden: !flashing || ![_verticalScroller isEnabled]];
    if ([self hasHorizontalScroller])
        [_horizontalScroller setHidden: !flashing || ![_horizontalScroller isEnabled]];
}

- (BOOL) _usesTransientOverlayScrollers {
    return [self scrollerStyle] == NSScrollerStyleOverlay &&
        NS_EXTRA(NSScrollView, self)->_usesTransientOverlayScrollers;
}

- (void) _hideFlashedScrollers {
    NS_EXTRA(NSScrollView, self)->_overlayScrollersAreFlashing = NO;
    [self _updateTransientOverlayScrollers];
}

// SPI. GUESS: hides overlay scrollers immediately and cancels any pending
// flash-hide timer when the scroll view uses NSScrollerStyleOverlay, leaving
// legacy scrollers untouched. Not documented; -_hideOverlayScrollers was
// observed via unrecognized-selector dispatch on an NSScrollView subclass;
// exact behavior under legacy style or NSScrollerImpPair has not been
// measured on real macOS yet.
// Test: tests/appkit-scrollview-hide-overlay-scrollers.m.
- (void) _hideOverlayScrollers {
    if ([self scrollerStyle] != NSScrollerStyleOverlay)
        return;
    [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_hideFlashedScrollers) object: nil];
    NS_EXTRA(NSScrollView, self)->_usesTransientOverlayScrollers = YES;
    NS_EXTRA(NSScrollView, self)->_overlayScrollersAreFlashing = NO;
    NS_EXTRA(NSScrollView, self)->_lastFlashedScrollOrigin = [_clipView bounds].origin;
    [self _updateTransientOverlayScrollers];
}

- (void) _showTransientOverlayScrollers {
    NS_EXTRA(NSScrollView, self)->_usesTransientOverlayScrollers = YES;
    NS_EXTRA(NSScrollView, self)->_overlayScrollersAreFlashing = YES;
    NS_EXTRA(NSScrollView, self)->_lastFlashedScrollOrigin = [_clipView bounds].origin;
    [self _updateTransientOverlayScrollers];
    [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_hideFlashedScrollers) object: nil];
    [self performSelector: @selector(_hideFlashedScrollers) withObject: nil afterDelay: 0.6
                  inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) flashScrollers {
    if ([self scrollerStyle] == NSScrollerStyleOverlay)
        [self _showTransientOverlayScrollers];
}

- (void) setScrollerStyle: (NSScrollerStyle) newScrollerStyle {
    if ([self scrollerStyle] != newScrollerStyle && [self _usesTransientOverlayScrollers]) {
        [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_hideFlashedScrollers) object: nil];
        NS_EXTRA(NSScrollView, self)->_usesTransientOverlayScrollers = NO;
        NS_EXTRA(NSScrollView, self)->_overlayScrollersAreFlashing = NO;
    }
    NS_EXTRA(NSScrollView, self)->_scrollerStyle = newScrollerStyle;
    [_verticalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_verticalScroller, newScrollerStyle)];
    [_horizontalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_horizontalScroller, newScrollerStyle)];
    [self tile];
}

- (void) setHorizontalScroller: (NSScroller *) scroller {
    scroller = [scroller retain];
    [_horizontalScroller removeFromSuperview];
    [_horizontalScroller release];
    _horizontalScroller = scroller;
    [_horizontalScroller _setHorizontalInScrollView: YES];
    [_horizontalScroller setScrollerStyle: effectiveScrollerStyleForScroller(_horizontalScroller, [self scrollerStyle])];
    [_horizontalScroller setKnobStyle: [self scrollerKnobStyle]];
    [_horizontalScroller setTarget: self];
    [_horizontalScroller setAction: @selector(_horizontalScroll:)];

    if (NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller)
        [self addSubview: _horizontalScroller];

    [self tile];
}

- (void) setHasVerticalScroller: (BOOL) flag {
    if (flag) {
        if (!NS_EXTRA(NSScrollView, self)->_hasVerticalScroller) {
            NS_EXTRA(NSScrollView, self)->_hasVerticalScroller = flag;
            [self createVerticalScrollerIfNeeded];
            [self addSubview: _verticalScroller];
            [self tile];
        }
    } else {
        if (NS_EXTRA(NSScrollView, self)->_hasVerticalScroller) {
            NS_EXTRA(NSScrollView, self)->_hasVerticalScroller = flag;
            [_verticalScroller removeFromSuperview];
            [self tile];
        }
    }
}

- (void) setHasHorizontalScroller: (BOOL) flag {
    if (flag) {
        if (!NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller) {
            NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller = flag;
            [self createHorizontalScrollerIfNeeded];
            [self addSubview: _horizontalScroller];
            [self tile];
        }
    } else {
        if (NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller) {
            NS_EXTRA(NSScrollView, self)->_hasHorizontalScroller = flag;
            [_horizontalScroller removeFromSuperview];
            [self tile];
        }
    }
}

- (void) setHasVerticalRuler: (BOOL) flag {
    if (NS_EXTRA(NSScrollView, self)->_hasVerticalRuler != flag) {
        NS_EXTRA(NSScrollView, self)->_hasVerticalRuler = flag;
        [self tile];
        [NS_EXTRA(NSScrollView, self)->_verticalRuler setNeedsDisplay: flag];
    }
}

- (void) setHasHorizontalRuler: (BOOL) flag {
    if (NS_EXTRA(NSScrollView, self)->_hasHorizontalRuler != flag) {
        NS_EXTRA(NSScrollView, self)->_hasHorizontalRuler = flag;
        [self tile];
        [NS_EXTRA(NSScrollView, self)->_horizontalRuler setNeedsDisplay: flag];
    }
}

- (void) setRulersVisible: (BOOL) flag {
    if (NS_EXTRA(NSScrollView, self)->_rulersVisible != flag) {
        NS_EXTRA(NSScrollView, self)->_rulersVisible = flag;
        [self tile];
    }
}

- (void) setVerticalLineScroll: (CGFloat) value {
    if (value > 0.0)
        NS_EXTRA(NSScrollView, self)->_verticalLineScroll = value;
}

- (void) setHorizontalLineScroll: (CGFloat) value {
    if (value > 0.0)
        NS_EXTRA(NSScrollView, self)->_horizontalLineScroll = value;
}

- (void) setVerticalPageScroll: (CGFloat) value {
    if (value > 0.0)
        NS_EXTRA(NSScrollView, self)->_verticalPageScroll = value;
}

- (void) setHorizontalPageScroll: (CGFloat) value {
    if (value > 0.0)
        NS_EXTRA(NSScrollView, self)->_horizontalPageScroll = value;
}

- (void) setLineScroll: (CGFloat) value {
    [self setHorizontalLineScroll: value];
    [self setVerticalLineScroll: value];
}

- (void) setPageScroll: (CGFloat) value {
    [self setHorizontalPageScroll: value];
    [self setVerticalPageScroll: value];
}

- (void) setScrollsDynamically: (BOOL) flag {
    NS_EXTRA(NSScrollView, self)->_scrollsDynamically = flag;
}

- (void) setDocumentCursor: (NSCursor *) cursor {
    [_clipView discardCursorRects];
    [NS_EXTRA(NSScrollView, self)->_documentCursor release];
    NS_EXTRA(NSScrollView, self)->_documentCursor = [cursor retain];
    if (NS_EXTRA(NSScrollView, self)->_documentCursor != nil)
        [_clipView addCursorRect: [_clipView bounds] cursor: NS_EXTRA(NSScrollView, self)->_documentCursor];
}

- (void) setAutohidesScrollers: (BOOL) value {
    NS_EXTRA(NSScrollView, self)->_autohidesScrollers = value;
    // FIXME: tile or hide/show scrollers?
}

static CGFloat clampMagnification(NSScrollView *self, CGFloat value) {
    if (value < NS_EXTRA(NSScrollView, self)->_minMagnification)
        value = NS_EXTRA(NSScrollView, self)->_minMagnification;
    if (value > NS_EXTRA(NSScrollView, self)->_maxMagnification)
        value = NS_EXTRA(NSScrollView, self)->_maxMagnification;
    return value;
}

// Magnification is carried by the content view: its bounds are the frame size
// divided by the magnification, and the document view is left alone.
// pointInClip stays at the same place on screen.
- (void) _setMagnification: (CGFloat) value anchoredAtClipPoint: (NSPoint) pointInClip {
    CGFloat magnification = clampMagnification(self, value);

    if (magnification == NS_EXTRA(NSScrollView, self)->_magnification)
        return;

    NSRect oldBounds = [_clipView bounds];
    NSSize frameSize = [_clipView frame].size;
    NSSize newSize = NSMakeSize(frameSize.width / magnification, frameSize.height / magnification);
    NSPoint origin = oldBounds.origin;

    if (oldBounds.size.width > 0 && oldBounds.size.height > 0) {
        origin.x = pointInClip.x - (pointInClip.x - oldBounds.origin.x) * newSize.width / oldBounds.size.width;
        origin.y = pointInClip.y - (pointInClip.y - oldBounds.origin.y) * newSize.height / oldBounds.size.height;
    }

    NS_EXTRA(NSScrollView, self)->_magnification = magnification;
    [_clipView setBoundsSize: newSize];
    [_clipView scrollToPoint: origin];
    [self reflectScrolledClipView: _clipView];
}

- (void) setMagnification: (CGFloat) value {
    NSRect visible = [self documentVisibleRect];
    NSPoint center = NSMakePoint(NSMidX(visible), NSMidY(visible));

    [self setMagnification: value centeredAtPoint: center];
}

- (void) setMagnification: (CGFloat) value centeredAtPoint: (NSPoint) point {
    NSView *documentView = [self documentView];
    NSPoint pointInClip = documentView != nil ? [_clipView convertPoint: point fromView: documentView] : point;

    [self _setMagnification: value anchoredAtClipPoint: pointInClip];
}

- (void) magnifyToFitRect: (NSRect) rect {
    NSSize frameSize = [_clipView frame].size;
    NSView *documentView = [self documentView];
    NSRect clipRect = documentView != nil ? [_clipView convertRect: rect fromView: documentView] : rect;
    NSRect visible = [_clipView bounds];

    // Scale about the middle of the visible area, then bring the middle of the
    // rect there. A zero-sized rect divides by zero and so ends up at the
    // maximum magnification.
    [self _setMagnification: MIN(frameSize.width / rect.size.width, frameSize.height / rect.size.height)
            anchoredAtClipPoint: NSMakePoint(NSMidX(visible), NSMidY(visible))];
    visible = [_clipView bounds];

    // QUIRK: the origin of the resulting bounds is rounded down to whole
    // units (setMagnification:centeredAtPoint: keeps fractions). Not
    // documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3
    // (tier 2) with rects at fractional origins. Test:
    // appkit-scroll-view-magnification.m (quirk: magnifyToFitRect: origin).
    [_clipView scrollToPoint: NSMakePoint(floor(NSMidX(clipRect) - visible.size.width / 2),
                                          floor(NSMidY(clipRect) - visible.size.height / 2))];
    [self reflectScrolledClipView: _clipView];
}

// QUIRK: a minimum below 0.0001 becomes 0.0001, and a minimum above the
// maximum (or a maximum below the minimum) raises NSInvalidArgumentException.
// The current magnification is not re-clamped to a new range. Not
// documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3
// (tier 2). Test: appkit-scroll-view-magnification.m (quirk: min/max).
- (void) setMinMagnification: (CGFloat) value {
    if (!(value >= NSScrollViewMinimumMagnificationFloor))
        value = NSScrollViewMinimumMagnificationFloor;
    if (value > NS_EXTRA(NSScrollView, self)->_maxMagnification)
        [NSException raise: NSInvalidArgumentException
                    format: @"-[NSScrollView setMinMagnification:]: %g is above the maximum magnification %g",
                            value, NS_EXTRA(NSScrollView, self)->_maxMagnification];
    NS_EXTRA(NSScrollView, self)->_minMagnification = value;
}

- (void) setMaxMagnification: (CGFloat) value {
    if (!(value >= NS_EXTRA(NSScrollView, self)->_minMagnification))
        [NSException raise: NSInvalidArgumentException
                    format: @"-[NSScrollView setMaxMagnification:]: %g is below the minimum magnification %g",
                            value, NS_EXTRA(NSScrollView, self)->_minMagnification];
    NS_EXTRA(NSScrollView, self)->_maxMagnification = value;
}

// The content insets live on the clip view, where nibs archive them.
- (BOOL) automaticallyAdjustsContentInsets {
    return [_clipView automaticallyAdjustsContentInsets];
}

- (void) setAutomaticallyAdjustsContentInsets: (BOOL) value {
    [_clipView setAutomaticallyAdjustsContentInsets: value];
    [self _updateAutomaticContentInsets];
}

- (NSEdgeInsets) contentInsets {
    return [_clipView contentInsets];
}

- (void) setContentInsets: (NSEdgeInsets) insets {
    [_clipView setContentInsets: insets];
}

- (NSEdgeInsets) scrollerInsets {
    return NS_EXTRA(NSScrollView, self)->_scrollerInsets;
}

- (void) setScrollerInsets: (NSEdgeInsets) insets {
    if (!isfinite(insets.top) || !isfinite(insets.left) ||
        !isfinite(insets.bottom) || !isfinite(insets.right))
        return;
    NSEdgeInsets current = NS_EXTRA(NSScrollView, self)->_scrollerInsets;
    if (current.top == insets.top && current.left == insets.left &&
        current.bottom == insets.bottom && current.right == insets.right)
        return;
    NS_EXTRA(NSScrollView, self)->_scrollerInsets = insets;
    [self tile];
}

- (void) setAllowsMagnification: (BOOL) value {
    NS_EXTRA(NSScrollView, self)->_allowsMagnification = value;
}

- (NSView *) findBarView {
    return NS_EXTRA(NSScrollView, self)->_findBarView;
}

- (void) setFindBarView: (NSView *) view {
    NSView *old = NS_EXTRA(NSScrollView, self)->_findBarView;

    if (view == old)
        return;
    NS_EXTRA(NSScrollView, self)->_findBarView = [view retain];
    [old removeFromSuperview];
    [old release];
    if (NS_EXTRA(NSScrollView, self)->_findBarVisible && view != nil)
        [self addSubview: view];
    [self tile];
}

- (BOOL) isFindBarVisible {
    return NS_EXTRA(NSScrollView, self)->_findBarVisible;
}

- (void) setFindBarVisible: (BOOL) visible {
    NSView *bar = NS_EXTRA(NSScrollView, self)->_findBarView;

    if (visible == NS_EXTRA(NSScrollView, self)->_findBarVisible)
        return;
    NS_EXTRA(NSScrollView, self)->_findBarVisible = visible;
    if (visible)
        [self addSubview: bar];
    else
        [bar removeFromSuperview];
    [self tile];
}

- (NSScrollViewFindBarPosition) findBarPosition {
    return NS_EXTRA(NSScrollView, self)->_findBarPosition;
}

- (void) setFindBarPosition: (NSScrollViewFindBarPosition) position {
    NS_EXTRA(NSScrollView, self)->_findBarPosition = position;
    [self tile];
}

- (void) findBarViewDidChangeHeight {
    [self tile];
}

- (void) tile {
    NSRect frame;

    [self _updateAutomaticContentInsets];

    [self createHeaderAndCornerViewsIfNeeded];
    [self createRulerViewsIfNeeded];

    if (NS_EXTRA(NSScrollView, self)->_findBarVisible)
        [NS_EXTRA(NSScrollView, self)->_findBarView setFrame: [self findBarFrame]];

    if (NS_EXTRA(NSScrollView, self)->_inspectorBarView != nil) {
        NSRect barFrame = [self _boundsBelowTitlebar];
        // A scroll view lower than the bar gives it what there is below the title bar.
        NSRect inner = [self _borderInsetBounds];
        CGFloat top = NSMinY(inner) + MIN(NS_EXTRA(NSScrollView, self)->_automaticTopInset, NSHeight(inner));
        barFrame.size.height = MIN([_NSTextInspectorBarView barHeight], NSMinY(barFrame) - top);
        barFrame.origin.y -= barFrame.size.height;
        [NS_EXTRA(NSScrollView, self)->_inspectorBarView setFrame: barFrame];
    }

    frame = [self headerClipViewFrame];
    [_headerClipView setFrame: frame];

    frame = [self cornerViewFrame];
    [_cornerView setFrame: frame];

    frame = [self verticalScrollerFrame];
    [_verticalScroller setFrame: frame];

    frame = [self horizontalScrollerFrame];
    [_horizontalScroller setFrame: frame];

    frame = [self clipViewFrame];
    [_clipView setFrame: frame];

    frame = [self horizontalRulerFrame];
    [NS_EXTRA(NSScrollView, self)->_horizontalRuler setFrame: frame];

    frame = [self verticalRulerFrame];
    [NS_EXTRA(NSScrollView, self)->_verticalRuler setFrame: frame];

    [self _updateFloatingSubviewContainers];

    [self reflectScrolledClipView: _clipView];
    [_clipView discardCursorRects];
    if (NS_EXTRA(NSScrollView, self)->_documentCursor != nil)
        [_clipView addCursorRect: [_clipView bounds] cursor: NS_EXTRA(NSScrollView, self)->_documentCursor];
}

// The document with the content inset above it, which the vertical scroller scrolls through.
- (NSRect) _scrolledRectOfDocument {
    NSView *document = [self documentView];
    NSRect rect = [document frame];
    CGFloat inset = [self _topInsetForScroller];

    rect.size.height += inset;
    if ([document isFlipped])
        rect.origin.y -= inset;
    return rect;
}

- (void) reflectScrolledClipView: (NSClipView *) clipView {

    if (_clipView == clipView) {
        NSView *docView = [self documentView];
        NSRect headerClipRect = [_headerClipView frame];

        if (docView == nil) {
            [_verticalScroller setEnabled: NO];
            [_verticalScroller setHidden: NS_EXTRA(NSScrollView, self)->_autohidesScrollers];
            [_horizontalScroller setEnabled: NO];
            [_horizontalScroller setHidden: NS_EXTRA(NSScrollView, self)->_autohidesScrollers];
        } else {
            NSRect docRect = [self _scrolledRectOfDocument];
            NSRect clipRect = [_clipView bounds];
            CGFloat heightDiff = docRect.size.height - clipRect.size.height;
            CGFloat widthDiff = docRect.size.width - clipRect.size.width;

            if (heightDiff <= 0) {
                [_verticalScroller setEnabled: NO];
                [_verticalScroller setHidden: NS_EXTRA(NSScrollView, self)->_autohidesScrollers];
            } else {
                CGFloat value =
                        (heightDiff <= 0)
                                ? 0
                                : (clipRect.origin.y - docRect.origin.y) /
                                          heightDiff;

                if (![docView isFlipped])
                    value = 1.0 - value;

                [_verticalScroller setEnabled: YES];
                [_verticalScroller setHidden: NO];
                [_verticalScroller setFloatValue: value
                                  knobProportion: clipRect.size.height /
                                                  docRect.size.height];
            }

            if (widthDiff <= 0) {
                [_horizontalScroller setEnabled: NO];
                [_horizontalScroller setHidden: NS_EXTRA(NSScrollView, self)->_autohidesScrollers];
            } else {
                CGFloat value =
                        (widthDiff <= 0)
                                ? 0
                                : (clipRect.origin.x - docRect.origin.x) /
                                          widthDiff;

                [_horizontalScroller setEnabled: YES];
                [_horizontalScroller setHidden: NO];
                [_horizontalScroller setFloatValue: value
                                    knobProportion: clipRect.size.width /
                                                    docRect.size.width];
            }
        }

        if ([self _usesTransientOverlayScrollers]) {
            if (!NSEqualPoints([_clipView bounds].origin, NS_EXTRA(NSScrollView, self)->_lastFlashedScrollOrigin))
                [self _showTransientOverlayScrollers];
            else
                [self _updateTransientOverlayScrollers];
        }

        if (NS_EXTRA(NSScrollView, self)->_followsContentInsets)
            [[self window] _scrolledContentUnderTitlebarMayHaveChanged];

        // Can't do sublayout in here because it messes with the tile method

        [NS_EXTRA(NSScrollView, self)->_horizontalRuler invalidateHashMarks];
        [NS_EXTRA(NSScrollView, self)->_verticalRuler invalidateHashMarks];

        // keep the header in line with the document
        // using scrollToPoint: ran into some ordering issues, since
        // scrollToPoint calls constrainScrollPoint *and* this method.
        headerClipRect.origin.x = [_clipView frame].origin.x;
        headerClipRect.size.width = [_clipView frame].size.width;
        // A clip view that reaches under the vertical scroller does not take the header over the corner view.
        if (NS_EXTRA(NSScrollView, self)->_allowsContentUnderLegacyScrollers)
            headerClipRect.size.width -= [self _layoutWidthOfVerticalScroller];
        if (!NSEqualRects([_headerClipView frame], headerClipRect)) {
            [_headerClipView setFrame: headerClipRect];
            [_headerClipView setNeedsDisplay: YES];
        }
        [self _updateFloatingSubviewContainers];
    }
}

- (void) drawRect: (NSRect) rect {

    if ([self drawsBackground]) {
        NSColor *bgColor = [self backgroundColor];
        if (bgColor != nil) {
            [bgColor setFill];
            NSRectFill(rect);
        }
    }

    // The square between a vertical and a horizontal legacy scroller is drawn like their tracks.
    // QUIRK: not documented. Evidence: pixel measurement of a scroll view with both legacy scrollers drawn by
    // macOS 10.14.4 (tier 2), probe mac-probes/aqua-scroller-divider.m. Test: tests/appkit-scroller-parts.m
    // (test_quirk_scroll_view_corner)
    if ([self scrollerStyle] == NSScrollerStyleLegacy && [self hasVerticalScroller] &&
        [self hasHorizontalScroller] && ![_verticalScroller isHidden] && ![_horizontalScroller isHidden])
    {
        NSRect vertical = [_verticalScroller frame], horizontal = [_horizontalScroller frame];
        if (!NSIsEmptyRect(vertical) && !NSIsEmptyRect(horizontal)) {
            NSRect corner = NSMakeRect(NSMinX(vertical), NSMinY(horizontal), NSWidth(vertical), NSHeight(horizontal));

            if (NSIntersectsRect(corner, rect))
                [[self graphicsStyle] drawScrollerCornerInRect: corner flipped: [self isFlipped]];
        }
    }

    switch (NS_EXTRA(NSScrollView, self)->_borderType) {
    case NSNoBorder:
        break;

    case NSLineBorder:
        [[self graphicsStyle] drawTextFieldBorderInRect: _bounds bezeledNotLine: NO];
        break;

    case NSBezelBorder:
        [[self graphicsStyle] drawTextFieldOutlineInRect: _bounds
                                                 enabled: YES];
        break;

    case NSGrooveBorder:
        NSDrawGroove(_bounds, rect);
        break;
    }
}

// GUESS: how many lines a scroll wheel notch scrolls. The documentation only says that the scrolling
// deltas of a wheel are counted in lines, to be multiplied by the height of a line or row; it gives no number.
// Three is what this class has always used.
// https://developer.apple.com/documentation/appkit/nsevent/scrollingdeltay
static const CGFloat NSScrollViewLinesPerWheelNotch = 3;

// To be called after an event of the user has scrolled, with the origin of the clip view before. Scrolling by code does
// not post the notification.
// https://developer.apple.com/documentation/appkit/nsscrollview/didlivescrollnotification
- (void) _didLiveScrollFromOrigin: (NSPoint) origin {
    if (!NSEqualPoints(origin, [_clipView bounds].origin))
        [[NSNotificationCenter defaultCenter] postNotificationName: NSScrollViewDidLiveScrollNotification
                                                            object: self];
}

- (void) _scrollWheelImmediately: (NSEvent *) event {
    NSView *documentView = [self documentView];
    if (documentView == nil) {
        [super scrollWheel: event];
        return;
    }

    NSRect bounds = [documentView bounds];
    NSRect visible = [documentView visibleRect];
    CGFloat direction = [documentView isFlipped] ? -1 : 1;

    // The scrolling deltas are the preferred ones for a scroll wheel event: a precise event gives the
    // amount to scroll by, and any other one counts lines, to be multiplied by the height of a line or row.
    // GUESS: the amount of a precise event is in points of the document view, and the line scroll amount
    // of the axis is the line height of a line-counting event (its page speaks of the scroll arrows).
    // https://developer.apple.com/documentation/appkit/nsevent/scrollingdeltay
    // https://developer.apple.com/documentation/appkit/nsevent/hasprecisescrollingdeltas
    CGFloat deltaX = [event scrollingDeltaX];
    CGFloat deltaY = [event scrollingDeltaY];
    if (![event hasPreciseScrollingDeltas]) {
        deltaX *= [self horizontalLineScroll] * NSScrollViewLinesPerWheelNotch;
        deltaY *= [self verticalLineScroll] * NSScrollViewLinesPerWheelNotch;
    }

    visible.origin.x -= deltaX;
    visible.origin.y += deltaY * direction;

    if (visible.origin.y < bounds.origin.y)
        visible.origin.y = bounds.origin.y;
    if (visible.origin.x < bounds.origin.x)
        visible.origin.x = bounds.origin.x;
    if (NSMaxY(visible) > NSMaxY(bounds))
        visible.origin.y = NSMaxY(bounds) - visible.size.height;
    if (NSMaxX(visible) > NSMaxX(bounds))
        visible.origin.x = NSMaxX(bounds) - visible.size.width;

    NSPoint origin = [_clipView bounds].origin;
    [documentView scrollRectToVisible: visible];
    [self _didLiveScrollFromOrigin: origin];
}

static NSScrollViewMotion *NSScrollViewMotionOf(NSScrollView *view) {
    NSScrollViewMotion *motion = objc_getAssociatedObject(view, &NSScrollViewMotionKey);
    if (motion == nil) {
        motion = [[[NSScrollViewMotion alloc] init] autorelease];
        motion->scrollView = view;
        objc_setAssociatedObject(view, &NSScrollViewMotionKey, motion, OBJC_ASSOCIATION_RETAIN);
    }
    return motion;
}

static NSPoint NSScrollViewClampedOrigin(NSPoint origin, NSRect visible, NSRect bounds) {
    origin.x = MAX(NSMinX(bounds), MIN(origin.x, NSMaxX(bounds) - visible.size.width));
    origin.y = MAX(NSMinY(bounds), MIN(origin.y, NSMaxY(bounds) - visible.size.height));
    return origin;
}

// Moves the document so that the origin of what is visible is origin, as near as the clip view can go.
- (void) _motionMoveTo: (NSPoint) origin {
    NSView *documentView = [self documentView];
    if (documentView == nil)
        return;
    NSRect visible = [documentView visibleRect];
    visible.origin = NSScrollViewClampedOrigin(origin, visible, [documentView bounds]);
    NSPoint previous = [_clipView bounds].origin;
    [documentView scrollRectToVisible: visible];
    [self _didLiveScrollFromOrigin: previous];
}

// The exact origin the motion is at, if the clip view is still where the motion last put it; else where the clip view is.
- (NSPoint) _motionOrigin: (NSScrollViewMotion *) motion {
    NSRect visible = [[self documentView] visibleRect];
    CGFloat scale = [self window] != nil ? [[self window] backingScaleFactor] : 1.0;
    if (scale <= 0)
        scale = 1;
    if (motion->mode != 0 || motion->sampleCount > 0) {
        if (fabs(round(motion->position.x * scale) / scale - visible.origin.x) < 1.0 / scale + 0.01 &&
            fabs(round(motion->position.y * scale) / scale - visible.origin.y) < 1.0 / scale + 0.01)
            return motion->position;
    }
    return visible.origin;
}

- (void) _motionStartTimer: (NSScrollViewMotion *) motion {
    if (motion->timer != nil)
        return;
    motion->lastTick = [NSDate timeIntervalSinceReferenceDate];
    motion->timer = [NSTimer timerWithTimeInterval: 1.0 / 120.0 target: motion selector: @selector(tick:) userInfo: nil repeats: YES];
    [[NSRunLoop currentRunLoop] addTimer: motion->timer forMode: NSRunLoopCommonModes];
}

- (void) _motionTick: (NSScrollViewMotion *) motion {
    NSView *documentView = [self documentView];
    if (documentView == nil || [self window] == nil || motion->mode == 0) {
        [motion stop];
        return;
    }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    CGFloat dt = MIN(now - motion->lastTick, 0.05);
    motion->lastTick = now;
    NSRect visible = [documentView visibleRect];
    NSRect bounds = [documentView bounds];
    NSPoint start = motion->position;

    if (motion->mode == 1) {
        // A wheel step eases to where it was asked to go.
        CGFloat fraction = 1 - exp(-dt / MAX(NSScrollViewTuningInUse()->wheelTau, 0.005));
        motion->position.x += (motion->target.x - motion->position.x) * fraction;
        motion->position.y += (motion->target.y - motion->position.y) * fraction;
        if (fabs(motion->target.x - motion->position.x) < 0.35 && fabs(motion->target.y - motion->position.y) < 0.35) {
            motion->position = motion->target;
            motion->mode = 0;
        }
    } else {
        // A flick coasts: the speed shrinks until it is too low to see.
        CGFloat keep = exp(-dt / MAX(NSScrollViewTuningInUse()->momentumTau, 0.01));
        motion->velocity.x *= keep;
        motion->velocity.y *= keep;
        motion->position.x += motion->velocity.x * dt;
        motion->position.y += motion->velocity.y * dt;
        if (hypot(motion->velocity.x, motion->velocity.y) < 15)
            motion->mode = 0;
    }

    NSPoint clamped = NSScrollViewClampedOrigin(motion->position, visible, bounds);
    if (motion->mode == 2) {
        // The end of the document stops the coasting along that axis.
        if (clamped.x != motion->position.x)
            motion->velocity.x = 0;
        if (clamped.y != motion->position.y)
            motion->velocity.y = 0;
    }
    motion->position = clamped;
    if (!NSEqualPoints(start, clamped))
        [self _motionMoveTo: clamped];
    else if (motion->mode == 2 && motion->velocity.x == 0 && motion->velocity.y == 0)
        motion->mode = 0;
    if (motion->mode == 0)
        [motion stop];
}

- (void) scrollWheel: (NSEvent *) event {
    NSView *documentView = [self documentView];
    static int smooth = -1;
    if (smooth < 0) {
        const char *setting = getenv("DARLING_APPKIT_SMOOTH_SCROLL");
        smooth = (setting != NULL && atoi(setting) == 0) ? 0 : 1;
    }
    if (documentView == nil || !smooth) {
        [self _scrollWheelImmediately: event];
        return;
    }

    NSScrollViewMotion *motion = NSScrollViewMotionOf(self);
    CGFloat direction = [documentView isFlipped] ? -1 : 1;
    NSPoint origin = [self _motionOrigin: motion];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

    if ([event hasPreciseScrollingDeltas]) {
        NSEventPhase phase = [event phase];
        if (phase == NSEventPhaseEnded) {
            // The fingers left the touchpad. The speed of the last 100 ms of the gesture is the speed it coasts at.
            NSPoint sum = NSZeroPoint;
            NSTimeInterval first = now;
            for (int i = 0; i < motion->sampleCount; i++) {
                if (now - motion->sampleTime[i] > 0.1)
                    continue;
                sum.x += motion->sampleDelta[i].x;
                sum.y += motion->sampleDelta[i].y;
                first = MIN(first, motion->sampleTime[i]);
            }
            NSTimeInterval span = MAX(now - first, 0.03);
            NSPoint speed = NSMakePoint(sum.x / span, sum.y / span);
            motion->sampleCount = 0;
            if (hypot(speed.x, speed.y) > 60) {
                motion->velocity = speed;
                motion->position = origin;
                motion->mode = 2;
                [self _motionStartTimer: motion];
            }
            return;
        }
        // Any other event of the fingers (a hold, a cancelled gesture, a movement) stops what is coasting.
        [motion stop];
        CGFloat deltaX = [event scrollingDeltaX], deltaY = [event scrollingDeltaY];
        if (phase == NSEventPhaseCancelled || (deltaX == 0 && deltaY == 0)) {
            motion->sampleCount = 0;
            return;
        }
        // A touchpad moves the document with the fingers, and the faster the fingers move the more each point
        // of movement scrolls.
        CGFloat units = hypot(deltaX, deltaY);
        CGFloat speed = units / MAX(now - motion->lastPreciseTime, 0.008);
        motion->lastPreciseTime = now;
        const NSScrollViewTuning *tuning = NSScrollViewTuningInUse();
        CGFloat factor = tuning->touchpadGain * (1 + tuning->touchpadAccel * MIN(speed / NSScrollViewTouchpadFullSpeed, 1.0));
        NSPoint step = NSMakePoint(-deltaX * factor, deltaY * direction * factor);
        motion->position = NSScrollViewClampedOrigin(NSMakePoint(origin.x + step.x, origin.y + step.y), [documentView visibleRect],
                                                     [documentView bounds]);
        if (motion->sampleCount == 8) {
            for (int i = 1; i < 8; i++) {
                motion->sampleTime[i - 1] = motion->sampleTime[i];
                motion->sampleDelta[i - 1] = motion->sampleDelta[i];
            }
            motion->sampleCount = 7;
        }
        motion->sampleTime[motion->sampleCount] = now;
        motion->sampleDelta[motion->sampleCount] = step;
        motion->sampleCount++;
        [self _motionMoveTo: motion->position];
        return;
    }

    // A wheel moves in steps; each step eases to its place instead of jumping there.
    if (motion->mode != 1)
        motion->target = origin;
    motion->position = origin;
    motion->sampleCount = 0;
    motion->velocity = NSZeroPoint;
    // Steps that follow each other quickly scroll further and further.
    motion->wheelStreak = (now - motion->lastWheelTime < NSScrollViewWheelStreakSeconds) ? MIN(motion->wheelStreak + 1, 5) : 0;
    motion->lastWheelTime = now;
    const NSScrollViewTuning *tuning = NSScrollViewTuningInUse();
    CGFloat wheelFactor = tuning->wheelGain * (1 + tuning->wheelAccel * 0.4 * motion->wheelStreak);
    motion->target.x -= [event scrollingDeltaX] * [self horizontalLineScroll] * NSScrollViewLinesPerWheelNotch * wheelFactor;
    motion->target.y += [event scrollingDeltaY] * direction * [self verticalLineScroll] * NSScrollViewLinesPerWheelNotch * wheelFactor;
    motion->target = NSScrollViewClampedOrigin(motion->target, [documentView visibleRect], [documentView bounds]);
    motion->mode = 1;
    [self _motionStartTimer: motion];
}

- (void) _verticalScroll: (NSScroller *) scroller {
    CGFloat value = [scroller floatValue];
    NSView *docView = [self documentView];
    NSRect docRect = [self _scrolledRectOfDocument];
    NSRect clipRect = [_clipView bounds];
    NSPoint origin = clipRect.origin;
    CGFloat lineScroll = NS_EXTRA(NSScrollView, self)->_verticalLineScroll;
    CGFloat pageScroll = NS_EXTRA(NSScrollView, self)->_verticalPageScroll;

    // The page scroll is the amount of the content that stays visible when scrolling by a page.
    pageScroll = MAX(clipRect.size.height - pageScroll, lineScroll);
    if (![docView isFlipped]) {
        lineScroll = 0.0 - lineScroll;
        pageScroll = 0.0 - pageScroll;
    }

    switch ([scroller hitPart]) {
    case NSScrollerIncrementLine:
        clipRect.origin.y += lineScroll;
        break;

    case NSScrollerDecrementLine:
        clipRect.origin.y -= lineScroll;
        break;

    case NSScrollerIncrementPage:
        clipRect.origin.y += pageScroll;
        break;

    case NSScrollerDecrementPage:
        clipRect.origin.y -= pageScroll;
        break;

    case NSScrollerKnobSlot:
    case NSScrollerKnob:
    default:
        if (![docView isFlipped])
            value = 1.0 - value;

        value *= (docRect.size.height - clipRect.size.height);
        clipRect.origin.y = docRect.origin.y + floor(value);
        break;
    }

    [_clipView scrollToPoint: clipRect.origin];
    [self _didLiveScrollFromOrigin: origin];
}

- (void) _horizontalScroll: (NSScroller *) scroller {
    CGFloat value = [scroller doubleValue];
    NSView *docView = [self documentView];
    NSRect docRect = [docView frame];
    NSRect clipRect = [_clipView bounds];
    NSPoint origin = clipRect.origin;
    NSRect headerClipRect = [_headerClipView bounds];

    switch ([scroller hitPart]) {
    case NSScrollerIncrementLine:
        clipRect.origin.x += NS_EXTRA(NSScrollView, self)->_horizontalLineScroll;
        break;

    case NSScrollerDecrementLine:
        clipRect.origin.x -= NS_EXTRA(NSScrollView, self)->_horizontalLineScroll;
        break;

    case NSScrollerIncrementPage:
        // the page scroll is the amount of the content that stays visible
        clipRect.origin.x += MAX(clipRect.size.width - NS_EXTRA(NSScrollView, self)->_horizontalPageScroll,
                                 NS_EXTRA(NSScrollView, self)->_horizontalLineScroll);
        break;

    case NSScrollerDecrementPage:
        clipRect.origin.x -= MAX(clipRect.size.width - NS_EXTRA(NSScrollView, self)->_horizontalPageScroll,
                                 NS_EXTRA(NSScrollView, self)->_horizontalLineScroll);
        break;

    case NSScrollerKnobSlot:
    case NSScrollerKnob:
    default:
        value *= (docRect.size.width - clipRect.size.width);
        clipRect.origin.x = docRect.origin.x + floor(value);
        break;
    }

    headerClipRect.origin.x = clipRect.origin.x;
    [_clipView scrollToPoint: clipRect.origin];
    [_headerClipView scrollToPoint: headerClipRect.origin];
    [self _didLiveScrollFromOrigin: origin];
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    [self tile];

    if ([self hasVerticalScroller])
        [self _verticalScroll: _verticalScroller];
    if ([self hasHorizontalScroller])
        [self _horizontalScroll: _horizontalScroller];
}

// Floating containers cover the clip view's frame inset by its contentInsets (black-box
// observation on macOS 26.1, probe X43a), while their bounds origin follows the clip view's
// bounds origin along the scrolling axis. Test: tests/appkit-scrollview-floating-subview.m
- (void) _syncFloatingContainer: (NSView *) container forAxis: (NSEventGestureAxis) axis {
    if (container == nil || _clipView == nil)
        return;
    NSRect clipFrame = [_clipView frame];
    NSRect clipBounds = [_clipView bounds];
    NSEdgeInsets insets = [_clipView contentInsets];
    CGFloat top = isfinite(insets.top) ? insets.top : 0;
    CGFloat left = isfinite(insets.left) ? insets.left : 0;
    CGFloat bottom = isfinite(insets.bottom) ? insets.bottom : 0;
    CGFloat right = isfinite(insets.right) ? insets.right : 0;
    CGFloat width = clipFrame.size.width - left - right;
    CGFloat height = clipFrame.size.height - top - bottom;
    if (!(width > 0) || !isfinite(width))
        width = 0;
    if (!(height > 0) || !isfinite(height))
        height = 0;
    NSRect containerFrame = NSMakeRect(
            clipFrame.origin.x + left,
            clipFrame.origin.y + ([self isFlipped] ? top : bottom),
            width,
            height);
    if (!NSEqualRects([container frame], containerFrame))
        [container setFrame: containerFrame];
    NSPoint origin = NSZeroPoint;
    if (axis == NSEventGestureAxisHorizontal)
        origin.y = clipBounds.origin.y;
    else if (axis == NSEventGestureAxisVertical)
        origin.x = clipBounds.origin.x;
    if (!NSEqualPoints([container bounds].origin, origin))
        [container setBoundsOrigin: origin];
}

- (void) _updateFloatingSubviewContainers {
    [self _syncFloatingContainer: NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer
                            forAxis: NSEventGestureAxisHorizontal];
    [self _syncFloatingContainer: NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer
                            forAxis: NSEventGestureAxisVertical];
}

// The container of the floating subviews of one axis, or nil while no floating subview was added for it (or for
// an axis that is neither horizontal nor vertical). A container is made by -addFloatingSubview:forAxis:, not by this
// lookup.
// QUIRK: the lookup is a private message that the scroll view answers; subclasses of the scroll view send it.
// Not documented. Evidence (tier 2, black-box observation of the public API plus respondsToSelector: on macOS
// 10.14.4 and 26.7.3): the scroll view answers the message, the answer is the superview of a floating subview,
// and it is nil for an axis nothing floats on and for NSEventGestureAxisNone.
// Test: tests/appkit-scrollview-floating-subview.m
- (NSView *) _floatingSubviewsContainerForAxis: (NSEventGestureAxis) axis {
    if (axis == NSEventGestureAxisHorizontal)
        return NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer;
    if (axis == NSEventGestureAxisVertical)
        return NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer;
    return nil;
}

// The container above the clip view that holds the floating subviews of an axis, made when the first one is added.
- (NSView *) _makeFloatingSubviewsContainerForAxis: (NSEventGestureAxis) axis {
    NSView **slot = NULL;
    if (axis == NSEventGestureAxisHorizontal)
        slot = &NS_EXTRA(NSScrollView, self)->_horizontalFloatingContainer;
    else if (axis == NSEventGestureAxisVertical)
        slot = &NS_EXTRA(NSScrollView, self)->_verticalFloatingContainer;
    else
        return nil;

    if (*slot == nil) {
        *slot = [[_NSScrollViewFloatingSubviewsContainerView alloc] initWithScrollView: self];
        [self addSubview: *slot positioned: NSWindowAbove relativeTo: _clipView];
        [self _syncFloatingContainer: *slot forAxis: axis];
    }
    return *slot;
}

- (void) addFloatingSubview: (NSView *) view forAxis: (NSEventGestureAxis) axis {
    if (view == nil)
        return;
    NSView *container = [self _makeFloatingSubviewsContainerForAxis: axis];
    if (container == nil)
        return;
    [container addSubview: view];
}

@end

