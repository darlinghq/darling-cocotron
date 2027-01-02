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

#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>

#import <AppKit/NSApplication.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenu+Private.h>
#import <AppKit/DarlingMenuPresenter.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSMenuView.h>
#import <AppKit/NSMenuWindow.h>
#import <AppKit/NSMainMenuView.h>
#import <AppKit/NSSubmenuView.h>
#import <AppKit/NSKeyEquivalentMatching.h>
#import "../NSEventQueue.h"
#import <AppKit/NSWindow.h>
#import <AppKit/NSScreen.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSKeyedArchiver.h>
#import <objc/runtime.h>

const NSNotificationName NSMenuWillSendActionNotification = @"NSMenuWillSendActionNotification";
const NSNotificationName NSMenuDidSendActionNotification = @"NSMenuDidSendActionNotification";
const NSNotificationName NSMenuDidBeginTrackingNotification = @"NSMenuDidBeginTrackingNotification";
const NSNotificationName NSMenuDidEndTrackingNotification = @"NSMenuDidEndTrackingNotification";
const NSNotificationName NSMenuDidAddItemNotification = @"NSMenuDidAddItemNotification";
const NSNotificationName NSMenuDidRemoveItemNotification = @"NSMenuDidRemoveItemNotification";
const NSNotificationName NSMenuDidChangeItemNotification = @"NSMenuDidChangeItemNotification";

// Not declared in a public header.
APPKIT_EXPORT const NSNotificationName NSMenuDidCompleteInteractionNotification;
const NSNotificationName NSMenuDidCompleteInteractionNotification = @"NSMenuDidCompleteInteractionNotification";
NSString *const _NSFontMenuName = @"Font";
NSString *const _NSHelpMenuName = @"Help";
NSString *const _NSMainMenuName = @"Application";
NSString *const _NSRecentDocumentsMenuName = @"Recents";
NSString *const _NSServicesMenuName = @"Services";
NSString *const _NSWindowsMenuName = @"Window";

// Private: keys of the options of a pop-up menu shown for a pop-up button
// that a client draws itself: the button's bounds on the screen (an NSValue
// of an NSRect), the offset of the label in it (an NSValue of an NSSize), its
// control size (an NSNumber) and the kind of button drawn (WebKit gives an
// empty string for a button styled by the page). The strings were read from
// the exported constants on macOS 26.7.3 and 10.14.4 (black-box observation).
NSString *const NSPopUpMenuPopupButtonBounds = @"NSPopUpMenuPopupButtonBounds";
NSString *const NSPopUpMenuPopupButtonLabelOffset = @"NSPopUpMenuPopupButtonLabelOffset";
NSString *const NSPopUpMenuPopupButtonSize = @"NSPopUpMenuPopupButtonSize";
NSString *const NSPopUpMenuPopupButtonWidget = @"NSPopUpMenuPopupButtonWidget";

// Defined in NSMenuView.m
extern void _NSMenuCancelTracking(NSMenu *menu);
extern id _NSMenuTrackingBegin(NSMenu *menu);
extern void _NSMenuTrackingEnd(id session);
extern BOOL _NSMenuTrackingCancelRequested(id session);

static id<DarlingMenuPresenter> menuPresenter;

void DarlingSetMenuPresenter(id<DarlingMenuPresenter> presenter) {
    menuPresenter = presenter;
}

id<DarlingMenuPresenter> DarlingGetMenuPresenter(void) {
    return menuPresenter;
}

BOOL DarlingMenuPresentationCancelled(id session) {
    return _NSMenuTrackingCancelRequested(session);
}

#import <AppKit/NSFont.h>
#import <AppKit/NSPrivateConstants.h>
#import "NSWeakOwner.h"

@interface NSApplication (ModalActionSearch)
- (id) _searchForAction: (SEL) action window: (NSWindow *) window sender: (id) sender;
- (BOOL) _isModalWindowOrItsSheet: (NSWindow *) window;
@end

static BOOL isInMainMenu(NSMenuItem *item) {
    NSMenu *menu = [item menu];

    while ([menu supermenu] != nil)
        menu = [menu supermenu];
    return menu != nil && menu == [NSApp mainMenu];
}

static NSWindow *windowOfTarget(id target) {
    if ([target isKindOfClass: [NSWindow class]])
        return target;
    if ([target isKindOfClass: [NSView class]])
        return [target window];
    if ([target isKindOfClass: [NSWindowController class]])
        return [target window];
    if ([target isKindOfClass: [NSViewController class]])
        return [target isViewLoaded] ? [[target view] window] : nil;
    return nil;
}

// While a modal session runs, an item of the main menu is usable only when its action lands in the modal window (or a
// sheet on it, or a window that works when modal). Returns whether the gate applies to the item; *target is then the
// receiver that passes it (nil when none does). A nil target is looked up in the responder chain of the key window
// when that is such a window, else of the modal window, never in the application, its delegate or the documents.
static BOOL modalGateTarget(NSMenuItem *item, id *target) {
    NSWindow *modalWindow = [NSApp modalWindow];

    if (modalWindow == nil || !isInMainMenu(item))
        return NO;

    id explicit = [item target];

    if (explicit == nil) {
        NSWindow *key = [NSApp keyWindow];
        BOOL keyWorks = key != nil && ([NSApp _isModalWindowOrItsSheet: key] || [key worksWhenModal]);

        *target = [NSApp _searchForAction: [item action] window: keyWorks ? key : modalWindow sender: item];
        return YES;
    }

    NSWindow *window = windowOfTarget(explicit);

    if ((window != nil && [NSApp _isModalWindowOrItsSheet: window]) ||
        ([explicit respondsToSelector: @selector(worksWhenModal)] && [explicit worksWhenModal]))
        *target = explicit;
    else
        *target = nil;
    return YES;
}

#if __BLOCKS__
static const char paletteHandlerKey;
#endif

@interface NSMenu ()
- (NSMenuPresentationStyle) _presentationStyle;
- (void) _setPresentationStyle: (NSMenuPresentationStyle) style;
- (NSMenuSelectionMode) _selectionMode;
- (void) _setSelectionMode: (NSMenuSelectionMode) mode;
- (NSArray *) _selectedItems;
- (void) _setSelectedItems: (NSArray *) selectedItems;
@end

@implementation NSMenu

// Every item property can change in a -menuNeedsUpdate: callback. macOS reports more bits than these six; they are
// the ones of NSMenuProperties.
static const NSMenuProperties NSMenuAllProperties =
        NSMenuPropertyItemTitle |
        NSMenuPropertyItemAttributedTitle |
        NSMenuPropertyItemKeyEquivalent |
        NSMenuPropertyItemImage |
        NSMenuPropertyItemEnabled |
        NSMenuPropertyItemAccessibilityDescription;

// QUIRK: outside the delegate's -menuNeedsUpdate: the method raises NSGenericException instead of answering 0 (the
// documentation says it may only be called from there): also from other menu callbacks such as
// -menuHasKeyEquivalent:forEvent:target:action:, after -update, and on a copy. Evidence: black-box observation on
// macOS 10.14.4 and 26.7.3 (tier 2).
// Test: appkit-menu-properties-to-update (outside a menu callback raises NSGenericException)
- (NSMenuProperties) propertiesToUpdate {
    NSMenuProperties properties = NS_EXTRA(NSMenu, self)->_propertiesToUpdate;

    if (properties == 0)
        [NSException raise: NSGenericException
                    format: @"The method propertiesToUpdate was called from outside of a menu callback.  "
                             "This method may only be called from within -menuNeedsUpdate:."];
    return properties;
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSMenu, showsStateColumn, _showsStateColumn, BOOL, showsStateColumn, setShowsStateColumn:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSMenu, allowsContextMenuPlugIns, _allowsContextMenuPlugIns, BOOL, allowsContextMenuPlugIns, setAllowsContextMenuPlugIns:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSMenu, automaticallyInsertsWritingToolsItems, _automaticallyInsertsWritingToolsItems, BOOL, automaticallyInsertsWritingToolsItems, setAutomaticallyInsertsWritingToolsItems:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSMenu, minimumWidth, _minimumWidth, CGFloat, minimumWidth, setMinimumWidth:)

- (NSFont *) font {
    NSFont *font = NS_EXTRA(NSMenu, self)->_font;
    return font != nil ? font : [NSFont menuFontOfSize: 0];
}

- (void) setFont: (NSFont *) font {
    font = [font retain];
    [NS_EXTRA(NSMenu, self)->_font release];
    NS_EXTRA(NSMenu, self)->_font = font;
}

- (NSUserInterfaceLayoutDirection) userInterfaceLayoutDirection {
    return NS_EXTRA(NSMenu, self)->_hasExplicitUserInterfaceLayoutDirection
                   ? NS_EXTRA(NSMenu, self)->_userInterfaceLayoutDirection
                   : [NSApp userInterfaceLayoutDirection];
}

- (void) setUserInterfaceLayoutDirection: (NSUserInterfaceLayoutDirection) direction {
    NS_EXTRA(NSMenu, self)->_hasExplicitUserInterfaceLayoutDirection = YES;
    NS_EXTRA(NSMenu, self)->_userInterfaceLayoutDirection = direction;
}
NS_EXTRA_SYNTHESIZE_COPY(NSMenu, identifier, _identifier, NSUserInterfaceItemIdentifier, identifier, setIdentifier:)
NS_EXTRA_SYNTHESIZE_RETAIN(NSMenu, appearance, _appearance, NSAppearance *, appearance, setAppearance:)

+ (NSSet *) keyPathsForValuesAffectingEffectiveAppearance {
    return [NSSet setWithObject: @"appearance"];
}

// NSAppearanceCustomization: the menu's own appearance, else the one it
// inherits. Observed on macOS 26.7.3: the application's for a menu that has no
// supermenu and is not attached to anything. GUESS: a submenu or a menu of a
// view or window inherits from its supermenu, view or window first; the
// reference says "the nearest ancestor that has set an appearance" and the
// probe did not reach those cases. Menu views do not
// draw from it yet, and a change of the application's appearance is not
// reported to observers of a menu that has none.
// https://developer.apple.com/documentation/appkit/nsappearancecustomization
- (NSAppearance *) effectiveAppearance {
    NSAppearance *own = [self appearance];

    return own != nil ? own : [NSApp effectiveAppearance];
}

// Moves a menu window's frame as little as needed to keep it inside the visible area of the screen that has
// the point (the main screen when none has it).
- (NSRect) _confinementRectOnScreen: (NSScreen *) screen {
    NSRect visible = [screen visibleFrame];
    id<NSMenuDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(confinementRectForMenu:onScreen:)]) {
        NSRect requested = NSIntersectionRect(visible, [delegate confinementRectForMenu: self onScreen: screen]);
        if (!NSIsEmptyRect(requested))
            return requested;
    }
    return visible;
}

static NSRect _NSMenuFrameOnScreen(NSMenu *menu, NSRect frame, NSPoint screenPoint) {
    NSScreen *screen = nil;
    for (NSScreen *candidate in [NSScreen screens])
        if (NSPointInRect(screenPoint, [candidate frame])) {
            screen = candidate;
            break;
        }
    if (screen == nil)
        screen = [NSScreen mainScreen];
    if (screen != nil) {
        NSRect visible = [menu _confinementRectOnScreen: screen];

        if (NSMaxX(frame) > NSMaxX(visible))
            frame.origin.x = NSMaxX(visible) - frame.size.width;
        if (NSMinX(frame) < NSMinX(visible))
            frame.origin.x = NSMinX(visible);
        if (NSMinY(frame) < NSMinY(visible))
            frame.origin.y = NSMinY(visible);
        if (NSMaxY(frame) > NSMaxY(visible))
            frame.origin.y = NSMaxY(visible) - frame.size.height;
    }
    return frame;
}

// The views menus are presented from, by menu (neither retained: a view outlives the presentation it makes).
// Pop-up presentations run on the main thread.
// Provenance: the selector name -_presentingView was observed at run time by our own does-not-recognize-selector hook
// in a guest app; the behaviour is inferred from the public API only (rung 5 name, rung 3 inference).
static CFMutableDictionaryRef presentingViews;

static void setPresentingView(NSMenu *menu, NSView *view) {
    if (view == nil) {
        if (presentingViews != NULL)
            CFDictionaryRemoveValue(presentingViews, menu);
        return;
    }
    if (presentingViews == NULL)
        presentingViews = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    CFDictionarySetValue(presentingViews, menu, view);
}

+ (void) popUpContextMenu: (NSMenu *) menu
                withEvent: (NSEvent *) event
                  forView: (NSView *) view
{
    NSPoint point = [[event window] convertBaseToScreen: [event locationInWindow]];
    NSMenuItem *item = [menu _trackPositioningItem: nil
                                     atScreenPoint: point
                                        cellHeight: 0
                                            inView: view
                                       contextMenu: YES
                                             event: event];

    if (item != nil) {
        NSMenu *owner = [item menu] != nil ? [item menu] : menu;
        NSInteger index = [owner indexOfItem: item];

        if (index >= 0)
            [owner performActionForItemAtIndex: index];
        else
            [NSApp sendAction: [item action] to: [item target] from: item];
    }
}

// Shows the menu as a pop-up menu and tracks it until an item is chosen or
// the menu is dismissed. The top left corner of `item` (which must belong to
// the menu), or of the menu's content when `item` is nil, goes to `location`,
// given in `view`'s coordinates, or in screen coordinates when `view` is nil;
// the menu is then moved as little as needed to keep it on that screen. The
// chosen item's action is sent before this returns. YES when an item was
// chosen, NO when tracking was cancelled.
- (BOOL) popUpMenuPositioningItem: (NSMenuItem *) item
                       atLocation: (NSPoint) location
                           inView: (NSView *) view
{
    if (item != nil && [self indexOfItem: item] < 0)
        return NO;

    if (view != nil)
        location = [[view window] convertBaseToScreen: [view convertPoint: location toView: nil]];

    NSMenuItem *chosen = [self _trackPositioningItem: item atScreenPoint: location cellHeight: 0 inView: view];

    if (chosen == nil)
        return NO;

    NSMenu *owner = [chosen menu] != nil ? [chosen menu] : self;
    NSInteger index = [owner indexOfItem: chosen];

    if (index >= 0)
        [owner performActionForItemAtIndex: index];
    else
        [NSApp sendAction: [chosen action] to: [chosen target] from: chosen];
    return YES;
}

// See NSMenu+Private.h.
- (NSMenuItem *) _trackPositioningItem: (NSMenuItem *) item
                         atScreenPoint: (NSPoint) screenPoint
                            cellHeight: (CGFloat) cellHeight
                                inView: (NSView *) view
{
    return [self _trackPositioningItem: item
                         atScreenPoint: screenPoint
                            cellHeight: cellHeight
                                inView: view
                           contextMenu: NO
                                 event: nil];
}

// The same. For a context menu the view is told when the menu opens and when it has closed, and tracking starts
// from `event`.
- (NSMenuItem *) _trackPositioningItem: (NSMenuItem *) item
                         atScreenPoint: (NSPoint) screenPoint
                            cellHeight: (CGFloat) cellHeight
                                inView: (NSView *) view
                           contextMenu: (BOOL) contextMenu
                                 event: (NSEvent *) event
{
    // A delegate may replace the view's menu, and with that release this one, while it is being opened.
    [[self retain] autorelease];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    // As on macOS: the begin notification, then -menuNeedsUpdate:, then
    // -menuWillOpen:, all before the menu is shown; -menuDidClose: and the end
    // notification come from the tracking that follows. The menu of a pop-up
    // cell is updated before the begin notification, see -[NSPopUpButtonCell
    // trackMouse:inRect:ofView:untilMouseUp:].
    id session = _NSMenuTrackingBegin(self);

    // From before the first validation until the menu window has closed.
    setPresentingView(self, view);
    if (cellHeight > 0)
        [self _updateWithoutSubmenus];
    [center postNotificationName: NSMenuDidBeginTrackingNotification object: self];
    if (cellHeight <= 0)
        [self _updateWithoutSubmenus];
    // A context menu that is empty so far goes on: the view may still add items.
    if (!contextMenu && [self numberOfItems] == 0) {
        setPresentingView(self, nil);
        _NSMenuTrackingEnd(session);
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSMenuDidEndTrackingNotification
                              object: self];
        return nil;
    }

    // The order of a context menu was observed on macOS 26.7.3: cancelled in -menuNeedsUpdate: or -menuWillOpen:,
    // what would follow is left out, -menuDidClose: too. Unlike there, the view is then not told that it opens. A
    // cancel in -willOpenMenu:withEvent: is treated the same way; that is a guess, it was not measured.
    id<NSMenuDelegate> delegate = [self delegate];
    BOOL cancelled = contextMenu && _NSMenuTrackingCancelRequested(session);

    if (!cancelled) {
        if ([delegate respondsToSelector: @selector(menuWillOpen:)])
            [delegate menuWillOpen: self];
        cancelled = _NSMenuTrackingCancelRequested(session);
    }
    // Before the window is sized: the view may still change the items.
    if (contextMenu && !cancelled) {
        [view willOpenMenu: self withEvent: event];
        [self _validateItems];
        cancelled = _NSMenuTrackingCancelRequested(session);
    }

    // Nothing is shown.
    if (cancelled || (contextMenu && [self numberOfItems] == 0)) {
        setPresentingView(self, nil);
        _NSMenuTrackingEnd(session);
        // Not `delegate`: the calls above may have replaced and released it.
        if (!cancelled && [[self delegate] respondsToSelector: @selector(menuDidClose:)])
            [[self delegate] menuDidClose: self];
        if (contextMenu)
            [view didCloseMenu: self withEvent: event];
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSMenuDidEndTrackingNotification
                              object: self];
        return nil;
    }

    id<DarlingMenuPresenter> presenter = DarlingGetMenuPresenter();
    if (presenter != nil) {
        NSMenuItem *choice = [presenter trackMenu: self positioningItem: item atScreenPoint: screenPoint
                cellSize: NSMakeSize([self minimumWidth], cellHeight) inView: view
                event: event skipFirstItem: NO trackingSession: session];
        _NSMenuTrackingEnd(session);
        if ([[self delegate] respondsToSelector: @selector(menuDidClose:)])
            [[self delegate] menuDidClose: self];
        if (contextMenu)
            [view didCloseMenu: self withEvent: event];
        setPresentingView(self, nil);
        [center postNotificationName: NSMenuDidEndTrackingNotification object: self];
        return choice;
    }

    NSMenuWindow *menuWindow = [[NSMenuWindow alloc] initWithMenu: self];
    NSMenuView *menuView = [menuWindow menuView];
    NSSize size = [menuWindow frame].size;
    // Where the anchor (the item's top left, or the menu's) is in the window,
    // measured from the window's top left corner.
    NSPoint anchor = NSZeroPoint;
    // The menu view counts the items it shows. A pop-up cell without a selected item has the first one over it.
    NSUInteger itemIndex = item == nil ? NSNotFound : [[menuView itemArray] indexOfObjectIdenticalTo: item];
    NSUInteger anchorIndex = itemIndex == NSNotFound && cellHeight > 0 ? 0 : itemIndex;
    if (anchorIndex < [[menuView itemArray] count]) {
        NSRect itemRect = [(NSSubmenuView *) menuView rectForItemAtIndex: anchorIndex];
        NSPoint topLeft = [menuView convertPoint: itemRect.origin toView: nil];

        anchor = NSMakePoint(topLeft.x, size.height - topLeft.y);
        if (cellHeight > 0) {
            anchor.x = 0;
            anchor.y -= floor((cellHeight - itemRect.size.height) / 2);
        }
    }
    NSRect frame = NSMakeRect(screenPoint.x - anchor.x, screenPoint.y + anchor.y - size.height, size.width, size.height);

    frame = _NSMenuFrameOnScreen(self, frame, screenPoint);

    [menuWindow setReleasedWhenClosed: YES];
    [menuWindow setFrame: frame display: NO];
    if (cellHeight > 0 && itemIndex != NSNotFound)
        [menuView setSelectedItemIndex: itemIndex];
    [menuWindow orderFront: nil];

    // Tracking starts from the event that made the menu appear when that was a
    // button press, so that releasing the button over an item chooses it;
    // otherwise (a key press, a timer) from the pointer's current position.
    NSEvent *current = [NSApp currentEvent];
    NSEventType type = NSLeftMouseDown;
    NSTimeInterval timestamp = [[NSProcessInfo processInfo] systemUptime];
    switch ([current type]) {
    case NSLeftMouseDown:
    case NSRightMouseDown:
    case NSOtherMouseDown:
        type = [current type];
        timestamp = [current timestamp];
        break;
    default:
        break;
    }
    NSEvent *start = [NSEvent mouseEventWithType: type
                                        location: [menuWindow convertScreenToBase: [NSEvent mouseLocation]]
                                   modifierFlags: 0
                                       timestamp: timestamp
                                    windowNumber: [menuWindow windowNumber]
                                         context: nil
                                     eventNumber: 0
                                      clickCount: 1
                                        pressure: 0];

    NSMenuItem *chosen = nil;
    @try {
        chosen = [menuView _trackForEvent: event != nil ? event : start
                                  session: session
                              contextView: contextMenu ? view : nil
                                    event: event];
    } @finally {
        [menuWindow close];
        setPresentingView(self, nil);
    }
    return chosen;
}

- (NSView *) _presentingView {
    return presentingViews != NULL ? (NSView *) CFDictionaryGetValue(presentingViews, self) : nil;
}

// Ends the tracking of this menu, when it is the menu being tracked (a pop-up
// menu, or the menu bar), as if the user had dismissed it: no item is chosen,
// so a pop-up menu's popUpMenuPositioningItem:atLocation:inView: returns NO,
// and NSMenuDidEndTrackingNotification is posted. Animations do not exist
// here, so both variants end the tracking the same way.
- (void) cancelTracking {
    _NSMenuCancelTracking(self);
}

- (void) cancelTrackingWithoutAnimation {
    _NSMenuCancelTracking(self);
}

// The menu bar is visible unless the application's presentation options hide
// it (or auto-hide it).
+ (BOOL) menuBarVisible {
    NSApplicationPresentationOptions options = [NSApp presentationOptions];

    return (options & (NSApplicationPresentationHideMenuBar |
                       NSApplicationPresentationAutoHideMenuBar)) == 0;
}

// The visibility is the presentation options: NO replaces them all with a
// hidden Dock and menu bar (the options require the Dock to be hidden too),
// YES replaces them with the default ones, as on macOS.
+ (void) setMenuBarVisible: (BOOL) visible {
    [NSApp setPresentationOptions: visible ? NSApplicationPresentationDefault
                                           : (NSApplicationPresentationHideDock |
                                              NSApplicationPresentationHideMenuBar)];
}

+ (NSZone *) menuZone {
    return NSDefaultMallocZone();
}

// Private AppKit class method that WebKit sends with every mouse event it handles: whether the event opens a context
// menu. Same answers as macOS 26.7.3 (black box): 1 (a context menu) for a right mouse down and for a left mouse down
// with Control held, whatever other modifiers are held too; 0 (none) for any other event, and for nil.
+ (NSInteger) menuTypeForEvent: (NSEvent *) event {
    switch ([event type]) {
    case NSEventTypeRightMouseDown:
        return 1;
    case NSEventTypeLeftMouseDown:
        return ([event modifierFlags] & NSEventModifierFlagControl) ? 1 : 0;
    default:
        return 0;
    }
}

// Private AppKit class method that Print Center calls. Apple documents nothing
// about it, so this cannot honour it: it accepts the call and does nothing,
// which keeps the app running. Cocotron has no sideband menu updaters whose
// order against -menuNeedsUpdate: could change.
+ (void) _setAlwaysCallDelegateBeforeSidebandUpdaters: (BOOL) flag {
}
// about it, so this cannot honour it: it accepts the call and does nothing.
// Cocotron has no window tabbing (-[NSWindow tabbedWindows] returns nil), so a
// menu has no window-tab items to install.
+ (void) _setAlwaysInstallWindowTabItems: (BOOL) flag {
}

// Private AppKit class method a selector survey lists. Nothing documents it: the options type is a GUESS (an unsigned
// integer) and its value is ignored. Cocotron has no devices to import from, so the menu it answers has no items; that keeps a
// menu-building caller running.
+ (NSMenu *) standardImportFromDeviceMenuWithOptions: (NSUInteger) options {
    return [[[NSMenu alloc] initWithTitle: @""] autorelease];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _title forKey: @"NSTitle"];
    // The keys, and that the values are number objects, are an observation on macOS 26.7.3.
    if ([self _selectionMode] != NSMenuSelectionModeAutomatic)
        [coder encodeObject: [NSNumber numberWithInteger: [self _selectionMode]] forKey: @"NSMenuSelectionMode"];
    if ([self _presentationStyle] != NSMenuPresentationStyleRegular)
        [coder encodeObject: [NSNumber numberWithInteger: [self _presentationStyle]] forKey: @"NSMenuPresentationStyle"];
    [coder encodeObject: NS_EXTRA(NSMenu, self)->_name forKey: @"NSName"];
    [coder encodeObject: NS_EXTRA(NSMenu, self)->_itemArray forKey: @"NSMenuItems"];
    [coder encodeBool: !NS_EXTRA(NSMenu, self)->_autoenablesItems forKey: @"NSNoAutoenable"];
    if (NS_EXTRA(NSMenu, self)->_identifier != nil)
        [coder encodeObject: NS_EXTRA(NSMenu, self)->_identifier forKey: @"NSMenuIdentifier"];
    if (NS_EXTRA(NSMenu, self)->_minimumWidth != 0)
        [coder encodeDouble: NS_EXTRA(NSMenu, self)->_minimumWidth forKey: @"NSMenuMinimumWidth"];
}

- (void) setMenuChangedMessagesEnabled: (BOOL) flag {
    // Deprecated, and without an effect on macOS: the notifications are posted
    // either way (10.14.4, 26.7.3, 27.3).
}

- initWithCoder: (NSCoder *) coder {
    NS_EXTRA(NSMenu, self)->_showsStateColumn = YES;
    NS_EXTRA(NSMenu, self)->_allowsContextMenuPlugIns = YES;
    NS_EXTRA(NSMenu, self)->_automaticallyInsertsWritingToolsItems = YES;

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _supermenu = [keyed decodeObjectForKey: @"NSMenu"];
        _title = [[keyed decodeObjectForKey: @"NSTitle"] copy];
        NS_EXTRA(NSMenu, self)->_name = [[keyed decodeObjectForKey: @"NSName"] copy];

        NS_EXTRA(NSMenu, self)->_itemArray = [[NSMutableArray alloc]
                initWithArray: [keyed decodeObjectForKey: @"NSMenuItems"]];
        NS_EXTRA(NSMenu, self)->_autoenablesItems = ![keyed decodeBoolForKey: @"NSNoAutoenable"];
        // The identifier applications look their menus up by (nibs and archives
        // store it under this key on macOS).
        NS_EXTRA(NSMenu, self)->_identifier = [[keyed decodeObjectForKey: @"NSMenuIdentifier"] copy];
        NS_EXTRA(NSMenu, self)->_minimumWidth = [keyed decodeDoubleForKey: @"NSMenuMinimumWidth"];
    } else {
        // One layout for every class version, as recorded from Mac archives: a flag word
        // (bit 31: no automatic enabling of items, bit 29: no state column), the title,
        // the item array and the name.
        int flags;

        [coder decodeValuesOfObjCTypes: "i@@@", &flags, &_title, &NS_EXTRA(NSMenu, self)->_itemArray, &NS_EXTRA(NSMenu, self)->_name];

        NS_EXTRA(NSMenu, self)->_autoenablesItems = !(flags & 0x80000000);
        NS_EXTRA(NSMenu, self)->_showsStateColumn = !(flags & 0x20000000);

        NSMutableArray *items = [NS_EXTRA(NSMenu, self)->_itemArray isKindOfClass: [NSArray class]] ? [NS_EXTRA(NSMenu, self)->_itemArray mutableCopy]
                                                                           : [[NSMutableArray alloc] init];
        [NS_EXTRA(NSMenu, self)->_itemArray release];
        NS_EXTRA(NSMenu, self)->_itemArray = items;
    }
    // The items do not archive their menu (a nib does not store it either): the menu that
    // decoded them is the one they belong to, as if they had been added to it.
    for (NSMenuItem *item in NS_EXTRA(NSMenu, self)->_itemArray) {
        [item performSelector: @selector(_setMenu:) withObject: self];
        [[item submenu] setSupermenu: self];
    }
    if ([coder allowsKeyedCoding]) {
        [self _setSelectionMode: [[coder decodeObjectForKey: @"NSMenuSelectionMode"] integerValue]];
        [self _setPresentationStyle: [[coder decodeObjectForKey: @"NSMenuPresentationStyle"] integerValue]];
    }
    return self;
}

- initWithTitle: (NSString *) title {
    _title = [title copy];
    NS_EXTRA(NSMenu, self)->_itemArray = [NSMutableArray new];
    NS_EXTRA(NSMenu, self)->_autoenablesItems = YES;
    NS_EXTRA(NSMenu, self)->_showsStateColumn = YES;
    NS_EXTRA(NSMenu, self)->_allowsContextMenuPlugIns = YES;
    NS_EXTRA(NSMenu, self)->_automaticallyInsertsWritingToolsItems = YES;
    return self;
}

- init {
    return [self initWithTitle: @""];
}

// QUIRK: -menuRepresentation answers nil even for a menu that was given a representation. The old SDKs declared
// -setMenuRepresentation: and -menuRepresentation, but macOS 10.14.4 and 26.7.3 return nil from the getter in every
// state a menu can be put in without showing it (fresh, after setting a representation, after setting nil, the menu
// of a pop-up button, the main menu); the setter tells the representation it replaces -setMenu: with nil (also when it is the
// same one) and then the new one -setMenu: with this menu. Evidence: black-box observation on both versions (tier 2), identical.
// Test: tests/appkit-menu-representation.m
- (id) menuRepresentation {
    return nil;
}

- (void) setMenuRepresentation: (id) representation {
    id previous = NS_EXTRA(NSMenu, self)->_menuRepresentation;
    NS_EXTRA(NSMenu, self)->_menuRepresentation = [representation retain];
    [previous setMenu: nil];
    [previous release];
    [representation setMenu: self];
}

- (void) dealloc {
    [_title release];
    [NS_EXTRA(NSMenu, self)->_name release];
    [NS_EXTRA(NSMenu, self)->_itemArray makeObjectsPerformSelector: @selector(_setMenu:)
                                withObject: nil];
    [NS_EXTRA(NSMenu, self)->_itemArray release];
    [NS_EXTRA(NSMenu, self)->_identifier release];
    [NS_EXTRA(NSMenu, self)->_appearance release];
    [NS_EXTRA(NSMenu, self)->_font release];
    [NS_EXTRA(NSMenu, self)->_menuRepresentation setMenu: nil];
    [NS_EXTRA(NSMenu, self)->_menuRepresentation release];
    objc_storeWeak((id *) &NS_EXTRA(NSMenu, self)->_delegate, nil);
    NS_EXTRA_FREE(NSMenu, self);
    setPresentingView(self, nil);
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSMenu *copy = NSCopyObject(self, 0, zone);
    NS_EXTRA_COPY(NSMenu, copy, self);
    // The copy above took only the bits of the weak slot, which registers nothing with the runtime
    NS_EXTRA(NSMenu, copy)->_delegate = nil;
    storeWeakOwner((id *) &NS_EXTRA(NSMenu, copy)->_delegate, [self delegate]);
    NS_EXTRA(NSMenu, copy)->_identifier =
        [NS_EXTRA(NSMenu, self)->_identifier copyWithZone: zone];
    // Observed on macOS 26.7.3: a copy keeps the appearance, as it keeps the identifier.
    [NS_EXTRA(NSMenu, copy)->_appearance retain];
    // QUIRK: a copy has the default font, not the font that was set on the original. Not documented. Evidence:
    // black-box observation on macOS 26.7.3 (tier 2). Test: appkit-menu-font-properties
    // (test_quirk_menu_copy_font).
    NS_EXTRA(NSMenu, copy)->_font = nil;
    // QUIRK: a copy has no minimum width. Not documented. Evidence: black-box observation on macOS 26.7.3
    // (tier 2). Test: appkit-menu-minimum-width (test_quirk_menu_copy_minimum_width).
    NS_EXTRA(NSMenu, copy)->_minimumWidth = 0;
    // QUIRK: a copy of a submenu has no supermenu. Not documented. Evidence: black-box observation on macOS
    // 26.7.3 (tier 2): the supermenu of a copy of a submenu, and of a copy of a menu with a supermenu, was nil.
    // Test: appkit-menu-appearance (test_copy_of_a_hierarchy)
    copy->_supermenu = nil;

    copy->_title = [_title copyWithZone: zone];
    NS_EXTRA(NSMenu, copy)->_name = [NS_EXTRA(NSMenu, self)->_name copyWithZone: zone];
    NS_EXTRA(NSMenu, copy)->_itemArray = [[NSMutableArray alloc] init];
    for (NSMenuItem *item in NS_EXTRA(NSMenu, self)->_itemArray) {
        [copy addItem: [[item copyWithZone: zone] autorelease]];
    }

    [copy _setSelectionMode: [self _selectionMode]];
    [copy _setPresentationStyle: [self _presentationStyle]];
    [copy setContextMenuRepresentation: [self contextMenuRepresentation]];
    [copy setTearOffMenuRepresentation: [self tearOffMenuRepresentation]];
#if __BLOCKS__
    objc_setAssociatedObject(copy, &paletteHandlerKey, objc_getAssociatedObject(self, &paletteHandlerKey),
                             OBJC_ASSOCIATION_COPY_NONATOMIC);
#endif
    return copy;
}

- (NSMenu *) supermenu {
    return _supermenu;
}

- (NSString *) title {
    return _title;
}

- (NSInteger) numberOfItems {
    return [NS_EXTRA(NSMenu, self)->_itemArray count];
}

// The size of the pop-up form of the menu: the one its view lays out for the visible items.
NSAppearance *_NSMenuDrawingAppearance(NSMenu *menu) {
    for (NSMenu *m = menu; m != nil; m = [m supermenu]) {
        if ([m appearance] != nil)
            return [m appearance];
    }
    return [NSApp effectiveAppearance];
}

- (NSFont *) _explicitFont {
    return NS_EXTRA(NSMenu, self)->_font;
}

- (NSSize) size {
    NSSubmenuView *view = [[NSSubmenuView alloc] initWithMenu: self];
    NSSize result = [view frame].size;

    [view release];
    // The size is 2 points taller than the window the menu is shown in (4 points of padding above and below the
    // rows, 5 in the size). Measured on macOS 10.14.4 (window bounds of pop-up menus against -[NSMenu size],
    // black-box, tier 2). Test: appkit-menu-look.m.
    result.height += 2;
    return result;
}

- (CGFloat) menuBarHeight {
    return self == [NSApp mainMenu] ? [NSMainMenuView menuHeight] : 0;
}

- (NSArray *) itemArray {
    return [NSArray arrayWithArray: NS_EXTRA(NSMenu, self)->_itemArray];
}

- (void) setItemArray: (NSArray *) itemArray {
    for (NSMenuItem *item in itemArray)
        if ([item menu] != nil && [item menu] != self)
            [NSException raise: NSInternalInconsistencyException
                        format: @"Item to be inserted into menu already is in another menu: %@", item];
    NSArray *items = [[itemArray copy] autorelease];
    [self removeAllItems];
    for (NSMenuItem *item in items)
        [self addItem: item];
}

- (void) _setItemArray: itemArray {
    if (NS_EXTRA(NSMenu, self)->_itemArray != itemArray) {
        [NS_EXTRA(NSMenu, self)->_itemArray release];
        NS_EXTRA(NSMenu, self)->_itemArray = [itemArray retain];
    }
}

- (BOOL) autoenablesItems {
    return NS_EXTRA(NSMenu, self)->_autoenablesItems;
}

- (NSMenuItem *) itemAtIndex: (NSInteger) index {
    return [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: index];
}

- (NSMenuItem *) itemWithTag: (NSInteger) tag {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i];

        if ([item tag] == tag)
            return item;
    }

    return nil;
}

- (NSMenuItem *) itemWithTitle: (NSString *) title {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i];

        if ([[item title] isEqualToString: title])
            return item;
    }

    return nil;
}

- (NSInteger) indexOfItem: (NSMenuItem *) item {
    NSUInteger index = [NS_EXTRA(NSMenu, self)->_itemArray indexOfObjectIdenticalTo: item];

    return index == NSNotFound ? -1 : (NSInteger) index;
}

- (NSInteger) indexOfItemWithTag: (NSInteger) tag {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; ++i)
        if ([[NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i] tag] == tag)
            return i;

    return -1;
}

- (NSInteger) indexOfItemWithTitle: (NSString *) title {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; i++)
        if ([[[NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i] title] isEqualToString: title])
            return i;

    return -1;
}

- (NSInteger) indexOfItemWithRepresentedObject: object {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; i++)
        if ([[(NSMenuItem *) [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i] representedObject]
                    isEqual: object])
            return i;

    return -1;
}

// needed this for NSApplication windowsMenu stuff, so i did 'em all..
- (NSInteger) indexOfItemWithTarget: (id) target andAction: (SEL) action {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; ++i) {
        NSMenuItem *item = [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i];

        if ([item target] == target) {
            if (action == NULL)
                return i;
            else if ([item action] == action)
                return i;
        }
    }

    return -1;
}

- (NSInteger) indexOfItemWithSubmenu: (NSMenu *) submenu {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; ++i)
        if ([[NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i] submenu] == submenu)
            return i;

    return -1;
}

- (void) setSupermenu: (NSMenu *) value {
    _supermenu = value;
}

- (void) setTitle: (NSString *) title {
    if (title == _title || [title isEqualToString: _title])
        return;
    title = [title copy];
    [_title release];
    _title = title;
    [[NSNotificationCenter defaultCenter] postNotificationName: _NSMenuDidChangeTitleNotification object: self];
}

- (void) setAutoenablesItems: (BOOL) flag {
    NS_EXTRA(NSMenu, self)->_autoenablesItems = flag;
}

// Tells observers that the structure of the menu changed. The index is
// the position of the item concerned, as documented for the notifications.
- (void) _postItemNotification: (NSNotificationName) name
                       atIndex: (NSInteger) index
{
    [[NSNotificationCenter defaultCenter]
            postNotificationName: name
                          object: self
                        userInfo: [NSDictionary dictionaryWithObject: [NSNumber numberWithInteger: index] forKey: @"NSMenuItemIndex"]];
}

- (void) addItem: (NSMenuItem *) item {
    [item performSelector: @selector(_setMenu:) withObject: self];
    [NS_EXTRA(NSMenu, self)->_itemArray addObject: item];
    [self _postItemNotification: NSMenuDidAddItemNotification
                        atIndex: [NS_EXTRA(NSMenu, self)->_itemArray count] - 1];
}

- (NSMenuItem *) addItemWithTitle: (NSString *) title
                           action: (SEL) action
                    keyEquivalent: (NSString *) keyEquivalent
{
    NSMenuItem *item =
            [[[NSMenuItem alloc] initWithTitle: title
                                        action: action
                                 keyEquivalent: keyEquivalent] autorelease];

    [self addItem: item];

    return item;
}

- (void) removeAllItems {
    while ([NS_EXTRA(NSMenu, self)->_itemArray count] > 0)
        [self removeItem: [NS_EXTRA(NSMenu, self)->_itemArray lastObject]];
}

- (void) removeItem: (NSMenuItem *) item {
    NSInteger index = [NS_EXTRA(NSMenu, self)->_itemArray indexOfObjectIdenticalTo: item];

    [item performSelector: @selector(_setMenu:) withObject: nil];
    [NS_EXTRA(NSMenu, self)->_itemArray removeObjectIdenticalTo: item];
    if (index != NSNotFound)
        [self _postItemNotification: NSMenuDidRemoveItemNotification
                            atIndex: index];
}

- (void) removeItemAtIndex: (NSInteger) index {
    [self removeItem: [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: index]];
}

- (void) insertItem: (NSMenuItem *) item atIndex: (NSInteger) index {
    [item performSelector: @selector(_setMenu:) withObject: self];
    [NS_EXTRA(NSMenu, self)->_itemArray insertObject: item atIndex: index];
    [self _postItemNotification: NSMenuDidAddItemNotification atIndex: index];
}

- (NSMenuItem *) insertItemWithTitle: (NSString *) title
                              action: (SEL) action
                       keyEquivalent: (NSString *) keyEquivalent
                             atIndex: (NSInteger) index
{
    NSMenuItem *item =
            [[[NSMenuItem alloc] initWithTitle: title
                                        action: action
                                 keyEquivalent: keyEquivalent] autorelease];

    [self insertItem: item atIndex: index];

    return item;
}

- (void) setSubmenu: (NSMenu *) submenu forItem: (NSMenuItem *) item {
    [item setSubmenu: submenu];
}

BOOL itemIsEnabled(NSMenuItem *item) {
    BOOL enabled = NO;

    if ([item action] != NULL) {
        id target = [item target];

        if (!modalGateTarget(item, &target))
            target = [NSApp targetForAction: [item action]
                                         to: [item target]
                                       from: nil];

        if ((target == nil) || ![target respondsToSelector: [item action]]) {
            enabled = NO;
        } else if ([target respondsToSelector: @selector(validateMenuItem:)]) {
            enabled = [target validateMenuItem: item];
        } else if ([target respondsToSelector: @selector
                           (validateUserInterfaceItem:)]) { // New validation
                                                            // scheme
            enabled = [target validateUserInterfaceItem: item];
        } else {
            enabled = YES;
        }
    }

    return enabled;
}

// QUIRK: -update validates the items of the menu and its submenus but does not send -menuNeedsUpdate: to the
// delegates; that message comes only when the menu is about to be shown (tracking, pop up). A delegate
// that calls -update on its menu from -menuNeedsUpdate: therefore does not recurse. Not documented.
// Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2, x86_64 and i386, mac-probes p799): a
// menu and its submenu whose delegates count -menuNeedsUpdate: receive none through -update, also not
// as the main menu, nor through performKeyEquivalent: or a Command key event, while validateMenuItem: is
// sent by -update, and a delegate calling -update in -menuNeedsUpdate: is never re-entered.
// Test: appkit-menu-update-reentrancy
- (void) update {
    [self _validateItems];

    for (NSMenuItem *item in [NSArray arrayWithArray: NS_EXTRA(NSMenu, self)->_itemArray])
        [[item submenu] update];
}

// The delegate's other way to fill a menu: it names the number of items, then fills each one.
static void askDelegateForItems(NSMenu *menu, id delegate) {
    // A callback may release the delegate, which the menu does not retain.
    [[delegate retain] autorelease];

    NSInteger count = [delegate numberOfItemsInMenu: menu];

    // Apple documents a negative count as "leave the items"; taking zero as "no items" is a guess.
    if (count < 0)
        return;
    while ([menu numberOfItems] > count)
        [menu removeItemAtIndex: [menu numberOfItems] - 1];
    while ([menu numberOfItems] < count)
        [menu addItemWithTitle: @"" action: NULL keyEquivalent: @""];

    if (![delegate respondsToSelector: @selector(menu:updateItem:atIndex:shouldCancel:)])
        return;
    for (NSInteger i = 0; i < count && i < [menu numberOfItems]; i++) {
        if (![delegate menu: menu updateItem: [menu itemAtIndex: i] atIndex: i shouldCancel: NO])
            break;
    }
}

// The delegate's -menuNeedsUpdate:, which may add, remove or change items; without that method, the item count and
// the items one by one. Which one macOS prefers when a delegate has both is a guess.
static void askDelegateToUpdate(NSMenu *menu) {
    id delegate = objc_loadWeak((id *) &NS_EXTRA(NSMenu, menu)->_delegate);

    if ([delegate respondsToSelector: @selector(menuNeedsUpdate:)]) {
        // The properties to update are known only during this callback (see -propertiesToUpdate).
        NSMenuProperties previous = NS_EXTRA(NSMenu, menu)->_propertiesToUpdate;

        NS_EXTRA(NSMenu, menu)->_propertiesToUpdate = NSMenuAllProperties;
        @try {
            [delegate menuNeedsUpdate: menu];
        } @finally {
            NS_EXTRA(NSMenu, menu)->_propertiesToUpdate = previous;
        }
    } else if ([delegate respondsToSelector: @selector(numberOfItemsInMenu:)]) {
        askDelegateForItems(menu, delegate);
    }
}

// Brings the enabled state of one item in line with its validation, when the menu enables its items itself,
// and returns the result of the validation (the item's own state when the menu does not).
static BOOL validateItem(NSMenu *menu, NSMenuItem *item) {
    if (!NS_EXTRA(NSMenu, menu)->_autoenablesItems)
        return [item isEnabled];

    BOOL enabled = itemIsEnabled(item) ? YES : NO;
    BOOL currentlyEnabled = [item isEnabled] ? YES : NO;

    if (enabled != currentlyEnabled &&
        ![item _binderForBinding: @"enabled" create: NO]) {
        [item setEnabled: enabled];
        [menu itemChanged: item];
    }
    return enabled;
}

// The delegates -menuNeedsUpdate: and the validation of this menus own
// items; a submenu is brought up to date when it is shown.
- (void) _updateWithoutSubmenus {
    askDelegateToUpdate(self);
    [self _validateItems];
}

// The validation of this menus own items, without asking the delegate.
- (void) _validateItems {
    NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

    for (i = 0; i < count; i++)
        validateItem(self, [NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i]);
}

- (void) itemChanged: (NSMenuItem *) item {
    NSInteger index = [NS_EXTRA(NSMenu, self)->_itemArray indexOfObjectIdenticalTo: item];

    if (index != NSNotFound)
        [self _postItemNotification: NSMenuDidChangeItemNotification
                            atIndex: index];
}

// Sends the action of an enabled item the way a choice made in the menu does,
// without updating or validating the menu first. A disabled item does nothing.
- (void) performActionForItemAtIndex: (NSInteger) index {
    NSMenuItem *item = [[[self itemAtIndex: index] retain] autorelease];

    if (![item isEnabled] || [item isSectionHeader])
        return;

    NSMenuSelectionMode mode = [self _selectionMode];
    if (mode != NSMenuSelectionModeAutomatic) {
        BOOL on = [item state] != NSControlStateValueOn;
        // Only one of the items with the same action and target.
        if (mode == NSMenuSelectionModeSelectOne && on) {
            for (NSMenuItem *other in [self _selectedItems]) {
                if ([other action] == [item action] && [other target] == [item target])
                    [other setState: NSControlStateValueOff];
            }
        }
        [item setState: on ? NSControlStateValueOn : NSControlStateValueOff];
    }

    NSDictionary *userInfo = [NSDictionary dictionaryWithObject: item forKey: @"MenuItem"];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    [center postNotificationName: NSMenuWillSendActionNotification
                          object: self
                        userInfo: userInfo];
    [NSApp sendAction: [item action] to: [item target] from: item];
#if __BLOCKS__
    void (^handler)(NSMenu *) = objc_getAssociatedObject(self, &paletteHandlerKey);
    if (handler != nil)
        handler(self);
#endif
    [center postNotificationName: NSMenuDidSendActionNotification
                          object: self
                        userInfo: userInfo];
}

// Asks the delegate of this menu, then those of the submenus below it, in order, whether it has a key
// equivalent for the event of its own (-menuHasKeyEquivalent:forEvent:target:action:). The first to answer
// YES has its action sent to its target, from the menu it belongs to, and ends the search.
- (BOOL) _delegateHandlesKeyEquivalent: (NSEvent *) event {
    id delegate = objc_loadWeak((id *) &NS_EXTRA(NSMenu, self)->_delegate);

    if ([delegate respondsToSelector: @selector(menuHasKeyEquivalent:forEvent:target:action:)]) {
        id target = nil;
        SEL action = NULL;

        if ([delegate menuHasKeyEquivalent: self forEvent: event target: &target action: &action]) {
            if (action != NULL)
                [NSApp sendAction: action to: target from: self];
            return YES;
        }
    }

    for (NSMenuItem *item in [NSArray arrayWithArray: NS_EXTRA(NSMenu, self)->_itemArray]) {
        if ([[item submenu] _delegateHandlesKeyEquivalent: event])
            return YES;
    }
    return NO;
}

// QUIRK: the search for a key equivalent never sends -menuNeedsUpdate: to the delegates. It asks them for
// -menuHasKeyEquivalent:forEvent:target:action: first (this menu's delegate and those below it, then again by each
// submenu that is searched), then validates the items of the menu that enables its items itself, then walks them
// in order, a submenu through its own -performKeyEquivalent:. So a delegate that changes the key equivalents of
// items when it updates has not done so yet. Not documented. Evidence: black-box observation on macOS 26.7.3
// (tier 2), 22 scenarios including delegates that rewrite a key and delegates that answer; the order of the calls
// is the one the scenarios of the test pin.
// Test: appkit-menu-key-equivalent-after-update (test_quirk_key_equivalent_search_*)
- (BOOL) performKeyEquivalent: (NSEvent *) event {
    if ([self _delegateHandlesKeyEquivalent: event])
        return YES;

    // The items are validated first, and an action or a validation may change the menu: the walk goes over a copy.
    NSArray *items = [NSArray arrayWithArray: NS_EXTRA(NSMenu, self)->_itemArray];

    NSMutableArray *validated = [NSMutableArray arrayWithCapacity: [items count]];

    for (NSMenuItem *item in items)
        [validated addObject: [NSNumber numberWithBool: validateItem(self, item)]];

    // An event made from a CGEvent follows the rule of NSKeyEquivalentMatchesCGEvent and is not consumed by a letter
    // equivalent that matches but is disabled; the search goes on.
    BOOL fromCGEvent = [event _storedCGEvent] != NULL;

    for (NSMenuItem *item in items) {
        NSString *key = [item keyEquivalent];
        NSUInteger modifiers = [item keyEquivalentModifierMask];
        BOOL matches = fromCGEvent ? NSKeyEquivalentMatchesCGEvent(key, modifiers, event)
                                   : NSKeyEquivalentMatchesEvent(key, modifiers, event);

        if (matches) {
            // With automatic enabling the validation above brought isEnabled in line with it. Without it only
            // isEnabled counts and validation is not consulted.
            BOOL enabled = [item isEnabled];
            if (enabled && NS_EXTRA(NSMenu, self)->_autoenablesItems)
                enabled = [[validated objectAtIndex: [items indexOfObjectIdenticalTo: item]] boolValue];
            id gated = nil;
            if (enabled && !modalGateTarget(item, &gated))
                gated = nil;
            else if (enabled && gated == nil)
                enabled = NO;
            if (enabled)
                [NSApp sendAction: [item action]
                               to: gated != nil ? gated : [item target]
                             from: item];
            // QUIRK: an event built with +keyEventWithType:... that matches an item consumes the key equivalent even
            // when the item is disabled or has no target to perform the action; the result is YES in every case, and
            // a later enabled item with the same equivalent is not reached. Not documented. Evidence: black-box
            // observation on macOS 27 (tier 2), recorded as MC11.12 and MC11.13 of the upstreaming evidence notes;
            // macOS 26.1 (probe p31-keyequiv-matrix.m, "[D:b:c:x E:b:c]" hand Cmd+lo/lo = "!"). An event made from a
            // CGEvent is not consumed by a disabled match of a letter equivalent, and a later enabled twin takes it (26.1,
            // same probe, the "real Cmd" column of "[D:b:c:x E:b:c]", "[D:b:c:v E:b:c]" and the lone "[D:b:c:x]" = "."; other
            // keys were not probed and keep consuming).
            // Test: appkit-menu-key-equivalents.m (disabled_matching_item_consumes_the_key),
            // appkit-menu-key-equivalent-cgevents.m
            if (enabled || !(fromCGEvent && NSKeyEquivalentIsLetter(key)))
                return YES;
        }

        if ([[item submenu] performKeyEquivalent: event])
            return YES;
    }

    return NO;
}

- (void) setDelegate: (id<NSMenuDelegate>) object {
    storeWeakOwner((id *) &NS_EXTRA(NSMenu, self)->_delegate, object);
}

// A zeroing weak reference, as the public documentation declares the delegate
- (id<NSMenuDelegate>) delegate {
    return objc_loadWeak((id *) &NS_EXTRA(NSMenu, self)->_delegate);
}

- (NSString *) _name {
    return NS_EXTRA(NSMenu, self)->_name;
}

- (void) _setMenuName: (NSString *) name {
    NSString* copied = [name copy];
    [NS_EXTRA(NSMenu, self)->_name release];
    NS_EXTRA(NSMenu, self)->_name = copied;
}

- (void) _setHasPadding: (BOOL) hasPadding onEdge: (NSInteger) edge {
}

// Private AppKit menu plugin mask (macOS 26.1 probe P47, fitted to 8 set values + default):
// defaults to all bits set, keeps low 2 bits; stored only. Test: tests/appkit-menu-private-plugin-types.m.
static const char menuPluginTypesKey;

- (NSUInteger) _menuPluginTypes {
    NSNumber *stored = objc_getAssociatedObject(self, &menuPluginTypesKey);
    return stored != nil ? [stored unsignedIntegerValue] : ~(NSUInteger)0;
}

- (void) _setMenuPluginTypes: (NSUInteger) types {
    NSUInteger masked = (~(NSUInteger)3) | (types & (NSUInteger)3);
    objc_setAssociatedObject(self, &menuPluginTypesKey,
                             [NSNumber numberWithUnsignedInteger: masked],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) _collectMenusWithName: (NSString *) name into: (NSMutableArray *) result {
    if (name != nil && [NS_EXTRA(NSMenu, self)->_name isEqual: name])
        [result addObject: self];
    NSInteger count = [NS_EXTRA(NSMenu, self)->_itemArray count];
    for (NSInteger i = 0; i < count; i++) {
        [[[NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i] submenu]
                _collectMenusWithName: name into: result];
    }
}

+ (NSArray *) _menusWithName: (NSString *) name {
    NSMutableArray *result = [NSMutableArray array];
    if (name != nil)
        [[NSApp mainMenu] _collectMenusWithName: name into: result];
    return result;
}

- (NSMenu *) _menuWithName: (NSString *) name {
    if ([NS_EXTRA(NSMenu, self)->_name isEqual: name])
        return self;
    else {
        NSInteger i, count = [NS_EXTRA(NSMenu, self)->_itemArray count];

        for (i = 0; i < count; i++) {
            NSMenu *check = [[[NS_EXTRA(NSMenu, self)->_itemArray objectAtIndex: i] submenu]
                    _menuWithName: name];

            if (check != nil)
                return check;
        }
    }

    return nil;
}

+ (void) setMenuZone: (NSZone *) zone {
    // Foundation allocates Objective-C objects in the default zone.
}

+ (void) popUpContextMenu: (NSMenu *) menu withEvent: (NSEvent *) event
                  forView: (NSView *) view withFont: (NSFont *) font {
    if (menu == nil)
        return;
    NSFont *previous = [NS_EXTRA(NSMenu, menu)->_font retain];
    [menu setFont: font];
    @try {
        [self popUpContextMenu: menu withEvent: event forView: view];
    } @finally {
        [menu setFont: previous];
        [previous release];
    }
}

#if __BLOCKS__
+ (NSMenu *) paletteMenuWithColors: (NSArray *) colors titles: (NSArray *) titles
                  selectionHandler: (void (^)(NSMenu *)) handler {
    return [self paletteMenuWithColors: colors titles: titles templateImage: nil selectionHandler: handler];
}

+ (NSMenu *) paletteMenuWithColors: (NSArray *) colors titles: (NSArray *) titles
                    templateImage: (NSImage *) templateImage selectionHandler: (void (^)(NSMenu *)) handler {
    NSMenu *menu = [[[self alloc] initWithTitle: @""] autorelease];
    [menu _setPresentationStyle: NSMenuPresentationStylePalette];
    [menu _setSelectionMode: NSMenuSelectionModeSelectAny];
    [menu setAutoenablesItems: NO];
    if (handler != nil)
        objc_setAssociatedObject(menu, &paletteHandlerKey, handler, OBJC_ASSOCIATION_COPY_NONATOMIC);
    for (NSUInteger index = 0; index < [colors count]; index++) {
        NSColor *color = [colors objectAtIndex: index];
        NSString *title = index < [titles count] ? [titles objectAtIndex: index] : @"";
        NSMenuItem *item = [menu addItemWithTitle: title action: NULL keyEquivalent: @""];
        // As on macOS 26.7.3 and 27.3 it is not an image of the item.
        [item _setPaletteColor: color templateImage: templateImage];
    }
    return menu;
}
#endif

- (NSMenu *) attachedMenu {
    return objc_getAssociatedObject(self, @selector(attachedMenu));
}

- (void) _setAttachedMenu: (NSMenu *) menu {
    objc_setAssociatedObject(self, @selector(attachedMenu), menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) isAttached {
    return [[self supermenu] attachedMenu] == self;
}

- (BOOL) isTornOff {
    // The menu tracker does not create torn-off windows.
    return NO;
}

- (void) helpRequested: (NSEvent *) event {
    [NSApp showHelp: self];
}

- (NSMenuItem *) highlightedItem {
    return objc_getAssociatedObject(self, @selector(highlightedItem));
}

- (void) _setTrackingHighlight: (NSMenuItem *) item {
    objc_setAssociatedObject(self, @selector(highlightedItem), item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSPoint) locationForSubmenu: (NSMenu *) submenu {
    NSInteger index = [self indexOfItemWithSubmenu: submenu];
    // This is the submenu's anchor in the pop-up menu view.
    if (index < 0 || index == NSNotFound || submenu == nil)
        return NSZeroPoint;
    NSSubmenuView *view = [[[NSSubmenuView alloc] initWithMenu: self] autorelease];
    NSUInteger row = [[view itemArray] indexOfObjectIdenticalTo: [self itemAtIndex: index]];
    if (row == NSNotFound)
        return NSZeroPoint;
    NSRect rect = [view rectForItemAtIndex: row];
    return NSMakePoint(NSMaxX(rect), NSMinY(rect));
}

- (BOOL) menuChangedMessagesEnabled {
    return NO;
}

- (NSMenuPresentationStyle) presentationStyle {
    return [self _presentationStyle];
}

- (void) setPresentationStyle: (NSMenuPresentationStyle) style {
    [self _setPresentationStyle: style];
}

- (NSMenuSelectionMode) selectionMode {
    return [self _selectionMode];
}

- (void) setSelectionMode: (NSMenuSelectionMode) mode {
    [self _setSelectionMode: mode];
}

- (NSArray *) selectedItems {
    return [self _selectedItems];
}

- (void) setSelectedItems: (NSArray *) items {
    [self _setSelectedItems: items];
}

- (NSMenuPresentationStyle) _presentationStyle {
    return [objc_getAssociatedObject(self, @selector(presentationStyle)) integerValue];
}

- (void) _setPresentationStyle: (NSMenuPresentationStyle) style {
    // A palette is shown with ordinary rows, one for each item.
    objc_setAssociatedObject(self, @selector(presentationStyle), [NSNumber numberWithInteger: style],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSMenuSelectionMode) _selectionMode {
    return [objc_getAssociatedObject(self, @selector(selectionMode)) integerValue];
}

// Items that are selected already stay so.
- (void) _setSelectionMode: (NSMenuSelectionMode) mode {
    objc_setAssociatedObject(self, @selector(selectionMode), [NSNumber numberWithInteger: mode],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSArray *) _selectedItems {
    NSMutableArray *items = [NSMutableArray array];
    for (NSMenuItem *item in [self itemArray])
        if ([item state] == NSControlStateValueOn && ![item isSeparatorItem])
            [items addObject: item];
    return [NSArray arrayWithArray: items];
}

// What is given is selected in any selection mode. An item in the mixed state
// keeps it unless it is given.
- (void) _setSelectedItems: (NSArray *) selectedItems {
    for (NSMenuItem *item in [self itemArray]) {
        if ([item isSeparatorItem])
            continue;
        if (selectedItems != nil && [selectedItems indexOfObjectIdenticalTo: item] != NSNotFound)
            [item setState: NSControlStateValueOn];
        else if ([item state] == NSControlStateValueOn)
            [item setState: NSControlStateValueOff];
    }
}

- (void) sizeToFit {
    // The automatic menu size is computed by its view at presentation time.
    id representation = NS_EXTRA(NSMenu, self)->_menuRepresentation;
    if ([representation respondsToSelector: @selector(sizeToFit)])
        [representation performSelector: @selector(sizeToFit)];
}
- (id) contextMenuRepresentation {
    return objc_getAssociatedObject(self, @selector(contextMenuRepresentation));
}

- (void) setContextMenuRepresentation: (id) value {
    objc_setAssociatedObject(self, @selector(contextMenuRepresentation), value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (id) tearOffMenuRepresentation {
    return objc_getAssociatedObject(self, @selector(tearOffMenuRepresentation));
}

- (void) setTearOffMenuRepresentation: (id) value {
    objc_setAssociatedObject(self, @selector(tearOffMenuRepresentation), value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

// An alternate goes with the item right before it in the menu when the two
// have the same key equivalent, letter case aside.
static BOOL isAlternateOfItem(NSMenuItem *item, NSMenuItem *previous) {
    return [item isAlternate] && previous != nil && ![previous isSeparatorItem] &&
           [[item keyEquivalent] caseInsensitiveCompare: [previous keyEquivalent]] == NSOrderedSame;
}

// The modifier keys an item's key equivalent needs: an upper-case key
// equivalent includes Shift.
static NSEventModifierFlags itemModifiers(NSMenuItem *item) {
    NSEventModifierFlags modifiers = NSCommandKeyMask | NSAlternateKeyMask |
                                     NSControlKeyMask | NSShiftKeyMask;
    NSEventModifierFlags mask = [item keyEquivalentModifierMask] & modifiers;
    NSString *key = [item keyEquivalent];

    if ([key length] > 0 && ![key isEqualToString: [key lowercaseString]])
        mask |= NSShiftKeyMask;
    return mask;
}

// Of an item and its alternates, the one for the modifier keys held: the
// first one shown unless one of the others is for exactly those keys, or for
// those keys added to the first one's.
static NSMenuItem *shownItemOfGroup(NSArray *group, NSEventModifierFlags flags) {
    NSMenuItem *first = nil;

    for (NSMenuItem *item in group)
        if (![item isHidden]) {
            first = item;
            break;
        }
    if (first == nil)
        return nil;

    NSEventModifierFlags held = flags & (NSCommandKeyMask | NSAlternateKeyMask |
                                         NSControlKeyMask | NSShiftKeyMask);
    if (held != 0) {
        NSEventModifierFlags withFirst = held | itemModifiers(first);
        for (NSMenuItem *item in group) {
            NSEventModifierFlags mask = itemModifiers(item);
            if (item != first && ![item isHidden] && (mask == held || mask == withFirst))
                return item;
        }
    }
    return first;
}

@implementation NSMenu (ShownItems)

- (NSArray *) _shownItemsWithModifierFlags: (NSEventModifierFlags) flags {
    NSMutableArray *shown = [NSMutableArray array];
    NSMutableArray *group = [NSMutableArray array];

    for (NSMenuItem *item in [self itemArray]) {
        if ([group count] > 0 && isAlternateOfItem(item, [group lastObject])) {
            [group addObject: item];
            continue;
        }
        if ([group count] > 0) {
            NSMenuItem *chosen = shownItemOfGroup(group, flags);
            if (chosen != nil)
                [shown addObject: chosen];
        }
        [group removeAllObjects];
        [group addObject: item];
    }
    if ([group count] > 0) {
        NSMenuItem *chosen = shownItemOfGroup(group, flags);
        if (chosen != nil)
            [shown addObject: chosen];
    }
    return shown;
}

- (NSArray *) _itemsWithAlternates {
    NSMutableArray *result = [NSMutableArray array];
    NSMenuItem *previous = nil;

    for (NSMenuItem *item in [self itemArray]) {
        if (isAlternateOfItem(item, previous)) {
            if (![previous isHidden] && [result lastObject] != previous)
                [result addObject: previous];
            if (![item isHidden])
                [result addObject: item];
        }
        previous = item;
    }
    return result;
}

+ (void) _drawOverlayForMenuHelpResultsInRect: (NSRect) rect
                                 withClipRect: (NSRect) clipRect
                                        flags: (NSUInteger) flags {
    (void) rect;
    (void) clipRect;
    (void) flags;
}

+ (void) _drawHelpResultsSeparatorInRect: (NSRect) rect
                            withClipRect: (NSRect) clipRect
                                   flags: (NSUInteger) flags {
    (void) rect;
    (void) clipRect;
    (void) flags;
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const _NSMenuDidCloseNotification = @"NSMenuDidCloseNotification";
NSString *const _NSMenuItemSelectedNotification = @"NSMenuItemSelectedNotification";
NSString *const _NSMenuWillOpenNotification = @"NSMenuWillOpenNotification";
NSString *const _NSMenuDidChangeTitleNotification = @"_NSMenuDidChangeTitleNotification";
NSString *const NSRecentDocumentsMenuName = @"NSRecentDocumentsMenu";
NSString *const NSRevertDocumentMenuName = @"NSRevertDocumentMenuName";
NSString *const NSServicesMenuName = @"NSServicesMenu";
NSString *const NSWindowsMenuName = @"NSWindowsMenu";
NSString *const NSShareDocumentMenuName = @"NSShareDocumentMenu";
