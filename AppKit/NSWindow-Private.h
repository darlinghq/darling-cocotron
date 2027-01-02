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

#import <AppKit/NSWindow.h>
#import <AppKit/NSDisplay.h>

@class CGWindow, CGSubWindow;
#import <Onyx2D/O2Context.h>

// style flag for private windows (that NSApp doesn't have to know about)
#define NSAppKitPrivateWindow 0x8000000

@class NSCursor, NSTrackingArea;

// Tells a view and its subviews of a new effective appearance, stopping at views with an appearance of their own.
void propagateAppearanceChangeToView(NSView *view);

@interface NSWindow (NSWindow_private)
// The window system's edge of a window with a shadow that the window system does not frame (a borderless window with
// -hasShadow, such as a menu window): drawn by the platform window over the outermost pixels of its backing every time
// it flushes. size is the window's size in points and scale its backing scale, which gives the line its width.
- (void) _drawShadowEdgeIntoContext: (O2ContextRef) context size: (CGSize) size scale: (CGFloat) scale;
// The window's platform window, created on first use. AppKit and its backends reach it only through this method:
// -platformWindow is not part of Apple's API, so an application's NSWindow subclass may define a method of that
// name for a purpose of its own. Test: tests/appkit-window-subclass-platform-window.m
- (CGWindow *) _platformWindow;
- (CGSubWindow *) _createSubWindowWithFrame: (CGRect) frame;
// Puts the native subwindows of the views (layer-backed views and OpenGL views) in the order of the views, as the
// window system would draw the views.
- (void) _restackSubWindows;
// Whether a window with this style mask shows nothing of a title bar of its
// own; the window system then gives it no frame either.
- (BOOL) _hasInvisibleTitlebarForStyleMask: (NSUInteger) styleMask;
// Whether a window with this style mask has a title bar at all: a titled
// window, or a resizable one in a program built against an SDK older than
// 10.7 (see the QUIRK in NSWindow.m).
- (BOOL) _hasTitlebarForStyleMask: (NSUInteger) styleMask;
// The CGSToplevelTitlebarKind of the window, and telling the platform window of it.
- (int) _titlebarKindForStyleMask: (NSUInteger) styleMask;
- (void) _updatePlatformTitlebarKindForStyleMask: (NSUInteger) styleMask;
// The window's effective appearance is another one (its own, its source's or the application's changed): its views are told
// and drawn again, and the window system's frame follows.
- (void) _effectiveAppearanceDidChange;
// What the window is to the window system: a DarlingWindowPresentation (see
// DarlingWindowPresentation.h), decided from the window's current state.
- (int) _windowPresentation;
- (BOOL) _floatsAboveApplications;
// The smallest and largest frame sizes that user resizing is limited to: minSize and maxSize, but
// only in a dimension where the content limit is set, so that the title bar a window always has is not
// a limit of its own. A 0 minimum or a maximum of FLT_MAX or more (or of 0 or less) is no limit.
- (NSSize) _minFrameSize;
// The aspect ratio a user's resize keeps (NSZeroSize for none), of the frame less `border`.
- (NSSize) _resizeAspectRatioWithBorder: (NSSize *) border;
- (NSSize) _maxFrameSize;
- (CGContextRef) cgContext;
- (BOOL) _isActive;
- (void) _clearActiveForDeactivation;
// The window becomes the key window of the application, whatever has the window system's focus
- (void) _takeKeyStatus;
// Whether this is a panel that becomes the key window without making its application the active one
// (NSWindowStyleMaskNonactivatingPanel, which only panels can have). NO on a display that does not give a window of an
// inactive application the keyboard when it asks, or does not say whose window has it (Wayland): there such a panel
// is like any other.
- (BOOL) _isNonactivatingPanel;
// Whether this is the window of an NSPopover.
- (BOOL) _isPopoverWindow;
- (void) _scheduleKeyViewLoopRecalculation;
- (void) _flushKeyViewLoop;
- (BOOL) _awaitsPlatformActivation;
- (NSResponder *) _currentFirstResponder;
- (BOOL) _isHiddenForDeactivation;
// Whether the window takes the mouse only where it draws something (see CoreGraphics/CGSDrawnMask.h).
- (BOOL) _takesMouseWhereDrawn;
// For an alert's window, see -_updateLevelForActivation
- (void) _setNormalLevelWhileInactive;
- (void) _updateLevelForActivation;
// Tells the window system what the window is now: whether it is listed in the task bar and whether it takes the input focus.
- (void) _updatePlatformPresentation;
// Whether the window is being closed on behalf of the user (see
// -_closeOnBehalfOfUser) at this moment.
- (BOOL) _isClosingByUser;
- (void) _closeOnBehalfOfUser;
// Clicks the button that has the Escape key. Returns NO when there is none.
- (BOOL) _clickCancelButton;
- (BOOL) _allowsCloseByUser; // asks the delegate
// What -performClose: and -_close: do
- (void) _askToCloseByUser;
- (void) _close: (id) sender;
- (void) _setVisible: (BOOL) visible;
// Whether the window is shown and not miniaturized, which is when the views
// in it count as appeared for their view controllers.
- (BOOL) _isShownForViewAppearance;
- (NSArray *) _draggedTypes;
- (void) _addCursorRect: (NSRect) rect
                 cursor: (NSCursor *) cursor
                   view: (NSView *) view;
- (void) _removeCursorRect: (NSRect) rect
                    cursor: (NSCursor *) cursor
                      view: (NSView *) view;
- (void) _discardCursorRectsForView: (NSView *) view;
- (void) _flushCursorRects;
- (void) _discardTrackingRectsForView: (NSView *) view
                         toolTipsOnly: (BOOL) toolTipsOnly;
- (NSTrackingRectTag) _addTrackingRect: (NSRect) rect
                                  view: (NSView *) view
                               flipped: (BOOL) flipped
                                 owner: owner
                              userData: (void *) userData
                          assumeInside: (BOOL) assumeInside
                             isToolTip: (BOOL) isToolTip;
- (void) _removeTrackingRect: (NSTrackingRectTag) tag;
- (void) _removeAllToolTips;
- (void) _attachSheetContextOrderFrontAndAnimate:
        (NSSheetContext *) sheetContext;
- (void) _setSheetContext: (NSSheetContext *) sheetContext;
- (NSSheetContext *) _sheetContext;
- (void) _detachSheetContextAnimateAndOrderOut;
- (void) _attachDrawer: (NSDrawer *) drawer;
- (void) _detachDrawer: (NSDrawer *) drawer;
// Takes a child window off this window's child windows.
- (void) _detachChildWindow: (NSWindow *) child;
// Moves the attached child windows along with this window.
- (void) _moveChildWindowsBy: (NSSize) delta;
- (NSView *) _backgroundView;
- (void) _fitContentSizeToConstraints;
- (void) _layoutAndDisplayIfNeeded;
- (void) _displayViews;
- (void) _hideMenuViewIfNeeded;
- (void) _showMenuViewIfNeeded;
- (void) _updateMenuViewForInvisibleTitlebar;
- (void) _updateTrackingAreas;
- (void) _invalidateTrackingAreas;
- (void) _forgetPendingCursorRectsForView: (NSView *) view;
// Dismisses the shared tool tip window when it belongs to an area of this window that the window no longer has.
- (void) _dismissLostToolTip;
- (void) _toolTipAreaWasRemoved: (NSTrackingArea *) area;
- (void) _setFrameAutosaveNameNoIO: (NSString *) name;
- (NSWindowAnimationContext *) _animationContext;
- (void) undo: sender;
- (void) redo: sender;
- (BOOL) validateMenuItem: (NSMenuItem *) item;
- (void) dirtyRect: (NSRect) rect;
// The restoration class that -encodeRestorableStateWithCoder: recorded in state, or Nil.
+ (Class) _restorationClassFromState: (NSCoder *) state;
// Sent by SwiftUI's FocusBridge while it moves focus during NSHostingView layout (GUESS: names a first-responder change); Darling has nothing to announce.
+ (void) _postActiveFirstResponderChanged;
@end

// Sent by NSWindow to a platform window that implements it when one of the size limits changed.
@interface NSObject (NSWindow_sizeLimits)
- (void) sizeLimitsChanged;
@end

// Sent by NSWindow when the color space of its content changes.
@interface NSObject (NSWindow_colorSpace)
- (void) colorSpaceChanged;
@end

@interface NSApplication (NSApplication_private)
// Posts NSApplicationDidChangeOcclusionStateNotification when -occlusionState changed.
- (void) _updateOcclusionState;
// Remembers the cursor a cursor rectangle set, for -_cursorRectCursor.
- (void) _setCursorRectCursor: (NSCursor *) cursor;
@end

// Used by the persistent window state restoration in NSStateRestoration.m.
@interface NSView (NSStateRestoration)
// Whether -invalidateRestorableState was called.
- (BOOL) _hasInvalidatedRestorableState;
@end

@interface NSWindow (NSStateRestoration)
// Whether the window was closed and not ordered in since.
- (BOOL) _isClosedForRestoration;
// The name this window has in the window-system session. Setting it before the native window
// exists takes effect when the native window is created. A restoring name is used only if it can
// be sent before the first commit; backends fall back to adding a new session entry otherwise.
- (void) _setSessionToplevelName: (NSString *) name restoring: (BOOL) restoring;
- (NSString *) _sessionToplevelName;
- (BOOL) _isRestoringSessionToplevel;
@end

@interface NSDisplay (NSSessionRestoration)
// Starts the window-system session before restored windows are mapped. A backend without sessions
// ignores this. The identifier is the one the compositor gave the previous session.
- (void) beginWindowSessionWithReason: (NSUInteger) reason identifier: (NSString *) identifier;
// The identifier of the current session, for saving with the application state; nil if none.
- (NSString *) windowSessionIdentifier;
// Whether the window system offers sessions. The marker file of a running application (see
// NSStateRestoration.m) is only written and read where it does.
- (BOOL) supportsWindowSessions;
@end

// Persistent window state restoration, in NSStateRestoration.m.
@interface NSApplication (NSStateRestoration)
- (void) _saveRestorableStateForTermination;
- (void) _restoreWindowsFromSavedState;
- (void) _finishRestoringWindowsAfterLaunch;
- (void) _applyRestoredState: (NSData *) stateData toWindow: (NSWindow *) window;
- (void) _postDidFinishRestoringWindowsIfDone;
- (void) _extendStateRestoration;
- (void) _completeStateRestoration;
- (BOOL) _restorableStateUsesSecureCoding;
// A marker left while the application is running lets the next launch distinguish a clean
// exit from a crash, and carries the session identifier when no saved state was written. It exists
// only where the window system has sessions (-[NSDisplay supportsWindowSessions]).
- (void) _writeWindowSessionMarkerWithIdentifier: (NSString *) identifier;
- (void) _removeWindowSessionMarker;
@end

// Defined in NSView.m.
extern NSRect _NSAlignRectToPixelGrid(NSRect rect,
                                    NSAlignmentOptions options);
