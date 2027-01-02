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
#import <AppKit/NSAppearance.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSMainMenuView.h>
#import <AppKit/NSMenu+Private.h>
#import <AppKit/NSMenuWindow.h>
#import "../private-include/AppKit/NSMenuBarController.h"
#import <AppKit/NSSubmenuView.h>
#import <AppKit/NSWindow.h>
#import "NSWindow-Private.h"

/*
   - implement raised border on mouse over
   - use system menu font
 */

// Each title has 11 points on both sides, the first title's border starts 10 points from the left edge, and
// the selected title is highlighted over the bar's full height. The first two are measured on macOS 10.14.4
// from the application menu's title and the Apple menu's mark in the menu bar's window image (black-box, tier
// 2); the highlighted title's extent is an estimate (never captured: it needs a held pointer).
#define TITLE_PADDING 11
#define BAR_LEADING_INSET 10

@implementation NSMainMenuView

+ (NSFont *) menuFont {
    return [NSFont menuBarFontOfSize: 0];
}

// The strip is part of its window's look and follows no menu's appearance (NSMenuView's answer). The window of the menu bar
// along the top of the screen answers with the system's interface style.
- (NSAppearance *) effectiveAppearance {
    NSWindow *window = [self window];
    return window != nil ? [window effectiveAppearance] : [NSAppearance appearanceNamed: NSAppearanceNameAqua];
}

- (BOOL) isDark {
    NSAppearanceName name = [[self effectiveAppearance]
        bestMatchFromAppearancesWithNames: [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil]];
    return [name isEqualToString: NSAppearanceNameDarkAqua];
}

// QUIRK: in the dark menu bar the titles are white at full opacity, while the items of a dark menu are white at 84.7%.
// Evidence: screen images of the menu bar on macOS 10.14.4 (tier 2, black-box). Test: appkit-menu-bar-dark.m
- (NSColor *) titleColorSelected: (BOOL) selected {
    if (selected)
        return [NSColor selectedMenuItemTextColor];
    return [self isDark] ? [NSColor whiteColor] : [NSColor menuItemTextColor];
}

// The menu bar is 22 points high on macOS 10.14.4 (-[NSMenu menuBarHeight], the thickness of the status bar and
// the window of the screen's menu bar, black-box, tier 2).
+ (CGFloat) menuHeight {
    return 22;
}

- initWithFrame: (NSRect) frame menu: (NSMenu *) menu {
    [super initWithFrame: frame];

    NS_EXTRA(NSView, self)->_menu = [menu retain];
    _font = [[[self class] menuFont] retain];
    _selectedItemIndex = NSNotFound;
    [self sizeToFit];
    [self observeMenu];

    return self;
}

// The strip has the titles of the menu's items, so it is drawn again when one is added, removed or changed. A menu
// bar title is the title of the item's submenu, which changes with no item notification.
- (void) observeMenu {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    NSNotificationName names[] = {NSMenuDidAddItemNotification, NSMenuDidRemoveItemNotification,
                                  NSMenuDidChangeItemNotification, _NSMenuDidChangeTitleNotification};

    for (NSUInteger i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        [center removeObserver: self name: names[i] object: nil];
        [center addObserver: self selector: @selector(menuContentsChanged:) name: names[i] object: nil];
    }
}

- (void) menuContentsChanged: (NSNotification *) note {
    NSMenu *changed = [note object];

    if (changed == [self menu] || [changed supermenu] == [self menu])
        [self setNeedsDisplay: YES];
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    // [_menu release]; NSView does this for us
    [_font release];
    [_applicationName release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isOpaque {
    return YES;
}

- (NSMenu *) menu {
    return NS_EXTRA(NSView, self)->_menu;
}

- (void) setMenu: (NSMenu *) menu {
    [super setMenu: menu];
    [self sizeToFit];
    [self setNeedsDisplay: YES];
}

// The menu bar names the first menu after the application and draws it in
// bold, whatever title the item has.
// A snapshot, because -visibleItemArray rebuilds one shared array on each call.
- (NSArray *) visibleItems {
    return [NSArray arrayWithArray: [self visibleItemArray]];
}

- (NSString *) applicationName {
    return _applicationName;
}

- (void) setApplicationName: (NSString *) name {
    if (name != _applicationName) {
        [_applicationName release];
        _applicationName = [name copy];
        [self setNeedsDisplay: YES];
    }
}

- (BOOL) isApplicationMenuItem: (NSMenuItem *) item {
    return item == [[self visibleItems] firstObject] &&
           (_applicationName != nil || [[[item submenu] _name] isEqualToString: @"_NSAppleMenu"]);
}

- (NSString *) displayTitleForItem: (NSMenuItem *) item {
    if (![self isApplicationMenuItem: item])
        return [item _mainMenuTitle];
    return _applicationName != nil ? _applicationName : [NSMenuBarController applicationName];
}

- (NSDictionary *) boldTitleAttributesSelected: (BOOL) selected {
    NSFont *font = [[NSFontManager sharedFontManager]
            convertFont: _font
            toHaveTrait: NSBoldFontMask];

    return [NSDictionary dictionaryWithObjectsAndKeys:
        font, NSFontAttributeName,
        [self titleColorSelected: selected], NSForegroundColorAttributeName, nil
    ];
}

- (NSSize) textSizeForItem: (NSMenuItem *) item {
    NSString *title = [self displayTitleForItem: item];
    NSSize size = [[self graphicsStyle] menuItemTextSize: title];

    if ([self isApplicationMenuItem: item]) {
        NSSize normal = [title sizeWithAttributes: [NSDictionary dictionaryWithObject: _font forKey: NSFontAttributeName]];
        NSSize bold = [title sizeWithAttributes:
                                     [self boldTitleAttributesSelected: NO]];

        size.width += bold.width - normal.width;
    }
    return size;
}

- (NSRect) titleRectForItem: (NSMenuItem *) item
         previousBorderRect: (NSRect) previousBorderRect
{
    NSRect result;
    NSSize titleSize = [self textSizeForItem: item];

    result.origin = NSMakePoint(
            NSMaxX(previousBorderRect) + TITLE_PADDING,
            floor(([self bounds].size.height - titleSize.height) / 2));
    result.size = titleSize;

    return result;
}

- (NSRect) borderRectFromTitleRect: (NSRect) titleRect {
    NSRect result = NSInsetRect(titleRect, -TITLE_PADDING, 0);

    // The titles span the whole height of the bar: no strip of the bar is on no
    // title, and a menu opens at the bar's real bottom edge.
    result.size.height = [self bounds].size.height;
    result.origin.y = 0;

    return result;
}

// The width at which every title fits.
- (CGFloat) widthOfTitles {
    NSRect border = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);

    for (NSMenuItem *item in [self visibleItems])
        border = [self borderRectFromTitleRect: [self titleRectForItem: item previousBorderRect: border]];
    return ceil(NSMaxX(border));
}

- (void) sizeToFit {
#if 1
    [self setFrameSize: NSMakeSize([self frame].size.width,
                                   [[self class] menuHeight])];
#else
    NSArray *items = [self visibleItems];
    int i, count = [items count];
    CGFloat height = 0;

    if (count == 0) {
        [self setFrameSize: NSMakeSize([self frame].size.width, 0)];
        return;
    }

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        NSString *title = [item _mainMenuTitle];
        NSSize size = [title sizeWithAttributes: [self titleAttributes]];

        height = MAX(height, size.height);
    }

    height += 2; // border top/bottom margin
    height += 4; // border
    height += 1; // sunken title baseline

    [self setFrameSize: NSMakeSize([self frame].size.width, height)];
#endif
}

// What opens the menu of the titles that have no room in the strip. Drawn as text, as wide as it is easy to hit.
#define OVERFLOW_TITLE @"\u00BB"
#define OVERFLOW_WIDTH 24

- (NSRect) overflowRect {
    NSRect bounds = [self bounds];

    return NSMakeRect(MAX(NSMinX(bounds), NSMaxX(bounds) - OVERFLOW_WIDTH), 0, OVERFLOW_WIDTH, NSHeight(bounds));
}

// The first title that has no room, NSNotFound if all have. A title is shown whole or not at all: when one does not
// fit, the others have to leave room for the overflow button as well.
- (NSUInteger) overflowIndex {
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count];

    if ([self widthOfTitles] <= NSWidth([self bounds]))
        return NSNotFound;

    CGFloat end = NSMinX([self overflowRect]);
    NSRect border = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);

    for (i = 0; i < count; i++) {
        border = [self borderRectFromTitleRect: [self titleRectForItem: [items objectAtIndex: i]
                                                    previousBorderRect: border]];
        if (NSMaxX(border) > end)
            break;
    }
    return i;
}

- (void) drawRect: (NSRect) rect {
    NSRect bounds = [self bounds];
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count], overflowIndex = [self overflowIndex];
    NSRect previousBorderRect = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);
    NSPoint mouseLoc = [[NSApp currentEvent] locationInWindow];

    mouseLoc = [self convertPoint: mouseLoc fromView: nil];

    [[self graphicsStyle] drawMenuBarBackgroundInRect: bounds];

    for (i = 0; i < MIN(count, overflowIndex); i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        NSString *title = [self displayTitleForItem: item];
        NSRect titleRect = [self titleRectForItem: item
                               previousBorderRect: previousBorderRect];
        NSRect borderRect = [self borderRectFromTitleRect: titleRect];

        [[self graphicsStyle]
                drawMenuBarItemBorderInRect: borderRect
                                      hover: (i ==
                                              _selectedItemIndex) /*NSPointInRect(mouseLoc,borderRect)*/
                                   selected: (i == _selectedItemIndex)];

        titleRect.origin.x = borderRect.origin.x +
                             (NSWidth(borderRect) - NSWidth(titleRect)) / 2;
        titleRect.origin.y = borderRect.origin.y +
                             (NSHeight(borderRect) - NSHeight(titleRect)) / 2;

        if ([self isApplicationMenuItem: item])
            [title drawInRect: titleRect
                    withAttributes: [self boldTitleAttributesSelected:
                                                  (i == _selectedItemIndex)]];
        else
            [[self graphicsStyle] drawMenuBarItemText: title
                                               inRect: titleRect
                                                color: [self titleColorSelected: (i == _selectedItemIndex)]];

        previousBorderRect = borderRect;
    }

    if (overflowIndex != NSNotFound) {
        BOOL selected = _selectedItemIndex == count;
        NSRect button = [self overflowRect];
        NSSize size = [[self graphicsStyle] menuItemTextSize: OVERFLOW_TITLE];

        [[self graphicsStyle] drawMenuBarItemBorderInRect: button hover: selected selected: selected];
        [[self graphicsStyle] drawMenuBarItemText: OVERFLOW_TITLE
                                           inRect: NSMakeRect(NSMidX(button) - size.width / 2,
                                                              NSMidY(button) - size.height / 2, size.width, size.height)
                                            color: [self titleColorSelected: selected]];
    }
}

// A press on the strip where no menu title is drags a window that is movable by
// its background. Anything else tracks the menu as usual.
//
// A press that reaches a strip that is not on the screen any more (the event waited in the queue while the bar was
// ordered out) starts nothing: the menu it would open has no strip to open from, and its place, computed from the
// strip's frame in screen coordinates, is not where the window that would then be its parent is.
- (void) mouseDown: (NSEvent *) event {
    NSWindow *window = [self window];
    if (window == nil || ![window isVisible])
        return;

    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];

    if ([window isMovableByWindowBackground] && [self itemIndexAtPoint: point] == NSNotFound) {
        [window performWindowDragWithEvent: event];
        return;
    }
    [super mouseDown: event];
}

- (NSUInteger) itemIndexAtPoint: (NSPoint) point {
    NSRect ignored;

    return [self itemIndexAtPoint: point rect: &ignored];
}

// The number of items stands for the overflow button.
- (NSUInteger) itemIndexAtPoint: (NSPoint) point rect: (NSRect*) rect {
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count], overflowIndex = [self overflowIndex];
    NSRect border = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);

    if (overflowIndex != NSNotFound && NSMouseInRect(point, [self overflowRect], [self isFlipped])) {
        *rect = [self overflowRect];
        return count;
    }

    for (i = 0; i < MIN(count, overflowIndex); i++) {
        border = [self borderRectFromTitleRect: [self titleRectForItem: [items objectAtIndex: i]
                                                    previousBorderRect: border]];
        if (NSMouseInRect(point, border, [self isFlipped])) {
            *rect = border;
            return i;
        }
    }

    return NSNotFound;
}

- (void) positionBranchForSelectedItem: (NSWindow *) branch
                                screen: (NSScreen *) screen
{
    NSRect branchFrame = [branch frame];
    NSMenu *menu = [[(NSMenuWindow *) branch menuView] menu];
    NSRect screenVisible = menu != nil ? [menu _confinementRectOnScreen: screen] : [screen visibleFrame];
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count];
    NSRect previousBorderRect = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);
    NSRect itemRect = NSZeroRect;
    NSPoint topLeft = NSZeroPoint;

    if (_selectedItemIndex == count) {
        itemRect = [self overflowRect];

        topLeft = NSMakePoint(itemRect.origin.x, NSMaxY(itemRect));
    } else {
        for (i = 0; i < count; i++) {
            NSMenuItem *item = [items objectAtIndex: i];
            NSRect titleRect = [self titleRectForItem: item
                                   previousBorderRect: previousBorderRect];
            itemRect = [self borderRectFromTitleRect: titleRect];

            if (i == _selectedItemIndex) {
                topLeft = NSMakePoint(itemRect.origin.x, NSMaxY(itemRect));
                break;
            }

            previousBorderRect = itemRect;
        }
    }

    topLeft = [self convertPoint: topLeft toView: nil];
    topLeft = [[self window] convertBaseToScreen: topLeft];

    if (topLeft.y - branchFrame.size.height < NSMinY(screenVisible)) {
        topLeft = NSMakePoint(itemRect.origin.x, NSMinY(itemRect));

        topLeft = [self convertPoint: topLeft toView: nil];
        topLeft = [[self window] convertBaseToScreen: topLeft];

        topLeft.y += branchFrame.size.height;
    }

    if (topLeft.x + branchFrame.size.width > NSMaxX(screenVisible))
        topLeft.x = NSMaxX(screenVisible) - branchFrame.size.width;
    if (topLeft.x < NSMinX(screenVisible))
        topLeft.x = NSMinX(screenVisible);

    [branch setFrameTopLeftPoint: topLeft];
}

- (NSMenuView *) viewAtSelectedIndexPositionOnScreen: (NSScreen *) screen {
    NSArray *items = [self visibleItems];

    if (_selectedItemIndex == [items count]) {
        NSMenuWindow *branch =
                [[NSMenuWindow alloc] initWithMenu: [self menu]
                                   overflowAtIndex: [self overflowIndex]];

        [self positionBranchForSelectedItem: branch screen: screen];

        [branch orderFront: nil];
        return [branch menuView];
    }

    if (_selectedItemIndex < [items count]) {
        NSMenuItem *item = [items objectAtIndex: _selectedItemIndex];

        if ([item hasSubmenu]) {
            [[item submenu] _updateWithoutSubmenus];
            if ([[[item submenu] itemArray] count] > 0) {
                NSMenuWindow *branch =
                        [[NSMenuWindow alloc] initWithMenu: [item submenu]];

                [self positionBranchForSelectedItem: branch screen: screen];

                [branch orderFront: nil];
                return [branch menuView];
            }
        }
    }
    return nil;
}

@end
