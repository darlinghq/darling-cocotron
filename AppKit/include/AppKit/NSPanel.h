/* Copyright (C) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSWindow.h>

NS_ASSUME_NONNULL_BEGIN

enum {
    NSUtilityWindowMask = 0x10,
    NSDocModalWindowMask = 0x40,
    NSNonactivatingPanelMask = 0x80,
    NSHUDWindowMask = 0x2000,
};

#define _NS_SIDE_NSPanel 0, 1,
// Legacy ObjC ABI (i386): instance size must stay 0x84, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
@interface NSPanel : NSWindow {
    NS_EXTRA_IVARS_BEGIN(NSPanel)
        BOOL _worksWhenModal;
        BOOL _becomesKeyOnlyIfNeeded;
        BOOL _isFloatingPanel;
    NS_SIDE_IVARS_END(NSPanel)
}

@property(nonatomic) BOOL worksWhenModal;
@property(nonatomic) BOOL becomesKeyOnlyIfNeeded;
@property(nonatomic, getter=isFloatingPanel) BOOL floatingPanel;


@end

enum {
    NSAlertErrorReturn = -2,
    NSAlertOtherReturn = -1,
    NSAlertAlternateReturn = 0,
    NSAlertDefaultReturn = 1
};

enum { NSCancelButton, NSOKButton };

NS_ASSUME_NONNULL_END

APPKIT_EXPORT NSInteger NSRunAlertPanelRelativeToWindow(
        NSString *title, NSString *message, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton,
        NSWindow *documentWindow, ...);
APPKIT_EXPORT NSInteger NSRunInformationalAlertPanelRelativeToWindow(
        NSString *title, NSString *message, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton,
        NSWindow *documentWindow, ...);
APPKIT_EXPORT NSInteger NSRunCriticalAlertPanelRelativeToWindow(
        NSString *title, NSString *message, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton,
        NSWindow *documentWindow, ...);
APPKIT_EXPORT NSInteger NSRunAlertPanel(NSString *title, NSString *message,
                                        NSString *defaultButton,
                                        NSString *alternateButton,
                                        NSString *otherButton, ...);
APPKIT_EXPORT NSInteger NSRunInformationalAlertPanel(
        NSString *title, NSString *msgFormat, NSString *defaultButton,
        NSString *alternateButton, NSString *otherButton, ...);
APPKIT_EXPORT NSInteger NSRunCriticalAlertPanel(NSString *title,
                                                NSString *msgFormat,
                                                NSString *defaultButton,
                                                NSString *alternateButton,
                                                NSString *otherButton, ...);
// Return an alert panel without running it; release it with NSReleaseAlertPanel().
APPKIT_EXPORT id NSGetAlertPanel(NSString *title, NSString *msgFormat,
                                 NSString *defaultButton,
                                 NSString *alternateButton,
                                 NSString *otherButton, ...);
APPKIT_EXPORT id NSGetInformationalAlertPanel(NSString *title,
                                              NSString *msgFormat,
                                              NSString *defaultButton,
                                              NSString *alternateButton,
                                              NSString *otherButton, ...);
APPKIT_EXPORT id NSGetCriticalAlertPanel(NSString *title, NSString *msgFormat,
                                         NSString *defaultButton,
                                         NSString *alternateButton,
                                         NSString *otherButton, ...);
APPKIT_EXPORT void NSReleaseAlertPanel(id panel);
APPKIT_EXPORT void NSShowSystemInfoPanel(NSDictionary *options);
APPKIT_EXPORT void NSBeginAlertSheet(NSString *title, NSString *defaultButton,
                                     NSString *alternateButton,
                                     NSString *otherButton,
                                     NSWindow *documentWindow, id modalDelegate,
                                     SEL didEndSelector, SEL didDismissSelector,
                                     void *contextInfo, NSString *message, ...);
APPKIT_EXPORT void
NSBeginCriticalAlertSheet(NSString *title, NSString *defaultButton,
                          NSString *alternateButton, NSString *otherButton,
                          NSWindow *documentWindow, id modalDelegate,
                          SEL didEndSelector, SEL didDismissSelector,
                          void *contextInfo, NSString *message, ...);
APPKIT_EXPORT void
NSBeginInformationalAlertSheet(NSString *title, NSString *defaultButton,
                               NSString *alternateButton, NSString *otherButton,
                               NSWindow *documentWindow, id modalDelegate,
                               SEL didEndSelector, SEL didDismissSelector,
                               void *contextInfo, NSString *message, ...);
