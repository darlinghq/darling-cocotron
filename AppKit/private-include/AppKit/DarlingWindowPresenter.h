/* Copyright (C) 2027 Lubos Dolezel
   SPDX-License-Identifier: MIT */

#ifndef DARLING_WINDOW_PRESENTER_H
#define DARLING_WINDOW_PRESENTER_H

#import <Foundation/Foundation.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSWindow.h>

// For a program whose windows are shown by another process. The windows it presents keep their AppKit state
// (visible, sheet, modal), but are never mapped on the local display. Without a presenter nothing changes.
@protocol DarlingWindowPresenter <NSObject>
- (BOOL)presentsWindow:(NSWindow *)window;
- (void)orderWindow:(NSWindow *)window mode:(NSWindowOrderingMode)mode sheetParent:(NSWindow *)parent;
// The window asks for the keyboard. It has it once the presenter sends -_takeKeyStatus.
- (void)makeWindowKey:(NSWindow *)window;
// Takes the place of the window's layout and display cycle.
- (void)displayWindowIfNeeded:(NSWindow *)window;
// A view drew outside that cycle (-lockFocus), for example a blinking caret.
- (void)window:(NSWindow *)window wasDrawnInRect:(NSRect)rect;
// The pointer and the modifier keys as the other process reports them: the local display does not know them.
- (NSPoint)mouseLocation; // on the screen the presented windows believe they are on
- (NSUInteger)pressedMouseButtons;
- (NSEventModifierFlags)modifierFlags;
@end

// Main-thread only. The client owns the presenter while it is installed.
APPKIT_EXPORT void DarlingSetWindowPresenter(id<DarlingWindowPresenter> presenter);
APPKIT_EXPORT id<DarlingWindowPresenter> DarlingGetWindowPresenter(void);

@interface NSWindow (DarlingWindowPresentation)
- (void)_askToCloseByUser;
- (void)_keepFirstResponderWhenMadeKey;
- (void)_takeKeyStatus;
@end

#endif
