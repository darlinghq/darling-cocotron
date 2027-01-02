/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSApplication.h>
#import "NSDelegateNotifications.h"
#import <AppKit/NSPanel.h>
#import <AppKit/NSPopover.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarItem.h>
#import "NSPopover-Private.h"
#import <objc/runtime.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new" // AppKit itself is never older

@interface NSToolbarItem (NSPopoverAnchor)
- (NSView *) _enclosingView;
@end

@interface NSToolbar (NSPopoverAnchor)
- (NSWindow *) _window;
@end

NSNotificationName const NSPopoverDidCloseNotification = @"NSPopoverDidCloseNotification";
NSNotificationName const NSPopoverWillCloseNotification = @"NSPopoverWillCloseNotification";
NSNotificationName const NSPopoverWillShowNotification = @"NSPopoverWillShowNotification";
NSNotificationName const NSPopoverDidShowNotification = @"NSPopoverDidShowNotification";

// The shown popovers that close on their own (transient and semitransient), each with the window of the view
// it was shown next to. Neither is retained: a popover leaves the table when it closes or goes away.
static CFMutableDictionaryRef closingPopovers;

@interface NSWindow (DarlingPopover)
- (void) _establishFirstResponder;
- (void) _keepFirstResponderWhenMadeKey;
- (NSView *) _firstKeyViewInReadingOrder;
- (void) _passKeyToFrontmostWindow;
- (BOOL) _withholdsFirstMouseEvent: (NSEvent *) event fromView: (NSView *) view;
@end

// QUIRK: the window of a popover can become the key window, although it is borderless, but not the main window. Not
// documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-popover-keyboard.m
//
// Different from macOS on purpose: there the key window of the application stays the window the popover was shown from,
// and the popover gets the keys all the same. Here keys go to the key window only, so the popover becomes it, but AppKit
// asks for that only if a view in the popover needs the keyboard.
__attribute__((visibility("hidden")))
@interface DarlingPopoverPanel : NSPanel {
    NSWindow *_shownFrom; // weak
    NSPopover *_popover;
    BOOL _isShown, _isAsking, _isClosing;
}
@property(assign) NSWindow *shownFrom;
@property(assign) NSPopover *popover; // clears it when it goes away
@property BOOL isShown, isAsking, isClosing;
@end

@implementation DarlingPopoverPanel

@synthesize popover = _popover;
@synthesize isShown = _isShown;
@synthesize isAsking = _isAsking;
@synthesize isClosing = _isClosing;

- (NSWindow *) shownFrom {
    return objc_loadWeak((id *) &_shownFrom);
}

- (void) setShownFrom: (NSWindow *) window {
    objc_storeWeak((id *) &_shownFrom, window);
}

- (void) dealloc {
    objc_storeWeak((id *) &_shownFrom, nil);
    [super dealloc];
}

- (BOOL) canBecomeKeyWindow {
    return YES;
}

- (BOOL) _isPopoverWindow {
    return YES;
}

// A click never has to activate a popover first (observed on macOS 26.7.3).
- (BOOL) _withholdsFirstMouseEvent: (NSEvent *) event fromView: (NSView *) view {
    return NO;
}

// The menu's Close Window is for the window the popover belongs to, which is the key window on macOS.
- (void) performClose: (id) sender {
    [[self shownFrom] performClose: sender];
}

// The key status goes back to the window the popover was shown from; past a popover that is gone, to the window of that one.
- (void) _passKeyToFrontmostWindow {
    NSWindow *window = [self shownFrom];
    for (int depth = 0; depth < 16 && [window isKindOfClass: [DarlingPopoverPanel class]] && ![window isVisible]; depth++)
        window = [(DarlingPopoverPanel *) window shownFrom];
    if ([window isVisible] && [window canBecomeKeyWindow])
        [window becomeKeyWindow];
    else
        [super _passKeyToFrontmostWindow];
}

@end

@implementation NSPopover

static char fullSizeContentKey;

// A popover has no chevron here, so the content already fills the whole window and the property changes nothing.
- (BOOL) hasFullSizeContent {
    return objc_getAssociatedObject(self, &fullSizeContentKey) != nil;
}

- (void) setHasFullSizeContent: (BOOL) fullSize {
    objc_setAssociatedObject(self, &fullSizeContentKey,
                             fullSize ? [NSNumber numberWithBool: YES] : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) isDetached {
    // The popover has no separate detached-window presentation.
    return NO;
}

- (void) showRelativeToToolbarItem: (NSToolbarItem *) item {
    NSView *anchor = [item _enclosingView];
    NSWindow *window = [[item toolbar] _window];

    if (window == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"The toolbar item %@ is in no toolbar or its toolbar in no window", [item itemIdentifier]];

    NSRect rect = [anchor bounds];
    if ([anchor window] != window || [anchor isHiddenOrHasHiddenAncestor]) {
        // The item is in the overflow menu, whose button is at the right end of the toolbar.
        anchor = [window contentView];
        rect = [anchor bounds];
        rect = NSMakeRect(MAX(NSMinX(rect), NSMaxX(rect) - 24), [anchor isFlipped] ? NSMinY(rect) : NSMaxY(rect) - 1,
                          MIN(24, NSWidth(rect)), 1);
    }
    // below the item
    [self showRelativeToRect: rect ofView: anchor preferredEdge: [anchor isFlipped] ? NSMaxYEdge : NSMinYEdge];
}

@synthesize behavior = _behavior;
@synthesize animates = _animates;
@synthesize contentViewController = _contentViewController;
@synthesize positioningRect = _positioningRect;

- (instancetype) init {
    if ((self = [super init]))
        _animates = YES;
    return self;
}

// Keyed-archive names as GNUstep's NSPopover (LGPL, libs-gui) reads them.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ only decodes keyed archives", [self class]];
    if ((self = [super initWithCoder: coder])) {
        [self setHasFullSizeContent: [coder decodeBoolForKey: @"NSHasFullSizeContent"]];
        _behavior = [coder decodeIntegerForKey: @"NSBehavior"];
        _animates = [coder decodeBoolForKey: @"NSAnimates"];
        _contentSize = NSMakeSize([coder decodeDoubleForKey: @"NSContentWidth"],
                                  [coder decodeDoubleForKey: @"NSContentHeight"]);
        _contentViewController = [[coder decodeObjectForKey: @"NSContentViewController"] retain];
    }
    return self;
}

// The size the content view controller prefers, if it has a full one, or else NSZeroSize.
- (NSSize) _preferredSize {
    NSSize size = [_contentViewController preferredContentSize];
    return size.width > 0 && size.height > 0 ? size : NSZeroSize;
}

// Observed on macOS 26.7.3 (tier 2, black-box probe): while the popover is shown, the size its controller prefers wins.
// Test: tests/appkit-view-controller-preferred-size.m
- (NSSize) contentSize {
    NSSize preferred = [self isShown] ? [self _preferredSize] : NSZeroSize;
    return NSEqualSizes(preferred, NSZeroSize) ? _contentSize : preferred;
}

- (void) setContentSize: (NSSize) size {
    _contentSize = size;
}

- (id<NSPopoverDelegate>) delegate {
    return _delegate;
}

// The delegate is an observer of the popover's notifications for the methods it implements.
- (void) setDelegate: (id<NSPopoverDelegate>) delegate {
    NSDelegateNotification notes[] = {{NSPopoverWillShowNotification, @selector(popoverWillShow:)},
                                      {NSPopoverDidShowNotification, @selector(popoverDidShow:)},
                                      {NSPopoverWillCloseNotification, @selector(popoverWillClose:)},
                                      {NSPopoverDidCloseNotification, @selector(popoverDidClose:)},
                                      {nil, NULL}};

    NSDelegateNotificationsRemove(_delegate, self, notes);
    _delegate = delegate;
    NSDelegateNotificationsAdd(_delegate, self, notes);
}

- (void) dealloc {
    if (closingPopovers != NULL)
        CFDictionaryRemoveValue(closingPopovers, self);
    [self setDelegate: nil];
    [(DarlingPopoverPanel *) _panel setPopover: nil];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_panel orderOut: nil];
    [_panel release];
    [_appearance release];
    [_contentViewController release];
    [super dealloc];
}

- (NSAppearance *) appearance {
    return _appearance;
}

- (void) setAppearance: (NSAppearance *) appearance {
    [self willChangeValueForKey: @"effectiveAppearance"];
    [appearance retain];
    [_appearance release];
    _appearance = appearance;
    [self didChangeValueForKey: @"effectiveAppearance"];
    [_panel setAppearance: [self effectiveAppearance]];
}

// Private API: asks that the content be drawn with the popover's appearance. The content is
// always given the popover's effective appearance here (see -showRelativeToRect:...), so there
// is nothing to change.
- (void) _setRequiresCorrectContentAppearance: (BOOL) flag {
}

- (NSAppearance *) effectiveAppearance {
    if (_appearance != nil)
        return _appearance;
    // QUIRK: without an appearance of its own, a popover's effective
    // appearance is NSAppearanceNameVibrantLight or NSAppearanceNameVibrantDark,
    // whichever matches the application's effective appearance, not the
    // application's appearance itself. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2). Test: tests/appkit-popover-appearance.m
    NSAppearanceName name = [[NSApp effectiveAppearance]
            bestMatchFromAppearancesWithNames: [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil]];
    return [NSAppearance appearanceNamed: [name isEqualToString: NSAppearanceNameDarkAqua]
                                                  ? NSAppearanceNameVibrantDark
                                                  : NSAppearanceNameVibrantLight];
}

- (BOOL) isShown {
    return [(DarlingPopoverPanel *) _panel isShown];
}

- (void) _notify: (NSNotificationName) name delegateSelector: (SEL) selector {
    [[NSNotificationCenter defaultCenter] postNotificationName: name object: self];
}

- (void) _chooseFocus {
    if ([_panel firstResponder] == _panel) // or else the content's -viewDidAppear has chosen
        [_panel _establishFirstResponder];
    // The program may have linked the views to each other, but not the content view to the first one.
    if ([_panel firstResponder] == _panel)
        [_panel makeFirstResponder: [_panel _firstKeyViewInReadingOrder]];
    [_panel _keepFirstResponderWhenMadeKey];
    NSResponder *first = [_panel firstResponder];
    if ([first isKindOfClass: [NSView class]] && [(NSView *) first needsPanelToBecomeKey])
        [_panel makeKeyWindow];
}

// The anchor is kept in the coordinates of the window the popover is shown from, which it moves with.
- (NSRect) _frameForSize: (NSSize) size relativeToWindow: (NSWindow *) window {
    NSRect anchor = [window convertRectToScreen: _anchor];
    NSPoint origin;
    switch (_anchorEdge) {
    case NSMinXEdge:
        origin = NSMakePoint(NSMinX(anchor) - size.width, NSMidY(anchor) - size.height / 2);
        break;
    case NSMaxXEdge:
        origin = NSMakePoint(NSMaxX(anchor), NSMidY(anchor) - size.height / 2);
        break;
    case NSMinYEdge:
        origin = NSMakePoint(NSMidX(anchor) - size.width / 2, NSMinY(anchor) - size.height);
        break;
    default:
        origin = NSMakePoint(NSMidX(anchor) - size.width / 2, NSMaxY(anchor));
        break;
    }
    return NSMakeRect(origin.x, origin.y, size.width, size.height);
}

// The content asked for another size: the popover stays next to what it is shown for.
- (void) _panelDidResize: (NSNotification *) notification {
    NSWindow *window = [(DarlingPopoverPanel *) _panel shownFrom];
    if (window != nil)
        [_panel setFrameOrigin: [self _frameForSize: [_panel frame].size relativeToWindow: window].origin];
}

- (void) showRelativeToRect: (NSRect) positioningRect
                     ofView: (NSView *) positioningView
              preferredEdge: (NSRectEdge) preferredEdge
{
    NSWindow *window = [positioningView window];
    if (window == nil)
        [NSException raise: NSInvalidArgumentException // as observed on macOS 26.7.3
                    format: @"NSPopover positioning view %@ is not in a window", positioningView];
    if (_contentViewController == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"NSPopover %@ has no content view controller", self];

    NSView *content = [_contentViewController view];
    NSSize size = [self _preferredSize];
    if (NSEqualSizes(size, NSZeroSize))
        size = NSEqualSizes(_contentSize, NSZeroSize) ? [content frame].size : _contentSize;
    if (NSIsEmptyRect(positioningRect))
        positioningRect = [positioningView bounds];
    _positioningRect = positioningRect;

    // The edge is given in the positioning view's coordinates; screen coordinates are never flipped.
    if ([positioningView isFlipped] && (preferredEdge == NSMinYEdge || preferredEdge == NSMaxYEdge))
        preferredEdge = preferredEdge == NSMinYEdge ? NSMaxYEdge : NSMinYEdge;
    _anchor = [positioningView convertRect: positioningRect toView: nil];
    _anchorEdge = preferredEdge;

    if (_panel == nil) {
        _panel = [[DarlingPopoverPanel alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [_panel setReleasedWhenClosed: NO];
        [_panel setLevel: NSPopUpMenuWindowLevel];
        [_panel setBecomesKeyOnlyIfNeeded: YES];
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_panelDidResize:)
                                                     name: NSWindowDidResizeNotification
                                                   object: _panel];
    }
    [_panel setAppearance: [self effectiveAppearance]];
    // One that is shown already keeps its focus. Setting even the same content view again would end the editing.
    // (Another popover may have taken the view since.)
    BOOL hasContent = [_panel contentView] == content && [content window] == _panel;
    BOOL keepsFocus = [self isShown] && [_panel isVisible] && hasContent;
    if (!hasContent) {
        [_panel setInitialFirstResponder: nil]; // may be a view of the content before
        [_panel setContentView: content];
    }
    [(DarlingPopoverPanel *) _panel setShownFrom: window];
    [(DarlingPopoverPanel *) _panel setPopover: self];
    [_panel setFrame: [self _frameForSize: size relativeToWindow: window] display: NO];

    if (closingPopovers == NULL)
        closingPopovers = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, NULL);
    if (_behavior == NSPopoverBehaviorTransient || _behavior == NSPopoverBehaviorSemitransient)
        CFDictionarySetValue(closingPopovers, self, window);
    else
        CFDictionaryRemoveValue(closingPopovers, self);

    [self _notify: NSPopoverWillShowNotification delegateSelector: @selector(popoverWillShow:)];
    // QUIRK: a text field in a popover is edited as soon as the popover is shown, whatever got the focus in
    // popoverWillShow:. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/appkit-popover-keyboard.m
    if (!keepsFocus)
        [_panel makeFirstResponder: nil];
    [(DarlingPopoverPanel *) _panel setIsShown: YES];
    // QUIRK: the window of a popover is a child window of the window it is shown from, until it closes. Not documented.
    // Evidence: black-box observation on macOS 26.7.3 and 27.3 (tier 2). It moves with that window, and a window system
    // that does not tell where its windows are (Wayland) places it relative to that window.
    // Test: tests/appkit-popover-parent-window.m
    [window addChildWindow: _panel ordered: NSWindowAbove];
    [_panel orderFront: nil];
    if (!keepsFocus && [self isShown])
        [self _chooseFocus];
    [self _notify: NSPopoverDidShowNotification delegateSelector: @selector(popoverDidShow:)];
}

- (void) performClose: (id) sender {
    DarlingPopoverPanel *panel = (DarlingPopoverPanel *) _panel;
    if ([panel isAsking] || [panel isClosing])
        return;
    // The delegate may close the popover or its window while it is asked.
    [panel setIsAsking: YES];
    BOOL refused = NO;
    @try {
        refused = [_delegate respondsToSelector: @selector(popoverShouldClose:)] && ![_delegate popoverShouldClose: self];
    } @finally {
        [panel setIsAsking: NO];
    }
    if (!refused)
        [self close];
}

- (void) close {
    DarlingPopoverPanel *panel = (DarlingPopoverPanel *) _panel;
    if (![self isShown] || [panel isClosing])
        return;
    [panel setIsClosing: YES];
    if (closingPopovers != NULL)
        CFDictionaryRemoveValue(closingPopovers, self);
    @try {
        [self _notify: NSPopoverWillCloseNotification delegateSelector: @selector(popoverWillClose:)];
        // Before the key status moves: a program that closes the popover because of that has nothing left to close.
        [panel setIsShown: NO];
        [panel orderOut: nil];
    } @finally {
        [panel setIsClosing: NO];
    }
    [self _notify: NSPopoverDidCloseNotification delegateSelector: @selector(popoverDidClose:)];
}

// QUIRK: a popover disappears with the window it was shown from. A transient one is closed, after its delegate was asked;
// any other gets no message and still says that it is shown. Not documented. Evidence: black-box observation on macOS
// 26.7.3 (tier 2). Test: tests/appkit-popover-keyboard.m
// GUESS: it does not come back with the window.
+ (void) _windowWasOrderedOut: (NSWindow *) window {
    for (NSWindow *panel in [[[NSApp windows] copy] autorelease]) {
        if (![panel isKindOfClass: [DarlingPopoverPanel class]] || ![panel isVisible] ||
            [(DarlingPopoverPanel *) panel shownFrom] != window)
            continue;
        NSPopover *popover = [[[(DarlingPopoverPanel *) panel popover] retain] autorelease];
        if ([popover behavior] == NSPopoverBehaviorTransient)
            [popover performClose: nil];
        if ([(DarlingPopoverPanel *) panel shownFrom] != window)
            continue; // the delegate has shown it elsewhere
        if (popover != nil && closingPopovers != NULL)
            CFDictionaryRemoveValue(closingPopovers, popover); // no click has to close it any more
        [panel orderOut: nil];
    }
}

// The popover's own window, or the window of a popover shown (at any depth) from a view in it.
- (BOOL) _ownsWindow: (NSWindow *) window {
    for (int depth = 0; window != nil && depth < 16; depth++) {
        if (window == _panel)
            return YES;
        NSWindow *next = nil;
        for (NSPopover *other in [(NSDictionary *) closingPopovers allKeys])
            if (other->_panel == window)
                next = (NSWindow *) CFDictionaryGetValue(closingPopovers, other);
        window = next;
    }
    return NO;
}

// A transient popover closes when the user interacts with something outside it, a semitransient one when that is
// in the window of the view it was shown next to; the delegate may keep it open (popoverShouldClose:). The event
// goes on to its target either way.
+ (void) _closeForMouseDown: (NSEvent *) event {
    if (closingPopovers == NULL || CFDictionaryGetCount(closingPopovers) == 0)
        return;
    NSWindow *window = [event window];
    NSArray *popovers = [(NSDictionary *) closingPopovers allKeys];
    for (NSPopover *popover in popovers) {
        if (CFDictionaryGetValue(closingPopovers, popover) == NULL || ![popover isShown] || [popover _ownsWindow: window])
            continue;
        if (popover->_behavior == NSPopoverBehaviorSemitransient && window != CFDictionaryGetValue(closingPopovers, popover))
            continue;
        [popover performClose: nil];
    }
}

@end

NSString * const NSPopoverCloseReasonKey = @"NSPopoverCloseReasonKey";

// Values observed on macOS 26.1 (black-box probe of the public constants).
NSPopoverCloseReasonValue const NSPopoverCloseReasonStandard = @"NSPopoverCloseReasonStandard";
NSPopoverCloseReasonValue const NSPopoverCloseReasonDetachToWindow = @"NSPopoverCloseReasonDetachToWindow";
