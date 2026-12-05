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

#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSUserDefaults.h>

NSString *const NSSplitViewDidResizeSubviewsNotification =
        @"NSSplitViewDidResizeSubviewsNotification";
NSString *const NSSplitViewWillResizeSubviewsNotification =
        @"NSSplitViewWillResizeSubviewsNotification";

static BOOL NSSplitViewRestoreAutosavedLayout(NSSplitView *splitView,
                                              NSString *autosaveName) {
    NSArray *subviews = [splitView subviews];
    if ([autosaveName length] == 0 || [subviews count] < 2)
        return NO;

    NSString *key = [NSString stringWithFormat:
                              @"NSSplitView Subview Frames %@", autosaveName];
    NSArray *savedSizes = [[NSUserDefaults standardUserDefaults]
            arrayForKey: key];
    if ([savedSizes count] != [subviews count])
        return NO;

    BOOL vertical = [splitView isVertical];
    NSRect bounds = [splitView bounds];
    CGFloat available = vertical ? NSWidth(bounds) : NSHeight(bounds);
    available -= [splitView dividerThickness] * ([subviews count] - 1);
    if (available < 0)
        available = 0;

    CGFloat fractionSum = 0;
    for (id value in savedSizes) {
        if ([value respondsToSelector: @selector(doubleValue)]) {
            double fraction = [value doubleValue];
            if (fraction > 0)
                fractionSum += fraction;
        }
    }
    if (fractionSum <= 0)
        return NO;

    CGFloat position = vertical ? NSMinX(bounds) : NSMinY(bounds);
    CGFloat remaining = available;
    NSUInteger count = [subviews count];
    for (NSUInteger index = 0; index < count; index++) {
        NSView *subview = [subviews objectAtIndex: index];
        id savedValue = [savedSizes objectAtIndex: index];
        double fraction = [savedValue respondsToSelector:
                                                  @selector(doubleValue)]
                                  ? [savedValue doubleValue]
                                  : 0;
        CGFloat extent = 0;
        if (fraction > 0) {
            extent = (index == count - 1)
                             ? remaining
                             : available * fraction / fractionSum;
            if (extent > remaining)
                extent = remaining;
            remaining -= extent;
        }

        NSRect frame = [subview frame];
        if (vertical) {
            frame.origin.x = position;
            frame.origin.y = NSMinY(bounds);
            frame.size.width = extent;
            frame.size.height = NSHeight(bounds);
        } else {
            frame.origin.x = NSMinX(bounds);
            frame.origin.y = position;
            frame.size.width = NSWidth(bounds);
            frame.size.height = extent;
        }
        [subview setHidden: (fraction <= 0)];
        [subview setFrame: frame];

        position += extent + [splitView dividerThickness];
    }
    [splitView setNeedsDisplay: YES];
    return YES;
}

@implementation NSSplitView

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSSplitView"];
        return;
    }

    [coder encodeBool: _isVertical forKey: @"NSIsVertical"];
    [coder encodeInteger: _dividerStyle forKey: @"NSSplitViewDividerStyle"];
    [coder encodeBool: _arrangesAllSubviews
               forKey: @"NSArrangesAllSubviews"];
    [coder encodeObject: _autosaveName forKey: @"NSSplitViewAutosaveName"];
    [coder encodeObject: _holdingPriorities
                 forKey: @"NSSplitViewHoldingPriorities"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _isVertical = [keyed decodeBoolForKey: @"NSIsVertical"];
        if ([keyed containsValueForKey: @"NSSplitViewDividerStyle"])
            _dividerStyle = (NSSplitViewDividerStyle)
                    [keyed decodeIntegerForKey: @"NSSplitViewDividerStyle"];
        _arrangesAllSubviews =
                [keyed decodeBoolForKey: @"NSArrangesAllSubviews"];
        _holdingPriorities =
                [[keyed decodeObjectForKey: @"NSSplitViewHoldingPriorities"]
                        mutableCopy];
        // The divider thickness in the nib may not be the same as ours
        [self resizeSubviewsWithOldSize: [self bounds].size];
        [self setAutosaveName:
                      [keyed decodeObjectForKey: @"NSSplitViewAutosaveName"]];
    } else {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
    }

    return self;
}

- (id) delegate {
    return _delegate;
}

- (BOOL) isVertical {
    return _isVertical;
}

- (void) _postNoteWillResize {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSSplitViewWillResizeSubviewsNotification
                          object: self];
}

- (void) _postNoteDidResize {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSSplitViewDidResizeSubviewsNotification
                          object: self];
}

- (void) setDelegate: (id) delegate {
    if ([_delegate respondsToSelector: @selector(splitViewDidResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                removeObserver: _delegate
                          name: NSSplitViewDidResizeSubviewsNotification
                        object: self];
    if ([_delegate respondsToSelector: @selector(splitViewWillResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                removeObserver: _delegate
                          name: NSSplitViewWillResizeSubviewsNotification
                        object: self];

    _delegate = delegate;

    if ([_delegate respondsToSelector: @selector(splitViewDidResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                addObserver: _delegate
                   selector: @selector(splitViewDidResizeSubviews:)
                       name: NSSplitViewDidResizeSubviewsNotification
                     object: self];
    if ([_delegate respondsToSelector: @selector(splitViewWillResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                addObserver: _delegate
                   selector: @selector(splitViewWillResizeSubviews:)
                       name: NSSplitViewWillResizeSubviewsNotification
                     object: self];
}

- (void) setVertical: (BOOL) flag {
    if (_isVertical == flag) {
        // Don't do unneccessary work
        return;
    }
    _isVertical = flag;

    // Now get the split axis sorted
    [self adjustSubviews];
}

- (void) dealloc {
    [_autosaveName release];
    [_holdingPriorities release];
    [super dealloc];
}

- (NSColor *) dividerColor {
    return [NSColor gridColor];
}

- (NSString *) autosaveName {
    return _autosaveName;
}

- (void) setAutosaveName: (NSString *) autosaveName {
    if (autosaveName != _autosaveName) {
        [_autosaveName release];
        _autosaveName = [autosaveName copy];
        _autosaveLayoutRestored = NO;
    }

    if (!_autosaveLayoutRestored && [_autosaveName length] > 0 &&
        [_subviews count] >= 2) {
        NSSplitViewRestoreAutosavedLayout(self, _autosaveName);
        _autosaveLayoutRestored = YES;
    }
}

/* Every subview of an NSSplitView is arranged (collapsed subviews stay in the
   hierarchy but hidden), so the arranged views are the subviews. */
- (NSArray *) arrangedSubviews {
    return [NSArray arrayWithArray: [self subviews]];
}

- (void) addArrangedSubview: (NSView *) view {
    if ([view superview] != self) {
        [self addSubview: view];
    }
}

- (void) insertArrangedSubview: (NSView *) view atIndex: (NSInteger) index {
    NSArray *subviews = [self subviews];
    if ([view superview] == self) {
        return;
    }
    if (index < 0 || index >= (NSInteger)[subviews count]) {
        [self addSubview: view];
    } else {
        [self addSubview: view
              positioned: NSWindowBelow
              relativeTo: [subviews objectAtIndex: index]];
        [self adjustSubviews];
    }
}

- (void) removeArrangedSubview: (NSView *) view {
    if ([view superview] == self) {
        [view removeFromSuperview];
        [self adjustSubviews];
    }
}

- (void) setArrangesAllSubviews: (BOOL) flag {
    _arrangesAllSubviews = flag;
}

- (NSLayoutPriority) holdingPriorityForSubviewAtIndex: (NSInteger) subviewIndex
{
    if (subviewIndex >= 0 &&
        subviewIndex < (NSInteger)[_holdingPriorities count]) {
        return [[_holdingPriorities objectAtIndex: subviewIndex] floatValue];
    }
    return 250;
}

- (void) setHoldingPriority: (NSLayoutPriority) priority
         forSubviewAtIndex: (NSInteger) subviewIndex
{
    if (subviewIndex < 0) {
        return;
    }
    if (_holdingPriorities == nil) {
        _holdingPriorities = [[NSMutableArray alloc] init];
    }
    while ((NSInteger)[_holdingPriorities count] <= subviewIndex) {
        [_holdingPriorities addObject: [NSNumber numberWithFloat: 250]];
    }
    [_holdingPriorities replaceObjectAtIndex: subviewIndex
                                  withObject: [NSNumber numberWithFloat: priority]];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isSubviewCollapsed: (NSView *) subview {

    /* From Apple's header comments:
     * Collapsed subviews are hidden but retained by the split view.
     * Collapsing of a subview will not change its bounds, but may set its frame
     * to zero pixels high (in horizontal split views) or zero pixels wide
     * (vertical).
     */
    return [subview isHidden];
}

- (void) setDividerStyle: (NSSplitViewDividerStyle) style {
    _dividerStyle = style;
    [self setNeedsDisplay: YES];
}

- (NSSplitViewDividerStyle) dividerStyle {
    return _dividerStyle;
}

/** adjust all the non-collapsed subviews so that they are equally spaced
 * horizontally within the splitview */
- (void) _adjustSubviewWidths {
    // Set all the subview heights to the bounds height of the split view
    CGFloat height = NSHeight([self bounds]);

    int i, count = [_subviews count], visible = 0;

    CGFloat totalWidthBefore = 0.;

    for (i = 0; i < count; i++) {
        NSView *subview = [_subviews objectAtIndex: i];
        if ([self isSubviewCollapsed: subview] == NO) {
            totalWidthBefore += NSWidth([subview frame]);
            visible++;
        }
    }

    if (visible == 0)
        return;

    // The width available to the subviews
    CGFloat totalWidthAfter =
            [self bounds].size.width - [self dividerThickness] * (visible - 1);

    int shown = visible;
    NSRect frame = [self bounds];
    for (i = 0; i < count; i++) {
        NSView *subview = [_subviews objectAtIndex: i];
        if ([self isSubviewCollapsed: subview] == NO) {
            // (the last view gets what rounding leaves)
            if (--visible == 0)
                frame.size.width = NSMaxX([self bounds]) - frame.origin.x;
            else if (totalWidthBefore > 0)
                frame.size.width = floor(NSWidth([subview frame]) *
                                         totalWidthAfter / totalWidthBefore);
            else
                frame.size.width = floor(totalWidthAfter / shown);
            frame.size.height = height;

            NSSize oldSize = [subview frame].size;

            [subview setFrame: frame];

            frame.origin.x += NSWidth(frame);
            frame.origin.x += [self dividerThickness];
        }
    }
}

- (void) _adjustSubviewHeights {
    // Set all the subview widths to the bounds width of the split view
    CGFloat width = NSWidth([self bounds]);

    int i, count = [_subviews count], visible = 0;

    // We've got to figure out how much the delta is between the old and new
    // heights and multiply all the heights to the new delta to get them to fit
    // (or something like that...) Apple says They resize proportionally
    CGFloat totalHeightBefore = 0.;

    for (i = 0; i < count; i++) {
        NSView *subview = [_subviews objectAtIndex: i];
        if ([self isSubviewCollapsed: subview] == NO) {
            NSRect subviewFrame = [subview frame];
            totalHeightBefore += NSHeight(subviewFrame);
            visible++;
        }
    }

    if (visible == 0)
        return;

    // The height available to the subviews
    CGFloat totalHeightAfter =
            [self bounds].size.height - [self dividerThickness] * (visible - 1);

    int shown = visible;
    NSRect frame = [self bounds];
    for (i = 0; i < count; i++) {
        NSView *subview = [_subviews objectAtIndex: i];
        if ([self isSubviewCollapsed: subview] == NO) {
            // (the last view gets what rounding leaves)
            if (--visible == 0)
                frame.size.height = NSMaxY([self bounds]) - frame.origin.y;
            else if (totalHeightBefore > 0)
                frame.size.height = floor(NSHeight([subview frame]) *
                                         totalHeightAfter / totalHeightBefore);
            else
                frame.size.height = floor(totalHeightAfter / shown);
            frame.size.width = width;

            NSSize oldSize = [subview frame].size;

            [subview setFrame: frame];

            frame.origin.y += NSHeight(frame);
            frame.origin.y += [self dividerThickness];
        }
    }
}

/**
 * Apple says this method sets the frames of the split view's subviews so that
 * they, plus the dividers, fill the split view. The default implementation of
 * this method resizes all of the subviews proportionally so that the ratio of
 * heights (in the horizontal split view case) or widths (in the vertical split
 * view case) doesn't change, even though the absolute sizes of the subviews do
 * change. This message should be sent to split views from which subviews have
 * been added or removed, to reestablish the consistency of subview placement.
 */
- (void) adjustSubviews {

    if ([_subviews count] < 2) {
        return;
    }

    if (!_autosaveLayoutRestored && [_autosaveName length] > 0) {
        NSSplitViewRestoreAutosavedLayout(self, _autosaveName);
        _autosaveLayoutRestored = YES;
    }

    [self _postNoteWillResize];

    if ([self isVertical]) {
        [self _adjustSubviewWidths];
    } else {
        [self _adjustSubviewHeights];
    }
    [self setNeedsDisplay: YES];
    [self _postNoteDidResize];
    [self _autosaveSubviewLayoutIfNecessary];
}

- (CGFloat) dividerThickness {
    if (_dividerStyle == NSSplitViewDividerStyleThick) {
        return 10;
    } else {
        return 5;
    }
}

- (NSImage *) dimpleImage {
    if ([self isVertical])
        return [NSImage imageNamed: @"NSSplitViewVDimple"];
    else
        return [NSImage imageNamed: @"NSSplitViewHDimple"];
}

- (void) drawDividerInRect: (NSRect) rect {

    if (_dividerStyle != NSSplitViewDividerStylePaneSplitter) {
        // Fill in the view - pane splitter means just draw the dimple
        [[NSColor controlColor] setFill];
        NSRectFill(rect);
    }

    NSImage *image = [self dimpleImage];
    NSSize imageSize = [image size];

    NSPoint point = rect.origin;

    if ([self isVertical]) {
        point.x += floor((NSWidth(rect) - imageSize.width) / 2);
        point.y += floor((NSHeight(rect) - imageSize.height) / 2);
    } else {
        point.x += floor((NSWidth(rect) - imageSize.width) / 2);
        point.y += floor((NSHeight(rect) - imageSize.height) / 2);
    }

    [image drawAtPoint: point
              fromRect: NSZeroRect
             operation: NSCompositeSourceOver
              fraction: 1.0];
}

- (void) addSubview: (NSView *) view {
    [super addSubview: view];
    [self adjustSubviews];
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    if (!_autosaveLayoutRestored && [_autosaveName length] > 0 &&
        [_subviews count] >= 2) {
        NSSplitViewRestoreAutosavedLayout(self, _autosaveName);
        _autosaveLayoutRestored = YES;
    }

    NSSize size = [self bounds].size;
    NSPoint origin = [self bounds].origin;
    int i, count = [_subviews count];

    if (size.width < 1)
        size.width = 1;
    if (size.height < 1)
        size.height = 1;
    if (oldSize.width < 1)
        oldSize.width = 1;
    if (oldSize.height < 1)
        oldSize.height = 1;

    if ([_delegate respondsToSelector: @selector(splitView:
                                               resizeSubviewsWithOldSize:)]) {
        [_delegate splitView: self resizeSubviewsWithOldSize: oldSize];
    } else {

        // Apple docs say just call adjustSubviews
        [self adjustSubviews];
    }
    [self _autosaveSubviewLayoutIfNecessary];
}

- (NSRect) dividerRectAtIndex: (unsigned) index {
    NSRect rect = [[_subviews objectAtIndex: index] frame];

    if ([self isVertical]) {
        rect.origin.x = rect.origin.x + rect.size.width;
        rect.size.width = [self dividerThickness];
    } else {
        rect.origin.y = rect.origin.y + rect.size.height;
        rect.size.height = [self dividerThickness];
    }

    return rect;
}

- (void) drawRect: (NSRect) rect {
    int i, count = [_subviews count];

    for (i = 0; i < count - 1; i++) {
        if ([self dividerThickness] > 0)
            [self drawDividerInRect: [self dividerRectAtIndex: i]];
    }
}

- (NSUInteger) dividerIndexAtPoint: (NSPoint) point {
    int i, count = [[self subviews] count];

    for (i = 0; i < count - 1; i++) {
        NSRect rect = [self dividerRectAtIndex: i];

        if (NSMouseInRect(point, rect, [self isFlipped]))
            return i;
    }

    return NSNotFound;
}

static CGFloat constrainTo(CGFloat value, CGFloat min, CGFloat max) {
    if (value < min)
        value = min;
    if (value > max)
        value = max;
    return value;
}

- (void) mouseDown: (NSEvent *) event {

    NSPoint firstPoint = [self convertPoint: [event locationInWindow]
                                   fromView: nil];
    NSUInteger divider = [self dividerIndexAtPoint: firstPoint];

    if (divider == NSNotFound) {
        return;
    }

    NSEventType eventType;

    [self _postNoteWillResize];

    do {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSPoint point;

        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask];
        eventType = [event type];

        point = [self convertPoint: [event locationInWindow] fromView: nil];

        if ([self isVertical]) {
            [self setPosition: point.x ofDividerAtIndex: divider];
        } else {
            [self setPosition: point.y ofDividerAtIndex: divider];
        }

        [pool release];
    } while (eventType != NSLeftMouseUp);

    if ([self dividerThickness] > 0)
        [[self window] invalidateCursorRectsForView: self];

    [self _postNoteDidResize];
}

- (void) resetCursorRects {

    if ([self dividerThickness] <= 0)
        return;

    int i, count = [_subviews count];
    NSCursor *cursor;

    if ([self isVertical])
        cursor = [NSCursor resizeLeftRightCursor];
    else
        cursor = [NSCursor resizeUpDownCursor];

    for (i = 0; i < count - 1; i++) {
        NSRect rect = [self dividerRectAtIndex: i];

        // FIX
        // The cursor is activated one pixel past NSMaxY(rect) if we don't do
        // this, not sure where the problem is.
        rect.origin.y -= 1.;

        [self addCursorRect: rect cursor: cursor];
    }
}

// The room the views on both sides of a divider share. A collapsed view takes
// up none, so its neighbours tell where it would be.
- (void) _getStart: (CGFloat *) start
                       end: (CGFloat *) end
    aroundDividerAtIndex: (int) index
{
    BOOL vertical = [self isVertical];
    CGFloat thickness = [self dividerThickness];
    int i, count = [_subviews count];

    *start = 0;
    for (i = index; i >= 0; i--) {
        NSView *view = [_subviews objectAtIndex: i];
        if ([self isSubviewCollapsed: view])
            continue;
        NSRect frame = [view frame];
        if (i == index)
            *start = vertical ? NSMinX(frame) : NSMinY(frame);
        else
            *start = (vertical ? NSMaxX(frame) : NSMaxY(frame)) + thickness;
        break;
    }

    NSSize size = [self bounds].size;
    *end = vertical ? size.width : size.height;
    for (i = index + 1; i < count; i++) {
        NSView *view = [_subviews objectAtIndex: i];
        if ([self isSubviewCollapsed: view])
            continue;
        NSRect frame = [view frame];
        if (i == index + 1)
            *end = vertical ? NSMaxX(frame) : NSMaxY(frame);
        else
            *end = (vertical ? NSMinX(frame) : NSMinY(frame)) - thickness;
        break;
    }
}

// How far a divider can go, whatever limits the delegate sets.
- (CGFloat) minPossiblePositionOfDividerAtIndex: (int) index {
    NSAssert(index >= 0 && index < (int) [_subviews count] - 1,
             @"divider index out of range");

    CGFloat start, end;
    [self _getStart: &start end: &end aroundDividerAtIndex: index];
    return start;
}

- (CGFloat) maxPossiblePositionOfDividerAtIndex: (int) index {
    NSAssert(index >= 0 && index < (int) [_subviews count] - 1,
             @"divider index out of range");

    CGFloat start, end;
    [self _getStart: &start end: &end aroundDividerAtIndex: index];
    return MAX(end - [self dividerThickness], start);
}

/** adjusts the subviews on either side of the divider while
 * honoring the constraints imposed by the delegate (if any)
 */
- (void) setPosition: (CGFloat) position ofDividerAtIndex: (int) index {
    NSAssert(index >= 0 && index < (int) [_subviews count] - 1,
             @"divider index out of range");

    NSView *subview0 = [_subviews objectAtIndex: index];
    NSView *subview1 = [_subviews objectAtIndex: index + 1];
    BOOL collapsed0 = [self isSubviewCollapsed: subview0];
    BOOL collapsed1 = [self isSubviewCollapsed: subview1];
    CGFloat thickness = [self dividerThickness];
    CGFloat start, end;

    [self _getStart: &start end: &end aroundDividerAtIndex: index];

    CGFloat lowest = start;
    CGFloat highest = MAX(end - thickness, start);
    CGFloat minPosition = lowest;
    CGFloat maxPosition = highest;

    // Check in with the delegate and see if it wants to tweak the min and max
    BOOL constrainsMin = [_delegate respondsToSelector: @selector
                                    (splitView:
                                            constrainMinCoordinate:ofSubviewAt:)];
    BOOL constrainsMax = [_delegate respondsToSelector: @selector
                                    (splitView:
                                            constrainMaxCoordinate:ofSubviewAt:)];

    if (constrainsMin || constrainsMax) {
        // Use the modern API
        if (constrainsMin)
            minPosition = [_delegate splitView: self
                        constrainMinCoordinate: minPosition
                                   ofSubviewAt: index];
        if (constrainsMax)
            maxPosition = [_delegate splitView: self
                        constrainMaxCoordinate: maxPosition
                                   ofSubviewAt: index];
    } else if ([_delegate respondsToSelector: @selector
                          (splitView:
                                  constrainMinCoordinate:maxCoordinate
                                                        :ofSubviewAt:)]) {
        // Use the deprecated API

        [_delegate splitView: self
                constrainMinCoordinate: &minPosition
                         maxCoordinate: &maxPosition
                           ofSubviewAt: index];
    }

    // And if it wants to constrain the divider position
    if ([_delegate respondsToSelector: @selector(splitView:
                                              constrainSplitPosition:
                                                         ofSubviewAt:)]) {
        position = [_delegate splitView: self
                 constrainSplitPosition: position
                            ofSubviewAt: index];
    }

    // A view collapses when the divider is dragged past the middle of the room
    // it needs, and comes back when the divider leaves that part.
    BOOL canCollapse = [_delegate
            respondsToSelector: @selector(splitView:canCollapseSubview:)];
    BOOL inRoom0 = minPosition > lowest &&
                   position < (lowest + minPosition) / 2;
    BOOL inRoom1 = maxPosition < highest &&
                   position > (highest + maxPosition) / 2;
    BOOL collapse0, collapse1;

    if (collapsed0)
        collapse0 = inRoom0 || position <= lowest;
    else
        collapse0 = inRoom0 && canCollapse &&
                    [_delegate splitView: self canCollapseSubview: subview0];
    if (collapsed1)
        collapse1 = inRoom1 || position >= highest;
    else
        collapse1 = inRoom1 && canCollapse && !collapse0 &&
                    [_delegate splitView: self canCollapseSubview: subview1];

    position = floor(MAX(MIN(position, MIN(maxPosition, highest)),
                         MAX(minPosition, lowest)));

    [self _postNoteWillResize];

    if (collapse0 != collapsed0)
        [subview0 setHidden: collapse0];
    if (collapse1 != collapsed1)
        [subview1 setHidden: collapse1];

    NSRect frame0 = [self bounds];
    NSRect frame1 = frame0;
    CGFloat end0 = collapse1 ? end : position;
    CGFloat start1 = collapse0 ? start : position + thickness;

    if ([self isVertical]) {
        frame0.origin.x = start;
        frame0.size.width = MAX(end0 - start, 0);
        frame1.origin.x = start1;
        frame1.size.width = MAX(end - start1, 0);
    } else {
        frame0.origin.y = start;
        frame0.size.height = MAX(end0 - start, 0);
        frame1.origin.y = start1;
        frame1.size.height = MAX(end - start1, 0);
    }

    if (!collapse0) {
        [subview0 setFrame: frame0];
        // Tell the view to redisplay otherwise there are drawing artifacts
        [subview0 setNeedsDisplay: YES];
    }
    if (!collapse1) {
        [subview1 setFrame: frame1];
        [subview1 setNeedsDisplay: YES];
    }

    [self setNeedsDisplay: YES];
    [self _postNoteDidResize];
    [self _autosaveSubviewLayoutIfNecessary];
}

- (void) _autosaveSubviewLayoutIfNecessary {
    if ([_autosaveName length] == 0 || [_subviews count] < 2)
        return;

    if (!_autosaveLayoutRestored) {
        NSSplitViewRestoreAutosavedLayout(self, _autosaveName);
        _autosaveLayoutRestored = YES;
    }

    CGFloat total = 0;
    for (NSView *subview in _subviews) {
        if (![self isSubviewCollapsed: subview]) {
            CGFloat extent = [self isVertical] ? NSWidth([subview frame])
                                               : NSHeight([subview frame]);
            if (extent > 0)
                total += extent;
        }
    }
    if (total <= 0)
        return;

    NSMutableArray *fractions = [NSMutableArray arrayWithCapacity:
                                               [_subviews count]];
    for (NSView *subview in _subviews) {
        CGFloat extent = 0;
        if (![self isSubviewCollapsed: subview])
            extent = [self isVertical] ? NSWidth([subview frame])
                                      : NSHeight([subview frame]);
        double fraction = extent > 0 ? extent / total : 0;
        [fractions addObject: [NSNumber numberWithDouble: fraction]];
    }

    NSString *key = [NSString stringWithFormat:
                              @"NSSplitView Subview Frames %@", _autosaveName];
    [[NSUserDefaults standardUserDefaults] setObject: fractions forKey: key];
}

- (BOOL) isOpaque {
    if (_dividerStyle == NSSplitViewDividerStylePaneSplitter)
        return NO;

    BOOL hasVisibleSubview = NO;
    for (NSView *subview in _subviews) {
        if ([self isSubviewCollapsed: subview])
            continue;
        hasVisibleSubview = YES;
        if (![subview isOpaque])
            return NO;
    }
    return hasVisibleSubview;
}

@end
