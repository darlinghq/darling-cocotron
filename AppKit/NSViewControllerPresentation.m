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
#import <AppKit/NSModalSessionX.h>
#import <AppKit/NSPopover.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>
#import <AppKit/NSWindow.h>

// The evidence of the QUIRK comments below is black-box observation on macOS 26.7.3 (tier 2). Unless a comment says
// otherwise, the test is tests/appkit-viewcontroller-presentation.m.

// The window of a sheet or a modal window. -[NSWindow performClose:] ends a modal session without closing the window;
// this one closes, which dismisses the controller.
// QUIRK: -performClose: does nothing to a sheet. Undocumented.
@interface _NSPresentedControllerWindow : NSWindow
@end

@implementation _NSPresentedControllerWindow

- (void) performClose: (id) sender {
    if ([self isSheet])
        return;
    id<NSWindowDelegate> delegate = [self delegate];
    if (![delegate respondsToSelector: @selector(windowShouldClose:)] || [delegate windowShouldClose: self])
        [self close];
}

@end

// Shows the controller in a window of its own. Code of the application runs while a window appears, and can dismiss
// the controller then; _dismissed tells the rest of the presentation. Subclasses implement -_windowWillClose:.
@interface _NSWindowPresentationAnimator : NSObject {
    NSWindow *_window;
    BOOL _dismissed;
}
@end

@implementation _NSWindowPresentationAnimator

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_window release];
    [super dealloc];
}

- (void) _makeWindowForController: (NSViewController *) controller {
    NSSize size = [controller preferredContentSize];

    _window = [[_NSPresentedControllerWindow windowWithContentViewController: controller] retain];
    [_window setReleasedWhenClosed: NO];
    [_window setStyleMask: [_window styleMask] & ~NSWindowStyleMaskMiniaturizable];
    if (size.width > 0 && size.height > 0)
        [_window setContentSize: size];
    // QUIRK: the window of a controller without a title gets a generic one. Undocumented. The word is our own.
    [_window setTitle: [controller title] ?: @"Window"];
    // The presented controller is the delegate, whether or not it declares the protocol.
    [_window setDelegate: (id<NSWindowDelegate>) controller];
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_windowWillClose:)
                                                 name: NSWindowWillCloseNotification
                                               object: _window];
}

- (void) _windowDismissed {
    _dismissed = YES;
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_window setDelegate: nil];
}

@end

@interface _NSSheetPresentationAnimator : _NSWindowPresentationAnimator <NSViewControllerPresentationAnimator>
@end

@implementation _NSSheetPresentationAnimator

- (void) _beginSheetOnWindow: (NSWindow *) parent {
    [NSApp beginSheet: _window modalForWindow: parent modalDelegate: nil didEndSelector: NULL contextInfo: NULL];
    // Dismissed while it appeared: the window was ordered in after that.
    if (_dismissed) {
        [NSApp endSheet: _window];
        [_window orderOut: nil];
    }
}

- (void) animatePresentationOfViewController: (NSViewController *) controller
                          fromViewController: (NSViewController *) fromController
{
    NSWindow *parent = [[fromController view] window];
    // QUIRK: this raises, and the controller stays presented until it is dismissed. Undocumented.
    if (parent == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The view of %@ is not in a window, so it cannot present a sheet", fromController];
    [self _makeWindowForController: controller];
    // QUIRK: with another sheet on the window, this one is shown when that one has ended. Undocumented.
    if ([parent attachedSheet] != nil)
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_otherSheetDidEnd:)
                                                     name: NSWindowDidEndSheetNotification
                                                   object: parent];
    else
        [self _beginSheetOnWindow: parent];
}

// QUIRK: -close ends the sheet, and the controller stays presented until it is dismissed. Undocumented.
- (void) _windowWillClose: (NSNotification *) notification {
    [NSApp endSheet: _window];
}

- (void) _otherSheetDidEnd: (NSNotification *) notification {
    NSWindow *parent = [notification object];
    // Of several waiting sheets, the first one to get here is next. An observer that dismisses this one can run first.
    if (_dismissed || [parent attachedSheet] != nil)
        return;
    [[self retain] autorelease];
    [[NSNotificationCenter defaultCenter] removeObserver: self name: NSWindowDidEndSheetNotification object: parent];
    [self _beginSheetOnWindow: parent];
}

- (void) animateDismissalOfViewController: (NSViewController *) controller
                       fromViewController: (NSViewController *) fromController
{
    [self _windowDismissed];
    [NSApp endSheet: _window];
    [_window orderOut: nil];
}

@end

@interface NSViewController (NSPreferredContentSize)
- (void) _tellPreferredContentSizeChanged;
@end

@interface _NSModalWindowPresentationAnimator : _NSWindowPresentationAnimator <NSViewControllerPresentationAnimator> {
    NSModalSession _session;
}
@end

@implementation _NSModalWindowPresentationAnimator

// QUIRK: presenting returns at once, and the window becomes modal from the run loop. Undocumented.
- (void) animatePresentationOfViewController: (NSViewController *) controller
                          fromViewController: (NSViewController *) fromController
{
    [self _makeWindowForController: controller];
    [_window makeKeyAndOrderFront: nil];
    if (!_dismissed)
        [self performSelector: @selector(_runModal)
                   withObject: nil
                   afterDelay: 0
                      inModes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode, nil]];
    else
        [_window orderOut: nil];
}

// QUIRK: closing the window, by the user or with -close, dismisses the controller. Undocumented.
- (void) _windowWillClose: (NSNotification *) notification {
    [[_window contentViewController] dismissController: nil];
}

// The animator has its own session so that a dismissal stops this one, also when another one has begun since. When
// the program stops the session, the window stays, no longer modal, as on macOS.
- (void) _runModal {
    NSModalSession session = [[NSApp beginModalSessionForWindow: _window] retain];
    _session = session;
    if (_dismissed)
        [session stopModalWithCode: NSRunStoppedResponse];
    while ([NSApp runModalSession: session] == NSRunContinuesResponse) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        // The time limit is for a session that is stopped by something that does not wake the run loop.
        [[NSRunLoop currentRunLoop] runMode: NSModalPanelRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        [pool release];
    }
    [NSApp endModalSession: session];
    _session = nil;
    [session release];
    if (_dismissed)
        [_window orderOut: nil];
}

- (void) animateDismissalOfViewController: (NSViewController *) controller
                       fromViewController: (NSViewController *) fromController
{
    [self _windowDismissed];
    [NSObject cancelPreviousPerformRequestsWithTarget: self];
    [_session stopModalWithCode: NSRunStoppedResponse];
    [_window orderOut: nil];
}

@end

@interface _NSPopoverPresentationAnimator : NSObject <NSViewControllerPresentationAnimator> {
    NSPopover *_popover;
    NSRect _rect;
    NSView *_view;
    NSRectEdge _edge;
    NSPopoverBehavior _behavior;
}
@end

@implementation _NSPopoverPresentationAnimator

- (instancetype) initWithRect: (NSRect) rect
                         view: (NSView *) view
                         edge: (NSRectEdge) edge
                     behavior: (NSPopoverBehavior) behavior
{
    if ((self = [super init])) {
        _rect = rect;
        _view = [view retain];
        _edge = edge;
        _behavior = behavior;
    }
    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_popover release];
    [_view release];
    [super dealloc];
}

- (void) animatePresentationOfViewController: (NSViewController *) controller
                          fromViewController: (NSViewController *) fromController
{
    NSSize size = [controller preferredContentSize];

    _popover = [NSPopover new];
    [_popover setContentViewController: controller];
    [_popover setBehavior: _behavior];
    [_popover setDelegate: (id<NSPopoverDelegate>) controller];
    if (size.width > 0 && size.height > 0)
        [_popover setContentSize: size];
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_popoverDidClose:)
                                                 name: NSPopoverDidCloseNotification
                                               object: _popover];
    [_popover showRelativeToRect: _rect ofView: _view preferredEdge: _edge];
}

// QUIRK: closing the popover, by the user or with -close, dismisses the controller. Undocumented.
- (void) _popoverDidClose: (NSNotification *) notification {
    [[_popover contentViewController] dismissController: nil];
}

- (void) animateDismissalOfViewController: (NSViewController *) controller
                       fromViewController: (NSViewController *) fromController
{
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_popover close];
}

@end

@implementation NSViewController (NSViewControllerPresentation)

- (NSArray *) presentedViewControllers {
    return [NSArray arrayWithArray: NS_EXTRA(NSViewController, self)->_presentedViewControllers];
}

- (NSViewController *) presentingViewController {
    return NS_EXTRA(NSViewController, self)->_presentingViewController;
}

- (void) presentViewController: (NSViewController *) controller
                      animator: (id<NSViewControllerPresentationAnimator>) animator
{
    NSParameterAssert(controller != nil);
    NSParameterAssert(animator != nil);
    NSViewController *presenter = [controller presentingViewController];
    // QUIRK: presenting a controller that is presented raises. Undocumented.
    if (presenter != nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"A view controller can be on screen only once: %@ is shown by %@", controller, presenter];

    if (NS_EXTRA(NSViewController, self)->_presentedViewControllers == nil)
        NS_EXTRA(NSViewController, self)->_presentedViewControllers = [NSMutableArray new];
    [NS_EXTRA(NSViewController, self)->_presentedViewControllers addObject: controller];
    NS_EXTRA(NSViewController, controller)->_presentingViewController = [self retain];
    NS_EXTRA(NSViewController, controller)->_presentationAnimator = [animator retain];

    [controller _tellPreferredContentSizeChanged];

    // The controller can be dismissed before this returns.
    [[animator retain] autorelease];
    [animator animatePresentationOfViewController: controller fromViewController: self];
}

- (void) dismissViewController: (NSViewController *) controller {
    NSViewController *presenter = [controller presentingViewController];
    // QUIRK: dismissing a controller that is not presented raises. Undocumented.
    if (presenter == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ cannot dismiss %@, which is not presented", self, controller];
    // Dismissed again by code that runs during the dismissal, such as -viewWillDisappear.
    if (NS_EXTRA(NSViewController, controller)->_isBeingDismissed)
        return;

    id<NSViewControllerPresentationAnimator> animator = NS_EXTRA(NSViewController, controller)->_presentationAnimator;
    [[controller retain] autorelease];
    NS_EXTRA(NSViewController, controller)->_isBeingDismissed = YES;
    // The controllers still count as presenting and presented during the animation.
    @try {
        [animator animateDismissalOfViewController: controller fromViewController: self];
    } @finally {
        NS_EXTRA(NSViewController, controller)->_isBeingDismissed = NO;
    }

    NS_EXTRA(NSViewController, controller)->_presentingViewController = nil;
    NS_EXTRA(NSViewController, controller)->_presentationAnimator = nil;
    [NS_EXTRA(NSViewController, presenter)->_presentedViewControllers removeObjectIdenticalTo: controller];
    [animator autorelease];
    [presenter autorelease];
}

- (void) dismissController: (id) sender {
    [[self presentingViewController] dismissViewController: self];
}

@end

@implementation NSViewController (NSViewControllerPresentationAndTransitionStyles)

- (void) presentViewControllerAsSheet: (NSViewController *) controller {
    [self presentViewController: controller animator: [[_NSSheetPresentationAnimator new] autorelease]];
}

- (void) presentViewControllerAsModalWindow: (NSViewController *) controller {
    [self presentViewController: controller animator: [[_NSModalWindowPresentationAnimator new] autorelease]];
}

- (void) presentViewController: (NSViewController *) controller
        asPopoverRelativeToRect: (NSRect) positioningRect
                         ofView: (NSView *) positioningView
                  preferredEdge: (NSRectEdge) preferredEdge
                       behavior: (NSPopoverBehavior) behavior
{
    [self presentViewController: controller
                       animator: [[[_NSPopoverPresentationAnimator alloc] initWithRect: positioningRect
                                                                                  view: positioningView
                                                                                  edge: preferredEdge
                                                                              behavior: behavior] autorelease]];
}

- (void) presentViewController: (NSViewController *) controller
        asPopoverRelativeToRect: (NSRect) positioningRect
                         ofView: (NSView *) positioningView
                  preferredEdge: (NSRectEdge) preferredEdge
                       behavior: (NSPopoverBehavior) behavior
             hasFullSizeContent: (BOOL) hasFullSizeContent
{
    // Popovers have one content style here.
    [self presentViewController: controller asPopoverRelativeToRect: positioningRect
                          ofView: positioningView preferredEdge: preferredEdge behavior: behavior];
}

@end
