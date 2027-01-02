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

#import "private-include/AppKit/NSMenuBarController.h"
#import "NSWindow-Private.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSMainMenuView.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSGlobalMenu+Private.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreGraphics/CGSNativeConnection.h>
#include <notify.h>
#include <dispatch/dispatch.h>
#include <unistd.h>
#import "NSNotifyRunLoop.h"

@interface NSApplication (NSMenuBarControllerAppearance)
- (NSAppearance *) _interfaceStyleAppearance;
@end

@interface NSWindow (NSMenuBarControllerStrip)
- (BOOL) hasMainMenu;
+ (void) _updateMainWindowMenuStrips;
@end

@implementation NSMenuBarWindow

// The menu bar is on the first screen, wherever the key window is: +[NSScreen mainScreen] is the screen of the key
// window.
static NSRect menuBarScreenFrame(void) {
    return [[[NSScreen screens] firstObject] frame];
}

- (instancetype) initWithMenu: (NSMenu *) menu applicationName: (NSString *) name {
    NSRect screen = menuBarScreenFrame();
    NSRect frame = NSMakeRect(NSMinX(screen), NSMaxY(screen), NSWidth(screen),
                              [NSMainMenuView menuHeight]);

    self = [super initWithContentRect: frame
                            styleMask: NSBorderlessWindowMask | NSAppKitPrivateWindow
                              backing: NSBackingStoreBuffered
                                defer: NO];
    if (self == nil)
        return nil;

    [self setLevel: NSMainMenuWindowLevel];
    [self setReleasedWhenClosed: NO];
    [self setHasShadow: NO];

    _barView = [[NSMainMenuView alloc]
            initWithFrame: NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))
                     menu: menu];
    [_barView setApplicationName: name];
    [_barView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [[self contentView] addSubview: _barView];
    [self placeAtTopOfScreen];
    return self;
}

- (void) dealloc {
    [_barView release];
    [super dealloc];
}

// QUIRK: the menu bar follows the interface style of the system and not the appearance of the application it belongs to.
// Evidence: black-box screen images on macOS 10.14.4 (tier 2): an application whose own appearance is DarkAqua has a light
// bar in light mode, and the bar turns dark with the system setting. Test: appkit-menu-bar-dark.m
- (NSAppearance *) effectiveAppearance {
    return [NSApp _interfaceStyleAppearance];
}

- (BOOL) canBecomeKeyWindow {
    return NO;
}

- (BOOL) canBecomeMainWindow {
    return NO;
}

- (void) setMainMenu: (NSMenu *) menu {
    [_barView setMenu: menu];
    [_barView setNeedsDisplay: YES];
}

- (void) setApplicationName: (NSString *) name {
    [_barView setApplicationName: name];
}

- (void) menuChanged {
    [_barView setNeedsDisplay: YES];
}

- (void) placeAtTopOfScreen {
    NSRect screen = menuBarScreenFrame();
    CGFloat height = [NSMainMenuView menuHeight];

    NSRect frame = NSMakeRect(NSMinX(screen), NSMaxY(screen) - height,
                              NSWidth(screen), height);

    if (!NSEqualRects(frame, [self frame]))
        [self setFrame: frame display: NO];
}

@end

#if !__BLOCKS__
static void ownershipNotified(void *controller);
#endif

@implementation NSMenuBarController

// The controller that has the main menu. A display also makes controllers without one, to look for a global menu.
static NSMenuBarController *mainMenuController;

+ (NSString *) applicationName {
    NSBundle *bundle = [NSBundle mainBundle];
    NSString *name = [bundle objectForInfoDictionaryKey: @"CFBundleDisplayName"];

    if ([name length] == 0)
        name = [bundle objectForInfoDictionaryKey: @"CFBundleName"];
    if ([name length] == 0)
        name = [[NSProcessInfo processInfo] processName];
    return name;
}

+ (void) systemAppearanceDidChange {
    [[mainMenuController bar] _effectiveAppearanceDidChange];
}

- (instancetype) initWithDelegate: (id<NSMenuBarControllerDelegate>) delegate {
    if ((self = [super init]) == nil)
        return nil;

    _delegate = delegate;
    _ownerToken = -1;

    // Another process becoming the front application, or the owner of the menu bar, or the focus
    // leaving the Darling applications is posted under this name.
    // The block does not retain the controller (a __block variable is not retained by a copied
    // block under manual reference counting); -dealloc cancels the registration.
#if __BLOCKS__
    __block NSMenuBarController *controller = self;

    notify_register_dispatch(kCGSFrontProcessNotificationName, &_ownerToken, dispatch_get_main_queue(),
                             ^(int unused) {
                                 [controller refreshOwnership];
                                 [controller update];
                             });
#else
    if (!_NSObserveNotifyNameOnMainRunLoop(kCGSFrontProcessNotificationName, ownershipNotified, self, &_ownerToken))
        _ownerToken = -1;
#endif
    [self refreshOwnership];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    [center addObserver: self
               selector: @selector(applicationActivationChanged:)
                   name: NSApplicationDidBecomeActiveNotification
                 object: nil];
    [center addObserver: self
               selector: @selector(applicationActivationChanged:)
                   name: NSApplicationDidResignActiveNotification
                 object: nil];
    [center addObserver: self
               selector: @selector(screensChanged:)
                   name: NSApplicationDidChangeScreenParametersNotification
                 object: nil];
    [center addObserver: self
               selector: @selector(menuStructureChanged:)
                   name: NSMenuDidAddItemNotification
                 object: nil];
    [center addObserver: self
               selector: @selector(menuStructureChanged:)
                   name: NSMenuDidRemoveItemNotification
                 object: nil];
    [center addObserver: self
               selector: @selector(menuStructureChanged:)
                   name: NSMenuDidChangeItemNotification
                 object: nil];
    return self;
}

- (void) dealloc {
    if (_ownerToken >= 0) {
#if __BLOCKS__
        notify_cancel(_ownerToken);
#else
        _NSCancelNotifyObservation(_ownerToken);
#endif
    }
    if (mainMenuController == self)
        mainMenuController = nil;
    _delegate = nil;
    [self cancelHide];
    [self stopRedrawingBar];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_bar close];
    [_bar release];
    [_menu release];
    [super dealloc];
}

- (void) setMainMenu: (NSMenu *) menu {
    if (menu == _menu)
        return;

    [_menu release];
    _menu = [menu retain];
    mainMenuController = self;
    [_bar setMainMenu: _menu];
    [self update];
}

// Whether a menu was changed that belongs to the main menu.
- (void) menuStructureChanged: (NSNotification *) notification {
    if (_menu == nil)
        return;

    NSMenu *menu = [notification object];

    while ([menu supermenu] != nil && menu != _menu)
        menu = [menu supermenu];
    if (menu != _menu)
        return;

    if ([_delegate respondsToSelector: @selector(menuBarControllerMenuDidChange:)])
        [_delegate menuBarControllerMenuDidChange: self];
    [_bar menuChanged];
}

- (void) applicationActivationChanged: (NSNotification *) notification {
    [self refreshOwnership];
    [self update];
}

// The first screen may be another one now, or have another size. The window system may also have taken the bar away
// with the screen it was on, in which case this shows it again.
- (void) screensChanged: (NSNotification *) notification {
    [self update];
}

// Whether the application asks for the menu bar to be out of the way: through
// its presentation options or their like in other frameworks, or because a window of it is in full screen mode
// (it has the full screen style), where the menu bar is hidden as well.
static BOOL menuBarHiddenByApplication(void) {
    // The presentation options, HIToolbox's calls and a captured display
    if (_CGSMenuBarHidden())
        return YES;

    return ([[NSApp keyWindow] styleMask] & NSWindowStyleMaskFullScreen) != 0 ||
           ([[NSApp mainWindow] styleMask] & NSWindowStyleMaskFullScreen) != 0;
}

// Whether a visible window of the application carries the menu strip, so the
// menu has a place inside the application's windows.
static BOOL visibleWindowCarriesMenuStrip(void) {
    static char stripOwner;
    BOOL carried = NO;

    if (![NSWindow _usesInWindowMenuBar])
        return NO;

    for (NSWindow *window in [NSApp windows]) {
        if ([window isKindOfClass: [NSMenuBarWindow class]])
            continue;
        if ([window isVisible] && [window hasMainMenu]) {
            carried = YES;
            break;
        }
    }
    // The Menu Manager of a Carbon application, which can be in the same process, draws its menu in the same
    // strips: while its windows carry them the bar is not shown for this menu either.
    _CGSMenuStripSetCarried(&stripOwner, carried);
    return carried || _CGSMenuStripCarriedByOthers(&stripOwner);
}

- (void) refreshOwnership {
    pid_t owner = 0;

    _ownsMenuBar = _CGSGetMenuBarOwnerProcess(&owner) == kCGErrorSuccess && owner == getpid();
}

// The bar is shown while the application owns the menu bar, has a main menu and
// the menu is neither in the desktop's global menu nor in the strip of a window,
// unless the application hides the menu bar. The owner is the application that
// became active last, unless that one is an agent application (LSUIElement),
// which leaves the menu bar to the one before it.
- (BOOL) barWanted {
    return [self barWantedWhileActive] && NSApp != nil && _ownsMenuBar;
}

// How long the bar stays after the application stopped being active.
static const NSTimeInterval barHideDelay = 0.5;

// Whether the bar would be wanted if the application were active.
- (BOOL) barWantedWhileActive {
    // Asked before anything else that can rule the bar out: asking also tells the other frameworks of the process
    // whether a window of AppKit carries the menu strip.
    return [self hasMenuForBar] && !visibleWindowCarriesMenuStrip() && [self barHasPlace];
}

- (BOOL) barWantedWhenNoWindowCarries {
    return [self hasMenuForBar] && [self barHasPlace];
}

- (BOOL) hasMenuForBar {
    return _menu != nil && NSApp != nil && ![_delegate menuBarControllerDesktopShowsMenu: self];
}

- (BOOL) barHasPlace {
    // A menu bar window of the Menu Manager of a Carbon application in the same process is the process's bar already
    return !menuBarHiddenByApplication() && !_CGSMenuBarWindowShownByOthers(self);
}

+ (BOOL) menuBarCoversScreen {
    // The second question is about the bar of a Carbon application's Menu Manager.
    return [mainMenuController barWantedWhileActive] || _CGSMenuBarWindowShownByOthers(NULL);
}

- (void) cancelHide {
    [_hideTimer invalidate];
    _hideTimer = nil;
}

// The moment is over: the application did not become active again.
- (void) hideTimerFired: (NSTimer *) timer {
    _hideTimer = nil;
    [self refreshOwnership];
    [self updateWaitingForHide: NO];
}

- (void) update {
    [self updateWaitingForHide: YES];
}

// With waiting, a bar that is only wanted while the application is active
// stays for barHideDelay after the application stopped being active, and is
// hidden then.
- (void) updateWaitingForHide: (BOOL) waiting {
    // Presentation options and window styles have no notification of their
    // own, so the observer below keeps checking while the application has a
    // main menu.
    if (_menu == nil)
        [self stopRedrawingBar];
    else
        [self startRedrawingBar];

    if (![self barWanted]) {
        if (waiting && _barShown && [self barWantedWhileActive]) {
            // Inactive, which may be a moment between two windows: wait before hiding.
            if (_hideTimer == nil) {
                _hideTimer = [NSTimer timerWithTimeInterval: barHideDelay
                                                     target: self
                                                   selector: @selector(hideTimerFired:)
                                                   userInfo: nil
                                                    repeats: NO];
                [[NSRunLoop currentRunLoop] addTimer: _hideTimer forMode: NSRunLoopCommonModes];
            }
            return;
        }
        [self cancelHide];
        [_bar orderOut: nil];
        _barShown = NO;
        _CGSMenuBarWindowSetShown(self, NO);
        // This can run from the run loop observer with no event to flush it.
        [_delegate menuBarControllerDidUpdateBar: self];
        return;
    }

    [self cancelHide];
    if (_bar == nil)
        _bar = [[NSMenuBarWindow alloc] initWithMenu: _menu
                                     applicationName: [NSMenuBarController applicationName]];
    [_bar placeAtTopOfScreen];
    // The bar is updated on every pass of the run loop that finds its state
    // changed; a bar that is already shown stays where it is.
    if (![_bar isVisible])
        [_bar orderFront: nil];
    _barShown = YES;
    _CGSMenuBarWindowSetShown(self, YES);
    [_delegate menuBarControllerDidUpdateBar: self];
}

static void redrawBar(CFRunLoopObserverRef observer, CFRunLoopActivity activity,
                      void *info) {
    NSMenuBarController *controller = info;

    // With the strip in the main window only, the window that carries it follows the main window, the windows that are
    // shown and the windows of the other frameworks of the process (which wake the run loop when that changes).
    [NSWindow _updateMenuStripsForMenuBarVisibility];
    [NSWindow _updateMainWindowMenuStrips];
    // For the window system: whether the bar is wanted once no window carries the menu.
    _CGSSetApplicationHasTopMenuBar([controller barWantedWhenNoWindowCarries]);
    if ([controller barWanted] != [controller barShown])
        [controller update];
    [[controller bar] displayIfNeeded];
}

- (BOOL) barShown {
    return _barShown;
}

- (NSMenuBarWindow *) bar {
    return _bar;
}

// Before the run loop sleeps, which includes the waits of the loops that track
// the mouse in a menu.
- (void) startRedrawingBar {
    if (_displayObserver != NULL)
        return;

    CFRunLoopObserverContext context = {.version = 0, .info = self};

    _displayObserver = CFRunLoopObserverCreate(kCFAllocatorDefault,
                                               kCFRunLoopBeforeWaiting, true, 0,
                                               redrawBar, &context);
    CFRunLoopAddObserver(CFRunLoopGetMain(), _displayObserver,
                         kCFRunLoopCommonModes);
}

- (void) stopRedrawingBar {
    if (_displayObserver == NULL)
        return;
    CFRunLoopObserverInvalidate(_displayObserver);
    CFRelease(_displayObserver);
    _displayObserver = NULL;
}

@end

#if !__BLOCKS__
static void ownershipNotified(void *controller) {
    [(NSMenuBarController *) controller refreshOwnership];
    [(NSMenuBarController *) controller update];
}
#endif
