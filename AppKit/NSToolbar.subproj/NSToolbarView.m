/* Copyright (c) 2006-2009 Christopher J. W. Lloyd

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
#import <AppKit/AppKitExport.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuView.h>
#import <AppKit/NSMenuWindow.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSSplitViewController.h>
#import <AppKit/NSSplitViewItem.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSText.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarCustomizationView.h>
#import <AppKit/NSToolbarItem.h>
#import <AppKit/NSToolbarView.h>
#import <AppKit/NSTrackingSeparatorToolbarItem.h>
#import <AppKit/NSWindow.h>
#import "../NSImage+TemplateDrawing.h"
#import "NSToolbarItemView.h"
#import "../NSWindowFullSizeContent.h"

NSString *const _NSToolbarItemDragType = @"NSToolbarItemDragType";
NSString *const _NSToolbarItemIdentifierPboardType = @"NSToolbarItemIdentifierPboardType";
static const CGFloat kToolbarItemSpacing = 8.0;

static CGFloat toolbarGapWidth(const BOOL *visible, const BOOL *isFlexible, NSUInteger count) {
    CGFloat gaps = 0;
    BOOL prevNonFlexible = NO;
    for (NSUInteger i = 0; i < count; i++) {
        if (!visible[i])
            continue;
        if (prevNonFlexible && !isFlexible[i])
            gaps += kToolbarItemSpacing;
        prevNonFlexible = !isFlexible[i];
    }
    return gaps;
}

// Each separator with a divider (NAN for every other item) ends its section, the items after the previous such
// separator, there: flexible spaces among them take the room up to it, else the separator does, as far as the limit
// on the width consumed allows. NO when a section already ends past its divider.
static BOOL toolbarAlign(NSRect *frames, const BOOL *visible, const BOOL *isFlexible, const CGFloat *dividers,
                         NSUInteger count, CGFloat before, CGFloat limit, CGFloat *consumed) {
    NSUInteger start = 0, flexible = 0;
    BOOL previous = NO, reached = YES;

    for (NSUInteger i = 0; i < count; i++) {
        if (!visible[i])
            continue;
        CGFloat width = frames[i].size.width;

        if (previous && !isFlexible[i])
            before += kToolbarItemSpacing;
        previous = !isFlexible[i];
        if (!isnan(dividers[i])) {
            CGFloat gap = floor(MIN(dividers[i] - before, limit - *consumed));

            reached = reached && before <= dividers[i];
            if (gap > 0) {
                *consumed += gap;
                before += gap;
                if (flexible == 0)
                    frames[i].size.width += gap;
                for (NSUInteger j = start; j < i && flexible > 0; j++) {
                    if (visible[j] && isFlexible[j]) {
                        CGFloat share = floor(gap / flexible);

                        frames[j].size.width += share;
                        gap -= share;
                        flexible--;
                    }
                }
            }
            start = i + 1;
            flexible = 0;
        } else {
            flexible += isFlexible[i];
        }
        before += width;
    }
    return reached;
}

// The width the visible items take with their sections ending at the dividers, CGFLOAT_MAX when one cannot.
static CGFloat toolbarWidth(const NSRect *frames, const BOOL *visible, const BOOL *isFlexible, const CGFloat *dividers,
                            NSUInteger count, CGFloat leftMargin, CGFloat rightMargin) {
    NSRect trial[count];
    CGFloat width = leftMargin + rightMargin + toolbarGapWidth(visible, isFlexible, count);

    for (NSUInteger i = 0; i < count; i++) {
        trial[i] = frames[i];
        if (visible[i])
            width += frames[i].size.width;
    }
    return toolbarAlign(trial, visible, isFlexible, dividers, count, leftMargin, CGFLOAT_MAX, &width) ? width
                                                                                                    : CGFLOAT_MAX;
}

// The split view of the first sidebar in the controllers below this one. GUESS: that is the sidebar divider that the
// standard sidebar tracking separator follows.
static NSSplitView *sidebarSplitView(NSViewController *controller) {
    if ([controller isKindOfClass: [NSSplitViewController class]]) {
        NSSplitViewItem *first = [[(NSSplitViewController *) controller splitViewItems] firstObject];

        if ([first behavior] == NSSplitViewItemBehaviorSidebar)
            return [(NSSplitViewController *) controller splitView];
    }
    for (NSViewController *child in [controller childViewControllers]) {
        NSSplitView *splitView = sidebarSplitView(child);

        if (splitView != nil)
            return splitView;
    }
    return nil;
}

// The first vertical split view below a view.
static NSSplitView *verticalSplitView(NSView *view) {
    if ([view isHidden]) // in a tab that is not shown, for one
        return nil;
    if ([view isKindOfClass: [NSSplitView class]] && [(NSSplitView *) view isVertical])
        return (NSSplitView *) view;
    for (NSView *subview in [view subviews]) {
        NSSplitView *splitView = verticalSplitView(subview);

        if (splitView != nil)
            return splitView;
    }
    return nil;
}

@interface NSToolbar (Private)
- (NSArray *) _itemsWithIdentifiers: (NSArray *) identifiers;
- (NSArray *) _allowedToolbarItems;
- (NSArray *) _defaultToolbarItems;
- (NSToolbarItem *) _itemForItemIdentifier: (NSToolbarItemIdentifier) identifier
                 willBeInsertedIntoToolbar: (BOOL) toolbar;
- (void) setItemIdentifiers: (NSArray *) identifiers;
- (NSArray *) itemIdentifiers;
@end

@interface NSToolbarItem (private)
- (NSSize) constrainedSize;
- (void) _setItemViewFrame: (NSRect) rect;
- (CGFloat) _expandWidth: (CGFloat) try;
- (NSView *) _contentView;
- (NSView *) _enclosingView;
- (void) drawInRect: (NSRect) rect;
@end

@interface NSWindow (NSToolbarViewPrivate)
- (BOOL) _hasInvisibleTitlebarForStyleMask: (NSUInteger) styleMask;
@end

@interface NSToolbarView ()
- (CGFloat) _leftMarginOverContent;
@end

static BOOL isEmptyItem(NSToolbarItem *item) {
    NSToolbarItemIdentifier identifier = [item itemIdentifier];

    return [identifier isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ||
           [identifier isEqualToString: NSToolbarSpaceItemIdentifier] ||
           [identifier isEqualToString: NSToolbarSeparatorItemIdentifier] ||
           [item isKindOfClass: [NSTrackingSeparatorToolbarItem class]];
}

@implementation NSToolbarView

- (instancetype) initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    // Layer-back the toolbar so sibling item views composite in their own
    // backing layers instead of letting copy-mode draws punch through views behind them.
    [self setWantsLayer: YES];
    [self setAutoresizesSubviews: YES];
    [self setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
    _minXMargin = 6.0;
    _minYMargin = 2.0;
    _visibleItems = [[NSMutableArray alloc] init];
    [self registerForDraggedTypes: [NSArray arrayWithObject: NSToolbarItemIdentifierPboardType]];
    return self;
}

// A tracking separator follows its divider.
- (void) _splitViewDidResize: (NSNotification *) notification {
    // A split view that gets its window later is laid out for by -[NSWindow setContentView:] and by its later resizes.
    if ([(NSView *) [notification object] window] != [self window])
        return;
    [self _layoutForTrackingSeparators];
}

- (void) _layoutForTrackingSeparators {
    // Not the toolbar's items: asking for those can load them, which is not for the middle of a resize. A separator
    // that found no room counts too: the divider may have moved back.
    if (_hasTrackingSeparator)
        [self layoutViews];
}

// Where in this view the divider of the separator is; NO when it is not beside this toolbar.
- (BOOL) _getDividerPosition: (CGFloat *) x ofSeparator: (NSTrackingSeparatorToolbarItem *) item {
    NSSplitView *splitView = [item splitView];

    if (splitView == nil &&
        [[item itemIdentifier] isEqualToString: NSToolbarSidebarTrackingSeparatorItemIdentifier]) {
        splitView = sidebarSplitView([[self window] contentViewController]);
        // GUESS: without a sidebar item, the first vertical split view of the window is the one with the sidebar.
        if (splitView == nil)
            splitView = verticalSplitView([[self window] contentView]);
    }

    NSInteger index = [item dividerIndex];

    if (splitView == nil || ![splitView isVertical] || [splitView window] != [self window] || index < 0 ||
        index + 1 >= (NSInteger) [[splitView arrangedSubviews] count])
        return NO;

    NSView *pane = [[splitView arrangedSubviews] objectAtIndex: index];

    if ([pane isHidden])
        return NO;
    *x = NSMaxX([self convertRect: [pane frame] fromView: splitView]);
    return YES;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    _toolbar = nil;
    [_visibleItems release];
    [super dealloc];
}

- (NSToolbar *) toolbar {
    return _toolbar;
}

- (void) setToolbar: (NSToolbar *) toolbar {
    _toolbar = toolbar;

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    [center removeObserver: self name: NSSplitViewDidResizeSubviewsNotification object: nil];
    if (_toolbar != nil)
        [center addObserver: self
                   selector: @selector(_splitViewDidResize:)
                       name: NSSplitViewDidResizeSubviewsNotification
                     object: nil];
}

- (NSArray *) visibleItems {
    return _visibleItems;
}

- (NSImage *) overflowImage {
    return [NSImage imageWithSystemSymbolName: @"chevron.right.2" accessibilityDescription: nil];
}

// The room of the overflow button, whatever is drawn in it: 24 x 16 with 4 points on each side. The size and margin
// on macOS are not measured.
- (NSSize) overflowImageSizeWithMargins {
    return NSMakeSize(32, 24);
}

- (NSRect) overflowRect {
    NSRect bounds = [self bounds];
    NSRect result;

    result.size = [self overflowImageSizeWithMargins];

    result.size.height = MAX(result.size.height, bounds.size.height);

    result.origin.y = bounds.origin.y;
    result.origin.x = NSMaxX(bounds) - result.size.width;
    return result;
}

// Centres the toolbar's centered items (centeredItemIdentifier, centeredItemIdentifiers) on the middle of the
// toolbar by moving width from one side of them to the other: the span from the first to the last visible
// centered item is placed at floor((width - spanWidth) / 2). The side that gives up width shrinks its flexible
// spaces and the width that flexible items have taken beyond their own size, in proportion to what each can
// give; the other side grows its flexible spaces by the same total, in proportion to their widths (evenly if
// they have none yet). Changes are whole points; the points rounding leaves over are given up one at a time
// by givers that still have the room, and taken by the last flexible space. Nothing changes when the growing
// side has no flexible space or the shrinking side cannot give enough (the item stays where the layout put it).
// Source: the public NSToolbar documentation of centeredItemIdentifier(s); the placement rule is our own.
// Test: tests/appkit-toolbar-centered-item.m
- (void) _centerItemsWithFrames: (NSRect *) frames
                     isFlexible: (BOOL *) isFlexible
                        visible: (BOOL *) visible
                          count: (NSUInteger) count
                          width: (CGFloat) desiredWidth
                     leftMargin: (CGFloat) leftMargin
{
    NSArray *items = [_toolbar items];
    NSMutableSet *centered = [[[_toolbar centeredItemIdentifiers] mutableCopy] autorelease];
    NSString *single = [_toolbar centeredItemIdentifier];
    NSInteger first = -1, last = -1;

    if (single != nil)
        [centered addObject: single];
    for (NSUInteger i = 0; i < count; i++) {
        if (visible[i] && [centered containsObject: [[items objectAtIndex: i] itemIdentifier]]) {
            if (first < 0)
                first = i;
            last = i;
        }
    }
    if (first < 0)
        return;

    // what each item could give up (a flexible space: all of its width; another item: the width it has
    // taken beyond its own size), and what the flexible spaces could take
    CGFloat give[count], take[count];
    CGFloat leftWidth = 0, spanWidth = 0, leftGive = 0, rightGive = 0, leftTake = 0, rightTake = 0;
    NSUInteger leftSpaces = 0, rightSpaces = 0;
    BOOL prevNonFlexible = NO;

    for (NSUInteger i = 0; i < count; i++) {
        give[i] = take[i] = 0;
        if (!visible[i])
            continue;
        BOOL hasGapBefore = prevNonFlexible && !isFlexible[i];
        prevNonFlexible = !isFlexible[i];
        if (isFlexible[i])
            give[i] = take[i] = frames[i].size.width;
        else
            give[i] = MAX(0, frames[i].size.width - [[items objectAtIndex: i] constrainedSize].width);
        if ((NSInteger) i < first) {
            if (hasGapBefore)
                leftWidth += kToolbarItemSpacing;
            leftWidth += frames[i].size.width;
            leftGive += give[i];
            leftTake += take[i];
            leftSpaces += isFlexible[i];
        } else if ((NSInteger) i <= last) {
            if ((NSInteger) i == first) {
                if (hasGapBefore)
                    leftWidth += kToolbarItemSpacing;
            } else if (hasGapBefore) {
                spanWidth += kToolbarItemSpacing;
            }
            spanWidth += frames[i].size.width;
        } else {
            rightGive += give[i];
            rightTake += take[i];
            rightSpaces += isFlexible[i];
        }
    }

    CGFloat delta = floor((desiredWidth - spanWidth) / 2) - (leftMargin + leftWidth);
    BOOL moveRight = delta > 0;           // the span moves right: the left side grows, the right gives up
    CGFloat amount = fabs(delta);
    CGFloat giveTotal = moveRight ? rightGive : leftGive;
    CGFloat takeTotal = moveRight ? leftTake : rightTake;
    NSUInteger growCount = moveRight ? leftSpaces : rightSpaces;

    if (amount == 0 || growCount == 0 || giveTotal < amount)
        return;

    // the share of each item on a side: its weight over the side's total, in whole points. The points the
    // rounding leaves over go to the givers one at a time (only to one with room for it), and to the last
    // flexible space that takes.
    CGFloat shareGive[count];
    BOOL gives[count];
    NSInteger lastTaker = -1;
    CGFloat given = 0, taken = 0;

    for (NSUInteger i = 0; i < count; i++) {
        BOOL leftSide = (NSInteger) i < first, rightSide = (NSInteger) i > last;

        gives[i] = (moveRight ? rightSide : leftSide) && give[i] > 0;
        shareGive[i] = gives[i] ? floor(amount * give[i] / giveTotal) : 0;
        given += shareGive[i];
        if ((moveRight ? leftSide : rightSide) && visible[i] && isFlexible[i]) {
            CGFloat share = takeTotal > 0 ? floor(amount * take[i] / takeTotal) : floor(amount / growCount);
            frames[i].size.width += share;
            taken += share;
            lastTaker = i;
        }
    }
    for (BOOL progress = YES; progress && given + 1 <= amount;) {
        progress = NO;
        for (NSUInteger i = 0; i < count && given + 1 <= amount; i++) {
            if (gives[i] && give[i] - shareGive[i] >= 1) {
                shareGive[i] += 1;
                given += 1;
                progress = YES;
            }
        }
    }
    // less than a point is left (the amount may not be whole): the giver with the most room gives it
    NSInteger roomiest = -1;
    for (NSUInteger i = 0; i < count; i++) {
        if (gives[i] && (roomiest < 0 || give[i] - shareGive[i] > give[roomiest] - shareGive[roomiest]))
            roomiest = i;
    }
    shareGive[roomiest] += amount - given;
    for (NSUInteger i = 0; i < count; i++)
        frames[i].size.width -= shareGive[i];
    frames[lastTaker].size.width += amount - taken;
}

- (void) layoutViewsWithWidth: (CGFloat) desiredWidth
                     setFrame: (BOOL) setFrame
{
    if (_toolbar == nil)
        return;

    NSArray *items = [_toolbar items];
    NSUInteger count = [items count];
    NSRect frames[count];
    BOOL isFlexible[count];
    BOOL notSpace[count];
    BOOL visible[count];
    NSSize overflowSize = [self overflowImageSizeWithMargins];
    BOOL overContent = [[self window] _hasFullSizeContentView];
    CGFloat leftMargin = overContent ? [self _leftMarginOverContent] : 5, rightMargin = 5;
    CGFloat itemViewHeight = 0;
    CGFloat consumedWidth = leftMargin + rightMargin,
            resultHeight = overflowSize.height;
    NSInteger totalNonSpace = 0, totalVisibleNonSpace = 0;
    NSInteger totalVisible = 0;

    [_visibleItems removeAllObjects];

    for (NSUInteger i = 0; i < count; i++) {
        NSToolbarItem *item = [items objectAtIndex: i];
        visible[i] = NO;
        isFlexible[i] = NO;
        notSpace[i] = NO;
        if ([item isHidden]) {
            frames[i] = NSZeroRect;
            continue;
        }
        NSToolbarItemIdentifier identifier = [item itemIdentifier];
        NSSize size = [item constrainedSize];

        frames[i].origin = NSZeroPoint;
        frames[i].size = size;
        resultHeight = MAX(resultHeight, size.height);
        if ([item _contentView] != nil)
            itemViewHeight = MAX(itemViewHeight, [item minSize].height);

        if ([identifier
                    isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) {
            isFlexible[i] = YES;
        } else if (![item isKindOfClass: [NSTrackingSeparatorToolbarItem class]] &&
                   ![identifier
                           isEqualToString: NSToolbarSeparatorItemIdentifier] &&
                   ![identifier
                           isEqualToString: NSToolbarSpaceItemIdentifier]) {
            notSpace[i] = YES;
            totalNonSpace++;
        }
    }

    // Space goes to the items of the highest visibilityPriority first (any value is a priority,
    // not only the named ones); items of equal priority are served left to right, so the ones
    // nearest the trailing edge are the first to overflow. An insertion sort is stable.
    NSUInteger order[count];
    for (NSUInteger i = 0; i < count; i++) {
        NSInteger itemPriority = [(NSToolbarItem *)[items objectAtIndex: i] visibilityPriority];
        NSUInteger at = i;
        while (at > 0 &&
               [(NSToolbarItem *)[items objectAtIndex: order[at - 1]] visibilityPriority] < itemPriority) {
            order[at] = order[at - 1];
            at--;
        }
        order[at] = i;
    }

    // Where the dividers of the separators are, and which of them a separator can reach: those claim the room up to
    // there. Such a separator is always shown and no item may push it past. Everything is shown if it all fits like
    // that; if not, the claims leave room for the overflow button and items are taken by priority.
    CGFloat dividers[count], claimed[count];
    _hasTrackingSeparator = NO;
    for (NSUInteger i = 0; i < count; i++) {
        NSToolbarItem *item = [items objectAtIndex: i];
        BOOL separates = ![item isHidden] && [item isKindOfClass: [NSTrackingSeparatorToolbarItem class]];

        _hasTrackingSeparator = _hasTrackingSeparator || separates;
        if (!separates ||
            ![self _getDividerPosition: &dividers[i] ofSeparator: (NSTrackingSeparatorToolbarItem *) item])
            dividers[i] = NAN;
    }
    BOOL claims = NO, fitsAll = NO;
    for (NSUInteger pass = 0; pass < 2 && !fitsAll; pass++) {
        CGFloat limit = desiredWidth - (pass == 0 ? 0 : overflowSize.width);

        claims = NO;
        for (NSUInteger i = 0; i < count; i++) {
            visible[i] = NO;
            claimed[i] = NAN;
        }
        for (NSUInteger i = 0; i < count; i++) {
            if (isnan(dividers[i]))
                continue;
            visible[i] = YES;
            claimed[i] = dividers[i];
            if (toolbarWidth(frames, visible, isFlexible, claimed, count, leftMargin, rightMargin) < limit) {
                claims = YES;
            } else {
                visible[i] = NO;
                claimed[i] = NAN;
            }
        }
        if (pass == 0 && claims) {
            for (NSUInteger i = 0; i < count; i++)
                visible[i] = ![(NSToolbarItem *) [items objectAtIndex: i] isHidden];
            fitsAll = toolbarWidth(frames, visible, isFlexible, claimed, count, leftMargin, rightMargin) <= desiredWidth;
        }
    }

    // Consume available space based on priority.
    for (NSUInteger k = 0; k < count; k++) {
        NSUInteger i = order[k];
        NSToolbarItem *item = [items objectAtIndex: i];
        if ([item isHidden])
            continue;
        if (!fitsAll && isnan(claimed[i])) {
            CGFloat availableWidth = desiredWidth;

            // If there are still items which can go in the overflow menu we
            // need to accomodate the menu. With room claimed, a space may not
            // take the menu's while an item is still to come.
            if (totalVisibleNonSpace + (claims ? notSpace[i] : 1) < totalNonSpace)
                availableWidth -= overflowSize.width;

            visible[i] = YES;
            if (toolbarWidth(frames, visible, isFlexible, claimed, count, leftMargin, rightMargin) >= availableWidth) {
                visible[i] = NO;
                continue;
            }
        }
        [_visibleItems addObject: item];
        totalVisible++;
        if (notSpace[i])
            totalVisibleNonSpace++;
    }

    consumedWidth += toolbarGapWidth(visible, isFlexible, count);
    for (NSUInteger i = 0; i < count; i++) {
        if (visible[i])
            consumedWidth += frames[i].size.width;
    }

    if (totalVisibleNonSpace < totalNonSpace) {
        consumedWidth += overflowSize.width;
        _overflow = YES;
    } else {
        _overflow = NO;
    }

    // The sections end at their dividers, as far as the width allows. The items keep their sizes; the rest of the
    // width goes to those after the last separator with a divider.
    NSUInteger separator = NSNotFound;
    for (NSUInteger i = 0; i < count; i++) {
        if (visible[i] && !isnan(dividers[i]))
            separator = i;
    }
    toolbarAlign(frames, visible, isFlexible, dividers, count, leftMargin, desiredWidth, &consumedWidth);

    // Distribute leftover.
    NSInteger growing = 0;
    for (NSUInteger i = 0; i < count; i++)
        growing += visible[i] && (separator == NSNotFound || i > separator) &&
                   ![[items objectAtIndex: i] isKindOfClass: [NSTrackingSeparatorToolbarItem class]];
    NSInteger totalConsumers = growing;
    BOOL useFlexible = NO;
    CGFloat maxWidths[count];
    BOOL hasMaxWidth[count];
    for (NSUInteger i = 0; i < count; i++) {
        maxWidths[i] = 0;
        hasMaxWidth[i] = NO;
    }

    while (consumedWidth < desiredWidth && totalConsumers > 0) {
        CGFloat availablePerItem =
                floor((desiredWidth - consumedWidth) / totalConsumers);

        if (availablePerItem < 1)
            break;

        totalConsumers = 0;
        for (NSUInteger i = 0; i < count && consumedWidth < desiredWidth; i++) {
            if (visible[i] && (separator == NSNotFound || i > separator) &&
                ![[items objectAtIndex: i] isKindOfClass: [NSTrackingSeparatorToolbarItem class]] &&
                (!isFlexible[i] || useFlexible)) {
                NSToolbarItem *item = [items objectAtIndex: i];
                CGFloat attempt = frames[i].size.width + availablePerItem;
                CGFloat final;
                if ([item view] != nil || [item _contentView] != nil) {
                    if (!hasMaxWidth[i]) {
                        maxWidths[i] = [item maxSize].width;
                        hasMaxWidth[i] = YES;
                    }
                    final = MIN(attempt, maxWidths[i]);
                } else {
                    final = [item _expandWidth: attempt];
                }
                CGFloat consumed = final - frames[i].size.width;

                if (consumed >= 1) {
                    frames[i].size.width += consumed;
                    consumedWidth += consumed;
                    totalConsumers++;
                }
            }
        }
        if (totalConsumers == 0 && !useFlexible) {
            useFlexible = YES;
            totalConsumers = growing;
        }
    }

    // Centring would move width across a tracking separator and take it off its divider.
    if (separator == NSNotFound)
        [self _centerItemsWithFrames: frames isFlexible: isFlexible visible: visible
                           count: count width: desiredWidth leftMargin: leftMargin];

    if (overContent)
        resultHeight = [[self window] _toolbarHeightWithItemViewsOfHeight: itemViewHeight];
    if (setFrame) {
        NSRect frame = [self frame];

        [self setFrame: NSMakeRect(frame.origin.x, frame.origin.y, desiredWidth,
                                   resultHeight)];
    }

    CGFloat x = leftMargin;
    CGFloat barHeight = setFrame ? resultHeight : NSHeight([self bounds]);
    BOOL prevVisibleNonFlexible = NO;
    NSView *previousView = nil;

    for (NSUInteger i = 0; i < count; i++) {
        NSToolbarItem *item = [items objectAtIndex: i];
        if (!visible[i]) {
            [[item _enclosingView] removeFromSuperview];
        } else {
            if (prevVisibleNonFlexible && !isFlexible[i])
                x += kToolbarItemSpacing;
            prevVisibleNonFlexible = !isFlexible[i];
            frames[i].origin.x = x;
            if (overContent)
                frames[i].size.height = MIN(frames[i].size.height, barHeight);
            // Items lower than the toolbar are centred vertically in it, like their views.
            frames[i].origin.y = floor((barHeight - frames[i].size.height) / 2);
            [item _setItemViewFrame: frames[i]];
            NSView *enclosing = [item _enclosingView];
            if (enclosing != nil) {
                if ([enclosing superview] != self) {
                    if (previousView != nil)
                        [self addSubview: enclosing positioned: NSWindowAbove relativeTo: previousView];
                    else
                        [self addSubview: enclosing positioned: NSWindowBelow relativeTo: nil];
                }
                [enclosing setToolTip: [item toolTip]];
                previousView = enclosing;
            }

            x += frames[i].size.width;
        }
    }

    [self setNeedsDisplay: YES];
}

// The standard buttons are shown at the left end of a toolbar over the content when there is no other title bar.
- (CGFloat) _leftMarginOverContent {
    NSWindow *window = [self window];
    CGFloat margin = 5;

    if (![window _hasInvisibleTitlebarForStyleMask: [window styleMask]])
        return margin;
    for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++) {
        NSButton *button = [window standardWindowButton: kind];

        if (button != nil && ![button isHidden] && [button superview] == [self superview])
            margin = MAX(margin, NSMaxX([button frame]) + kToolbarItemSpacing);
    }
    return margin;
}

- (BOOL) _isOverflowPoint: (NSPoint) point {
    return _overflow && NSPointInRect(point, [self overflowRect]);
}

// The empty parts of a toolbar over a full-size content view leave the mouse to the content in a window that wants it.
- (NSView *) hitTest: (NSPoint) point {
    NSView *hit = [super hitTest: point];

    if (hit == nil || ![[self window] _hasFullSizeContentView] ||
        ![[self window] _toolbarLeavesEmptyPartsToContent] || [_toolbar customizationPaletteIsRunning])
        return hit;
    if (hit == self)
        return [self _isOverflowPoint: [self convertPoint: point fromView: [self superview]]] ? self : nil;
    if ([hit isKindOfClass: [NSToolbarItemView class]] && isEmptyItem([(NSToolbarItemView *) hit toolbarItem]))
        return nil;
    return hit;
}

// As the frame view does: a press on the title bar of an inactive window drags it at once.
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return [[self window] _hasFullSizeContentView] ? YES : [super acceptsFirstMouse: event];
}

// Content that is scrolled under the toolbar would mix with its items, so it gets a background then, and the separator
// that titlebarSeparatorStyle asks for. A transparent title bar never has them.
- (void) _drawBackgroundOverContent {
    NSWindow *window = [self window];

    if (![window _hasFullSizeContentView] || [window titlebarAppearsTransparent])
        return;

    BOOL scrolled = [window _hasScrolledContentUnderTitlebar];
    NSTitlebarSeparatorStyle style = [window titlebarSeparatorStyle];
    NSRect bounds = [self bounds];

    if (scrolled) {
        [[NSColor windowBackgroundColor] setFill];
        NSRectFill(bounds);
    }
    if (style == NSTitlebarSeparatorStyleLine || style == NSTitlebarSeparatorStyleShadow ||
        (style == NSTitlebarSeparatorStyleAutomatic && scrolled)) {
        [[NSColor separatorColor] setFill];
        NSRectFillUsingOperation(NSMakeRect(NSMinX(bounds), NSMinY(bounds), NSWidth(bounds), 1),
                                 NSCompositingOperationSourceOver);
    }
}

- (void) drawRect: (NSRect) rect {
    [self _drawBackgroundOverContent];
    if (_overflow) {
        NSSize imageSize = [[self overflowImage] size];
        NSRect rect = [self overflowRect];

        rect.origin.x += (rect.size.width - imageSize.width) / 2;
        rect.origin.y += (rect.size.height - imageSize.height) / 2;
        rect.size = imageSize;

        // in the colour of an enabled item's label, so that it follows the appearance
        [[self overflowImage] _drawTemplateInRect: rect color: [NSColor controlTextColor] fraction: 1.0];
    }
}

- (void) layoutViews {
    [self layoutViewsWithWidth: [self bounds].size.width setFrame: NO];
}

- (void) _insertItem: (NSToolbarItem *) item atIndex: (NSInteger) index {
    [self layoutViews];
}

- (void) _removeItemAtIndex: (NSInteger) index {
    [[[[self subviews] copy] autorelease]
            makeObjectsPerformSelector: @selector(removeFromSuperview)];
    [self layoutViews];
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    [super resizeWithOldSuperviewSize: oldSize];
    [self layoutViews];
}

- (void) popUpOverflowMenu: (id) sender {
}

// NSView dragging destination settings.
// - as drop target: if decoded object is an item, then insert; if NSArray, then
// replace all
- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) sender {
    if ([_toolbar customizationPaletteIsRunning]) {
        NSPasteboard *pboard = [NSPasteboard pasteboardWithName: NSDragPboard];
        NSData *data = [pboard dataForType: NSToolbarItemIdentifierPboardType];
        id droppedObject = [NSUnarchiver unarchiveObjectWithData: data];

        if ([droppedObject isKindOfClass: [NSString class]]) {
            NSToolbarItem *item;
            item = [_toolbar _itemForItemIdentifier: droppedObject
                          willBeInsertedIntoToolbar: NO];

            if ([[_toolbar itemIdentifiers] containsObject: droppedObject] &&
                ![item allowsDuplicatesInToolbar]) {
                return NSDragOperationNone;
            }
        }

        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}

// It'd be nice to do the OSX-style visual toolbar item insertion stuff
- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    return NSDragOperationCopy;
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    NSPasteboard *pboard = [sender draggingPasteboard];
    if ([_toolbar customizationPaletteIsRunning]) {
        if ([[pboard types]
                    containsObject: NSToolbarItemIdentifierPboardType]) {
            NSData *data =
                    [pboard dataForType: NSToolbarItemIdentifierPboardType];
            id droppedObject = [NSUnarchiver unarchiveObjectWithData: data];

            if ([droppedObject isKindOfClass: [NSArray class]]) {
                [_toolbar setItemIdentifiers: droppedObject];
            } else {
                NSPoint location = [self convertPoint: [sender draggingLocation]
                                             fromView: nil];
                NSArray *subviews = [self subviews];
                NSUInteger i, count = [subviews count];

                // Figure out what this drop "means". I figure:
                // [ Item 0 ] [ Item 1 ] [ Item 2 ]
                //  0 ] [ Insert 1 ] [ Insert 2 ] ... etc
                for (i = 0; i < count; i++) {
                    NSRect frame = [[subviews objectAtIndex: i] frame];
                    frame.origin.x -= floor(frame.size.width / 2);
                    if (NSPointInRect(location, frame))
                        break;
                }
                [_toolbar insertItemWithItemIdentifier: droppedObject
                                               atIndex: i];
            }
            return YES;
        }
    }
    return NO;
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) isLocal {
    return NSDragOperationCopy;
}

- (void) mouseDown: (NSEvent *) event {
    if ([_toolbar customizationPaletteIsRunning]) {
        NSPasteboard *pboard = [NSPasteboard pasteboardWithName: NSDragPboard];
        NSView *subview = [self hitTest: [event locationInWindow]];
        int index = [[self subviews] indexOfObject: subview];
        NSToolbarItem *item = [[[_toolbar items] objectAtIndex: index] retain];
        NSRect frame = NSMakeRect(0, 0, [subview frame].size.width + 4,
                                  [subview frame].size.height + 4);
        NSImage *image =
                [[[NSImage alloc] initWithSize: frame.size] autorelease];
        NSData *data =
                [NSArchiver archivedDataWithRootObject: [item itemIdentifier]];

        [image setCachedSeparately: YES];
        [image lockFocus];
        [item drawInRect: [self bounds]];
        [[NSColor blackColor] setFill];
        NSFrameRect(frame);
        [image unlockFocus];

        [pboard declareTypes: [NSArray arrayWithObject: NSToolbarItemIdentifierPboardType]
                       owner: nil];
        [pboard setData: data forType: NSToolbarItemIdentifierPboardType];

        [_toolbar removeItemAtIndex: index];

        [self dragImage: image
                        at: NSMakePoint([[item image] size].width / 2,
                                        [[item image] size].height / 2)
                    offset: NSZeroSize
                     event: event
                pasteboard: pboard
                    source: self
                 slideBack: YES];

        [item release];
        return;
    }

    if (![self _isOverflowPoint: [self convertPoint: [event locationInWindow] fromView: nil]]) {
        // The title bar of a window with a full-size content view is where its toolbar is.
        if ([[self window] _hasFullSizeContentView] && [[self window] isMovable])
            [[self window] performWindowDragWithEvent: event];
        return;
    }

    NSArray *items = [_toolbar items];
    NSString *menuTitle = NSLocalizedStringFromTableInBundle(
            @"Overflow", nil, [NSBundle bundleForClass: [NSToolbarView class]],
            @"Describes the overflow area of the toolbar");
    NSMenu *menu = [[NSMenu alloc] initWithTitle: menuTitle];
    NSRect menuFrame = [self frame];

    for (NSToolbarItem *item in items) {
        NSToolbarItemIdentifier identifier = [item itemIdentifier];

        if ([identifier
                    isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ||
            [identifier isEqualToString: NSToolbarSeparatorItemIdentifier] ||
            [identifier isEqualToString: NSToolbarSpaceItemIdentifier]) {
            continue;
        }
        if ([item isKindOfClass: [NSTrackingSeparatorToolbarItem class]])
            continue;

        if ([[item _enclosingView] superview] == nil) {
            [menu addItem: [item menuFormRepresentation]];
        }
    }

    for (NSUInteger i = 0; i < [menu numberOfItems]; ++i) {
        NSToolbarItem *item = [[menu itemAtIndex: i] representedObject];

        if ([[item label] sizeWithAttributes: nil].width > menuFrame.size.width)
            menuFrame.size.width =
                    [[item label] sizeWithAttributes: nil].width + 20.0; // argh
    }

    NSMenuWindow *window = [[NSMenuWindow alloc] initWithMenu: menu];

    menuFrame.origin.x = NSMaxX([self frame]);
    menuFrame.origin.y = [self frame].origin.y + [self frame].size.height / 2;
    menuFrame.origin = [[self window] convertBaseToScreen: menuFrame.origin];

    menuFrame.origin.y -= [[window menuView] frame].size.height;

    [window setFrameOrigin: menuFrame.origin];
    [window orderFront: nil];

    BOOL didAccept = [window acceptsMouseMovedEvents];

    [window setAcceptsMouseMovedEvents: YES];
    NSMenuItem *menuItem = [[window menuView] trackForEvent: event];
    [window setAcceptsMouseMovedEvents: didAccept];

    [window close];

    if (menuItem != nil) {
        [NSApp sendAction: [menuItem action]
                       to: [menuItem target]
                     from: [menuItem representedObject]];
    }

    [menu release];
}

@end
