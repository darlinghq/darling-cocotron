/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <AppKit/NSTextInsertionIndicator.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import <Foundation/NSTimer.h>

static const CGFloat indicatorWidth = 2;
static const NSTimeInterval blinkInterval = 0.5;

@implementation NSTextInsertionIndicator

- initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]))
        _automaticModeOptions = NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView;
    return self;
}

- initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]))
        _automaticModeOptions = NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView;
    return self;
}

- (void) dealloc {
    [_blinkTimer invalidate];
    [_color release];
#if __BLOCKS__
    [_effectsViewInserter release];
#endif /* __BLOCKS__ */
    [super dealloc];
}

// The timer retains the view, so it runs only while the view is in a window.
- (void) _restartBlinkingInWindow: (NSWindow *) window {
    [_blinkTimer invalidate];
    _blinkTimer = nil;
    _blinkedOff = NO;
    if (window != nil && _displayMode == NSTextInsertionIndicatorDisplayModeAutomatic) {
        _blinkTimer = [NSTimer scheduledTimerWithTimeInterval: blinkInterval
                                                       target: self
                                                     selector: @selector(_blink:)
                                                     userInfo: nil
                                                      repeats: YES];
    }
    [self setNeedsDisplay: YES];
}

- (void) _blink: (NSTimer *) timer {
    _blinkedOff = !_blinkedOff;
    [self setNeedsDisplay: YES];
}

- (void) viewWillMoveToWindow: (NSWindow *) window {
    [super viewWillMoveToWindow: window];
    [self _restartBlinkingInWindow: window];
}

- (void) setFrameOrigin: (NSPoint) origin {
    [super setFrameOrigin: origin];
    [self _restartBlinkingInWindow: [self window]];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _restartBlinkingInWindow: [self window]];
}

- (NSTextInsertionIndicatorDisplayMode) displayMode {
    return _displayMode;
}

- (void) setDisplayMode: (NSTextInsertionIndicatorDisplayMode) mode {
    _displayMode = mode;
    [self _restartBlinkingInWindow: [self window]];
}

- (NSColor *) color {
    return _color != nil ? _color : [NSColor textInsertionPointColor];
}

- (void) setColor: (NSColor *) color {
    NSColor *copy = [color copy];
    [_color release];
    _color = copy;
    [self setNeedsDisplay: YES];
}

- (NSTextInsertionIndicatorAutomaticModeOptions) automaticModeOptions {
    return _automaticModeOptions;
}

- (void) setAutomaticModeOptions: (NSTextInsertionIndicatorAutomaticModeOptions) options {
    _automaticModeOptions = options;
}

#if __BLOCKS__
- (void (^)(NSView *)) effectsViewInserter {
    return _effectsViewInserter;
}

- (void) setEffectsViewInserter: (void (^)(NSView *)) inserter {
    void (^copy)(NSView *) = [inserter copy];
    [_effectsViewInserter release];
    _effectsViewInserter = copy;
}
#endif /* __BLOCKS__ */

- (void) drawRect: (NSRect) dirtyRect {
    if (_displayMode == NSTextInsertionIndicatorDisplayModeHidden || _blinkedOff)
        return;

    NSRect bounds = [self bounds];
    CGFloat width = MIN(indicatorWidth, NSWidth(bounds));
    [[self color] set];
    NSRectFillUsingOperation(NSMakeRect(NSMidX(bounds) - width / 2, NSMinY(bounds), width, NSHeight(bounds)),
                             NSCompositeSourceOver);
}

@end
