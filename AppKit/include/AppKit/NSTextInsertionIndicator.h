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

#import <AppKit/NSView.h>

@class NSColor, NSTimer;

NS_ASSUME_NONNULL_BEGIN

// GUESS: Apple's documentation lists these cases without numbers; they are counted in the listed order.
// NOT TO BE MERGED before the numbers of both enumerations are confirmed on macOS.
typedef NS_ENUM(NSInteger, NSTextInsertionIndicatorDisplayMode) {
    NSTextInsertionIndicatorDisplayModeAutomatic = 0,
    NSTextInsertionIndicatorDisplayModeHidden = 1,
    NSTextInsertionIndicatorDisplayModeVisible = 2,
};

typedef NS_OPTIONS(NSInteger, NSTextInsertionIndicatorAutomaticModeOptions) {
    NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView = 1 << 0,
    NSTextInsertionIndicatorAutomaticModeOptionsShowWhileTracking = 1 << 1,
};

// The insertion indicator for views with their own text engine. There is no dictation here, so
// effectsViewInserter is stored and never called. automaticModeOptions is stored only: the documentation says
// both that ShowWhileTracking shows the indicator during event tracking and that it hides it then. The indicator
// does not blink while events are tracked, it stays as it was, shown or not.
@interface NSTextInsertionIndicator : NSView {
    NSColor *_color;
    void *_effectsViewInserter;
    NSTimer *_blinkTimer;
    NSTextInsertionIndicatorDisplayMode _displayMode;
    NSTextInsertionIndicatorAutomaticModeOptions _automaticModeOptions;
    BOOL _blinkedOff;
}

@property NSTextInsertionIndicatorDisplayMode displayMode;
@property NSTextInsertionIndicatorAutomaticModeOptions automaticModeOptions;
@property(copy, null_resettable) NSColor *color;

#if __BLOCKS__
@property(copy, nullable) void (^effectsViewInserter)(NSView *view);
#endif /* __BLOCKS__ */

@end

NS_ASSUME_NONNULL_END
