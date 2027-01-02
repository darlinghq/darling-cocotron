/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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
#import <AppKit/NSAlertPanel.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSPanel.h>
#import "NSWindow-Private.h"
#import <CoreGraphics/CGWindowPrivate.h>

@implementation NSPanel

+ (BOOL) hasMainMenuForStyleMask: (NSWindowStyleMask) styleMask {
    return NO;
}

- (instancetype) initWithContentRect: (NSRect) contentRect
                           styleMask: (NSWindowStyleMask) styleMask
                             backing: (NSBackingStoreType) backing
                               defer: (BOOL) defer
{
    self = [super initWithContentRect: contentRect
                            styleMask: styleMask
                              backing: backing
                                defer: defer];
    if ((styleMask & NSUtilityWindowMask) ||
        (styleMask & NSDocModalWindowMask)) {
        // We want these panels to be above normal windows - so they don't get
        // lost!
        _level = NSFloatingWindowLevel;
    } else {
        _level = NSNormalWindowLevel;
    }
    NS_EXTRA(NSWindow, self)->_releaseWhenClosed = NO;
    return self;
}

- (BOOL) canBecomeMainWindow {
    return NO;
}

- (void) becomeMainWindow {
    if ([self canBecomeMainWindow])
        [super becomeMainWindow];
}

- (BOOL) worksWhenModal {
    return NS_EXTRA(NSPanel, self)->_worksWhenModal;
}

- (BOOL) becomesKeyOnlyIfNeeded {
    return NS_EXTRA(NSPanel, self)->_becomesKeyOnlyIfNeeded;
}

- (BOOL) isFloatingPanel {
    return NS_EXTRA(NSPanel, self)->_isFloatingPanel;
}

- (void) setWorksWhenModal: (BOOL) flag {
    NS_EXTRA(NSPanel, self)->_worksWhenModal = flag;
}

- (void) setBecomesKeyOnlyIfNeeded: (BOOL) flag {
    NS_EXTRA(NSPanel, self)->_becomesKeyOnlyIfNeeded = flag;
}

- (void) setFloatingPanel: (BOOL) flag {
    NS_EXTRA(NSPanel, self)->_isFloatingPanel = flag;
}

// QUIRK: without a cancel button, Escape closes a panel that has a close button; a window stays open. Undocumented; black-box
// observation on macOS 26.7.3 (tier 2). Test: tests/appkit-panel-escape.m
- (void) cancelOperation: (id) sender {
    if ([self _clickCancelButton])
        return;
    if (!([self styleMask] & NSClosableWindowMask) || ![[self standardWindowButton: NSWindowCloseButton] isEnabled])
        return;
    if ([NSApp modalWindow] != self)
        [self performClose: sender];
    else if ([self _allowsCloseByUser])
        [self _closeOnBehalfOfUser]; // -performClose: aborts the modal session, which goes on here
}

@end

static NSInteger runAlertPanel(NSString *title, NSString *format,
                               NSString *defaultButton,
                               NSString *alternateButton,
                               NSString *otherButton, NSWindow *documentWindow,
                               va_list arguments)
{
    NSString *message =
            [[[NSString alloc] initWithFormat: format
                                    arguments: arguments] autorelease];

    // Run and begin functions show "OK" for an empty default title too, unlike NSGetAlertPanel() and its relatives
    // (black-box observation on macOS 10.14.4). Test: tests/appkit-alert-empty-button-title.m
    if ([defaultButton length] == 0)
        defaultButton = nil;

    NSPanel *panel = [[NSAlertPanel alloc] initWithTitle: title
                                                 message: message
                                           defaultButton: defaultButton
                                         alternateButton: alternateButton
                                             otherButton: otherButton
                                                   sheet: NO];

    if (documentWindow != nil) {
        NSRect documentFrame = [documentWindow frame];
        NSRect panelFrame = [panel frame];
        panelFrame.origin.x = NSMidX(documentFrame) - panelFrame.size.width / 2;
        panelFrame.origin.y = NSMidY(documentFrame) - panelFrame.size.height / 2;
        [panel setFrameOrigin:panelFrame.origin];
        // The modal session centres a window that is not visible yet on the
        // screen; showing the panel first keeps the position chosen above.
        [panel orderFront:nil];
    }

    NSInteger result = [NSApp runModalForWindow: panel];
    [panel release];
    return result;
}

NSInteger NSRunAlertPanel(NSString *title, NSString *format,
                          NSString *defaultButton, NSString *alternateButton,
                          NSString *otherButton, ...)
{
    va_list arguments;
    va_start(arguments, otherButton);
    NSInteger result = runAlertPanel(title, format, defaultButton,
                                     alternateButton, otherButton, nil,
                                     arguments);
    va_end(arguments);
    return result;
}

NSInteger NSRunInformationalAlertPanel(NSString *title, NSString *format,
                                       NSString *defaultButton,
                                       NSString *alternateButton,
                                       NSString *otherButton, ...)
{
    va_list arguments;
    va_start(arguments, otherButton);
    // FIXME: Should have a different icon.
    NSInteger result = runAlertPanel(title, format, defaultButton,
                                     alternateButton, otherButton, nil,
                                     arguments);
    va_end(arguments);
    return result;
}

NSInteger NSRunCriticalAlertPanel(NSString *title, NSString *format,
                                  NSString *defaultButton,
                                  NSString *alternateButton,
                                  NSString *otherButton, ...)
{
    va_list arguments;
    va_start(arguments, otherButton);
    // FIXME: Should have a different icon.
    NSInteger result = runAlertPanel(title, format, defaultButton,
                                     alternateButton, otherButton, nil,
                                     arguments);
    va_end(arguments);
    return result;
}

NSInteger NSRunAlertPanelRelativeToWindow(
        NSString *title, NSString *format, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton,
        NSWindow *documentWindow, ...)
{
    va_list arguments;
    va_start(arguments, documentWindow);
    NSInteger result = runAlertPanel(title, format, defaultButton,
                                     alternateButton, otherButton,
                                     documentWindow, arguments);
    va_end(arguments);
    return result;
}

NSInteger NSRunInformationalAlertPanelRelativeToWindow(
        NSString *title, NSString *format, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton,
        NSWindow *documentWindow, ...)
{
    va_list arguments;
    va_start(arguments, documentWindow);
    // FIXME: Should have a different icon.
    NSInteger result = runAlertPanel(title, format, defaultButton,
                                     alternateButton, otherButton,
                                     documentWindow, arguments);
    va_end(arguments);
    return result;
}

NSInteger NSRunCriticalAlertPanelRelativeToWindow(
        NSString *title, NSString *format, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton,
        NSWindow *documentWindow, ...)
{
    va_list arguments;
    va_start(arguments, documentWindow);
    // FIXME: Should have a different icon.
    NSInteger result = runAlertPanel(title, format, defaultButton,
                                     alternateButton, otherButton,
                                     documentWindow, arguments);
    va_end(arguments);
    return result;
}

static id newAlertPanel(NSString *title, NSString *format,
                        NSString *defaultButton, NSString *alternateButton,
                        NSString *otherButton, va_list arguments)
{
    NSString *message =
            [[[NSString alloc] initWithFormat: format
                                    arguments: arguments] autorelease];

    // Unlike the run and begin functions, these show no button at all when the default title is nil (black-box
    // observation on macOS 10.14.4). Test: tests/appkit-alert-empty-button-title.m
    if (defaultButton == nil) {
        defaultButton = @"";
        alternateButton = nil;
        otherButton = nil;
    }

    return [[NSAlertPanel alloc] initWithTitle: title
                                       message: message
                                 defaultButton: defaultButton
                               alternateButton: alternateButton
                                   otherButton: otherButton
                                         sheet: NO];
}

id NSGetAlertPanel(NSString *title, NSString *format, NSString *defaultButton,
                   NSString *alternateButton, NSString *otherButton, ...)
{
    va_list arguments;
    va_start(arguments, otherButton);
    id panel = newAlertPanel(title, format, defaultButton, alternateButton,
                             otherButton, arguments);
    va_end(arguments);
    return panel;
}

id NSGetInformationalAlertPanel(NSString *title, NSString *format,
                                NSString *defaultButton,
                                NSString *alternateButton,
                                NSString *otherButton, ...)
{
    va_list arguments;
    va_start(arguments, otherButton);
    // Same panel as NSGetAlertPanel: alert panels here have no per-style icon.
    id panel = newAlertPanel(title, format, defaultButton, alternateButton,
                             otherButton, arguments);
    va_end(arguments);
    return panel;
}

id NSGetCriticalAlertPanel(NSString *title, NSString *format,
                           NSString *defaultButton, NSString *alternateButton,
                           NSString *otherButton, ...)
{
    va_list arguments;
    va_start(arguments, otherButton);
    // Same panel as NSGetAlertPanel: alert panels here have no per-style icon.
    id panel = newAlertPanel(title, format, defaultButton, alternateButton,
                             otherButton, arguments);
    va_end(arguments);
    return panel;
}

void NSReleaseAlertPanel(id panel)
{
    [panel release];
}

void NSShowSystemInfoPanel(NSDictionary *options)
{
    // This implementation has no separate system information panel, so the
    // standard About panel stands in for it.
    [NSApp orderFrontStandardAboutPanelWithOptions: options];
}

void NSBeginAlertSheet(NSString *title, NSString *defaultButton,
                       NSString *alternateButton, NSString *otherButton,
                       NSWindow *window, id modalDelegate, SEL didEndSelector,
                       SEL didDismissSelector, void *contextInfo,
                       NSString *format, ...)
{
    va_list arguments;
    va_start(arguments, format);
    NSString *message =
            [[[NSString alloc] initWithFormat: format
                                    arguments: arguments] autorelease];

    if ([defaultButton length] == 0)
        defaultButton = nil;

    NSPanel *panel = [[[NSAlertPanel alloc] initWithTitle: title
                                                  message: message
                                            defaultButton: defaultButton
                                          alternateButton: alternateButton
                                              otherButton: otherButton
                                                    sheet: YES] autorelease];

    [NSApp beginSheet: panel
            modalForWindow: window
             modalDelegate: modalDelegate
            didEndSelector: didEndSelector
               contextInfo: contextInfo];
}

void NSBeginCriticalAlertSheet(NSString *title, NSString *defaultButton,
                               NSString *alternateButton, NSString *otherButton,
                               NSWindow *window, id modalDelegate,
                               SEL didEndSelector, SEL didDismissSelector,
                               void *contextInfo, NSString *format, ...)
{
    va_list arguments;
    va_start(arguments, format);
    NSString *message =
            [[[NSString alloc] initWithFormat: format
                                    arguments: arguments] autorelease];

    // FIXME: Should probably have different icon or so.
    NSBeginAlertSheet(title, defaultButton, alternateButton, otherButton,
                      window, modalDelegate, didEndSelector, didDismissSelector,
                      contextInfo, message);
}

void NSBeginInformationalAlertSheet(NSString *title, NSString *defaultButton,
                                    NSString *alternateButton,
                                    NSString *otherButton, NSWindow *window,
                                    id modalDelegate, SEL didEndSelector,
                                    SEL didDismissSelector, void *contextInfo,
                                    NSString *format, ...)
{
    va_list arguments;
    va_start(arguments, format);
    NSString *message =
            [[[NSString alloc] initWithFormat: format
                                    arguments: arguments] autorelease];

    // FIXME: Should probably have different icon or so.
    NSBeginAlertSheet(title, defaultButton, alternateButton, otherButton,
                      window, modalDelegate, didEndSelector, didDismissSelector,
                      contextInfo, message);
}
