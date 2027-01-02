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
    return _applicationName != nil && item == [[self visibleItems] firstObject];
}

- (NSString *) displayTitleForItem: (NSMenuItem *) item {
    return [self isApplicationMenuItem: item] ? _applicationName : [item _mainMenuTitle];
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

static void drawSunkenBorder(NSRect rect) {
    NSRect rects[5];
    NSColor *colors[5];

    rects[0] = rect;
    rects[0].size.width = 1;
    colors[0] = [NSColor darkGrayColor];
    rects[1] = rect;
    rects[1].size.height = 1;
    colors[1] = [NSColor darkGrayColor];
    rects[2] = rect;
    rects[2].origin.x = NSMaxX(rect) - 1;
    rects[2].size.width = 1;
    colors[2] = [NSColor whiteColor];
    rects[3] = rect;
    rects[3].origin.y = NSMaxY(rect) - 1;
    rects[3].size.height = 1;
    colors[3] = [NSColor whiteColor];
    rects[4] = NSInsetRect(rect, 1, 1);
    colors[4] = [NSColor controlColor];

    NSRectFillListWithColors(rects, colors, 5);
}

- (NSImage *) overflowImage {
    return [[self window] isKeyWindow]
                   ? [NSImage imageNamed: @"NSMenuViewDoubleRightArrow"]
                   : [NSImage imageNamed: @"NSMenuViewDoubleRightArrowGray"];
}

- (NSRect) overflowRect {
    NSRect bounds = [self bounds];
    NSImage *image = [self overflowImage];
    NSSize size = [image size];
    NSRect rect = NSInsetRect(NSMakeRect(0, 0, size.width, bounds.size.height),
                              -3, 0);

    rect.origin.x = NSMaxX(bounds) - rect.size.width;

    return rect;
}

- (void) drawRect: (NSRect) rect {
    NSRect bounds = [self bounds];
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count];
    NSRect previousBorderRect = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);
    BOOL overflow = NO;
    NSPoint mouseLoc = [[NSApp currentEvent] locationInWindow];

    mouseLoc = [self convertPoint: mouseLoc fromView: nil];

    [[self graphicsStyle] drawMenuBarBackgroundInRect: bounds];

    for (i = 0; i < count; i++) {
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

        if (NSMaxX(borderRect) > NSMaxX(bounds)) {
            overflow = YES;
            break;
        }
    }

    if (overflow) {
        NSImage *image = [self overflowImage];
        NSSize size = [image size];
        NSRect rect = [self overflowRect];
        NSPoint origin;
        NSRect fill = rect;

        BOOL dark = [self isDark];

        // The dark controlColor is translucent and would let the title below show through.
        [(dark ? [NSColor mainMenuBarColor] : [NSColor controlColor]) setFill];
        fill.origin.x -= 4;
        fill.size.width += 4;
        NSRectFill(fill);

        if (_selectedItemIndex == count) {
            if (dark)
                [[self graphicsStyle] drawMenuBarItemBorderInRect: rect hover: NO selected: YES];
            else
                drawSunkenBorder(rect);
        }

        origin = rect.origin;
        origin.x += 3;
        origin.y += floor((rect.size.height - size.height) / 2);
        if (dark) // the arrow is black, or grey in a window that is not the key window
            image = [image _imageByApplyingTintColor: [NSColor colorWithCalibratedWhite: 1 alpha: [[self window] isKeyWindow] ? 1 : 0.5]];
        [image compositeToPoint: origin operation: NSCompositeSourceOver];
    }
}

- (NSUInteger) overflowIndex {
    NSRect bounds = [self bounds];
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count];
    NSRect previousBorderRect = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        NSRect titleRect = [self titleRectForItem: item
                               previousBorderRect: previousBorderRect];
        NSRect borderRect = [self borderRectFromTitleRect: titleRect];

        if (NSMaxX(borderRect) > NSMaxX(bounds))
            return i;

        previousBorderRect = borderRect;
    }

    return NSNotFound;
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
    NSUInteger result = NSNotFound;
    NSRect bounds = [self bounds];
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count];
    NSRect previousBorderRect = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);
    BOOL overflow = NO;

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        NSRect titleRect = [self titleRectForItem: item
                               previousBorderRect: previousBorderRect];
        NSRect borderRect = [self borderRectFromTitleRect: titleRect];

        if (NSMaxX(borderRect) > NSMaxX(bounds))
            overflow = YES;

        if (NSMouseInRect(point, borderRect, [self isFlipped]))
            result = i;

        previousBorderRect = borderRect;
    }

    if (overflow) {
        if (NSMouseInRect(point, [self overflowRect], [self isFlipped]))
            return count;
    }

    return result;
}

- (NSUInteger) itemIndexAtPoint: (NSPoint) point rect: (NSRect*) rect {
    NSUInteger result = NSNotFound;
    NSRect bounds = [self bounds];
    NSArray *items = [self visibleItems];
    NSUInteger i, count = [items count];
    NSRect previousBorderRect = NSMakeRect(BAR_LEADING_INSET, 0, 0, 0);
    BOOL overflow = NO;

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        NSRect titleRect = [self titleRectForItem: item
                               previousBorderRect: previousBorderRect];
        NSRect borderRect = [self borderRectFromTitleRect: titleRect];

        if (NSMaxX(borderRect) > NSMaxX(bounds))
            overflow = YES;

        if (NSMouseInRect(point, borderRect, [self isFlipped])) {
            *rect = borderRect;
            result = i;
        }

        previousBorderRect = borderRect;
    }

    if (overflow) {
        if (NSMouseInRect(point, [self overflowRect], [self isFlipped])) {
            *rect = [self overflowRect];
            return count;
        }
    }

    return result;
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
