/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSAccessibility.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMutableParagraphStyle.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTrackingArea.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindowTab.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import "NSImage+TemplateDrawing.h"
#import "NSStringDrawer.h"
#import <AppKit/_NSWindowTabStripView.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

// macOS 15.8.3: the close button is square, this far from the tab's leading edge.
static const CGFloat closeSize = 16, closeMargin = 5;

// A closable window's tab has the button when it fits, with the margin on both sides.
static BOOL hasCloseButton(NSWindow *window, NSRect tab) {
    return ([window styleMask] & NSWindowStyleMaskClosable) != 0 && NSWidth(tab) >= closeSize + 2 * closeMargin;
}

// macOS 15.8.3: a third of the colour's own alpha.
static void fadeColors(NSMutableAttributedString *title) {
    NSRange run;

    for (NSUInteger i = 0; i < [title length]; i = NSMaxRange(run)) {
        NSColor *color = [title attribute: NSForegroundColorAttributeName atIndex: i effectiveRange: &run];

        if (color == nil)
            color = [NSColor controlTextColor];
        [title addAttribute: NSForegroundColorAttributeName
                      value: [color colorWithAlphaComponent: [color alphaComponent] * 0.33] ?: color
                      range: run];
    }
}

@interface NSApplication (NewTabTarget)
- (id) _targetForAction: (SEL) action startingInWindow: (NSWindow *) window;
@end

@interface NSObject (NewTab)
- (void) newWindowForTab: (id) sender;
@end

// macOS 15.8.3: centred in height, this far from the trailing edge of the tab.
static const CGFloat accessoryMargin = 4;

static NSSize accessorySize(NSView *view) {
    NSSize size = [view fittingSize], own = [view frame].size;
    return NSMakeSize(size.width > 0 ? size.width : own.width, size.height > 0 ? size.height : own.height);
}

@implementation _NSWindowTabStripView

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil) {
        [self setAccessibilityElement: YES];
        [self setAccessibilityRole: NSAccessibilityTabGroupRole];
    }
    return self;
}

- (NSArray *) _windows {
    return [[[self window] _tabGroupIfMade] windows];
}

- (void) dealloc {
    [_toolTips release];
    [super dealloc];
}

- (void) _updateToolTips {
    // The list retains the windows, and one of them may be changing its title in its -dealloc.
    @autoreleasepool {
        NSArray *windows = [self _windows];
        NSUInteger count = [windows count];
        NSMutableDictionary *toolTips = [NSMutableDictionary dictionary];

        for (NSUInteger i = 0; i < count; i++) {
            NSString *toolTip = [[[windows objectAtIndex: i] tab] toolTip];
            if ([toolTip length] > 0)
                [toolTips setObject: toolTip forKey: [NSValue valueWithRect: [self _rectForTabAtIndex: i count: count]]];
        }
        // Setting them again would dismiss the one that shows.
        if ([toolTips isEqual: _toolTips])
            return;
        [_toolTips release];
        _toolTips = [toolTips copy];
        [self removeAllToolTips];
        for (NSValue *tab in _toolTips)
            [self addToolTipRect: [tab rectValue] owner: [_toolTips objectForKey: tab] userData: NULL];
    }
}

- (void) _titlesDidChange {
    [self _layOutTabs];
    [self setNeedsDisplay: YES];
}

// The views of all tabs are in the bar that shows, that of the selected window.
- (void) _updateAccessories {
    NSWindow *window = [self window];
    if ([[window _tabGroupIfMade] selectedWindow] != window)
        return;
    @autoreleasepool {
        NSArray *windows = [self _windows];
        NSUInteger count = [windows count];
        NSMutableArray *views = [NSMutableArray array];

        for (NSUInteger i = 0; i < count; i++) {
            NSView *view = [[[windows objectAtIndex: i] tab] accessoryView];
            NSRect tab = [self _rectForTabAtIndex: i count: count];
            NSSize size = view != nil ? accessorySize(view) : NSZeroSize;

            // Darling's choice, macOS was not measured: none when it would cover the close button.
            if (view == nil || NSWidth(tab) < size.width + accessoryMargin + closeSize + 2 * closeMargin)
                continue;
            [views addObject: view];
            if ([view superview] != self)
                [self addSubview: view];
            // The view's own code has removed this bar.
            if ([self window] != window) {
                [view removeFromSuperview];
                return;
            }
            NSRect frame = [self _placeRect: NSMakeRect(NSMaxX(tab) - accessoryMargin - size.width,
                                                        floor(NSMidY(tab) - size.height / 2), size.width, size.height)
                                     inRect: tab];
            frame.origin.x = floor(NSMinX(frame));
            [view setFrame: frame];
        }
        for (NSView *view in [[[self subviews] copy] autorelease]) {
            if ([view superview] == self && [views indexOfObjectIdenticalTo: view] == NSNotFound)
                [view removeFromSuperview];
        }
    }
}

- (void) _layOutTabs {
    // Moving an accessory view runs application code, which may remove this bar.
    [[self retain] autorelease];
    [self _updateToolTips];
    [self _updateAccessories];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _layOutTabs];
}

- (void) _updatePlus {
    // The lookup asks application code, which may remove this bar.
    [[self retain] autorelease];
    BOOL shows = [self _newTabTarget] != nil;

    if (shows != _showsPlus) {
        _showsPlus = shows;
        [self _layOutTabs];
        [self setNeedsDisplay: YES];
    }
}

// The button is also decided here: -[NSWindow display] draws without sending -viewWillDraw.
- (void) _tabsDidChange {
    [self _updatePlus];
    [self _layOutTabs];
    [self setAccessibilityLabel: [NSString stringWithFormat: @"Tab bar, %lu tabs.",
                                                            (unsigned long) [[self _windows] count]]];
    [self setNeedsDisplay: YES];
}

// macOS 15.8.3: square, at the trailing end of the bar, when newWindowForTab: has a target from this window on.
- (id) _newTabTarget {
    return [NSApp _targetForAction: @selector(newWindowForTab:) startingInWindow: [self window]];
}

// Rectangles are worked out for left to right. In the other direction everything is mirrored, as on macOS 15.8.3.
- (NSRect) _placeRect: (NSRect) rect inRect: (NSRect) outer {
    if ([self userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft)
        rect.origin.x = NSMinX(outer) + NSMaxX(outer) - NSMaxX(rect);
    return rect;
}

- (NSRect) _closeRectInTab: (NSRect) tab {
    NSRect rect = NSMakeRect(NSMinX(tab) + closeMargin, floor(NSMidY(tab) - closeSize / 2), closeSize, closeSize);
    return [self _placeRect: rect inRect: tab];
}

- (NSRect) _plusRect {
    NSRect bounds = [self bounds];
    CGFloat width = _showsPlus ? MIN(NSHeight(bounds), NSWidth(bounds)) : 0;

    return [self _placeRect: NSMakeRect(NSMaxX(bounds) - width, NSMinY(bounds), width, NSHeight(bounds))
                     inRect: bounds];
}

// Equal widths. Both edges are floored, so neighbouring tabs share one.
- (NSRect) _rectForTabAtIndex: (NSUInteger) index count: (NSUInteger) count {
    NSRect bounds = [self bounds];
    CGFloat width = NSWidth(bounds) - NSWidth([self _plusRect]);
    CGFloat left = floor(width * index / count);
    CGFloat right = floor(width * (index + 1) / count);

    return [self _placeRect: NSMakeRect(NSMinX(bounds) + left, NSMinY(bounds), right - left, NSHeight(bounds))
                     inRect: bounds];
}

- (void) viewWillDraw {
    [self _updatePlus];
    [super viewWillDraw];
}

- (void) drawRect: (NSRect) rect {
    NSArray *windows = [self _windows];
    NSUInteger count = [windows count];
    NSWindow *selected = [[[self window] _tabGroupIfMade] selectedWindow];
    NSWindow *hovered = [self _hoveredWindow];
    NSGraphicsStyle *style = [self graphicsStyle];
    NSMutableParagraphStyle *paragraph = [[[NSMutableParagraphStyle alloc] init] autorelease];

    [paragraph setAlignment: NSCenterTextAlignment];
    [paragraph setLineBreakMode: NSLineBreakByTruncatingTail];
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill([self bounds]);

    for (NSUInteger i = 0; i < count; i++) {
        NSWindow *window = [windows objectAtIndex: i];
        NSRect tab = [self _rectForTabAtIndex: i count: count];

        // The strip's own look is the lighter one; the style's selected look is darker than it.
        if (window == selected)
            [style drawTabStripInRect: NSInsetRect(tab, 1, 3)];
        else if (i > 0 && [windows objectAtIndex: i - 1] != selected) {
            [[NSColor separatorColor] setFill];
            NSRect line = NSMakeRect(NSMinX(tab), NSMinY(tab) + 6, 1, NSHeight(tab) - 12);
            NSRectFillUsingOperation([self _placeRect: line inRect: tab], NSCompositingOperationSourceOver);
        }

        NSColor *color = window == selected ? [NSColor controlTextColor] : [NSColor secondaryLabelColor];
        NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
                [NSFont systemFontOfSize: [NSFont smallSystemFontSize]], NSFontAttributeName,
                color, NSForegroundColorAttributeName, nil];
        // An attributed title keeps its own font and colours, paler while the tab is not selected.
        NSAttributedString *own = [[window tab] attributedTitle];
        NSMutableAttributedString *label = own != nil
                ? [[own mutableCopy] autorelease]
                : [[[NSMutableAttributedString alloc] initWithString: [[window tab] title]
                                                          attributes: attributes] autorelease];
        if (own != nil && window != selected)
            fadeColors(label);
        [label addAttribute: NSParagraphStyleAttributeName value: paragraph range: NSMakeRange(0, [label length])];
        CGFloat height = [label size].height;
        // The title stays centred and clear of the close button and the accessory view.
        CGFloat inset = hasCloseButton(window, tab) ? closeSize + 2 * closeMargin : 8;
        NSView *accessory = [[window tab] accessoryView];
        if (accessory != nil && [accessory superview] == self)
            inset = MAX(inset, NSWidth([accessory frame]) + 2 * accessoryMargin);
        CGFloat width = NSWidth(tab) - 2 * inset;

        // -drawInRect: does not truncate here.
        if (width > 0)
            [label _clipAndDrawInRect: NSMakeRect(NSMinX(tab) + inset, floor(NSMidY(tab) - height / 2), width, height)
                        lineBreakMode: NSLineBreakByTruncatingTail];
        if (window == hovered && hasCloseButton(window, tab))
            [[NSImage imageNamed: NSImageNameStopProgressTemplate] _drawTemplateInRect: NSInsetRect([self _closeRectInTab: tab], 4, 4)
                                                                                color: color
                                                                             fraction: 1];
    }
    if (_showsPlus)
        [[NSImage imageNamed: NSImageNameAddTemplate] _drawTemplateInRect: NSInsetRect([self _plusRect], 5, 6)
                                                                    color: [NSColor secondaryLabelColor]
                                                                 fraction: 1];
}

// The group's window whose tab has the point, nil outside every tab.
- (NSWindow *) _windowAtPoint: (NSPoint) point tab: (NSRect *) tab {
    NSArray *windows = [self _windows];
    NSUInteger count = [windows count];

    for (NSUInteger i = 0; i < count; i++) {
        NSRect rect = [self _rectForTabAtIndex: i count: count];

        if (NSMouseInRect(point, rect, [self isFlipped])) {
            if (tab != NULL)
                *tab = rect;
            return [windows objectAtIndex: i];
        }
    }
    return nil;
}

// The window whose close button has the point.
- (NSWindow *) _windowToCloseAtPoint: (NSPoint) point {
    NSRect tab = NSZeroRect;
    NSWindow *window = [self _windowAtPoint: point tab: &tab];

    return hasCloseButton(window, tab) && NSMouseInRect(point, [self _closeRectInTab: tab], [self isFlipped]) ? window : nil;
}

- (NSWindow *) _hoveredWindow {
    if (!_pointerInside)
        return nil;
    return [self _windowAtPoint: [self convertPoint: _pointer fromView: nil] tab: NULL];
}

- (void) _setPointer: (NSPoint) point inside: (BOOL) inside {
    NSWindow *before = [self _hoveredWindow];

    _pointer = point;
    _pointerInside = inside;
    if ([self _hoveredWindow] != before)
        [self setNeedsDisplay: YES];
}

// Retains no window: a member ordered out from its -dealloc gets here.
- (void) _forgetPointer {
    if (_pointerInside)
        [self setNeedsDisplay: YES];
    _pointerInside = NO;
}

- (void) mouseEntered: (NSEvent *) event {
    [self _setPointer: [event locationInWindow] inside: YES];
}

- (void) mouseMoved: (NSEvent *) event {
    [self _setPointer: [event locationInWindow] inside: YES];
}

- (void) mouseExited: (NSEvent *) event {
    [self _forgetPointer];
}

// One area over whatever shows of the bar. It retains its owner, so it goes when the bar leaves its window.
- (void) viewWillMoveToWindow: (NSWindow *) window {
    if (window == nil) {
        for (NSTrackingArea *area in [self trackingAreas])
            [self removeTrackingArea: area];
        [_toolTips release];
        _toolTips = nil;
    } else if ([[self trackingAreas] count] == 0) {
        NSTrackingArea *area = [[NSTrackingArea alloc]
                initWithRect: NSZeroRect
                     options: NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways |
                              NSTrackingInVisibleRect
                       owner: self
                    userInfo: nil];

        [self addTrackingArea: area];
        [area release];
    }
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (void) _selectWindow: (NSWindow *) target {
    // Selecting hides this window and runs application code, which may close any of these.
    [[self retain] autorelease];
    NSWindow *window = [[[self window] retain] autorelease];
    NSWindowTabGroup *group = [[[window _tabGroupIfMade] retain] autorelease];
    BOOL wasKey = [window isKeyWindow];

    [group setSelectedWindow: target];
    if (wasKey && target != window && [group selectedWindow] == target)
        [target makeKeyAndOrderFront: nil];
}

// As on macOS the press selects, wherever the button is let go. The close button waits for the release.
- (void) mouseDown: (NSEvent *) event {
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSWindow *target = [self _windowAtPoint: point tab: NULL];

    // Only a button that shows can be pressed.
    _pressedClose = target == [self _hoveredWindow] ? [self _windowToCloseAtPoint: point] : nil;
    _pressedPlus = NSMouseInRect(point, [self _plusRect], [self isFlipped]);
    if (target != nil && _pressedClose == nil)
        [self _selectWindow: target];
}

- (void) mouseUp: (NSEvent *) event {
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSWindow *target = [self _windowToCloseAtPoint: point];
    NSWindow *pressed = _pressedClose;
    BOOL makesTab = _pressedPlus && NSMouseInRect(point, [self _plusRect], [self isFlipped]);

    _pressedClose = nil;
    _pressedPlus = NO;
    // Darling's choice, macOS was not measured: the button fires on the release, inside it.
    if (makesTab) {
        // Application code may remove this bar.
        [[self retain] autorelease];
        [[self _newTabTarget] newWindowForTab: [self window]];
        return;
    }
    if (target == nil || target != pressed)
        return;

    // Closing runs application code, which may remove this bar and close any of these.
    [[self retain] autorelease];
    [[target retain] autorelease];

    [target performClose: self];
    // Darling's choice, macOS was not measured: a tab that stays to ask a question in a sheet is selected.
    if ([target attachedSheet] == nil || ![[self _windows] containsObject: target])
        return;
    [self _selectWindow: target];
    // It was placed on the hidden window, which takes the frame of the shown one only now.
    [target _setSheetOriginAndFront];
    [[target attachedSheet] makeKeyWindow];
}

@end
