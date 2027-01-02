/*
 This file is part of Darling.

 Copyright (C) 2020 Lubos Dolezel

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

#ifndef CGSCONNECTIONX11_H
#define CGSCONNECTIONX11_H
#import <CoreGraphics/CGSConnection.h>
#import <X11/Xlib.h>
#import <CoreFoundation/CFRunLoop.h>
#include <pthread.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSSet.h>
#import <CoreFoundation/CFSocket.h>
#import "X11Monitors.h"
#include "../CGSInputState.h"
#import <CoreGraphics/CGSCursorPrivate.h>

@class CGSWindowX11;
@class CGSX11Keyboard;
@class CGSX11Pointer;
@class CGSX11Drag;
@class CGSX11InputMethod;
@class CGSX11EventInjector;
struct CGSX11ScreenReader;
struct X11WatchedWindow;

@interface CGSConnectionX11 : CGSConnection <CGSCursorNativeOwner> {
@public
	// The X11 display, which the CGS windows and surfaces of this connection draw on.
	Display *_display;

	// What is known of the pointer, the buttons, the keys and the modifiers (see X11InputState.h).
	CGSInputState _inputState;

	// The toplevel the process put in front last, the windows that the window manager's stacking list can still show on
	// top while it has not acted on that, and when it was (see -_frontToplevelForLevel:)
	Window _frontToplevel;
	NSMutableArray<NSNumber*>* _frontStale;
	Time _lastUserTime;     // of the last key or button press
	BOOL _focusMovedSinceInput;
	// Holds the keyboard focus of an application whose focused window goes away, see -unmapWindowKeepingKeyboardFocus:
	Window _focusHolder;
	uint32_t _pressedXButtons; // bit n: the server sent a press of button n and no release of it yet
	CFTimeInterval _frontTime;

@protected
	// We use CFRunLoop directly, without going through any Foundation wrapper,
    // because Apple's Cocoa has none. Unlike Apple's Cocoa, we need to watch
    // over a Unix domain socket, not a Mach port.
    CFSocketRef _cfSocket;
    CFRunLoopSourceRef _source;
    CFRunLoopObserverRef _beforeWaitingObserver;

	// RandR reported a layout change that -processPendingEvents has not looked at yet.
	BOOL _layoutChanged;
	// The panels of the desktop may have changed (see X11FreeArea.h).
	BOOL _panelsChanged;
	// Set while the pending events are handled: a query of the key state then does not handle events itself
	BOOL _processingEvents;

	CGSKeyboardLayout* _keyboardLayout;
	int _keyboardLayoutGroup;

	int _xkbEventBase;
	int _xrrEventBase;

	// Registered global hot keys (X11HotKeyEntry), the combinations grabbed on the X server
	// (as NSNumbers) and the uids whose press was reported and release is still due.
	// Guarded by @synchronized(self).
	NSMutableArray* _hotKeys;
	NSMutableSet<NSNumber*>* _grabbedHotKeys;
	NSMutableSet<NSNumber*>* _pressedHotKeys;
	BOOL _detectableAutoRepeat;

	// The keyboard of the connection: its key events become CGEvents (see CGSX11Keyboard.h).
	CGSX11Keyboard* _keyboard;
	// The pointer of the connection: its button and motion events become CGEvents (see CGSX11Pointer.h).
	CGSX11Pointer* _pointer;
	// The connection's part in XDND (see CGSX11Drag.h), made when the first window gets a drag destination or
	// the first drag starts.
	CGSX11Drag* _dragSupport;
	// The connection's input method (see CGSX11InputMethod.h), made when the first window uses it.
	CGSX11InputMethod* _inputMethodSupport;

	// Reads the screen for captures, made on the first one (see CGSX11ScreenImage.h). Guarded by @synchronized on
	// the lock: a capture can wait for the main thread, which takes @synchronized(self), to draw a window.
	NSObject* _screenReaderLock;
	struct CGSX11ScreenReader* _screenReader;
	BOOL _screenReaderTried;
	BOOL _looksForUnsharedWindows;
	// Closes the reader some time after the last picture of chosen windows. NULL until the first one.
	dispatch_source_t _screenReaderTimer;
	dispatch_queue_t _screenReaderQueue;
	dispatch_source_t _screenReaderEvents; // while the reader watches the windows

	// Gives posted events to the server (see CGSX11EventInjector.h), made on first use.
	CGSX11EventInjector* _injector;
	BOOL _injectorTried;

	// The windows the process asked to hear about (see -watchWindows:count:), and the connection to the X server that
	// tells of them, open while there are any. Guarded by the lock.
	pthread_mutex_t _watchLock;
	struct X11WatchedWindow* _watchedWindows;
	int _watchedWindowCount;
	Display* _watchDisplay;
	CFSocketRef _watchSocket;
	CFRunLoopSourceRef _watchSource;

	// The windows of the menus that are shown (see -[CGSWindow setToplevelHoldsInputForMenu:]), oldest first (not retained
	// beyond the window's own call to -menuWindowHidden:).
	NSMutableArray* _openMenuWindows;

@private
	// The main monitor in root coordinates, cached for -mouseLocation. Guarded by
	// @synchronized(self); the cache is dropped when XRandR reports a
	// reconfiguration, like _screens.
	X11Frame _primaryRoot;
	// Device pixels per point, read together with _primaryRoot.
	CGFloat _primaryScale;
	BOOL _primaryRootValid;
	// The cursor the connection's windows show while the process' cursor is hidden (None before the first hide).
	Cursor _blankCursor;

	// Whether another client's window covers a toplevel window (see X11Occlusion.h). The window manager
	// publishes the focused window and the stacking order on the root window, and the focused foreign window is
	// watched for changes of its size, its fullscreen state and its unmapping; the windows are judged once per
	// batch of events, when _occlusionDirty is set.
	BOOL _occlusionDirty;
	Window _occlusionWatchWindow;
	// What the judgement needs, read again only after an event that can change it: the focused foreign window
	// (_occlusionActive, from _NET_ACTIVE_WINDOW), its geometry and whether it is fullscreen and opaque.
	BOOL _occlusionActiveKnown;
	Window _occlusionActive;
	BOOL _occlusionCoverValid;
	BOOL _occlusionCoverOK;
	BOOL _occlusionCoverFullscreen;
	BOOL _occlusionCoverOpaque;
	int _occlusionCoverX, _occlusionCoverY;
	unsigned int _occlusionCoverWidth, _occlusionCoverHeight;
	BOOL _occlusionWatchGeometryKnown;
	int _occlusionWatchX, _occlusionWatchY, _occlusionWatchWidth, _occlusionWatchHeight;

	// The arrow shown over the windows of the framework above while no cursor is selected.
	Cursor _defaultArrow;
	CGFloat _defaultArrowScale;
	// What -_applyCursor last did, so that it repeats nothing: the cursor given to the connection's windows (and
	// whether they were set to none), and the window under the pointer that was last checked for belonging to the
	// process.
	Cursor _appliedCursor;
	BOOL _appliedUndefine;
	Window _appliedUnderPointer;
}

-(instancetype) initWithConnectionID:(CGSConnectionID)connId;
-(void) dealloc;
-(CGSWindow*) newWindow:(CGSRegionRef)region;
-(CGSWindow*) newToplevelWindowWithAttributes:(const CGSToplevelAttributes*)attributes;
-(BOOL) supportsTranslucentToplevels;

-(void) processPendingEvents;
-(void) _dispatchEvent:(XEvent*) event observer:(id) observer;
// The main monitor's rectangle in root coordinates (device pixels).
-(X11Frame) _primaryRoot;
// A point in root coordinates (device pixels) in CoreGraphics' global space (points).
-(CGPoint) _cgPointFromRoot:(CGPoint)root;
// The CGS window that has this X window, 0 when none.
-(CGSWindowID) _windowIDForNativeWindow:(Window)native;
-(CGSWindowX11*) _cgsWindowForNativeWindow:(Window)native;
// The display overlay (see -[CGSWindow becomeDisplayOverlay:]) shown last, nil when there is none, and whether an
// X window is a display overlay.
-(CGSWindowX11*) _displayOverlayWindow;
-(BOOL) _isDisplayOverlayNativeWindow:(Window)native;
// The device pixel position of a point of CoreGraphics' global space (rounded).
-(void) _getRootX:(int*)x y:(int*)y forPoint:(CGPoint)point;
// The blank cursor, made on first use.
-(Cursor) _blankCursorMade;
// Gives the window system what the process shows over its windows: the blank cursor while it is hidden, else the
// selected cursor. Main thread.
-(void) _applyCursor;
-(NSArray<NSDictionary*>*) copyWindowDescriptions;
// The parts of -watchWindows:count:, called with the lock held; the last one takes it.
-(void) _openWatch;
-(void) _closeWatch;
-(void) _findWatchedWindows:(struct X11WatchedWindow*)windows count:(int)count;
-(void) _readWatchEventsInto:(NSMutableArray<NSNumber*>*)notifications;
-(void) _postWatchNotifications;
-(void) _addWindowDescriptionsTo:(NSMutableArray<NSDictionary*>*) result;
-(BOOL) _foreignWindowIgnoresMouse:(NSInteger) number;
// The toplevel windows of the UI layer.
-(NSArray<CGSWindowX11*>*) _toplevelWindows;
// The toplevel window that has this X window, nil when none.
-(CGSWindowX11*) _toplevelForNativeWindow:(Window)native;
// A toplevel window was made or made again: the windows are judged again for being covered.
-(void) _toplevelWindowCreated;
// Puts the windows of this connection in the order of their levels around a window that was ordered to the front,
// mapped or given another level (see X11LevelStacking.h): an unmanaged window is above the frames the window
// manager restacks around it, so the unmanaged windows are moved, never the managed ones.
-(void) _restackToplevelWindowsForLevelsAround:(CGSWindowX11*)anchor;
// The topmost shown window in the window manager's stacking list that a window of the level goes in front of: one of
// the process at that level or below, or another program's that is not kept above. None without one.
-(Window) _topClientForLevel:(int)level;
// The window that is in front of a level as far as the process knows: the one of the stacking list, or the one the
// process put in front a moment ago when the list does not show that yet. None without a stacking list.
-(Window) _frontToplevelForLevel:(int)level;
// The process asks the window manager to put this toplevel on top (it is mapped or raised)
-(void) _noteFrontToplevel:(Window)window level:(int)level;

// Whether the pointer, or the keyboard focus, is in a window of this process.
-(BOOL) _pointerIsOverOwnWindow;
-(BOOL) _keyboardFocusIsOwnWindow;
// A posted event has gone to the server, so what it said about keys and buttons is out of date.
-(void) _forgetInputState;

+(BOOL) isAvailable;
// The pointer of the process' connection, nil without one. Not retained for the caller (a test of the pointer's
// decoding uses it to give the decoder an event of its own).
+(CGSX11Pointer*) _processPointer;
// The connection's input method, made on first use, and whether an input method of the application composes
// dead keys and Compose sequences (see CGSX11InputMethod.h).
-(CGSX11InputMethod*) _inputMethod;
-(BOOL) _inputMethodComposes;

// A window that holds the input for its menu was shown or hidden: the pointer and the keyboard are held for the newest
// shown one, and let go when none is left.
-(void) menuWindowShown:(CGSWindowX11*) window;
-(void) menuWindowHidden:(CGSWindowX11*) window;

// The timestamp for a request that follows from what the user did last
-(Time) lastUserTime;
// The process moved the input focus itself, with CurrentTime
-(void) noteFocusMoved;
// Unmaps a window that has the focus, which moves to a window of the process that is on no screen.
-(void) unmapWindowKeepingKeyboardFocus: (Window) window;
@end

#endif

