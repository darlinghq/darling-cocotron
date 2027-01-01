/* Copyright (c) 2009 Christopher J. W. Lloyd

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
#import "NSToolbarItemView.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGradient.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbar-Private.h>
#import <AppKit/NSToolbarItem.h>
#import <AppKit/NSWindow.h>
#import "NSViewLayoutInternal.h"
#import "../NSWindowFullSizeContent.h"

@interface NSToolbarItem (private)
- (void) drawInRect: (NSRect) bounds highlighted: (BOOL) highlighted;
- (NSSize) _labelSize;
- (BOOL) _hasNoLabelToShow;
- (BOOL) _sizeFollowsView;
- (NSSize) _viewSize;
- (NSView *) _contentView;
@end

@interface NSToolbar (private)
- (void) didSelectToolbarItem: (NSString *) identifier;
- (void) _itemViewIntrinsicSizeDidChange: (NSToolbarItem *) item;
@end

static NSString *const NSToolbarItemViewSubviewConstraintIdentifier = @"NSToolbarItemView-subview";

@implementation NSToolbarItemView

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    [self setAutoresizesSubviews: NO];
    _toolbarItem = nil;
    return self;
}

- (void) dealloc {
    _toolbarItem = nil;
    [super dealloc];
}

- (BOOL) _removeSubviewConstraints {
    NSArray *existing = [self constraints];
    NSMutableArray *toRemove = nil;
    for (NSLayoutConstraint *c in existing) {
        if ([[c identifier] isEqualToString: NSToolbarItemViewSubviewConstraintIdentifier]) {
            if (toRemove == nil)
                toRemove = [NSMutableArray array];
            [toRemove addObject: c];
        }
    }
    if (toRemove == nil)
        return NO;
    [self removeConstraints: toRemove];
    return YES;
}

- (void) setToolbarItem: (NSToolbarItem *) item {
    if (item == nil)
        [self _removeSubviewConstraints];
    _toolbarItem = item;
}

- (void) setSubview: (NSView *) view {
    [self _removeSubviewConstraints];
    while ([[self subviews] count])
        [[[self subviews] lastObject] removeFromSuperview];

    if (view != nil) {
        [self addSubview: view];
        [self _layoutSubview];
    }
}

- (NSRect) availableRectForSubview {
    NSRect rect = [self bounds];
    CGFloat labelHeight = [_toolbarItem _labelSize].height;

    // The label is drawn at the bottom, 4 points below the view (see -[NSToolbarItem drawInRect:]);
    // without a label (none to show, or icon-only mode) the view has the whole height.
    if (labelHeight > 0 && ![_toolbarItem _hasNoLabelToShow]) {
        rect.size.height -= labelHeight + 4;
        rect.origin.y += labelHeight + 4;
    }
    return rect;
}

static CGFloat clampToolbarDimension(CGFloat value, CGFloat minDim, CGFloat maxDim, CGFloat available) {
    if (maxDim > 0 && value > maxDim)
        value = maxDim;
    if (minDim > 0 && value < minDim)
        value = minDim;
    return MAX((CGFloat) 0.0, MIN(value, available));
}

// Size of an item whose size follows its view: the minimum size, widened up to the maximum
// (a view that can expand, see -[NSToolbarItem maxSize]) as far as the available width allows.
static NSSize followViewSize(NSToolbarItem *item, NSRect availableRect) {
    NSSize minSize = [item minSize];
    NSSize maxSize = [item maxSize];
    NSSize size = minSize;
    if (maxSize.width > minSize.width) {
        size.width = clampToolbarDimension(NSWidth(availableRect),
                                           minSize.width, maxSize.width, NSWidth(availableRect));
    }
    return size;
}

- (NSRect) _targetRectForSubview: (NSView *) view {
    NSRect availableRect = [self availableRectForSubview];
    NSRect viewRect = [view frame];

    // An item that has no sizes of its own makes its view the size it asks for;
    // explicit-size items resize flexible subviews directly from availableRect
    // (clamped to min/max) rather than letting superview autoresizing compound.
    if ([_toolbarItem _sizeFollowsView]) {
        viewRect.size = followViewSize(_toolbarItem, availableRect);
    } else {
        NSSize minSize = [_toolbarItem minSize];
        NSSize maxSize = [_toolbarItem maxSize];
        NSUInteger mask = [view autoresizingMask];

        // An item whose sizes allow a range of widths is flexible: its view fills the item (between the
        // sizes) whatever its autoresizing mask says.
        if ((mask & NSViewWidthSizable) || maxSize.width > minSize.width) {
            viewRect.size.width = clampToolbarDimension(NSWidth(availableRect),
                                                        minSize.width, maxSize.width, NSWidth(availableRect));
        }
        if (mask & NSViewHeightSizable) {
            CGFloat height = NSHeight(availableRect);
            // The unused label room centres the view; it does not stretch it.
            if ([_toolbarItem _hasNoLabelToShow] && [_toolbarItem _labelSize].height > 0)
                height -= [_toolbarItem _labelSize].height + 4;
            viewRect.size.height = clampToolbarDimension(height,
                                                         minSize.height, maxSize.height, NSHeight(availableRect));
        }
    }

    // Center the subview within the available bounds, both ways, so that views of
    // different heights line up on the middle of the toolbar and none sticks out of it.
    viewRect.origin.x = NSMinX(availableRect) +
                        (NSWidth(availableRect) - NSWidth(viewRect)) / 2.f;
    viewRect.origin.y = NSMinY(availableRect) +
                        floor((NSHeight(availableRect) - NSHeight(viewRect)) / 2);
    return viewRect;
}

// Target size for an Auto Layout (tamic == NO) custom view, derived from followViewSize() or
// availableRect clamped to the item's min/max sizes rather than [view frame] or autoresizingMask.
// For height on explicit-size items, start from the view's preferred height when available so
// views with a natural height are not stretched to full toolbar height when maxSize.height is
// unbounded or taller than the view.
- (NSSize) _autoLayoutTargetSizeForAvailableRect: (NSRect) availableRect {
    if ([_toolbarItem _sizeFollowsView])
        return followViewSize(_toolbarItem, availableRect);
    NSSize minSize = [_toolbarItem minSize];
    NSSize maxSize = [_toolbarItem maxSize];
    CGFloat targetW = clampToolbarDimension(NSWidth(availableRect),
                                            minSize.width, maxSize.width, NSWidth(availableRect));
    CGFloat preferredH = [_toolbarItem _viewSize].height;
    CGFloat baseH = preferredH > 0 ? preferredH : NSHeight(availableRect);
    CGFloat targetH = clampToolbarDimension(baseH,
                                            minSize.height, maxSize.height, NSHeight(availableRect));
    return NSMakeSize(targetW, targetH);
}

// Constraints positioning a custom toolbar item view that uses Auto Layout
// (translatesAutoresizingMaskIntoConstraints == NO) inside NSToolbarItemView:
// centered in availableRectForSubview, with optional target size at priority 997
// (matching macOS 26.1 NSToolbarItemViewer behavior, Mac probe X43b) so required
// size constraints on the view win without conflict while flexible views stay
// centered inside the item rather than floating to an unconstrained origin.
// Test: tests/appkit-toolbar-item-autolayout.m
- (void) _syncSubviewConstraints {
    NSView *view = [_toolbarItem _contentView];
    if (view == nil || [view superview] != self || [view translatesAutoresizingMaskIntoConstraints]) {
        BOOL removed = [self _removeSubviewConstraints];
        if (removed && view != nil && [view superview] == self &&
            [view translatesAutoresizingMaskIntoConstraints] && !NSIsEmptyRect([self bounds]))
            [view setFrame: [self _targetRectForSubview: view]];
        return;
    }

    NSRect bounds = [self bounds];
    NSRect availableRect = NSIsEmptyRect(bounds) ? NSZeroRect : [self availableRectForSubview];
    BOOL empty = availableRect.size.width <= 0 || availableRect.size.height <= 0;
    NSSize targetSize = empty ? NSZeroSize : [self _autoLayoutTargetSizeForAvailableRect: availableRect];
    CGFloat cxConst = empty ? 0 : (NSMidX(availableRect) - NSMidX(bounds));
    CGFloat cyConst = empty ? 0
                            : ([self isFlipped] ? (NSMidY(availableRect) - NSMidY(bounds))
                                                : (NSMidY(bounds) - NSMidY(availableRect)));
    BOOL wantW = !empty && targetSize.width > 0;
    BOOL wantH = !empty && targetSize.height > 0;

    NSLayoutConstraint *existingCX = nil, *existingCY = nil, *existingW = nil, *existingH = nil;
    NSUInteger ownCount = 0;
    for (NSLayoutConstraint *c in [self constraints]) {
        if (![[c identifier] isEqualToString: NSToolbarItemViewSubviewConstraintIdentifier])
            continue;
        ownCount++;
        if ([c firstItem] != view)
            continue;
        if ([c firstAttribute] == NSLayoutAttributeCenterX && [c secondItem] == self)
            existingCX = c;
        else if ([c firstAttribute] == NSLayoutAttributeCenterY && [c secondItem] == self)
            existingCY = c;
        else if ([c firstAttribute] == NSLayoutAttributeWidth && [c secondItem] == nil)
            existingW = c;
        else if ([c firstAttribute] == NSLayoutAttributeHeight && [c secondItem] == nil)
            existingH = c;
    }

    NSUInteger expectedCount = 2 + (wantW ? 1 : 0) + (wantH ? 1 : 0);
    if (ownCount == expectedCount && existingCX != nil && existingCY != nil &&
        (existingW != nil) == wantW && (existingH != nil) == wantH) {
        if (fabs([existingCX constant] - cxConst) > 0.001)
            [existingCX setConstant: cxConst];
        if (fabs([existingCY constant] - cyConst) > 0.001)
            [existingCY setConstant: cyConst];
        if (wantW && fabs([existingW constant] - targetSize.width) > 0.001)
            [existingW setConstant: targetSize.width];
        if (wantH && fabs([existingH constant] - targetSize.height) > 0.001)
            [existingH setConstant: targetSize.height];
        return;
    }

    [self _removeSubviewConstraints];

    NSMutableArray *constraints = [NSMutableArray arrayWithCapacity: expectedCount];
    NSLayoutConstraint *cx = [NSLayoutConstraint constraintWithItem: view
                                                          attribute: NSLayoutAttributeCenterX
                                                          relatedBy: NSLayoutRelationEqual
                                                             toItem: self
                                                          attribute: NSLayoutAttributeCenterX
                                                         multiplier: 1.0
                                                           constant: cxConst];
    [cx setIdentifier: NSToolbarItemViewSubviewConstraintIdentifier];
    [constraints addObject: cx];

    NSLayoutConstraint *cy = [NSLayoutConstraint constraintWithItem: view
                                                          attribute: NSLayoutAttributeCenterY
                                                          relatedBy: NSLayoutRelationEqual
                                                             toItem: self
                                                          attribute: NSLayoutAttributeCenterY
                                                         multiplier: 1.0
                                                           constant: cyConst];
    [cy setIdentifier: NSToolbarItemViewSubviewConstraintIdentifier];
    [constraints addObject: cy];

    if (wantW) {
        NSLayoutConstraint *w = [NSLayoutConstraint constraintWithItem: view
                                                             attribute: NSLayoutAttributeWidth
                                                             relatedBy: NSLayoutRelationEqual
                                                                toItem: nil
                                                             attribute: NSLayoutAttributeNotAnAttribute
                                                            multiplier: 1.0
                                                              constant: targetSize.width];
        [w setPriority: 997];
        [w setIdentifier: NSToolbarItemViewSubviewConstraintIdentifier];
        [constraints addObject: w];
    }
    if (wantH) {
        NSLayoutConstraint *h = [NSLayoutConstraint constraintWithItem: view
                                                             attribute: NSLayoutAttributeHeight
                                                             relatedBy: NSLayoutRelationEqual
                                                                toItem: nil
                                                             attribute: NSLayoutAttributeNotAnAttribute
                                                            multiplier: 1.0
                                                              constant: targetSize.height];
        [h setPriority: 997];
        [h setIdentifier: NSToolbarItemViewSubviewConstraintIdentifier];
        [constraints addObject: h];
    }
    [self addConstraints: constraints];
}

// Run super first so the item view's own -updateConstraints finishes (including any constraints
// or translatesAutoresizingMaskIntoConstraints changes) before syncing positioning constraints once.
- (void) updateConstraintsForSubtreeIfNeeded {
    [super updateConstraintsForSubtreeIfNeeded];
    [self _syncSubviewConstraints];
}

- (void) _layoutSubview {
    NSView *view = [_toolbarItem _contentView];
    if (view == nil)
        return;
    if (![view translatesAutoresizingMaskIntoConstraints]) {
        [self _syncSubviewConstraints];
        return;
    }
    [self _removeSubviewConstraints];
    if (NSIsEmptyRect([self bounds]))
        return;
    [view setFrame: [self _targetRectForSubview: view]];
}

// -setFrame: goes through -setFrameSize: as well.
- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _layoutSubview];
}
- (NSView *) view {
    return [[self subviews] lastObject];
}

// An item that has no sizes of its own is laid out again when its view's intrinsic
// content size changes (a pop-up button shows a longer title, for example).
- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview {
    [super _subviewIntrinsicContentSizeDidChange: subview];
    if (subview == [_toolbarItem _contentView] && [_toolbarItem _sizeFollowsView])
        [[_toolbarItem toolbar] _itemViewIntrinsicSizeDidChange: _toolbarItem];
}

typedef struct {
    CGFloat _C0[4];
    CGFloat _C1[4];
} gradientColors;

static void evaluate(void *info, const CGFloat *in, CGFloat *output) {
    CGFloat x = in[0];
    gradientColors *colors = info;
    int i;

    for (i = 0; i < 4; i++)
        output[i] = colors->_C0[i] + x * (colors->_C1[i] - colors->_C0[i]);
}

const CGFloat kFillGrayLevel = 0.75;
const CGFloat kEdgeGrayLevel = 0.5;
const CGFloat kEdgeThickness = 2.f;

- (void) drawRect: (NSRect) rect {
    if ([[_toolbarItem itemIdentifier]
                isEqual: [[_toolbarItem toolbar] selectedItemIdentifier]]) {

        NSArray *colors = [NSArray
                arrayWithObjects:
                        [NSColor colorWithCalibratedWhite: kFillGrayLevel
                                                    alpha: 0],
                        [NSColor colorWithCalibratedWhite: kFillGrayLevel
                                                    alpha: 0.5],
                        [NSColor colorWithCalibratedWhite: kFillGrayLevel
                                                    alpha: 1],
                        [NSColor colorWithCalibratedWhite: kFillGrayLevel
                                                    alpha: 0.0],
                        nil];
        NSGradient *gradient =
                [[[NSGradient alloc] initWithColors: colors] autorelease];
        [gradient drawInRect: [self bounds] angle: 270];

        // fill the edges
        colors = [NSArray
                arrayWithObjects:
                        [NSColor colorWithCalibratedWhite: kEdgeGrayLevel
                                                    alpha: 0],
                        [NSColor colorWithCalibratedWhite: kEdgeGrayLevel
                                                    alpha: 1],
                        [NSColor colorWithCalibratedWhite: kEdgeGrayLevel
                                                    alpha: 0.0],
                        nil];
        gradient = [[[NSGradient alloc] initWithColors: colors] autorelease];
        NSRect edgeRect = [self bounds];
        edgeRect.size.width = kEdgeThickness;
        [gradient drawInRect: edgeRect angle: 270];
        edgeRect.origin.x = NSMaxX([self bounds]) - kEdgeThickness;
        [gradient drawInRect: edgeRect angle: 270];
    }
    [_toolbarItem drawInRect: [self bounds] highlighted: _isHighlighted];
}

- (NSToolbarItem *) toolbarItem {
    return _toolbarItem;
}

- (void) mouseDown: (NSEvent *) event {
    // A space over a full-size content view is an empty part of the title bar.
    if ([[self window] _hasFullSizeContentView] && [_toolbarItem view] == nil && [_toolbarItem action] == NULL &&
        [_toolbarItem image] == nil && ![[_toolbarItem toolbar] customizationPaletteIsRunning]) {
        [super mouseDown: event];
        return;
    }
    if (![_toolbarItem isEnabled])
        return;

    NSToolbar *toolbar = [_toolbarItem toolbar];
    NSView *customView = [_toolbarItem view];
    if (customView != nil && [_toolbarItem action] == NULL &&
        ![toolbar customizationPaletteIsRunning]) {
        NSPoint point = [customView convertPoint: [event locationInWindow] fromView: nil];
        // A custom view may let its mouse-down bubble up while its recognizer
        // waits for the release. Track here only if the item owns selection.
        if (NSMouseInRect(point, [customView bounds], [customView isFlipped]) &&
            ![toolbar _isSelectableItemIdentifier: [_toolbarItem itemIdentifier]])
            return;
    }

    do {
        NSPoint point = [self convertPoint: [event locationInWindow]
                                  fromView: nil];

        _isHighlighted = NSMouseInRect(point, [self bounds], [self isFlipped]);

        [self setNeedsDisplay: YES];
        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask];
    } while ([event type] != NSLeftMouseUp);

    if (_isHighlighted) {
        _isHighlighted = NO;
        [[_toolbarItem toolbar]
                didSelectToolbarItem: [_toolbarItem itemIdentifier]];
        [NSApp sendAction: [_toolbarItem action]
                       to: [_toolbarItem target]
                     from: _toolbarItem];
        [self setNeedsDisplay: YES];
    }
}

@end
