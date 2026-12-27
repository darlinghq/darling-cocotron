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
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMainMenuView.h>
#import <AppKit/NSMenuView.h>
#import <AppKit/NSThemeFrame.h>
#import <AppKit/NSToolbarView.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import <AppKit/_NSWindowTabStripView.h>

@interface NSWindow (private)
- (BOOL) hasMainMenu;
+ (BOOL) hasMainMenuForStyleMask: (NSUInteger) styleMask;
+ (BOOL) _reservesMenuStripForStyleMask: (NSUInteger) styleMask;
- (void) _layerBackStandardWindowButtonsIfCovered;
@end

@interface NSView (NSThemeFrameLayers)
- (void) _createLayersInTreeIfNeeded;
@end

static void fillThemeBackground(NSWindow *window, NSRect rect) {
    NSColor *bg = [window backgroundColor];
    if (bg == nil)
        bg = [window isOpaque] ? [NSColor windowBackgroundColor] : [NSColor clearColor];
    if ([bg alphaComponent] < 1.0) {
        if (![window isOpaque]) {
            [bg setFill];
            NSRectFillUsingOperation(rect, NSCompositingOperationCopy);
        } else {
            [[NSColor windowBackgroundColor] setFill];
            NSRectFill(rect);
            if ([bg alphaComponent] > 0.0) {
                [bg setFill];
                NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
            }
        }
    } else {
        [bg setFill];
        NSRectFill(rect);
    }
}

// Defined in NSTitlebarAccessoryViewController.m
@interface NSTitlebarContainerView : NSView
@end
@interface NSTitlebarView : NSView
@end


@implementation NSThemeFrame

// The frame view is opaque when the window's background colour is opaque, whatever the window's
// own isOpaque says (black-box observation on macOS 10.14.4 and 26.7.3: windowBackgroundColor
// gives YES and clearColor or a translucent colour give NO, for opaque and non-opaque windows
// alike).
- (BOOL) isOpaque {
    NSColor *background = [[self window] backgroundColor];

    if (background == nil)
        return [[self window] isOpaque];
    return [background alphaComponent] >= 1.0;
}

- (NSWindowBorderType) windowBorderType {
    return _borderType;
}

- (void) setWindowBorderType: (NSWindowBorderType) borderType {
    _borderType = borderType;
    [self setNeedsDisplay: YES];
}

- (NSColor *) _borderColorForNSShowAllViews {
    return [NSColor yellowColor];
}

- (void) drawRect: (NSRect) rect {
    NSRect bounds = [self bounds];

    switch (_borderType) {
    case NSNoBorder:
        fillThemeBackground([self window], rect);
        return;

    case NSWindowToolTipBorderType:
        fillThemeBackground([self window], rect);
        [[NSColor blackColor] setFill];
        NSFrameRect(bounds);
        return;

    case NSWindowSheetBorderType:
        // A hairline around the sheet where its content leaves the frame uncovered. The window system draws the
        // sheet's frame and shadow; one that draws none (a compositor without decorations) leaves the sheet
        // without an edge over a background of its own colour. A raised button bevel (black on two sides) is a
        // look no current system has.
        fillThemeBackground([self window], rect);
        [[[NSColor blackColor] colorWithAlphaComponent: 0.25] setFill];
        NSRectFillUsingOperation(NSMakeRect(NSMinX(bounds), NSMinY(bounds), NSWidth(bounds), 1),
                                 NSCompositingOperationSourceOver);
        NSRectFillUsingOperation(NSMakeRect(NSMinX(bounds), NSMaxY(bounds) - 1, NSWidth(bounds), 1),
                                 NSCompositingOperationSourceOver);
        NSRectFillUsingOperation(NSMakeRect(NSMinX(bounds), NSMinY(bounds) + 1, 1, NSHeight(bounds) - 2),
                                 NSCompositingOperationSourceOver);
        NSRectFillUsingOperation(NSMakeRect(NSMaxX(bounds) - 1, NSMinY(bounds) + 1, 1, NSHeight(bounds) - 2),
                                 NSCompositingOperationSourceOver);
        return;
    }
    fillThemeBackground([self window], rect);
}

- (NSView *) _tabStrip {
    for (NSView *view in _subviews) {
        if ([view isKindOfClass: [_NSWindowTabStripView class]])
            return view;
    }
    return nil;
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    NSView *menuView = nil;
    NSToolbarView *toolbarView = nil;
    // The subview that holds the window's content view, which may be the
    // content view itself or a view wrapping it. Other subviews added to the
    // frame view are not the content, even when they come last.
    NSView *contentView = [[self window] contentView];
    while (contentView != nil && [contentView superview] != nil &&
           [contentView superview] != self)
        contentView = [contentView superview];
    if ([contentView superview] != self)
        contentView = nil;

    // tile the subviews, when/if we add titlebars and such do it here
    for (NSView *view in _subviews) {
        if ([view isKindOfClass: [NSMenuView class]])
            menuView = view;
        else if ([view isKindOfClass: [NSToolbarView class]])
            toolbarView = (NSToolbarView *) view;
    }

    // Any other subview follows its own autoresizing mask.
    for (NSView *view in [[_subviews copy] autorelease])
        if (view != contentView && view != menuView && view != toolbarView &&
            ![view isKindOfClass: [_NSWindowTabStripView class]])
            [view resizeWithOldSuperviewSize: oldSize];

    // subtracts menu height but not toolbar height
    NSRect contentFrame = [[[self window] class]
            contentRectForFrameRect: [self bounds]
                          styleMask: [[self window] styleMask]];

    // If the class thinks there is a menu but the instance does not want an
    // instance we need to add the menu height back to the content view as
    // contentRectForFrameRect subtracts it

    if ([[[self window] class]
                _reservesMenuStripForStyleMask: [[self window] styleMask]]) {
        if (![[self window] hasMainMenu])
            contentFrame.size.height += [NSMainMenuView menuHeight];
    } else if ([[self window] hasMainMenu]) {
        // and the other way round: the window carries the strip while the class reserves none (the strip is in
        // the main window only)
        contentFrame.size.height -= [NSMainMenuView menuHeight];
    }

    NSRect menuFrame = (menuView != nil) ? [menuView frame] : NSZeroRect;
    NSRect toolbarFrame =
            (toolbarView != nil) ? [toolbarView frame] : NSZeroRect;

    menuFrame.origin.y = NSMaxY(contentFrame);
    menuFrame.origin.x = contentFrame.origin.x;
    menuFrame.size.width = contentFrame.size.width;
    [menuView setFrame: menuFrame];

    toolbarFrame.origin.y = NSMaxY(contentFrame) - toolbarFrame.size.height;
    toolbarFrame.origin.x = contentFrame.origin.x;
    toolbarFrame.size.width = contentFrame.size.width;

    [toolbarView setFrame: toolbarFrame];
    [toolbarView layoutViews];

    // A hidden toolbar takes no room
    if (toolbarView != nil && ![toolbarView isHidden])
        contentFrame.size.height -= toolbarFrame.size.height;

    // Only a bar that is there takes room: a member resized before it has one
    // would keep the reduced content if it left again before getting it.
    NSView *tabStrip = [self _tabStrip];
    if (tabStrip != nil) {
        CGFloat tabBarHeight = [[self window] _tabBarHeight];
        [tabStrip setFrame: NSMakeRect(NSMinX(contentFrame),
                                       NSMaxY(contentFrame) - [self _tabStripTopInset] - tabBarHeight,
                                       NSWidth(contentFrame), tabBarHeight)];
        // A full-size content view extends under the bar.
        if (!([[self window] styleMask] & NSWindowStyleMaskFullSizeContentView))
            contentFrame.size.height -= tabBarHeight;
    }
    [contentView setFrame: contentFrame];
}

// Height of the title bar of a titled window: 22 points on macOS 10.14
// (32 on macOS 26). Measured as the difference between the frame and the
// content rect of a titled window (+frameRectForContentRect:styleMask:) on
// macOS 10.14.4 and 26.7.3.
static const CGFloat NSThemeFrameTitlebarHeight = 22;

- (BOOL) _updateTabStrip {
    _NSWindowTabStripView *strip = (_NSWindowTabStripView *) [self _tabStrip];
    BOOL shown = [[self window] _tabBarHeight] > 0;
    BOOL changes = shown != (strip != nil);

    if (changes && shown) {
        strip = [[[_NSWindowTabStripView alloc] initWithFrame: NSZeroRect] autorelease];
        [self addSubview: strip];
    } else if (changes) {
        [strip removeFromSuperview];
    }
    if (shown)
        [strip _tabsDidChange];
    return changes;
}

- (void) _redrawTabStrip {
    [(_NSWindowTabStripView *) [self _tabStrip] _titlesDidChange];
}

- (void) _forgetTabStripPointer {
    [(_NSWindowTabStripView *) [self _tabStrip] _forgetPointer];
}

// Only a full-size content view under a title bar that is not drawn leaves the
// buttons in this view's own top area, and a toolbar there is already below them.
- (CGFloat) _tabStripTopInset {
    NSWindow *window = [self window];

    for (NSView *view in _subviews) {
        if ([view isKindOfClass: [NSToolbarView class]] && ![view isHidden])
            return 0;
    }
    if (!([window styleMask] & NSWindowStyleMaskFullSizeContentView) ||
        ![window _hasInvisibleTitlebarForStyleMask: [window styleMask]])
        return 0;
    return NSThemeFrameTitlebarHeight;
}

// The standard buttons go at the top left of the title bar area, 7, 27 and 47
// points from the left edge and 3 points below the top, as on Mac OS X
// 10.14.4 (black-box: -[NSButton frame] of the window's buttons in window
// coordinates; macOS 26.7.3 puts its 14 point buttons at 9, 32 and 55, 9
// points below the top).
static NSRect standardButtonFrame(NSWindowButton kind, NSRect bounds) {
    return NSMakeRect(NSMinX(bounds) + 7 + 20 * kind, NSMaxY(bounds) - 3 - 16, 14, 16);
}

// QUIRK: a window's standard buttons are subviews of a title bar view, inside a title bar container view at the top of the
// frame view, also when the window manager draws the title bar: -[NSView superview] of a standard button is not nil.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2): the three buttons of a titled window share
// the superview of class NSTitlebarView, whose superview is an NSTitlebarContainerView in the frame view.
// Here that container is hidden while the window manager shows the title bar, because its place is outside the client
// area. Test: tests/appkit-window-standard-button-superview.m
- (NSView *) _hiddenTitlebarView {
    if (_titlebarContainer == nil) {
        NSRect bounds = [self bounds];
        _titlebarContainer = [[[NSTitlebarContainerView alloc]
                initWithFrame: NSMakeRect(NSMinX(bounds), NSMaxY(bounds) - NSThemeFrameTitlebarHeight, NSWidth(bounds),
                                          NSThemeFrameTitlebarHeight)] autorelease];
        [_titlebarContainer setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
        NSTitlebarView *titlebar = [[[NSTitlebarView alloc] initWithFrame: [_titlebarContainer bounds]] autorelease];
        [titlebar setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [_titlebarContainer addSubview: titlebar];
        [_titlebarContainer setHidden: YES];
        [self addSubview: _titlebarContainer positioned: NSWindowBelow relativeTo: nil];
    }
    return [[_titlebarContainer subviews] objectAtIndex: 0];
}

- (void) _updateStandardWindowButtons {
    NSWindow *window = [self window];
    if (window == nil || _updatingStandardButtons)
        return;
    _updatingStandardButtons = YES;
    BOOL shown = [window _hasInvisibleTitlebarForStyleMask: [window styleMask]];
    NSView *holder = nil;
    // Below the menu strip, where the window has one. A strip that comes or goes later resizes the frame view
    // without moving its subviews.
    NSRect area = [self bounds];
    if (shown && [window hasMainMenu])
        area.size.height -= [NSMainMenuView menuHeight];

    for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++) {
        NSButton *button = [window standardWindowButton: kind];
        if (button == nil)
            continue;
        NSView *superview = [button superview];
        if (!shown) {
            // The window manager shows the title bar: the buttons wait in the hidden title bar view.
            if (superview == nil || superview == self) {
                if (holder == nil)
                    holder = [self _hiddenTitlebarView];
                [button setFrame: standardButtonFrame(kind, [holder bounds])];
                [button setAutoresizingMask: NSViewMaxXMargin | NSViewMinYMargin];
                [holder addSubview: button];
            }
        } else if (superview == nil || (_titlebarContainer != nil && [superview isDescendantOf: _titlebarContainer])) {
            // Placed once: the application may move them afterwards.
            [button setFrame: standardButtonFrame(kind, area)];
            [button setAutoresizingMask: NSViewMaxXMargin | NSViewMinYMargin];
            [self addSubview: button positioned: NSWindowAbove relativeTo: nil];
        }
    }
    _updatingStandardButtons = NO;
    if (shown)
        [window _layerBackStandardWindowButtonsIfCovered];
}

// The native window of a layer-backed view, or of an OpenGL context, covers what views without a layer draw in the
// window's backing store, also the standard buttons of a window that shows no title bar of its own. macOS keeps them
// above the content, so they are given layers, and with them native windows stacked in view order. The buttons in the
// hidden title bar view are not shown and stay as they are.
// Test: tests/appkit-window-buttons-over-layer-content.m
- (void) _layerBackStandardWindowButtons {
    Class buttonClass = NSClassFromString(@"NSStandardWindowButton");
    for (NSView *view in [[_subviews copy] autorelease]) {
        if ([view isKindOfClass: buttonClass] && [view layer] == nil) {
            [view _createLayersInTreeIfNeeded];
            [view setNeedsDisplay: YES];
        }
    }
}

// The buttons stay in front of the content, also of a content view set after
// they were shown.
// QUIRK: the frame view answers the private -_updateMouseTracking, which applications send to it after they change the
// window. Not documented. Evidence: black-box observation on Mac OS X 10.14.4 (tier 2, runtime queries only): NSThemeFrame
// responds to it, the frame view of a titled window is an NSThemeFrame, and the message returns normally. Here it makes the
// window collect its tracking areas again the next time it needs them, as a frame change does.
// Test: tests/appkit-theme-frame-update-mouse-tracking.m
- (void) _updateMouseTracking {
    [[self window] _invalidateTrackingAreas];
}

- (void) didAddSubview: (NSView *) subview {
    [super didAddSubview: subview];

    Class buttonClass = NSClassFromString(@"NSStandardWindowButton");
    if ([subview isKindOfClass: buttonClass])
        return;
    // A content view set later must not cover the tab bar.
    NSView *tabStrip = [self _tabStrip];
    if (tabStrip != nil && subview != tabStrip) {
        [self addSubview: tabStrip positioned: NSWindowAbove relativeTo: nil];
        // So does its native window, which it has over layer-backed content.
        [[self window] _restackSubWindows];
    }
    for (NSView *view in [[_subviews copy] autorelease])
        if ([view isKindOfClass: buttonClass])
            [self addSubview: view positioned: NSWindowAbove relativeTo: nil];
}


// Whether a press that reached the frame view moves the window. That is a
// press on the window background, or on a view that does not handle it and
// lets the window move (-mouseDownCanMoveWindow), in a window that is movable
// by its background, or in the title bar area of a window that shows no
// title bar, where the application's content covers the title bar.
- (BOOL) _mouseDownMovesWindow: (NSEvent *) event {
    NSWindow *window = [self window];
    if (![window isMovable])
        return NO;

    NSPoint location = [event locationInWindow];
    NSView *hit = [self hitTest: location];
    if (hit != nil && hit != self && ![hit mouseDownCanMoveWindow])
        return NO;

    if ([window isMovableByWindowBackground])
        return YES;

    NSPoint point = [self convertPoint: location fromView: nil];
    CGFloat strip = [window hasMainMenu] ? [NSMainMenuView menuHeight] : 0;
    return [window _hasInvisibleTitlebarForStyleMask: [window styleMask]] &&
           point.y >= NSMaxY([self bounds]) - strip - NSThemeFrameTitlebarHeight;
}

// The frame view is the window's own chrome: the press that activates a window
// and lands on it, in the title bar area or on the background of a window that is
// movable by it, drags the window at once, as pressing the title bar of an inactive
// window does on macOS, instead of only activating it.
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (void) mouseDown: (NSEvent *) event {
    // A click that reaches the background either moves the window or goes
    // on up the responder chain.
    if (![self _mouseDownMovesWindow: event]) {
        [super mouseDown: event];
        return;
    }

    [[self window] performWindowDragWithEvent: event];
}

@end
