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
#import "NSPopover-Private.h"

NSNotificationName const NSPopoverDidCloseNotification = @"NSPopoverDidCloseNotification";
NSNotificationName const NSPopoverWillCloseNotification = @"NSPopoverWillCloseNotification";
NSNotificationName const NSPopoverWillShowNotification = @"NSPopoverWillShowNotification";
NSNotificationName const NSPopoverDidShowNotification = @"NSPopoverDidShowNotification";

// The shown popovers that close on their own (transient and semitransient), each with the window of the view
// it was shown next to. Neither is retained: a popover leaves the table when it closes or goes away.
static CFMutableDictionaryRef closingPopovers;

@implementation NSPopover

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
    return [_panel isVisible];
}

- (void) _notify: (NSNotificationName) name delegateSelector: (SEL) selector {
    [[NSNotificationCenter defaultCenter] postNotificationName: name object: self];
}

- (NSRect) _frameForSize: (NSSize) size {
    NSPoint origin;
    switch (_anchorEdge) {
    case NSMinXEdge:
        origin = NSMakePoint(NSMinX(_anchor) - size.width, NSMidY(_anchor) - size.height / 2);
        break;
    case NSMaxXEdge:
        origin = NSMakePoint(NSMaxX(_anchor), NSMidY(_anchor) - size.height / 2);
        break;
    case NSMinYEdge:
        origin = NSMakePoint(NSMidX(_anchor) - size.width / 2, NSMinY(_anchor) - size.height);
        break;
    default:
        origin = NSMakePoint(NSMidX(_anchor) - size.width / 2, NSMaxY(_anchor));
        break;
    }
    return NSMakeRect(origin.x, origin.y, size.width, size.height);
}

// The content asked for another size: the popover stays next to what it is shown for.
- (void) _panelDidResize: (NSNotification *) notification {
    [_panel setFrameOrigin: [self _frameForSize: [_panel frame].size].origin];
}

- (void) showRelativeToRect: (NSRect) positioningRect
                     ofView: (NSView *) positioningView
              preferredEdge: (NSRectEdge) preferredEdge
{
    NSWindow *window = [positioningView window];
    if (window == nil)
        [NSException raise: NSInternalInconsistencyException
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
    NSRect anchor = [window convertRectToScreen: [positioningView convertRect: positioningRect toView: nil]];
    _anchor = anchor;
    _anchorEdge = preferredEdge;

    if (_panel == nil) {
        _panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                            styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered
                                                defer: NO];
        [_panel setReleasedWhenClosed: NO];
        [_panel setLevel: NSPopUpMenuWindowLevel];
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_panelDidResize:)
                                                     name: NSWindowDidResizeNotification
                                                   object: _panel];
    }
    [_panel setAppearance: [self effectiveAppearance]];
    [_panel setContentView: content];
    [_panel setFrame: [self _frameForSize: size] display: NO];

    if (closingPopovers == NULL)
        closingPopovers = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, NULL);
    if (_behavior == NSPopoverBehaviorTransient || _behavior == NSPopoverBehaviorSemitransient)
        CFDictionarySetValue(closingPopovers, self, window);
    else
        CFDictionaryRemoveValue(closingPopovers, self);

    [self _notify: NSPopoverWillShowNotification delegateSelector: @selector(popoverWillShow:)];
    [_panel orderFront: nil];
    [self _notify: NSPopoverDidShowNotification delegateSelector: @selector(popoverDidShow:)];
}

- (void) performClose: (id) sender {
    if ([_delegate respondsToSelector: @selector(popoverShouldClose:)] &&
        ![_delegate popoverShouldClose: self])
        return;
    [self close];
}

- (void) close {
    if (![self isShown])
        return;
    if (closingPopovers != NULL)
        CFDictionaryRemoveValue(closingPopovers, self);
    [self _notify: NSPopoverWillCloseNotification delegateSelector: @selector(popoverWillClose:)];
    [_panel orderOut: nil];
    [self _notify: NSPopoverDidCloseNotification delegateSelector: @selector(popoverDidClose:)];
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
