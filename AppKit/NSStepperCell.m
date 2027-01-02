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

#import <AppKit/NSButtonCell.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSMatrix.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStepper.h>
#import <AppKit/NSStepperCell.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSWindow.h>

// NSCell.m
@interface NSCell (NSTrackableCells)
- (NSCellHitResult) _trackableHitForEvent: (NSEvent *) event inRect: (NSRect) frame ofView: (NSView *) view;
@end

@implementation NSStepperCell
// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    [coder encodeDouble: _minValue forKey: @"NSMinValue"];
    [coder encodeDouble: _maxValue forKey: @"NSMaxValue"];
    [coder encodeObject: NS_EXTRA(NSCell, self)->_objectValue forKey: @"NSValue"];
    [coder encodeBool: _valueWraps forKey: @"NSValueWraps"];
    [coder encodeBool: _autorepeat forKey: @"NSAutorepeat"];
    [coder encodeDouble: _increment forKey: @"NSIncrement"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _minValue = [keyed decodeDoubleForKey: @"NSMinValue"];
        _maxValue = [keyed decodeDoubleForKey: @"NSMaxValue"];
        if ([keyed containsValueForKey: @"NSValue"]) {
            // This cell prefers NSValue to NSContents
            [NS_EXTRA(NSCell, self)->_objectValue release];
            NS_EXTRA(NSCell, self)->_objectValue = [[keyed decodeObjectForKey: @"NSValue"] retain];
        }
        _valueWraps = [keyed decodeBoolForKey: @"NSValueWraps"];
        _autorepeat = [keyed decodeBoolForKey: @"NSAutorepeat"];
        _increment = [keyed decodeDoubleForKey: @"NSIncrement"];
    } else {
        // The value, minimum, maximum and increment, then a flag word (bit 31 value
        // wraps, bit 30 autorepeat) and four unused ints.
        double value;
        int flags, unused[4];

        [coder decodeValuesOfObjCTypes: "ddddiiiii", &value, &_minValue, &_maxValue, &_increment, &flags,
                                        &unused[0], &unused[1], &unused[2], &unused[3]];
        [NS_EXTRA(NSCell, self)->_objectValue release];
        NS_EXTRA(NSCell, self)->_objectValue = [[NSNumber numberWithDouble: value] retain];
        _valueWraps = ((unsigned) flags & 0x80000000u) != 0;
        _autorepeat = ((unsigned) flags & 0x40000000u) != 0;
    }

    return self;
}

- (NSCellHitResult) hitTestForEvent: (NSEvent *) event inRect: (NSRect) frame ofView: (NSView *) view {
    return [self _trackableHitForEvent: event inRect: frame ofView: view];
}

- (void) getPeriodicDelay: (float *) delay interval: (float *) interval {
    if (delay != NULL)
        *delay = 0.5f;
    if (interval != NULL)
        *interval = 0.1f;
}

- (double) minValue {
    return _minValue;
}

- (double) increment {
    return _increment;
}

- (double) maxValue {
    return _maxValue;
}

- (BOOL) autorepeat {
    return _autorepeat;
}

- (BOOL) valueWraps {
    return _valueWraps;
}

- (void) setMinValue: (double) value {
    _minValue = value;
}

- (void) setIncrement: (double) value {
    _increment = value;
}

- (void) setMaxValue: (double) value {
    _maxValue = value;
}

- (void) setAutorepeat: (BOOL) flag {
    _autorepeat = flag;
}

- (void) setValueWraps: (BOOL) flag {
    _valueWraps = flag;
}

- (NSRect) _upArrowFrameForFrame: (NSRect) frame {
    int half = frame.size.height / 2;
    if (![_controlView isFlipped])
        frame.origin.y += half;
    frame.size.height = half;
    return frame;
}

- (NSRect) _downArrowFrameForFrame: (NSRect) frame {
    int half = frame.size.height / 2;
    frame.size.height = half;
    if ([_controlView isFlipped])
        frame.origin.y += half;
    return frame;
}

- (void) _incrementAndConstrainBy: (double) delta {
    double value = [self doubleValue];
    value += delta;
    if (value < _minValue) {
        if (_valueWraps)
            value = _maxValue;
        else
            value = _minValue;
    }
    if (value > _maxValue) {
        if (_valueWraps)
            value = _minValue;
        else
            value = _maxValue;
    }
    [self setDoubleValue: value];
}

// not so pretty
- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) cellFrame
              ofView: (NSView *) controlView
        untilMouseUp: (BOOL) untilMouseUp
{
    NSPoint point;
    double delta = 0.0;
    NSRect trackFrame;
    BOOL sendAction = NO;

    if (_autorepeat && untilMouseUp)
        [NSEvent startPeriodicEventsAfterDelay: 0.0 withPeriod: 0.5];

    do {
        if ([event type] != NSPeriodic)
            point = [controlView convertPoint: [event locationInWindow]
                                     fromView: nil];

        if ([event type] == NSLeftMouseUp)
            untilMouseUp = NO;

        if (NSMouseInRect(point, [self _upArrowFrameForFrame: cellFrame],
                          [controlView isFlipped])) {
            delta = [self increment];
            trackFrame = [self _upArrowFrameForFrame: cellFrame];
            _isUpHighlighted = YES;
            sendAction = YES;
        } else if (NSMouseInRect(point,
                                 [self _downArrowFrameForFrame: cellFrame],
                                 [controlView isFlipped])) {
            delta = 0.0 - [self increment];
            trackFrame = [self _downArrowFrameForFrame: cellFrame];
            _isDownHighlighted = YES;
            sendAction = YES;
        } else
            sendAction = NO;

        [self drawWithFrame: cellFrame inView: controlView];
        if (sendAction)
            [self _incrementAndConstrainBy: delta];

        if (untilMouseUp) {
            if (_autorepeat && sendAction)
                [(NSControl *) controlView sendAction: _action to: [self target]];

            event = [[controlView window]
                    nextEventMatchingMask: NSPeriodicMask | NSLeftMouseUpMask |
                                           NSLeftMouseDraggedMask];
        }
        if ([event type] == NSLeftMouseUp)
            untilMouseUp = NO;

        _isUpHighlighted = _isDownHighlighted = NO;
    } while (untilMouseUp == YES);

    if (_autorepeat)
        [NSEvent stopPeriodicEvents];

    return sendAction;
}

// QUIRK: the capsule is 13 x 22, 11 x 19 and 9 x 15 points for the regular, small and mini control sizes,
// centred across the cell (rounded down); in the frames of -sizeToFit (27, 22 and 15 points high) it is 3, 1 and 0
// points below the top, and in a taller or shorter frame it moves down by half the difference (rounded down).
// -setHighlighted: YES draws the lower half pressed. Not documented. Evidence: black-box renders on macOS 10.14.4
// at 1x in those frames and in 40 point high ones (tier 2). Test: test_quirk_stepper in
// tests/appkit-small-controls-aqua.m
- (NSRect) _capsuleRectInFrame: (NSRect) frame flipped: (BOOL) flipped {
    static const CGFloat widths[3] = {13, 11, 9}, heights[3] = {22, 19, 15};
    static const CGFloat fitHeights[3] = {27, 22, 15}, fitTops[3] = {3, 1, 0};
    int index = [self controlSize] == NSSmallControlSize ? 1 : ([self controlSize] == NSMiniControlSize ? 2 : 0);
    CGFloat top = fitTops[index] + floor((NSHeight(frame) - fitHeights[index]) / 2);
    NSRect capsule = NSMakeRect(NSMinX(frame) + floor((NSWidth(frame) - widths[index]) / 2), 0, widths[index],
                                heights[index]);

    capsule.origin.y = flipped ? NSMinY(frame) + top : NSMaxY(frame) - top - heights[index];
    return capsule;
}

// I don't believe there are < > horizontal steppers?
- (void) drawWithFrame: (NSRect) frame inView: (NSView *) controlView {

    _controlView = controlView;
    NSRect capsule = [self _capsuleRectInFrame: frame flipped: [controlView isFlipped]];
    [[_controlView graphicsStyle] drawAquaStepperInRect: capsule
                                            controlSize: [self controlSize]
                                                enabled: [self isEnabled]
                                          upHighlighted: _isUpHighlighted
                                        downHighlighted: _isDownHighlighted || [self isHighlighted]];
}

// the ring is drawn around the capsule
- (NSBezierPath *) _focusRingPathWithFrame: (NSRect) frame inView: (NSView *) controlView {
    NSRect capsule = [self _capsuleRectInFrame: frame flipped: [controlView isFlipped]];

    return [NSBezierPath bezierPathWithRoundedRect: capsule xRadius: 6 yRadius: 6];
}

// *!* hmm. this is too fast! it's not visually discernible.
- (void) moveUp: (id) sender {
    [self _incrementAndConstrainBy: [self increment]];

    _isUpHighlighted = YES;
    [self drawWithFrame: [_controlView bounds] inView: _controlView];
    [[_controlView window] flushWindow];

    [(NSControl *) _controlView sendAction: [self action] to: [self target]];

    _isUpHighlighted = NO;
    [self drawWithFrame: [_controlView bounds] inView: _controlView];
    [[_controlView window] flushWindow];
}

- (void) moveDown: (id) sender {
    [self _incrementAndConstrainBy: 0.0 - [self increment]];

    _isDownHighlighted = YES;
    [self drawWithFrame: [_controlView bounds] inView: _controlView];
    [[_controlView window] flushWindow];

    [(NSControl *) _controlView sendAction: [self action] to: [self target]];

    _isDownHighlighted = NO;
    [self drawWithFrame: [_controlView bounds] inView: _controlView];
    [[_controlView window] flushWindow];
}

@end
