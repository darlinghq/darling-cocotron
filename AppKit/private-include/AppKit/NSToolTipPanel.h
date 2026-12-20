/* Copyright (C) 2026 Lubos Dolezel */
#import <AppKit/NSPanel.h>

// A private panel class that Xcode imports. On macOS 26.1 it is an NSPanel and answers the NSPanel selectors of the
// designated initializer, orderFront: and setFloatingPanel: (probe X83b); the tool tip text is not set through it.
// Darling's tool tips use NSToolTipWindow, so this class only exists to be found and subclassed.
@interface NSToolTipPanel : NSPanel
@end
