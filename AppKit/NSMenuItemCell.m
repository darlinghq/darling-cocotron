/*
 * This file is part of Darling.
 *
 * Copyright (C) 2024 Darling Developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSView.h>

 #import <AppKit/NSMenuItemCell.h>
 #import <AppKit/NSAttributedString.h>
 #import <AppKit/NSFont.h>
 #import <AppKit/NSImage.h>
 #import <AppKit/NSMenuItem.h>
 #import <AppKit/NSStringDrawing.h>

@implementation NSMenuItemCell

NS_EXTRA_SYNTHESIZE_ASSIGN(NSMenuItemCell, needsSizing, _needsSizing, BOOL, needsSizing, setNeedsSizing:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSMenuItemCell, needsDisplay, _needsDisplay, BOOL, needsDisplay, setNeedsDisplay:)

// A new cell has to be sized before it is drawn, and has nothing to redraw yet (both as on macOS 26.7.3 and 10.14.4).
static void initMenuItemCellState(NSMenuItemCell *self) {
    NS_EXTRA(NSMenuItemCell, self)->_needsSizing = YES;
    NS_EXTRA(NSMenuItemCell, self)->_needsDisplay = NO;
}

- (instancetype) initTextCell: (NSString *) string {
    self = [super initTextCell: string];
    if (self != nil)
        initMenuItemCellState(self);
    return self;
}

- (instancetype) initImageCell: (NSImage *) image {
    self = [super initImageCell: image];
    if (self != nil)
        initMenuItemCellState(self);
    return self;
}

 - initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];
    if (self == nil)
        return nil;

    if ([coder allowsKeyedCoding]) {
        _menuItem = [[coder decodeObjectForKey:@"NSMenuItem"] retain];
    } else {
        NSInteger version = [coder versionForClassName: @"NSMenuItemCell"];

        if (version >= 207) {
            id object;
            [coder decodeValuesOfObjCTypes:"@@", &_menuItem, &object];

            // Discard for now
            [object release];

            if (version <= 209) {
                [self setBordered: NO];
            }
        } else {
            [self setBordered: NO];
        }
    }

    initMenuItemCellState(self);
    return self;
 }

- (id) copyWithZone: (NSZone *) zone {
    NSMenuItemCell *copy = [super copyWithZone: zone];
    NS_EXTRA_COPY(NSMenuItemCell, copy, self);
    // A copy has to be sized again, but keeps the redraw state of the original (macOS 26.7.3 and 10.14.4).
    NS_EXTRA(NSMenuItemCell, copy)->_needsSizing = YES;
    copy->_menuItem = [_menuItem retain];
    return copy;
}

 - (void) dealloc {
    [_menuItem release];
    NS_EXTRA_FREE(NSMenuItemCell, self);
    [super dealloc];
}

- (NSMenuItem *) menuItem {
    NSMenuItem *item;
    @synchronized(self) {
        item = [_menuItem retain];
    }
    return [item autorelease];
}

- (void) setMenuItem: (NSMenuItem *) menuItem {
    NSMenuItem *owned = [menuItem retain];
    NSMenuItem *old;
    @synchronized(self) {
        old = _menuItem;
        _menuItem = owned;
        NS_EXTRA(NSMenuItemCell, self)->_needsSizing = YES;
    }
    [old release];
}

- (void) setFont: (NSFont *) font {
    [super setFont: font];
    NS_EXTRA(NSMenuItemCell, self)->_needsSizing = YES;
}

- (void) calcSize {
    NS_EXTRA(NSMenuItemCell, self)->_needsSizing = NO;
}

// QUIRK: -cellSize, like -calcSize, leaves the cell sized: needsSizing is NO afterwards and needsDisplay is
// not changed. Not documented. Evidence: black-box observation of the public properties on macOS 26.7.3 and
// 10.14.4, identical (tier 2), for NSMenuItemCell and NSPopUpButtonCell.
// Test: tests/appkit-menuitemcell-sizing.m (test_quirk_cellsize_clears_needs_sizing)
- (NSSize) cellSize {
    NSSize size = [super cellSize];

    NS_EXTRA(NSMenuItemCell, self)->_needsSizing = NO;
    return size;
}

// The widths of the parts of a menu item as the cell lays them out: state
// column, image, title and key equivalent. A cell without a menu item has
// none of them. The values follow what macOS 26.7.3 reports for cells not
// drawn by a menu view.

// The state column takes 18 points whatever the font, or the width of the
// widest state image the item has, if that is more.
- (CGFloat) stateImageWidth {
    NSMenuItem *item = [self menuItem];
    if (item == nil)
        return 0;
    CGFloat width = 18;
    width = MAX(width, [[item onStateImage] size].width);
    width = MAX(width, [[item offStateImage] size].width);
    width = MAX(width, [[item mixedStateImage] size].width);
    return width;
}

- (CGFloat) imageWidth {
    NSImage *image = [[self menuItem] image];
    return image != nil ? [image size].width : 0;
}

// The width of the title in the cell's font, with 2 points of margin on
// each side.
- (CGFloat) titleWidth {
    NSMenuItem *item = [self menuItem];
    if (item == nil)
        return 0;
    NSAttributedString *attributed = [item attributedTitle];
    if (attributed != nil)
        return [attributed size].width + 4;
    NSString *title = [item title];
    NSFont *font = [self font];
    NSDictionary *attributes = font != nil ? [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName] : nil;
    return [title sizeWithAttributes: attributes].width + 4;
}

// Key equivalents are shown only in menus, which draw their items
// themselves; a cell on its own leaves no room for one.
- (CGFloat) keyEquivalentWidth {
    return 0;
}

// QUIRK: whole-cell drawing is the border and background step and then the interior; the border and background of
// a plain menu item cell is empty (the highlight of a menu item is not drawn here, menus draw their items
// themselves), and the step does not go through -drawBezelWithFrame:inView:, so a bordered menu item cell has no
// bezel. A subclass sees the call order border, interior. Not documented beyond the step existing, ahead of the
// others, on this class (and on NSPopUpButtonCell, which has its own, see there) and not on NSButtonCell or NSCell.
// Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (x86_64 and i386), probe p767.m of batch 12a in
// mac-probes/cristim (tier 2): the method is found on NSMenuItemCell and NSPopUpButtonCell and not on NSButtonCell,
// NSCell or NSActionCell; a menu item cell subclass is called border and then interior by -drawWithFrame:inView:
// and draws no pixels in either step, whether or not it is bordered and has a menu item.
// Test: appkit-menuitemcell-draw-border-background (test_quirk_menu_item_cell_border_is_empty)
- (void) drawBorderAndBackgroundWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
}

- (void) drawWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    _controlView = controlView;

    if ([self isTransparent])
        return;

    [self drawBorderAndBackgroundWithFrame: cellFrame inView: controlView];
    [self drawInteriorWithFrame: cellFrame inView: controlView];
}


- (NSRect) stateImageRectForBounds: (NSRect) bounds {
    bounds.size.width = MIN(MAX(0, NSWidth(bounds)), [self stateImageWidth]);
    return bounds;
}

- (NSRect) keyEquivalentRectForBounds: (NSRect) bounds {
    NSString *key = [[self menuItem] _keyEquivalentDescription];
    if ([key length] == 0)
        return NSZeroRect;
    NSFont *font = [self font];
    NSDictionary *attributes = font != nil ? [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName] : nil;
    CGFloat width = MIN(MAX(0, NSWidth(bounds)), ceil([key sizeWithAttributes: attributes].width));
    return NSMakeRect(NSMaxX(bounds) - width, NSMinY(bounds), width, NSHeight(bounds));
}

- (void) drawImageWithFrame: (NSRect) frame inView: (NSView *) view {
    NSImage *image = [[self menuItem] image];
    NSSize size = [image size];
    frame.origin.x += floor((NSWidth(frame) - size.width) / 2);
    frame.origin.y += floor((NSHeight(frame) - size.height) / 2);
    frame.size = size;
    [[view graphicsStyle] drawButtonImage: image inRect: frame enabled: [[self menuItem] isEnabled] mixed: NO];
}

- (void) drawKeyEquivalentWithFrame: (NSRect) frame inView: (NSView *) view {
    NSString *key = [[self menuItem] _keyEquivalentDescription];
    if ([key length] != 0)
        [[view graphicsStyle] drawMenuItemText: key inRect: frame enabled: [[self menuItem] isEnabled]
                                     selected: [self isHighlighted]];
}

- (void) drawSeparatorItemWithFrame: (NSRect) frame inView: (NSView *) view {
    [[view graphicsStyle] drawMenuSeparatorInRect: frame];
}

- (void) drawStateImageWithFrame: (NSRect) frame inView: (NSView *) view {
    NSMenuItem *item = [self menuItem];
    NSImage *image = [item offStateImage];
    if ([item state] == NSControlStateValueOn)
        image = [item onStateImage];
    else if ([item state] == NSControlStateValueMixed)
        image = [item mixedStateImage];
    if (image != nil)
        [[view graphicsStyle] drawMenuStateImage: image inRect: frame enabled: [item isEnabled]
                                       selected: [self isHighlighted]];
}

- (void) drawTitleWithFrame: (NSRect) frame inView: (NSView *) view {
    NSMenuItem *item = [self menuItem];
    NSGraphicsStyle *style = [view graphicsStyle];
    NSAttributedString *title = [item attributedTitle];
    if ([title length] != 0)
        [style drawAttributedMenuItemText: title inRect: frame enabled: [item isEnabled]
                                 selected: [self isHighlighted]];
    else if ([[item title] length] != 0)
        [style drawMenuItemText: [item title] inRect: frame enabled: [item isEnabled]
                       selected: [self isHighlighted]];
}

@end
