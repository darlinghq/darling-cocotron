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

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSMenuWindow.h>
#import <AppKit/NSSubmenuView.h>
#import <AppKit/NSMenu+Private.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSMenuItemBadge.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSBezierPath.h>

// Holds the views of one menu view's items, over the rows between its scroll arrows.
@interface _NSMenuItemViewsView : NSView {
@public
    NSMutableArray *_views;  // the views placed, so that one the application removes is not added again
    NSMutableArray *_widths; // their widths before stretching
}
@end

@implementation _NSMenuItemViewsView

- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    _views = [[NSMutableArray alloc] init];
    _widths = [[NSMutableArray alloc] init];
    [self setAutoresizesSubviews: NO];
    return self;
}

- (void) dealloc {
    [_views release];
    [_widths release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

// A press that a view leaves to its superviews must not reach the menu view, which would start tracking again.
- (void) mouseDown: (NSEvent *) event {
}

- (void) mouseDragged: (NSEvent *) event {
}

- (void) mouseUp: (NSEvent *) event {
}

- (void) removeViewAtIndex: (NSUInteger) index {
    NSView *view = [_views objectAtIndex: index];

    if ([view superview] == self) {
        // Assumption: a stretched view gets its own width back, else the menu could not get narrower again.
        if ([view autoresizingMask] & NSViewWidthSizable)
            [view setFrameSize: NSMakeSize([[_widths objectAtIndex: index] doubleValue], NSHeight([view frame]))];
        [view removeFromSuperview];
    }
    [_views removeObjectAtIndex: index];
    [_widths removeObjectAtIndex: index];
}

@end

@implementation NSSubmenuView

// The menu window has no frame line; the item rows start 4 points below the top and end 4 points above the
// bottom (WINDOW_VERTICAL_PADDING), and the selection runs the full width of the menu.
#define WINDOW_BORDER_THICKNESS 0
#define WINDOW_VERTICAL_PADDING 4
// An item with an image is taller than the row by this much (measured: a 16 point image gives a 21 point row).
#define IMAGE_ROW_EXTRA 5

// The font the items are drawn in: the one set on the menu, else the 14 point menu font (the size of a new menu's
// font on macOS 10.14.4). The rows are 5 points taller than the font's size, as in a pop-up button's menu.
- (NSFont *) itemFont {
    NSFont *font = [[self menu] _explicitFont];

    return font != nil ? font : [NSFont menuFontOfSize: 14];
}

- (CGFloat) itemRowHeight {
    return ceil([[self itemFont] pointSize]) + 5;
}

// Text in the menu's font. The style draws and measures plain strings in the default menu font, so a menu that has
// a font of its own goes through the attributed forms.
- (BOOL) hasCustomItemFont {
    return [[self menu] _explicitFont] != nil;
}

- (NSAttributedString *) attributedItemString: (NSString *) string {
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: [self itemFont] forKey: NSFontAttributeName];

    return [[[NSAttributedString alloc] initWithString: string attributes: attributes] autorelease];
}

- (NSSize) sizeOfItemString: (NSString *) string {
    NSGraphicsStyle *style = [self graphicsStyle];

    if ([self hasCustomItemFont])
        return [style menuItemAttributedTextSize: [self attributedItemString: string]];
    return [style menuItemTextSize: string];
}

- (void) drawItemString: (NSString *) string inRect: (NSRect) rect enabled: (BOOL) enabled selected: (BOOL) selected {
    NSGraphicsStyle *style = [self graphicsStyle];

    if ([self hasCustomItemFont])
        [style drawAttributedMenuItemText: [self attributedItemString: string]
                                   inRect: rect
                                  enabled: enabled
                                 selected: selected];
    else
        [style drawMenuItemText: string inRect: rect enabled: enabled selected: selected];
}

- (NSSize) sizeForMenuItemImage: (NSMenuItem *) item {
    NSSize result = NSZeroSize;

    NSImage *image = [item _menuImage];
    if (image != nil)
        result = [image size];

    return result;
}

- (NSString *) badgeLabelForItem: (NSMenuItem *) item {
    NSMenuItemBadge *badge = [item badge];
    if (badge == nil)
        return nil;
    return [badge stringValue] != nil ? [badge stringValue] :
            [NSString stringWithFormat: @"%ld", (long) [badge itemCount]];
}

- (NSAttributedString *) secondaryLabel: (NSString *) text bold: (BOOL) bold {
    if ([text length] == 0)
        return nil;
    CGFloat size = MAX(9, [[self itemFont] pointSize] - 3);
    NSFont *font = bold ? [NSFont boldSystemFontOfSize: size] : [NSFont systemFontOfSize: size];
    return [[[NSAttributedString alloc] initWithString: text
                  attributes: [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName]] autorelease];
}

// The width of the part of an item left of its key equivalent.
- (CGFloat) leadingWidthForItem: (NSMenuItem *) item {
    NSGraphicsStyle *style = [self graphicsStyle];
    CGFloat width = [item indentationLevel] * [style menuItemIndentationWidth];
    NSSize imageSize = [self sizeForMenuItemImage: item];
    NSAttributedString *atitle = [item attributedTitle];

    if (imageSize.width > 0)
        width += imageSize.width + [style menuItemImageTitleGap];
    if ([item isSectionHeader])
        atitle = [self secondaryLabel: [item title] bold: YES];
    CGFloat titleWidth = [atitle length] != 0 ? [style menuItemAttributedTextSize: atitle].width :
                                              [self sizeOfItemString: [item title]].width;
    NSAttributedString *subtitle = [self secondaryLabel: [item _menuSubtitle] bold: NO];
    if (subtitle != nil)
        titleWidth = MAX(titleWidth, [style menuItemAttributedTextSize: subtitle].width);
    return width + titleWidth;
}

- (NSSize) contentSizeForItem: (NSMenuItem *) item {
    NSGraphicsStyle *style = [self graphicsStyle];

    // Assumption: a view has no margins, and a separator item with a view shows the view.
    if ([item view] != nil)
        return NSMakeSize(ceil(NSWidth([[item view] frame])), ceil(NSHeight([[item view] frame])));
    if ([item isSeparatorItem])
        return [style menuItemSeparatorSize];

    CGFloat height = [self itemRowHeight];
    NSSize imageSize = [self sizeForMenuItemImage: item];
    NSAttributedString *atitle = [item attributedTitle];

    if (imageSize.width > 0)
        height = MAX(height, imageSize.height + IMAGE_ROW_EXTRA);
    if (atitle != nil && [atitle length] > 0)
        height = MAX(height, [style menuItemAttributedTextSize: atitle].height);
    NSAttributedString *subtitle = [self secondaryLabel: [item _menuSubtitle] bold: NO];
    if (subtitle != nil)
        height += ceil([style menuItemAttributedTextSize: subtitle].height);
    return NSMakeSize([self leadingWidthForItem: item], height);
}

- (NSSize) sizeForMenuItems: (NSArray *) items {
    NSGraphicsStyle *style = [self graphicsStyle];
    CGFloat maxKeyWidth = 0.0f;
    CGFloat totalHeight = 0.0f;
    unsigned i, count = [items count];

    // Separators at the end of the menu add nothing to its size (measured: an item followed by one or two
    // separators is as high as the item alone; black-box on macOS 10.14.4, tier 2).
    unsigned end = count;
    while (end > 0 && [[items objectAtIndex: end - 1] isSeparatorItem] && [[items objectAtIndex: end - 1] view] == nil)
        end--;

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        if (i < end)
            totalHeight += [self contentSizeForItem: item].height;
        if ([item isSeparatorItem] || [item view] != nil)
            continue;

        if ([[item keyEquivalent] length] != 0)
            maxKeyWidth = MAX(maxKeyWidth, [self sizeOfItemString: [item _keyEquivalentDescription]].width);
    }

    // Each row needs its own width: the title and the space after it, which is the trailing margin, or the
    // submenu arrow's column (39 points more), or a key equivalent after the gap; the menu is as wide as the widest.
    CGFloat gutter = [style menuItemGutterSize].width;
    CGFloat titleBased = 0.0f, keyBased = 0.0f;

    for (i = 0; i < end; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        if ([item view] != nil) {
            titleBased = MAX(titleBased, [self contentSizeForItem: item].width);
            continue;
        }
        if ([item isSeparatorItem])
            continue;

        CGFloat leading = gutter + [self leadingWidthForItem: item];
        NSAttributedString *badge = [self secondaryLabel: [self badgeLabelForItem: item] bold: NO];
        if (badge != nil)
            leading += [style menuItemAttributedTextSize: badge].width + 16;

        if ([item hasSubmenu])
            titleBased = MAX(titleBased, leading + [style menuItemTrailingMargin] + [style menuItemSubmenuColumnWidth]);
        else
            titleBased = MAX(titleBased, leading + [style menuItemTrailingMargin]);
        if ([[item keyEquivalent] length] != 0)
            keyBased = MAX(keyBased, leading + [style menuItemKeyEquivalentGap] + maxKeyWidth +
                                             [style menuItemKeyEquivalentRightMargin] + 1);
    }
    NSSize result;
    // Whole points, as macOS has them (-[NSMenu size] of menus with titles of fractional widths, 26.7.3).
    result.width = ceil(MAX(titleBased, keyBased));
    result.height = totalHeight + WINDOW_VERTICAL_PADDING * 2;
    return result;
}

- initWithMenu: (NSMenu *) menu {
    NSRect frame = NSZeroRect;

    [self initWithFrame: frame];

    NS_EXTRA(NSView, self)->_menu = [menu retain];
    _selectedItemIndex = NSNotFound;

    NSArray *items = [self visibleItemArray];
    frame.size = [self sizeForMenuItems: items];
    // The open menu keeps its width when a modifier key puts an alternate in the place of its item, so it has room for
    // both (measured: -[NSMenu size] is as wide with an item as an alternate as with the same item in a row of its own;
    // black-box on macOS 27.3, tier 2). Test: appkit-menu-alternate-width.m.
    NSArray *alternates = [menu _itemsWithAlternates];
    if ([alternates count] > 0) {
        NSSize size = [self sizeForMenuItems: [items arrayByAddingObjectsFromArray: alternates]];
        frame.size.width = MAX(frame.size.width, size.width);
    }
    if ([menu minimumWidth] > frame.size.width)
        frame.size.width = [menu minimumWidth];
    [self setFrame: frame];

    return self;
}

- (BOOL) isFlipped {
    return YES;
}

static NSRect boundsToTitleAreaRect(NSRect rect) {
    return NSInsetRect(rect, WINDOW_BORDER_THICKNESS, WINDOW_VERTICAL_PADDING);
}

// The rows' area, moved up by what is scrolled off.
- (NSRect) itemAreaRect {
    NSRect result = boundsToTitleAreaRect([self bounds]);

    result.origin.y -= _scrollOffset;
    return result;
}

// The height of the zone at each end of a scrolling menu that holds the scroll arrow; the rows run under it.
- (CGFloat) scrollZoneHeight {
    return [self itemRowHeight];
}

- (void) limitHeightTo: (CGFloat) height {
    NSRect frame = [self frame];

    if (frame.size.height <= height || height < 3 * [self scrollZoneHeight])
        return;
    if (_contentHeight == 0)
        _contentHeight = frame.size.height;
    _scrollOffset = 0;
    frame.size.height = height;
    [self setFrame: frame];
    [self _layoutItemViews];
}

// The window system may give the menu's window less height than it asked for; the menu then scrolls.
- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    NSView *superview = [self superview];

    if (superview != nil && NSHeight([superview bounds]) > 0)
        [self limitHeightTo: NSHeight([superview bounds])];
}

- (BOOL) scrolls {
    return _contentHeight > 0;
}

- (CGFloat) maxScrollOffset {
    return [self scrolls] ? _contentHeight - NSHeight([self bounds]) : 0;
}

- (void) scrollToOffset: (CGFloat) offset {
    offset = MAX(0, MIN(offset, [self maxScrollOffset]));
    if (offset != _scrollOffset) {
        _scrollOffset = offset;
        [self _layoutItemViews];
        [self setNeedsDisplay: YES];
    }
}

// Scrolls just far enough to show a row completely, clear of the scroll arrows.
- (void) scrollRowToVisible: (NSUInteger) index {
    if (![self scrolls] || index == NSNotFound)
        return;
    NSRect row = [self rectForItemAtIndex: index];
    CGFloat zone = [self scrollZoneHeight], top = zone, bottom = NSHeight([self bounds]) - zone;

    if (_scrollOffset <= 0)
        top = 0;
    if (_scrollOffset >= [self maxScrollOffset])
        bottom = NSHeight([self bounds]);
    if (NSMinY(row) < top)
        [self scrollToOffset: _scrollOffset - (top - NSMinY(row))];
    else if (NSMaxY(row) > bottom)
        [self scrollToOffset: _scrollOffset + (NSMaxY(row) - bottom)];
}

- (void) setSelectedItemIndex: (NSUInteger) itemIndex {
    [super setSelectedItemIndex: itemIndex];
    [self scrollRowToVisible: itemIndex];
}

// The scroll wheel scrolls the rows.
- (void) scrollWheel: (NSEvent *) event {
    if ([self scrolls])
        [self scrollToOffset: _scrollOffset - [event deltaY] * [self itemRowHeight]];
}

- (_NSMenuItemViewsView *) itemViewsView {
    for (NSView *view in [self subviews]) {
        if ([view isKindOfClass: [_NSMenuItemViewsView class]])
            return (_NSMenuItemViewsView *) view;
    }
    return nil;
}

// Puts the items' views over their rows. Called again whenever the items or the rows may have changed.
- (void) _layoutItemViews {
    if ([self window] == nil)
        return;

    NSArray *items = [NSArray arrayWithArray: [self visibleItemArray]];
    NSMutableArray *wanted = [NSMutableArray array];
    for (NSMenuItem *item in items) {
        if ([item view] != nil)
            [wanted addObject: [item view]];
    }

    _NSMenuItemViewsView *holder = [self itemViewsView];
    if (holder == nil) {
        if ([wanted count] == 0)
            return;
        holder = [[[_NSMenuItemViewsView alloc] initWithFrame: NSZeroRect] autorelease];
        [self addSubview: holder];
    }
    for (NSUInteger i = [holder->_views count]; i > 0; i--) {
        if ([wanted indexOfObjectIdenticalTo: [holder->_views objectAtIndex: i - 1]] == NSNotFound) {
            [holder removeViewAtIndex: i - 1];
            [self setNeedsDisplay: YES];
        }
    }

    CGFloat top = _scrollOffset > 0 ? [self scrollZoneHeight] : 0;
    CGFloat bottom = _scrollOffset < [self maxScrollOffset] ? [self scrollZoneHeight] : 0;
    NSRect shown = NSMakeRect(0, top, NSWidth([self bounds]), NSHeight([self bounds]) - top - bottom);
    if (!NSEqualRects([holder frame], shown))
        [holder setFrame: shown];

    for (NSUInteger i = 0; i < [items count]; i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        NSView *view = [item view];

        if (view == nil)
            continue;
        _NSMenuItemSetViewOwner(view, item);
        BOOL placed = [holder->_views indexOfObjectIdenticalTo: view] != NSNotFound;
        if (placed && [view superview] != holder)
            continue;

        NSRect row = [self rectForItemAtIndex: i];
        NSRect frame = NSMakeRect(row.origin.x, row.origin.y - top, NSWidth([view frame]), NSHeight([view frame]));
        if (!placed) {
            [holder->_views addObject: view];
            [holder->_widths addObject: [NSNumber numberWithDouble: NSWidth(frame)]];
        }
        if ([view autoresizingMask] & NSViewWidthSizable)
            frame.size.width = NSWidth(row);
        if (!NSEqualRects([view frame], frame))
            [view setFrame: frame];
        if (!placed) {
            [holder addSubview: view];
            [self setNeedsDisplay: YES];
        }
    }
}

// The views leave the menu when it closes, so that they can be shown again.
- (void) _removeItemViews {
    _NSMenuItemViewsView *holder = [self itemViewsView];

    if (holder == nil)
        return;
    while ([holder->_views count] > 0)
        [holder removeViewAtIndex: 0];
    [holder removeFromSuperview];
}

// The view of an item, or the view inside it, at a point of this view.
- (NSView *) _itemViewAtPoint: (NSPoint) point {
    NSView *holder = [self itemViewsView];
    NSView *hit = [holder hitTest: point];

    return hit != holder ? hit : nil;
}

- (CGFloat) heightOfMenuItem: (NSMenuItem *) item {
    NSSize titleSize = [self contentSizeForItem: item];

    return titleSize.height;
}

- (void) drawRect: (NSRect) rect {
    NSRect bounds = [self bounds];
    NSRect itemArea = [self itemAreaRect];
    NSArray *items = [self visibleItemArray];
    unsigned i, count = [items count];
    NSPoint origin = itemArea.origin;
    NSGraphicsStyle *style = [self graphicsStyle];
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    [style drawMenuWindowBackgroundInRect: rect];

    CGContextSaveGState(context);
    [style clipToMenuWindowShape];

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        // An item with a view draws nothing of its own, also no selection.
        if ([item view] != nil) {
            origin.y += [self heightOfMenuItem: item];
            continue;
        }

        if ([item isSeparatorItem]) {
            NSRect separatorRect = NSMakeRect(origin.x, origin.y, NSWidth(itemArea), [style menuItemSeparatorSize].height);

            [style drawMenuSeparatorInRect: separatorRect];

            origin.y += NSHeight(separatorRect);
        } else {
            BOOL header = [item isSectionHeader];
            BOOL selected = i == _selectedItemIndex && !header;
            NSImage *image = [item _menuImage];
            if (selected && [item _highlightedImage] != nil)
                image = [item _highlightedImage];
            CGFloat itemHeight = [self heightOfMenuItem: item];
            BOOL showsEnabled = !header && ([item isEnabled] || [item hasSubmenu]);
            NSRect rowRect = NSMakeRect(origin.x, origin.y, itemArea.size.width, itemHeight);
            NSSize gutterSize = [style menuItemGutterSize];

            if (selected)
                [style drawMenuSelectionInRect: rowRect enabled: showsEnabled];

            // The state mark, in the gutter column at the left edge.
            NSImage *stateImage = nil;
            if ([item state] == NSControlStateValueOn)
                stateImage = [item onStateImage];
            else if ([item state] == NSControlStateValueMixed)
                stateImage = [item mixedStateImage];
            else
                stateImage = [item offStateImage];
            if (stateImage != nil) {
                NSRect gutterRect = NSMakeRect(origin.x, origin.y, gutterSize.width, itemHeight);

                [style drawMenuGutterInRect: gutterRect];
                [style drawMenuStateImage: stateImage inRect: gutterRect enabled: showsEnabled selected: selected];
            }

            CGFloat x = origin.x + gutterSize.width + [item indentationLevel] * [style menuItemIndentationWidth];

            // The image, then the title after it.
            if (image) {
                NSSize imageSize = [image size];
                NSRect drawingRect = NSMakeRect(x, origin.y + floor((itemHeight - imageSize.height) / 2), imageSize.width,
                                                imageSize.height);

                CGContextSaveGState(context);
                CGContextTranslateCTM(context, drawingRect.origin.x, drawingRect.origin.y);
                if ([self isFlipped]) {
                    CGContextTranslateCTM(context, 0, drawingRect.size.height);
                    CGContextScaleCTM(context, 1, -1);
                }
                drawingRect.origin = NSZeroPoint;
                [style drawButtonImage: image inRect: drawingRect enabled: showsEnabled mixed: NO];
                CGContextRestoreGState(context);

                x += imageSize.width + [style menuItemImageTitleGap];
            }

            NSAttributedString *atitle = header ? [self secondaryLabel: [item title] bold: YES] : [item attributedTitle];
            NSAttributedString *subtitle = [self secondaryLabel: [item _menuSubtitle] bold: NO];
            CGFloat subtitleHeight = subtitle != nil ? ceil([style menuItemAttributedTextSize: subtitle].height) : 0;
            NSRect textRect = NSMakeRect(x, origin.y, 0, 0);

            if (atitle != nil && [atitle length] > 0) {
                textRect.size = [style menuItemAttributedTextSize: atitle];
                textRect.origin.y = origin.y + (itemHeight - subtitleHeight - textRect.size.height) / 2;
                [style drawAttributedMenuItemText: atitle inRect: textRect enabled: showsEnabled selected: selected];
            } else {
                textRect.size = [self sizeOfItemString: [item title]];
                textRect.origin.y = origin.y + (itemHeight - subtitleHeight - textRect.size.height) / 2;
                [self drawItemString: [item title] inRect: textRect enabled: showsEnabled selected: selected];
            }

            if (subtitle != nil) {
                NSSize size = [style menuItemAttributedTextSize: subtitle];
                NSRect subtitleRect = NSMakeRect(x, NSMaxY(textRect), size.width, size.height);
                [style drawAttributedMenuItemText: subtitle inRect: subtitleRect enabled: NO selected: selected];
            }

            // The key equivalent, ending at a fixed distance from the right edge.
            CGFloat badgeRight = NSMaxX(itemArea) - [style menuItemTrailingMargin];
            if ([[item keyEquivalent] length] != 0) {
                NSString *keyString = [item _keyEquivalentDescription];
                NSSize keySize = [self sizeOfItemString: keyString];
                NSRect keyRect = NSMakeRect(NSMaxX(itemArea) - [style menuItemKeyEquivalentRightMargin] - keySize.width,
                                            origin.y + (itemHeight - keySize.height) / 2, keySize.width, keySize.height);

                [self drawItemString: keyString inRect: keyRect enabled: showsEnabled selected: selected];
                badgeRight = NSMinX(keyRect) - 6;
            }

            // The submenu arrow.
            if ([item hasSubmenu]) {
                NSSize arrowSize = [style menuItemBranchArrowSize];
                NSRect arrowRect = NSMakeRect(NSMaxX(itemArea) - [style menuItemBranchArrowMargins].right - arrowSize.width,
                                              origin.y + (itemHeight - arrowSize.height) / 2, arrowSize.width,
                                              arrowSize.height);

                [style drawMenuBranchArrowInRect: arrowRect enabled: showsEnabled selected: selected];
                badgeRight = MIN(badgeRight, NSMinX(arrowRect) - 6);
            }

            NSAttributedString *badge = [self secondaryLabel: [self badgeLabelForItem: item] bold: NO];
            if (badge != nil) {
                NSSize size = [style menuItemAttributedTextSize: badge];
                NSRect badgeText = NSMakeRect(badgeRight - size.width - 4,
                        origin.y + (itemHeight - size.height) / 2, size.width, size.height);
                NSRect badgeRect = NSInsetRect(badgeText, -4, -1);
                NSColor *fill = selected ? [NSColor colorWithCalibratedWhite: 1 alpha: 0.24] :
                                          [NSColor colorWithCalibratedWhite: 0.5 alpha: 0.18];
                [fill setFill];
                [[NSBezierPath bezierPathWithRoundedRect: badgeRect xRadius: 4 yRadius: 4] fill];
                [style drawAttributedMenuItemText: badge inRect: badgeText enabled: showsEnabled selected: selected];
            }

            origin.y += itemHeight;
        }
    }

    if ([self scrolls]) {
        CGFloat zone = [self scrollZoneHeight];

        if (_scrollOffset > 0)
            [style drawMenuScrollArrowUp: YES inRect: NSMakeRect(0, 0, NSWidth(bounds), zone)];
        if (_scrollOffset < [self maxScrollOffset])
            [style drawMenuScrollArrowUp: NO inRect: NSMakeRect(0, NSHeight(bounds) - zone, NSWidth(bounds), zone)];
    }
    CGContextRestoreGState(context);
}

- (NSUInteger) itemIndexAtPoint: (NSPoint) point {
    NSArray *items = [self itemArray];
    NSUInteger i, count = [items count];
    NSRect check = [self itemAreaRect];

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        check.size.height = [self heightOfMenuItem: item];

        if (NSMouseInRect(point, check, [self isFlipped]))
            return i;

        check.origin.y += check.size.height;
    }

    return NSNotFound;
}

- (NSUInteger) itemIndexAtPoint: (NSPoint) point rect: (NSRect*) rect {
    NSArray *items = [self itemArray];
    NSUInteger i, count = [items count];
    NSRect check = [self itemAreaRect];

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        check.size.height = [self heightOfMenuItem: item];

        if (NSMouseInRect(point, check, [self isFlipped])) {
            *rect = check;
            return i;
        }
            
        check.origin.y += check.size.height;
    }

    return NSNotFound;
}

- (NSRect) rectForItemAtIndex: (NSUInteger) index {
    NSArray *items = [self itemArray];
    NSUInteger i, count = [items count];
    NSRect rect = [self itemAreaRect];

    for (i = 0; i < count; i++) {
        rect.size.height = [self heightOfMenuItem: [items objectAtIndex: i]];
        if (i == index)
            return rect;
        rect.origin.y += rect.size.height;
    }
    return NSZeroRect;
}

- (void) positionBranchForSelectedItem: (NSWindow *) branch
                                screen: (NSScreen *) screen
{
    NSRect branchFrame = [branch frame];
    NSMenu *menu = [[(NSMenuWindow *) branch menuView] menu];
    NSRect screenVisible = menu != nil ? [menu _confinementRectOnScreen: screen] : [screen visibleFrame];
    NSArray *items = [self itemArray];
    NSUInteger i, count = [items count];
    NSRect itemRect = [self itemAreaRect];
    NSPoint topLeft = NSZeroPoint;

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        itemRect.size.height = [self heightOfMenuItem: item];

        if (i == _selectedItemIndex) {
            topLeft = itemRect.origin;

            topLeft.x += itemRect.size.width;
            // the branch's first row lines up with this item, so its window starts its padding above the item
            topLeft.y -= WINDOW_VERTICAL_PADDING;

            break;
        }

        itemRect.origin.y += itemRect.size.height;
    }

    topLeft = [self convertPoint: topLeft toView: nil];
    topLeft = [[self window] convertBaseToScreen: topLeft];

    if (topLeft.y - branchFrame.size.height < NSMinY(screenVisible)) {
        topLeft = itemRect.origin;

        topLeft.x += itemRect.size.width;
        topLeft.y += itemRect.size.height;
        topLeft.y += WINDOW_VERTICAL_PADDING;

        topLeft = [self convertPoint: topLeft toView: nil];
        topLeft = [[self window] convertBaseToScreen: topLeft];

        topLeft.y += branchFrame.size.height;
    }

    if (topLeft.x + branchFrame.size.width > NSMaxX(screenVisible)) {
        NSPoint redo = itemRect.origin;

        redo = [self convertPoint: redo toView: nil];
        redo = [[self window] convertBaseToScreen: redo];
        redo.x -= branchFrame.size.width;

        topLeft.x = redo.x;
    }

    [branch setFrameTopLeftPoint: topLeft];
}

- (NSMenuView *) viewAtSelectedIndexPositionOnScreen: (NSScreen *) screen {
    NSArray *items = [self visibleItemArray];

    if (_selectedItemIndex < [items count]) {
        NSMenuItem *item = [items objectAtIndex: _selectedItemIndex];

        if ([item hasSubmenu]) {
            [[item submenu] _updateWithoutSubmenus];

            NSMenuWindow *branch =
                    [[NSMenuWindow alloc] initWithMenu: [item submenu]];

            [self positionBranchForSelectedItem: branch screen: screen];

            [branch orderFront: nil];
            return [branch menuView];
        }
    }
    return nil;
}

@end

/*@implementation MenuMetrics

-(id)initWithStyle:(NSGraphicsStyle *)style
{
        checkBoxMargins = [style menuItemCheckBoxMargins];
        checkBoxBackgroundMargins = [style menuItemCheckBoxBackgroundMargins];
        itemMargins = [style menuItemMargins];
    keyEquivalentMargins = [style menuItemKeyEquivalentMargins];

        checkMarkSize = [style menuItemCheckMarkSize];
        separatorSize = [style menuItemSeparatorSize];

        minTitleKeyEquivalentWidth = [style minimumTitleKeyEquivalentWidth];
        extraTitleGutterMargin = [style extraTitleGutterMargin];

        titleMargins = itemMargins;
        titleMargins.left = [style menuBorderBackgroundSize].width;
        titleMargins.right = [style menuBorderSize].width;

        extraCheckMarkHeight = checkBoxBackgroundMargins.top +
checkBoxBackgroundMargins.bottom;
}

-(Margins)checkMarkMargins
{
        return checkMarkMargins;
}

-(Margins)checkMarkBackgroundMargins
{
        return checkMarkBackgroundMargins;
}

-(Margins)itemMargins
{
        return itemMargins;
}

-(Margins)titleMargins
{
        return titleMargins;
}

-(Margins)keyEquivalentMargins
{
        return keyEquivalentMargins;
}

-(NSSize)checkMarkSize
{
        return checkMarkSize;
}

-(NSSize)separatorSize
{
        return separatorSize;
}

-(CGFloat)minTitleKeyEquivalentWidth
{
        return minTitleKeyEquivalentWidth;
}

-(CGFloat)extraTitleGutterMargin
{
        return extraTitleGutterMargin;
}

-(CGFloat)extraCheckMarkHeight
{
        return extraCheckMarkHeight;
}


@end
*/
