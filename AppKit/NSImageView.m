/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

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
#import <AppKit/NSBitmapImageRep-Private.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageCell.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSNotification.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSTimer.h>
#import <objc/runtime.h>

@interface NSImage (SymbolImage)
- (BOOL) _isSymbolImage;
@end

@interface NSImageCell (AnimationPrivate)
- (BOOL) _animates;
- (void) _setAnimates: (BOOL) flag;
- (NSRect) _scaledAndAlignedImageFrame: (NSRect) frame;
@end

@class _NSImageViewAnimationState;

@interface NSImageView (AnimationPrivate)
- (void) _advanceAnimationFrame: (NSTimer *) timer;
- (void) _updateAnimationTimer;
- (void) _resetAnimationState;
- (void) _syncOcclusionObserver: (_NSImageViewAnimationState *) state window: (NSWindow *) window;
@end

@interface _NSImageViewAnimationProxy : NSObject {
    NSImageView *_view;
}
- (instancetype) initWithView: (NSImageView *) view;
- (void) invalidate;
- (void) fire: (NSTimer *) timer;
@end

@implementation _NSImageViewAnimationProxy
- (instancetype) initWithView: (NSImageView *) view {
    if ((self = [super init]) != nil)
        _view = view;
    return self;
}
- (void) invalidate {
    _view = nil;
}
- (void) fire: (NSTimer *) timer {
    [_view _advanceAnimationFrame: timer];
}
@end

@interface _NSImageViewAnimationState : NSObject {
@public
    BOOL animatesFallback;
    NSUInteger currentFrame;
    NSUInteger completedLoops;
    BOOL finished;
    CGImageRef frameImage;
    NSImage *trackedImage;
    NSTimer *timer;
    _NSImageViewAnimationProxy *proxy;
    NSWindow *observedWindow;
}
- (void) stopTimer;
- (void) clearFrameImage;
@end

@implementation _NSImageViewAnimationState
- (instancetype) init {
    if ((self = [super init]) != nil)
        animatesFallback = YES;
    return self;
}
- (void) stopTimer {
    [proxy invalidate];
    [proxy release];
    proxy = nil;
    [timer invalidate];
    [timer release];
    timer = nil;
}
- (void) clearFrameImage {
    if (frameImage != NULL) {
        CGImageRelease(frameImage);
        frameImage = NULL;
    }
}
- (void) dealloc {
    [self stopTimer];
    [self clearFrameImage];
    [super dealloc];
}
@end

static char imageViewAnimationStateKey;

@implementation NSImageView

// Symbol effects are not animated: what is left of one when its animation is over is shown at once. That is the symbol gone
// for NSSymbolDisappearEffect and NSSymbolDrawOffEffect, and the symbol there for all others. Images that are not symbols are
// drawn as always.
//
// QUIRK: only another effect or removing all effects brings the symbol back. Removing the effect by its type, or setting another
// image, even with a content transition, does not. Not documented. Evidence: black-box observation on macOS 27.3 (tier 2).
// Test: tests/appkit-symbol-effects.m.
static char symbolImageHiddenKey;

- (BOOL) _isSymbolImageHidden {
    return objc_getAssociatedObject(self, &symbolImageHiddenKey) != nil && [[self image] _isSymbolImage];
}

- (void) _setSymbolImageHidden: (BOOL) hidden {
    objc_setAssociatedObject(self, &symbolImageHiddenKey, hidden ? self : nil, OBJC_ASSOCIATION_ASSIGN);
    [self setNeedsDisplay: YES];
}

- (void) _symbolEffectDone: (id) effect {
    // By name: an application that has an effect to add has loaded the Symbols framework, which AppKit does not link.
    [self _setSymbolImageHidden: [effect isKindOfClass: NSClassFromString(@"NSSymbolDisappearEffect")] ||
                                 [effect isKindOfClass: NSClassFromString(@"NSSymbolDrawOffEffect")]];
}

- (void) addSymbolEffect: (NSSymbolEffect *) effect {
    [self _symbolEffectDone: effect];
}

- (void) addSymbolEffect: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options {
    [self _symbolEffectDone: effect];
}

- (void) addSymbolEffect: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options animated: (BOOL) animated {
    [self _symbolEffectDone: effect];
}

- (void) removeAllSymbolEffects {
    [self _setSymbolImageHidden: NO];
}

- (void) removeAllSymbolEffectsWithOptions: (NSSymbolEffectOptions *) options {
    [self _setSymbolImageHidden: NO];
}

- (void) removeAllSymbolEffectsWithOptions: (NSSymbolEffectOptions *) options animated: (BOOL) animated {
    [self _setSymbolImageHidden: NO];
}

- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect {
}

- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options {
}

- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options animated: (BOOL) animated {
}

- (void) setSymbolImage: (NSImage *) image withContentTransition: (NSSymbolContentTransition *) transition {
    [self setImage: image];
}

- (void) setSymbolImage: (NSImage *) image withContentTransition: (NSSymbolContentTransition *) transition
                 options: (NSSymbolEffectOptions *) options {
    [self setImage: image];
}

// An image view hugs like a plain view (observed on macOS 10.14.4 and 26.7.3).
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return NSLayoutPriorityDefaultLow;
}


+ (Class) cellClass {
    return [NSImageCell class];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        if ([coder containsValueForKey: @"NSAnimates"])
            [self setAnimates: [coder decodeBoolForKey: @"NSAnimates"]];
    } else {
        // A single byte follows the control; its meaning is unknown (no accessor of the
        // view changes with it).
        char unknown;
        [coder decodeValuesOfObjCTypes: "c", &unknown];
    }
    return self;
}

- (void) dealloc {
    _NSImageViewAnimationState *state = objc_getAssociatedObject(self, &imageViewAnimationStateKey);
    if (state != nil) {
        [self _syncOcclusionObserver: state window: nil];
        [state stopTimer];
    }
    [super dealloc];
}

- (instancetype) initWithImage: (NSImage *) image {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, 0, 0)]) != nil)
        [self setImage: image];
    return self;
}

+ (NSImageView *) imageViewWithImage: (NSImage *) image {
    return [[[self alloc] initWithImage: image] autorelease];
}

- target {
    return _target;
}

- (SEL) action {
    return _action;
}

- (void) setTarget: target {
    _target = target;
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (BOOL) allowsCutCopyPaste {
    // Because cut, copy, paste isn't implemented yet ...
    return NO;
}

- (_NSImageViewAnimationState *) _animationStateCreateIfNeeded: (BOOL) create {
    _NSImageViewAnimationState *state = objc_getAssociatedObject(self, &imageViewAnimationStateKey);
    if (state == nil && create) {
        state = [[[_NSImageViewAnimationState alloc] init] autorelease];
        objc_setAssociatedObject(self, &imageViewAnimationStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

- (NSBitmapImageRep *) _animatedBitmapImageRep {
    NSImage *image = [self image];
    if (image == nil)
        return nil;
    for (NSImageRep *rep in [image representations]) {
        if ([rep isKindOfClass: [NSBitmapImageRep class]]) {
            NSNumber *count = [(NSBitmapImageRep *) rep valueForProperty: NSImageFrameCount];
            if ([count unsignedIntegerValue] > 1)
                return (NSBitmapImageRep *) rep;
        }
    }
    return nil;
}

- (BOOL) _canAnimateWithRep: (NSBitmapImageRep *) rep state: (_NSImageViewAnimationState *) state {
    if (![self animates] || rep == nil || state == nil || state->finished)
        return NO;
    NSWindow *window = [self window];
    if (window == nil || [self isHiddenOrHasHiddenAncestor])
        return NO;
    if (([window occlusionState] & NSWindowOcclusionStateVisible) == 0)
        return NO;
    return YES;
}

- (void) _scheduleAnimationTimerForRep: (NSBitmapImageRep *) rep state: (_NSImageViewAnimationState *) state {
    [state stopTimer];
    NSTimeInterval delay = [rep _durationForFrame: state->currentFrame];
    if (delay < 0.01)
        delay = 0.01;
    state->proxy = [[_NSImageViewAnimationProxy alloc] initWithView: self];
    state->timer = [[NSTimer timerWithTimeInterval: delay
                                            target: state->proxy
                                          selector: @selector(fire:)
                                          userInfo: nil
                                           repeats: NO] retain];
    [[NSRunLoop currentRunLoop] addTimer: state->timer forMode: NSRunLoopCommonModes];
}

- (void) _resetAnimationState {
    _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: NO];
    if (state == nil)
        return;
    [state stopTimer];
    [state clearFrameImage];
    state->currentFrame = 0;
    state->completedLoops = 0;
    state->finished = NO;
    state->trackedImage = [self image];
}

- (void) _updateAnimationTimer {
    NSBitmapImageRep *rep = [self _animatedBitmapImageRep];
    _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: rep != nil];
    if (state == nil)
        return;
    [self _syncOcclusionObserver: state window: [self window]];
    if (state->trackedImage != [self image]) {
        [state stopTimer];
        [state clearFrameImage];
        state->currentFrame = 0;
        state->completedLoops = 0;
        state->finished = NO;
        state->trackedImage = [self image];
    }
    if ([self _canAnimateWithRep: rep state: state]) {
        if (state->timer == nil)
            [self _scheduleAnimationTimerForRep: rep state: state];
    } else {
        [state stopTimer];
    }
}

- (NSRect) _animationRedrawRect {
    NSRect bounds = [self bounds];
    if ([_cell isKindOfClass: [NSImageCell class]]) {
        NSSize imageSize = [[self image] size];
        if (imageSize.width > 0 && imageSize.height > 0) {
            NSRect frame = [self imageFrameStyle] != NSImageFrameNone ? NSInsetRect(bounds, 2, 2) : bounds;
            return [(NSImageCell *) _cell _scaledAndAlignedImageFrame: frame];
        }
    }
    return bounds;
}

- (void) _advanceAnimationFrame: (NSTimer *) timer {
    _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: NO];
    if (state == nil || state->timer != timer)
        return;
    [state stopTimer];

    NSBitmapImageRep *rep = [self _animatedBitmapImageRep];
    if (![self _canAnimateWithRep: rep state: state])
        return;

    NSUInteger frameCount = [[rep valueForProperty: NSImageFrameCount] unsignedIntegerValue];
    if (frameCount <= 1)
        return;

    NSInteger loopCount = [[rep valueForProperty: NSImageLoopCount] integerValue];
    if (state->currentFrame + 1 < frameCount) {
        state->currentFrame++;
    } else {
        state->completedLoops++;
        if (loopCount > 0 && state->completedLoops >= (NSUInteger) loopCount) {
            state->finished = YES;
            return;
        }
        state->currentFrame = 0;
    }

    CGImageRef nextImage = [rep _copyCGImageForFrame: state->currentFrame];
    if (nextImage != NULL) {
        [state clearFrameImage];
        state->frameImage = nextImage;
    }

    if (!NSIsEmptyRect([self visibleRect]))
        [self setNeedsDisplayInRect: [self _animationRedrawRect]];

    [self _scheduleAnimationTimerForRep: rep state: state];
}

- (void) _windowOcclusionDidChange: (NSNotification *) note {
    [self _updateAnimationTimer];
}

- (void) _syncOcclusionObserver: (_NSImageViewAnimationState *) state window: (NSWindow *) window {
    if (state == nil || state->observedWindow == window)
        return;
    if (state->observedWindow != nil) {
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSWindowDidChangeOcclusionStateNotification
                        object: state->observedWindow];
        state->observedWindow = nil;
    }
    if (window != nil) {
        state->observedWindow = window;
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(_windowOcclusionDidChange:)
                       name: NSWindowDidChangeOcclusionStateNotification
                     object: window];
    }
}

- (void) viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    _NSImageViewAnimationState *state =
            [self _animationStateCreateIfNeeded: [self window] != nil && [self _animatedBitmapImageRep] != nil];
    [self _syncOcclusionObserver: state window: [self window]];
    [self _updateAnimationTimer];
}

- (void) viewDidHide {
    [super viewDidHide];
    [self _updateAnimationTimer];
}

- (void) viewDidUnhide {
    [super viewDidUnhide];
    [self _updateAnimationTimer];
}

- (void) updateCell: (NSCell *) cell {
    [super updateCell: cell];
    _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: NO];
    if (state != nil ? (state->trackedImage != [self image]) : ([self _animatedBitmapImageRep] != nil))
        [self _updateAnimationTimer];
}

- (void) drawRect: (NSRect) dirtyRect {
    NSBitmapImageRep *rep = [self _animatedBitmapImageRep];
    if (rep != nil) {
        _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: YES];
        [self _syncOcclusionObserver: state window: [self window]];
        [self _updateAnimationTimer];
        if (state->frameImage != NULL && [self animates]) {
            CGImageRef previous = [rep _swapCGImage: state->frameImage];
            @try {
                [super drawRect: dirtyRect];
            } @finally {
                CGImageRef swapped = [rep _swapCGImage: previous];
                CGImageRelease(swapped);
                CGImageRelease(previous);
            }
            return;
        }
    }
    [super drawRect: dirtyRect];
}

- (BOOL) animates {
    if ([_cell isKindOfClass: [NSImageCell class]])
        return [(NSImageCell *) _cell _animates];
    _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: NO];
    return state != nil ? state->animatesFallback : YES;
}

- (NSImage *) image {
    return [_cell image];
}

- (NSImageAlignment) imageAlignment {
    return [_cell imageAlignment];
}

- (NSImageFrameStyle) imageFrameStyle {
    return [_cell imageFrameStyle];
}

// The intrinsic size is the size of the image (zero without one), so a view that pins the image view to
// its edges is not asked for the "no preference" size of a plain cell. QUIRK: with an image frame style
// other than NSImageFrameNone the view has no intrinsic size at all (NSViewNoIntrinsicMetric in both
// dimensions). Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2),
// identical on both; probe vd-upstream mac-probes/ua7-imageview-size.m.
// Test: tests/appkit-image-view-intrinsic-size.m (test_quirk_image_view_frame_style_has_no_intrinsic_size)
- (NSSize) intrinsicContentSize {
    if ([self imageFrameStyle] != NSImageFrameNone)
        return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);

    NSImage *image = [self image];

    return image != nil ? [image size] : NSZeroSize;
}

- (NSImageScaling) imageScaling {
    return [_cell imageScaling];
}

- (BOOL) refusesFirstResponder {
    // we don't have an NSCell
    return YES;
}

- (BOOL) isEditable {
    return [_cell isEditable];
}

// An image view that is not editable and sends no action takes no part in a click: it goes to the next
// responder, so that an image inside a custom button or a cell is a click on the button or the cell. Not
// documented. Evidence: GoPro Player's close button is a view whose only content is an image view, and
// handles -mouseDown: and -mouseUp: itself; it works on macOS (inferred from the application, not measured
// on a Mac). Test: tests/appkit-image-view-forwards-mouse.m
- (void) mouseDown: (NSEvent *) event {
    if ([self isEditable] || [self action] != NULL)
        [super mouseDown: event];
    else
        [[self nextResponder] mouseDown: event];
}

- (void) setAllowsCutCopyPaste: (BOOL) allow {
    if (allow != NO)
        NSUnimplementedMethod();
}

- (void) setAnimates: (BOOL) flag {
    if ([_cell isKindOfClass: [NSImageCell class]])
        [(NSImageCell *) _cell _setAnimates: flag];
    else
        [self _animationStateCreateIfNeeded: YES]->animatesFallback = flag;

    if (!flag) {
        _NSImageViewAnimationState *state = [self _animationStateCreateIfNeeded: NO];
        if (state != nil) {
            [state stopTimer];
            [state clearFrameImage];
            state->currentFrame = 0;
            state->completedLoops = 0;
            state->finished = NO;
        }
    }
    [self _updateAnimationTimer];
    [self setNeedsDisplay: YES];
}

- (void) setEditable: (BOOL) flag {
    [_cell setEditable: flag];
}

- (void) setImage: (NSImage *) image {
    [_cell setImage: image];
    [self _resetAnimationState];
    [self _updateAnimationTimer];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setValuePath: (NSString *) path {
    NSImage *image =
            [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
    [_cell setImage: image];
    [self _resetAnimationState];
    [self _updateAnimationTimer];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setValueURL: (NSURL *) url {
    NSImage *image = [[[NSImage alloc] initWithContentsOfURL: url] autorelease];
    [_cell setImage: image];
    [self _resetAnimationState];
    [self _updateAnimationTimer];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setImageAlignment: (NSImageAlignment) alignment {
    [_cell setImageAlignment: alignment];
    [self setNeedsDisplay: YES];
}

- (void) setImageFrameStyle: (NSImageFrameStyle) frameStyle {
    [_cell setImageFrameStyle: frameStyle];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setImageScaling: (NSImageScaling) scaling {
    [_cell setImageScaling: scaling];
    [self setNeedsDisplay: YES];
}

static char imageViewContentTintColorKey;
static char imageViewSymbolConfigurationKey;

// Stored only: symbol images are not drawn with a configuration here.
- (NSImageSymbolConfiguration *) symbolConfiguration {
    return objc_getAssociatedObject(self, &imageViewSymbolConfigurationKey);
}

- (void) setSymbolConfiguration: (NSImageSymbolConfiguration *) configuration {
    objc_setAssociatedObject(self, &imageViewSymbolConfigurationKey, configuration, OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay: YES];
}

- (NSColor *) contentTintColor {
    return objc_getAssociatedObject(self, &imageViewContentTintColorKey);
}

- (void) setContentTintColor: (NSColor *) color {
    objc_setAssociatedObject(self, &imageViewContentTintColorKey, color,
                             OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay: YES];
}

static char imageViewSymbolScaleKey;
static char imageViewSymbolFontKey;

// Kept and redrawn on change, not applied when drawing. Defaults observed on macOS 26.7.3: the scale reads -1 until set, and
// the font reads the 13 point system font until one is set (setting nil restores it).
- (NSInteger) symbolScale {
    NSNumber *scale = objc_getAssociatedObject(self, &imageViewSymbolScaleKey);

    return scale != nil ? [scale integerValue] : -1;
}

- (void) setSymbolScale: (NSInteger) scale {
    objc_setAssociatedObject(self, &imageViewSymbolScaleKey, [NSNumber numberWithInteger: scale],
                             OBJC_ASSOCIATION_RETAIN);
    [self setNeedsDisplay: YES];
}

- (NSFont *) symbolFont {
    NSFont *font = objc_getAssociatedObject(self, &imageViewSymbolFontKey);

    return font != nil ? font : [NSFont systemFontOfSize: 13];
}

- (void) setSymbolFont: (NSFont *) font {
    objc_setAssociatedObject(self, &imageViewSymbolFontKey, font, OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay: YES];
}

static char imageViewDynamicRangeKey;
static NSImageDynamicRange defaultImageDynamicRange = NSImageDynamicRangeConstrainedHigh;

// Defaults observed on macOS 26.7.3: new views prefer the constrained high range, and the preference is not archived.
+ (NSImageDynamicRange) defaultPreferredImageDynamicRange {
    return defaultImageDynamicRange;
}

+ (void) setDefaultPreferredImageDynamicRange: (NSImageDynamicRange) range {
    defaultImageDynamicRange = range;
}

- (NSImageDynamicRange) preferredImageDynamicRange {
    NSNumber *range = objc_getAssociatedObject(self, &imageViewDynamicRangeKey);

    return range != nil ? [range integerValue] : defaultImageDynamicRange;
}

- (void) setPreferredImageDynamicRange: (NSImageDynamicRange) range {
    objc_setAssociatedObject(self, &imageViewDynamicRangeKey, [NSNumber numberWithInteger: range],
                             OBJC_ASSOCIATION_RETAIN);
}

// Only the standard range is drawn here
- (NSImageDynamicRange) imageDynamicRange {
    return NSImageDynamicRangeStandard;
}

@end
