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

// The Cocotron half of CGWindow: the platform window class every AppKit backend
// subclasses, its delegate protocol, and the backing store type. None of this
// exists on macOS, and its Foundation and OpenGL dependencies are what forced a
// CoreGraphics module to re-enter Foundation. The CoreGraphics umbrella header
// deliberately does not include this file.

#ifndef COREGRAPHICS_CGWINDOWPRIVATE_H
#define COREGRAPHICS_CGWINDOWPRIVATE_H

#include <CoreGraphics/CGWindow.h>
#import <CoreGraphics/CGSubWindow.h>
#import <CoreGraphics/CGWindowLevel.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif
#import <OpenGL/CGLTypes.h>

typedef enum {
    CGSBackingStoreRetained = 0,
    CGSBackingStoreNonretained = 1,
    CGSBackingStoreBuffered = 2
} CGSBackingStoreType;

#ifdef __OBJC__
@class CGEvent;

@interface CGWindow : NSObject

- (void) setDelegate: delegate;
- delegate;

- (void) invalidate;
- (void) syncDelegateProperties;

// Goes in private interface
//- (O2Context *)cgContext;
- (CGLContextObj) cglContext;

// Per-window rendering scale, or zero to use the screen scale.
- (CGFloat) backingScaleFactor;

- (NSUInteger) styleMask;

- (void) setLevel: (int) value;
- (void) setStyleMask: (NSUInteger) mask;
- (void) setTitle: (NSString *) title;
- (void) setFrame: (CGRect) frame;
// The window's frame in AppKit's global space (origin at the bottom left of the main
// display), or CGRectNull for a window system that does not know it.
- (CGRect) frame;
- (void) setOpaque: (BOOL) value;
- (void) setAlphaValue: (CGFloat) value;
- (void) setHasShadow: (BOOL) value;

- (void) sheetOrderFrontFromFrame: (NSRect) frame
                      aboveWindow: (CGWindow *) aboveWindow;
- (void) sheetOrderOutToFrame: (NSRect) frame;

- (void) showWindowForAppActivation: (NSRect) frame;
- (void) hideWindowForAppDeactivation: (NSRect) frame;

- (void) hideWindow;
- (void) showWindowWithoutActivation;

+ windowWithWindowNumber: (NSInteger) windowNumber;
// The number of this process's window whose platform window is the given
// one, or 0.
+ (NSInteger) windowNumberForPlatformWindowID: (unsigned long) platformWindowID;

- (NSInteger) windowNumber;
// For the platform windows that are made on a CGS window (see CGSWindow.h): the window number is the
// id of that window, which this returns. The default, 0, leaves the number to be assigned on first use.
- (NSInteger) _assignedWindowNumber;
// The window system's identifier of the window (an X11 Window, for example),
// or 0 if it has none.
- (unsigned long) platformWindowID;

- (void) placeAboveWindow: (NSInteger) otherNumber;
- (void) placeBelowWindow: (NSInteger) otherNumber;

- (void) makeKey;
- (void) makeMain;
- (void) captureEvents;
- (void) miniaturize;
- (void) deminiaturize;
- (BOOL) isMiniaturized;
// Whether the window system reports an ordered-in window as not being seen: held
// back by the window manager or compositor, or covered by another client's
// opaque fullscreen window. Always NO where the window system cannot tell.
- (BOOL) isOccluded;

- (void) disableFlushWindow;
- (void) enableFlushWindow;
- (void) flushBuffer;

- (NSPoint) mouseLocationOutsideOfEventStream;

- (void) sendEvent: (CGEvent *) event;

- (void) addEntriesToDeviceDictionary: (NSDictionary *) entries;
- (void) flashWindow;

// What the window shows of a title bar (a CGSToplevelTitlebarKind, see CGSWindow.h), as the UI layer decides it from the
// window's style. The default does nothing.
- (void) setTitlebarKind: (int) kind;
// Whether the title bar and frame around the window should be dark, as the window's content is. The default does nothing.
- (void) setDarkFrame: (BOOL) dark;
// Asks the window system to move the window while the left button that is down stays down (the window manager or
// compositor does it, so that the button's release goes to it). NO when it cannot.
- (BOOL) moveByWindowSystem;

- (void) addCGLContext: (CGLContextObj) cglContext;
- (void) removeCGLContext: (CGLContextObj) cglContext;

- (void) flushCGLContext: (CGLContextObj) cglContext;

- (CGSubWindow *) createSubWindowWithFrame: (CGRect) frame;
// Stacks the native windows of the subwindows, which the window system keeps in the order they were created,
// from the lowest to the highest in the order of the array.
- (void) orderSubWindows: (NSArray *) subwindows;

// A window system that persists toplevel state across launches identifies a toplevel by a stable
// name. The default is no session support: the methods do nothing and return nil.
- (NSString *) ensureSessionToplevelName;
- (void) setSessionToplevelName: (NSString *) name restoring: (BOOL) restoring;

@end

@interface NSObject (CGWindow_delegate)

- (void) platformWindow: (CGWindow *) window
           frameChanged: (NSRect) frame
                didSize: (BOOL) didSize;
- (NSSize) platformWindow: (CGWindow *) window
        frameSizeWillChange: (NSSize) size;
- (void) platformWindowWillBeginSizing: (CGWindow *) window;
- (void) platformWindowDidEndSizing: (CGWindow *) window;
- (void) platformWindowExitMove: (CGWindow *) window;

- (void) platformWindow: (CGWindow *) window needsDisplayInRect: (NSRect) rect;
- (void) platformWindowStyleChanged: (CGWindow *) window;

// The window's backing scale factor (its device pixels per point) changed, for
// instance because it moved to an output with another scale. The window already
// reports the new value from -backingScaleFactor.
- (void) platformWindow: (CGWindow *) window didChangeBackingScaleFrom: (CGFloat) oldScale;
- (void) platformWindowWillClose: (CGWindow *) window;

- (void) platformWindowWillMove: (CGWindow *) window;
- (void) platformWindowDidMove: (CGWindow *) window;

// The window system's report of what is seen of the window changed (see -isOccluded),
// or it was miniaturized or deminiaturized by the window manager.
- (void) platformWindowOcclusionChanged: (CGWindow *) window;

- (void) platformWindowDeminiaturized: (CGWindow *) window;
- (void) platformWindowMiniaturized: (CGWindow *) window;
- (void) platformWindowActivated: (CGWindow *) window
                 displayIfNeeded: (BOOL) displayIfNeeded;
- (void) platformWindowDeactivated: (CGWindow *) window
           checkForAppDeactivation: (BOOL) checkForApp;

- (void) platformWindowExposed: (CGWindow *) window inRect: (NSRect) rect;

- (BOOL) platformWindowIgnoreModalMessages: (CGWindow *) window;

- (BOOL) platformWindowSetCursorEvent: (CGWindow *) window;
// The pointer is no longer over the window (it moved away, or the window was hidden, covered or moved from under
// it): the tracking areas it was in are exited, whatever the last known position says.
- (void) platformWindowPointerLeft: (CGWindow *) window;

- (void) platformWindowDidInvalidateCGContext: (CGWindow *) window;

- (void) platformWindowShouldZoom: (CGWindow *) window;

// The window system confirms that the window is now (YES) or no longer (NO)
// shown fullscreen. Sent when the state it reports changes, whoever asked for it.
- (void) platformWindow: (CGWindow *) window didChangeFullScreen: (BOOL) fullScreen;

@end
#endif

#endif
