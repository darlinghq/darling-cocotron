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

#import <AppKit/NSClipView.h>
#import <QuartzCore/CALayer.h>
#import <math.h>
#import "NSCoder+AppKit.h"
#import <AppKit/NSColor.h>
#import <AppKit/NSColor_dynamic.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSScroller.h>
#import <Foundation/NSKeyedArchiver.h>

@interface NSView (NSClipViewInvalidRects)
- (BOOL) _hasOnlyPartialInvalidRects;
- (void) _clipInvalidRectsToRect: (NSRect) clipRect;
@end

@interface NSScrollView (NSClipViewFloatingSync)
- (void) _updateFloatingSubviewContainers;
@end

@interface NSObject (NSClipViewTableRows)
- (void) _layoutViewsOfVisibleRows;
@end

@implementation NSClipView

// QUIRK: -_isAnimatingScroll is sent by Xcode to its clip views but is in no public header. The name is from
// runtime observation and the meaning is inferred: a scroll animation is running. Darling scrolls without
// animating a clip view, so NO. Test: tests/appkit-scroller-clipview-private-state.m
- (BOOL) _isAnimatingScroll {
    return NO;
}

// QUIRK: -_setCanAnimateScrolls: is sent by Xcode to its clip views but is in no public header. The name is
// from runtime observation and the meaning is inferred: whether scrolls may animate. Darling scrolls a clip
// view without animating, so there is no state for the flag to change and -_isAnimatingScroll stays NO.
// Test: tests/appkit-scroller-clipview-private-state.m
- (void) _setCanAnimateScrolls: (BOOL) value {
}

// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    [coder encodeInt: NS_EXTRA(NSClipView, self)->_drawsBackground ? 0x04 : 0 forKey: @"NScvFlags"];
    [coder encodeObject: _backgroundColor forKey: @"NSBGColor"];
    [coder encodeObject: _docView forKey: @"NSDocView"];
    [coder encodeBool: NS_EXTRA(NSClipView, self)->_automaticallyAdjustsContentInsets
               forKey: @"NSAutomaticallyAdjustsContentInsets"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];
    [self setClipsToBounds: YES];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NScvFlags"];

        NS_EXTRA(NSClipView, self)->_drawsBackground = (flags & 0x04) ? YES : NO;
        _backgroundColor = [[keyed decodeObjectForKey: @"NSBGColor"] retain];
        _docView = [[keyed decodeObjectForKey: @"NSDocView"] retain];
        NS_EXTRA(NSClipView, self)->_automaticallyAdjustsContentInsets =
                [keyed containsValueForKey: @"NSAutomaticallyAdjustsContentInsets"]
                        ? [keyed decodeBoolForKey: @"NSAutomaticallyAdjustsContentInsets"]
                        : YES;

        if (_docView != nil)
            [[NSNotificationCenter defaultCenter]
                    addObserver: self
                       selector: @selector(viewFrameChanged:)
                           name: NSViewFrameDidChangeNotification
                         object: _docView];
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(viewBoundsChanged:)
                       name: NSViewBoundsDidChangeNotification
                     object: _docView];
    } else {
        // Layouts per class version as recorded from Mac archives, with the same grouping
        // of the decode calls. From version 17 the document view, background colour and
        // document cursor come first (as one object, then a group of two from 41, as
        // three objects before), then bytes: one of unknown meaning, one that is set when
        // the view does not copy on scroll and, from 18, one that is set when the view
        // draws its background (always drawn at 17). Versions 4 to 16 have a group of
        // document view, background colour, a short and the cursor; versions 0 to 3 are
        // read and kept only in their sequence (their values are not interpreted).
        NSInteger version = [coder versionForClassName: @"NSClipView"];
        id docView = nil, background = nil, cursor = nil;
        char unknownByte = 0, noCopy = 0, drawsBackground = 1;

        [self setAutoresizesSubviews: YES];

        if (version >= 41) {
            docView = [[coder decodeObject] retain];
            [coder decodeValuesOfObjCTypes: "@@ccc", &background, &cursor, &unknownByte, &noCopy, &drawsBackground];
        } else if (version >= 17) {
            docView = [[coder decodeObject] retain];
            background = [[coder decodeObject] retain];
            cursor = [[coder decodeObject] retain];
            [coder decodeValuesOfObjCTypes: "c", &unknownByte];
            [coder decodeValuesOfObjCTypes: "c", &noCopy];
            if (version >= 18) {
                [coder decodeValuesOfObjCTypes: "c", &drawsBackground];
            }
        } else if (version >= 4) {
            short unknownShort = 0;
            [coder decodeValuesOfObjCTypes: "@@s@", &docView, &background, &unknownShort, &cursor];
        } else {
            // Values of unknown meaning.
            float unknownFloat = 0;
            short unknownShort = 0;
            char unknownChar = 0;
            id unknownObject = nil;
            if (version == 0) {
                [coder decodeValuesOfObjCTypes: "fc", &unknownFloat, &unknownChar];
            } else {
                [coder decodeValuesOfObjCTypes: "@fs", &unknownObject, &unknownFloat, &unknownShort];
                [unknownObject release];
                if (version >= 2) {
                    [coder decodeNXColor];
                }
                if (version >= 3) {
                    unknownObject = nil;
                    [coder decodeValuesOfObjCTypes: "@", &unknownObject];
                    [unknownObject release];
                }
            }
        }

        if ([background isKindOfClass: [NSColor class]]) {
            _backgroundColor = background;
        } else {
            [background release];
            _backgroundColor = [[NSColor controlBackgroundColor] retain];
        }
        if ([cursor isKindOfClass: [NSCursor class]]) {
            _documentCursor = cursor;
        } else {
            [cursor release];
        }
        NS_EXTRA(NSClipView, self)->_copiesOnScroll = noCopy ? NO : YES;
        NS_EXTRA(NSClipView, self)->_drawsBackground = drawsBackground ? YES : NO;

        // The document view is already a subview from NSView decoding.
        if ([docView isKindOfClass: [NSView class]]) {
            _docView = docView;
            [[NSNotificationCenter defaultCenter] addObserver: self
                                                     selector: @selector(viewFrameChanged:)
                                                         name: NSViewFrameDidChangeNotification
                                                       object: _docView];
            [[NSNotificationCenter defaultCenter] addObserver: self
                                                     selector: @selector(viewBoundsChanged:)
                                                         name: NSViewBoundsDidChangeNotification
                                                       object: _docView];
        } else {
            [docView release];
        }
    }
    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    // A clip view's layer clips its sublayers: the document is drawn by layers too, when the views are layer-backed.
    [self setClipsToBounds: YES];
    _backgroundColor = [[NSColor controlBackgroundColor] retain];
    NS_EXTRA(NSClipView, self)->_copiesOnScroll = YES;
    NS_EXTRA(NSClipView, self)->_drawsBackground = YES;
    NS_EXTRA(NSClipView, self)->_automaticallyAdjustsContentInsets = YES;
    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_backgroundColor release];
    [_documentCursor release];
    [_docView release];
    NS_EXTRA_FREE(NSClipView, self);
    [super dealloc];
}

- (BOOL) drawsBackground {
    return NS_EXTRA(NSClipView, self)->_drawsBackground;
}

// Applied by the scroll view, -[NSScrollView _updateAutomaticContentInsets].
- (BOOL) automaticallyAdjustsContentInsets {
    return NS_EXTRA(NSClipView, self)->_automaticallyAdjustsContentInsets;
}

- (void) setAutomaticallyAdjustsContentInsets: (BOOL) value {
    NS_EXTRA(NSClipView, self)->_automaticallyAdjustsContentInsets = value;
}

- (NSEdgeInsets) contentInsets {
    return NS_EXTRA(NSClipView, self)->_contentInsets;
}

- (void) setContentInsets: (NSEdgeInsets) insets {
    if (!isfinite(insets.top) || !isfinite(insets.left) ||
        !isfinite(insets.bottom) || !isfinite(insets.right))
        return;
    NS_EXTRA(NSClipView, self)->_contentInsets = insets;
    NSView *superview = [self superview];
    if ([superview isKindOfClass: [NSScrollView class]] &&
        [(NSScrollView *) superview contentView] == self)
        [(NSScrollView *) superview _updateFloatingSubviewContainers];
}

- (BOOL) copiesOnScroll {
    return NS_EXTRA(NSClipView, self)->_copiesOnScroll;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (NSCursor *) documentCursor {
    return _documentCursor;
}

- (id) documentView {
    return _docView;
}

- (void) setDrawsBackground: (BOOL) value {
    NS_EXTRA(NSClipView, self)->_drawsBackground = value;
    [self setNeedsDisplay: YES];
}

- (void) setCopiesOnScroll: (BOOL) value {
    NS_EXTRA(NSClipView, self)->_copiesOnScroll = value;
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color copy];
    [_backgroundColor release];
    _backgroundColor = color;
    [self setNeedsDisplay: YES];
}

- (void) setDocumentCursor: (NSCursor *) value {
    if (_documentCursor == value)
        return;

    value = [value retain];
    [_documentCursor release];
    _documentCursor = value;
    [[self window] invalidateCursorRectsForView: self];
}

- (void) resetCursorRects {
    [super resetCursorRects];
    if (_documentCursor != nil && !NSIsEmptyRect([self bounds]))
        [self addCursorRect: [self bounds] cursor: _documentCursor];
}

- (void) setDocumentView: (NSView *) view {
    if (_docView != nil) {
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSViewFrameDidChangeNotification
                        object: _docView];
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSViewBoundsDidChangeNotification
                        object: _docView];
    }

    [_docView removeFromSuperview];

    view = [view retain];
    [_docView release];
    _docView = view;

    [self addSubview: view];

    if (_docView != nil) {
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(viewFrameChanged:)
                       name: NSViewFrameDidChangeNotification
                     object: _docView];
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(viewBoundsChanged:)
                       name: NSViewBoundsDidChangeNotification
                     object: _docView];
    }
}

// The document view's frame, with a side that is shorter than the clip view's bounds made as long as
// that side; a scroll view measures its knobs against this and the clip view's bounds.
- (NSRect) documentRect {
    // GUESS: with no document view there is no frame to adjust, so the rectangle is empty.
    if (_docView == nil)
        return NSZeroRect;

    NSRect result = [_docView frame];
    NSSize size = [self bounds].size;

    result.size.width = MAX(result.size.width, size.width);
    result.size.height = MAX(result.size.height, size.height);
    return result;
}

- (NSRect) documentVisibleRect {
    return [self convertRect: [self bounds] toView: _docView];
}

// One axis of -constrainScrollPoint:. The content insets extend the document on both sides: the
// clip view scrolls until the document's edge is the inset away from its own, so with a leading
// inset the bounds origin goes below the document's.
// Test: tests/appkit-clipview-content-insets-scroll-range.m
static CGFloat constrainedScrollOrigin(CGFloat origin, CGFloat length, CGFloat documentMin, CGFloat documentMax,
                                       CGFloat insetBefore, CGFloat insetAfter) {
    CGFloat lowest = documentMin - insetBefore;
    CGFloat highest = documentMax + insetAfter - length;

    if (highest < lowest || origin < lowest)
        return lowest;
    return MIN(origin, highest);
}

- (NSPoint) constrainScrollPoint: (NSPoint) point {
    NSRect bounds = [self bounds];
    NSRect docFrame = [[self documentView] frame];
    NSEdgeInsets insets = NS_EXTRA(NSClipView, self)->_contentInsets;
    BOOL flipped = [self isFlipped];

    point.x = constrainedScrollOrigin(point.x, bounds.size.width, NSMinX(docFrame), NSMaxX(docFrame), insets.left,
                                      insets.right);
    point.y = constrainedScrollOrigin(point.y, bounds.size.height, NSMinY(docFrame), NSMaxY(docFrame),
                                      flipped ? insets.top : insets.bottom, flipped ? insets.bottom : insets.top);
    return point;
}

- (NSRect) constrainBoundsRect: (NSRect) proposedBounds {
    proposedBounds.origin = [self constrainScrollPoint: proposedBounds.origin];
    return proposedBounds;
}

- (NSPoint) _scrollPoint {
    return [self bounds].origin;
}

static void _syncScrollView(NSClipView *self) {
    NSScrollView *sv = [[self superview] isKindOfClass: [NSScrollView class]]
            ? (NSScrollView *) [self superview]
            : nil;
    BOOL vHiddenBefore = sv != nil ? [[sv verticalScroller] isHidden] : NO;
    BOOL hHiddenBefore = sv != nil ? [[sv horizontalScroller] isHidden] : NO;

    [self scrollToPoint: [self _scrollPoint]];

    if (sv == nil)
        return;

    [sv reflectScrolledClipView: self];
    // Tiling resizes the clip view, which comes back here, and a document that follows the size of the clip view
    // can show and hide the scrollers for ever. So only the outermost call tiles, and a few times at most.
    if (![sv autohidesScrollers] || NS_EXTRA(NSClipView, self)->_syncingScrollView)
        return;
    NS_EXTRA(NSClipView, self)->_syncingScrollView = YES;
    for (int i = 0; i < 4 &&
                    ([[sv verticalScroller] isHidden] != vHiddenBefore ||
                     [[sv horizontalScroller] isHidden] != hHiddenBefore); i++) {
        vHiddenBefore = [[sv verticalScroller] isHidden];
        hHiddenBefore = [[sv horizontalScroller] isHidden];
        [sv tile];
    }
    NS_EXTRA(NSClipView, self)->_syncingScrollView = NO;
}

- (void) viewBoundsChanged: (NSNotification *) note {
    _syncScrollView(self);
}

- (void) viewFrameChanged: (NSNotification *) note {
    _syncScrollView(self);

    // if the docview doesn't completely fill the clip view, we need a redraw
    // because some of our content has been revealed
    NSRect visibleRect = [self visibleRect];
    NSRect frame = [_docView frame];
    if (NSContainsRect(frame, visibleRect) == NO) {
        [self setNeedsDisplay: YES];
    }
}

static BOOL hasOverlappingSiblingAbove(NSView *view) {
    NSRect visible = [view visibleRect];
    for (NSView *v = view; [v superview] != nil; v = [v superview]) {
        NSView *superview = [v superview];
        NSArray *siblings = [superview subviews];
        NSUInteger idx = [siblings indexOfObjectIdenticalTo: v];
        if (idx == NSNotFound)
            continue;
        NSRect rectInSuper = [view convertRect: visible toView: superview];
        for (NSUInteger i = idx + 1; i < [siblings count]; i++) {
            NSView *sib = [siblings objectAtIndex: i];
            if (![sib isHidden] && NSIntersectsRect(rectInSuper, [sib frame]))
                return YES;
        }
    }
    return NO;
}

- (BOOL) isOpaque {
    if (!NS_EXTRA(NSClipView, self)->_drawsBackground || _backgroundColor == nil)
        return NO;
    NSColor *resolved = [(id)_backgroundColor _resolvedColor];
    return resolved != nil && [resolved type] != NSColorTypePattern &&
           [resolved alphaComponent] >= 1.;
}

- (BOOL) isFlipped {
    return [_docView isFlipped];
}

- (void) drawRect: (NSRect) rect {
    if ([_docView isOpaque]) {
        NSRect frame = [_docView frame];

        // if the docview completely fills the drawing rect, don't draw the
        // background
        if (NSContainsRect(frame, rect))
            return;
    }

    if ([self drawsBackground] && _backgroundColor != nil) {
        [_backgroundColor setFill];
        NSRectFillUsingOperation(rect, NSCompositeSourceOver);
    }
}

- (BOOL) autoscroll: (NSEvent *) event {
    NSRect bounds = [self bounds];
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    int deltax = 0, deltay = 0;
    NSView *superview = [self superview];

    if (NSMouseInRect(point, bounds, [self isFlipped]))
        return NO;

    if (![superview isKindOfClass: [NSScrollView class]] ||
        [(NSScrollView *) [self superview] hasVerticalScroller]) {
        if (point.y < NSMinY(bounds))
            deltay = NSMinY(bounds) - point.y;
        else if (point.y > NSMaxY(bounds))
            deltay = NSMaxY(bounds) - point.y;
        if (deltay < -bounds.size.height)
            deltay = -bounds.size.height;
        if (deltay > bounds.size.height)
            deltay = bounds.size.height;
    }
    if (![superview isKindOfClass: [NSScrollView class]] ||
        [(NSScrollView *) [self superview] hasHorizontalScroller]) {
        if (point.x < NSMinX(bounds))
            deltax = NSMinX(bounds) - point.x;
        else if (point.x > NSMaxX(bounds))
            deltax = NSMaxX(bounds) - point.x;
        if (deltax < -bounds.size.width)
            deltax = -bounds.size.width;
        if (deltax > bounds.size.width)
            deltax = bounds.size.width;
    }

    // "Returns YES if any scrolling is performed; otherwise returns NO." -
    // AppKit documentation
    if (deltax != 0.f || deltay != 0.f) {
        bounds.origin.y -= deltay;
        bounds.origin.x -= deltax;
        [self scrollToPoint: bounds.origin];
        // Return YES only if some scrolling really happened
        return NSEqualPoints(bounds.origin, _bounds.origin) == NO;
    } else {
        return NO;
    }
}

// A scroll marks only the clip view, so a view-based table it shows gets no -viewWillDraw of its own for the rows
// that came into view.
- (void) viewWillDraw {
    if ([_docView respondsToSelector: @selector(_layoutViewsOfVisibleRows)])
        [(id) _docView _layoutViewsOfVisibleRows];
    [super viewWillDraw];
}

- (void) scrollToPoint: (NSPoint) point {
    point = [self constrainScrollPoint: point];
    // Not need for more work and a full redislay if we don't really scroll
    if (!NSEqualPoints(point, _bounds.origin)) {
        NSRect oldBounds = _bounds;
        NSRect oldVisible = [self visibleRect];
        CGFloat dx = oldBounds.origin.x - point.x;
        CGFloat dy = oldBounds.origin.y - point.y;
        NSRect newBounds = NSMakeRect(point.x, point.y, oldBounds.size.width, oldBounds.size.height);
        NSRect newVisible = NSMakeRect(oldVisible.origin.x - dx, oldVisible.origin.y - dy,
                                       oldVisible.size.width, oldVisible.size.height);
        NSRect overlap = NSIntersectionRect(oldVisible, newVisible);
        BOOL didCopy = NO;

        BOOL canReusePartial = ![self needsDisplay] || ([self isOpaque] && [self _hasOnlyPartialInvalidRects]);
        if (NS_EXTRA(NSClipView, self)->_copiesOnScroll &&
            _layer == nil &&
            !NSIsEmptyRect(overlap) &&
            canReusePartial &&
            dx == floor(dx) && dy == floor(dy) &&
            NSEqualSizes(oldBounds.size, _frame.size) &&
            ([self isOpaque] || ([[self documentView] isOpaque] && NSContainsRect([_docView frame], overlap))) &&
            !hasOverlappingSiblingAbove(self) &&
            [self canDraw]) {
            [self scrollRect: overlap by: NSMakeSize(dx, dy)];
            didCopy = YES;
        }

        [self setBoundsOrigin: point];

        if (didCopy) {
            if ([self needsDisplay])
                [self _clipInvalidRectsToRect: newVisible];
            if (point.y > oldBounds.origin.y) {
                NSRect strip = NSMakeRect(newVisible.origin.x, NSMaxY(oldVisible),
                                          newVisible.size.width, point.y - oldBounds.origin.y);
                [self setNeedsDisplayInRect: NSIntersectionRect(strip, newVisible)];
            } else if (point.y < oldBounds.origin.y) {
                NSRect strip = NSMakeRect(newVisible.origin.x, newVisible.origin.y,
                                          newVisible.size.width, oldBounds.origin.y - point.y);
                [self setNeedsDisplayInRect: NSIntersectionRect(strip, newVisible)];
            }
            if (point.x > oldBounds.origin.x) {
                NSRect strip = NSMakeRect(NSMaxX(oldVisible), newVisible.origin.y,
                                          point.x - oldBounds.origin.x, newVisible.size.height);
                [self setNeedsDisplayInRect: NSIntersectionRect(strip, newVisible)];
            } else if (point.x < oldBounds.origin.x) {
                NSRect strip = NSMakeRect(newVisible.origin.x, newVisible.origin.y,
                                          oldBounds.origin.x - point.x, newVisible.size.height);
                [self setNeedsDisplayInRect: NSIntersectionRect(strip, newVisible)];
            }
        } else {
            [self setNeedsDisplay: YES];
        }

        if ([[self superview] isKindOfClass: [NSScrollView class]])
            [[self superview] reflectScrolledClipView: self];
    }
}

@end
