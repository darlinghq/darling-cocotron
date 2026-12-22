/* Copyright (c) 2026 Darling developers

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

#import <AppKit/NSColor.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSTextInsertionIndicator.h>
#import <AppKit/NSWindow.h>

@implementation NSTextInsertionIndicator

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]))
        _automaticModeOptions = NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView;
    return self;
}

// GUESS: the indicator's own properties are not archived; they start with their defaults.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]))
        _automaticModeOptions = NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView;
    return self;
}

- (void) dealloc {
    [_blinkTimer invalidate];
    [_blinkTimer release];
    [_color release];
#if __BLOCKS__
    [(id) _effectsViewInserter release];
#endif
    [super dealloc];
}

- (void) _blink: (NSTimer *) timer {
    if ([self window] == nil) {
        // A subclass did not pass on -viewDidMoveToWindow. Stopping the timer can release the last reference.
        [[self retain] autorelease];
        [self _restartBlinking];
        return;
    }

    _blinkedOff = !_blinkedOff;
    [self setNeedsDisplay: YES];
}

// Shows the indicator and, in the automatic mode, starts a new blink period.
- (void) _restartBlinking {
    [_blinkTimer invalidate];
    [_blinkTimer release];
    _blinkTimer = nil;
    _blinkedOff = NO;
    [self setNeedsDisplay: YES];

    if (_displayMode != NSTextInsertionIndicatorDisplayModeAutomatic || [self window] == nil)
        return;

    NSTimeInterval interval = [[NSDisplay currentDisplay] textCaretBlinkInterval];
    if (interval <= 0)
        return;

    // The timer retains the indicator until the indicator leaves its window.
    _blinkTimer = [[NSTimer scheduledTimerWithTimeInterval: interval
                                                    target: self
                                                  selector: @selector(_blink:)
                                                  userInfo: nil
                                                   repeats: YES] retain];
    [[NSRunLoop currentRunLoop] addTimer: _blinkTimer forMode: NSModalPanelRunLoopMode];
}

- (void) viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self _restartBlinking];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _restartBlinking];
}

- (void) setFrameOrigin: (NSPoint) origin {
    [super setFrameOrigin: origin];
    [self _restartBlinking];
}

- (NSTextInsertionIndicatorDisplayMode) displayMode {
    return _displayMode;
}

- (void) setDisplayMode: (NSTextInsertionIndicatorDisplayMode) displayMode {
    if (_displayMode == displayMode)
        return;
    _displayMode = displayMode;
    [self _restartBlinking];
}

- (NSTextInsertionIndicatorAutomaticModeOptions) automaticModeOptions {
    return _automaticModeOptions;
}

- (void) setAutomaticModeOptions: (NSTextInsertionIndicatorAutomaticModeOptions) options {
    _automaticModeOptions = options;
}

- (NSColor *) color {
    @synchronized(self) {
        return [[(_color != nil ? _color : [NSColor textInsertionPointColor]) retain] autorelease];
    }
}

- (void) setColor: (NSColor *) color {
    @synchronized(self) {
        NSColor *old = _color;
        _color = [color copy];
        [old release];
    }
    [self setNeedsDisplay: YES];
}

#if __BLOCKS__
- (void (^)(NSView *)) effectsViewInserter {
    @synchronized(self) {
        return [[(id) _effectsViewInserter retain] autorelease];
    }
}

- (void) setEffectsViewInserter: (void (^)(NSView *)) inserter {
    @synchronized(self) {
        id old = (id) _effectsViewInserter;
        _effectsViewInserter = [inserter copy];
        [old release];
    }
}
#endif

- (void) drawRect: (NSRect) dirtyRect {
    if (_displayMode == NSTextInsertionIndicatorDisplayModeHidden || _blinkedOff)
        return;

    // As high as the view and centered in it. GUESS: one point wide.
    NSRect bar = [self bounds];
    if (bar.size.width > 1) {
        bar.origin.x += floor((bar.size.width - 1) / 2);
        bar.size.width = 1;
    }
    [[self color] set];
    NSRectFillUsingOperation(bar, NSCompositeSourceOver);
}

@end
