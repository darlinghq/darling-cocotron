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
#ifndef CGSWINDOWX11_H
#define CGSWINDOWX11_H

#import <CoreGraphics/CGSWindow.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>

// A CGS window is a plain X11 top-level window: a child of the root window, so that
// there is no window manager in the way of its geometry. Its pixels come from its
// CGSSurface, which is a child X11 window of this one; nothing in this tree composites
// a CGS window, so it stays unmapped until CGSOrderWindow() is asked to show it.

@class CGSX11InputContext;
@class CGSConnectionX11;

// The pixels that a toplevel window was last drawn from (see -presentBackingBytes:...). A lock guards the list of them; nothing
// is waited for while it is held. Whoever reads the pixels retains the owner under the lock, which keeps them valid whatever
// becomes of the window.
typedef struct CGSX11Backing {
	struct CGSX11Backing* next;
	Window window;
	id owner; // nil: the window is not in the list
	const void* bytes;
	size_t width, height, rowBytes;
} CGSX11Backing;

// Draws the whole window of this process from these pixels, through any connection and on any thread. NO, and nothing is
// drawn, when they are not all that it shows: the window has another size, a border or child windows, or a layer tree draws it.
// The window's own thread can be drawing into the pixels meanwhile.
BOOL CGSX11DrawWindowFromBacking(Display* display, Window window);

@interface CGSWindowX11 : CGSWindow {
@public
	CGSConnectionX11* _x11Connection; // Not retained; the connection owns us.
	Display* _display; // Borrowed from _x11Connection.
	Window _window;
	NSString* _title;
	GC _gc;                  // for putting the contents on the window; created when first needed
	CGSX11Backing _backing;
	BOOL _contentsShaped;    // the window's shape follows the alpha of its contents
	NSData* _contentsOutline; // the XRectangles of the contents' outline
	NSData* _contentsShape;   // what was last set: the outline and the child windows
	BOOL _displayOverlay;    // -becomeDisplayOverlay: made this window the cover of a display
	Window _focusBehindOverlay;  // who had the keyboard focus when such a window took it
	int _focusBehindOverlayRevert;
	BOOL _overlayTookFocus;
	// A new size that -setRegion: asked for and that the server does not show yet: the window manager carries out the request
	// for a managed window when it gets to it
	BOOL _resizePending;
	CGSize _sizeAsked;
	CGSize _sizeBeforeAsked;

	// A toplevel window of the application's UI layer (see CGSWindow.h), which draws into it itself.
	BOOL _toplevel;
	BOOL _toplevelUnmanaged;     // override-redirect: the window manager leaves the window alone
	XVisualInfo* _visualInfo;    // the visual of the window (not owned)
	Colormap _colormap;          // made with the window; freed with it
	CGRect _toplevelRoot;        // the window's frame on the root window, in points (y down)
	CGFloat _toplevelScale;      // device pixels per point the window is sized with
	CGSize _toplevelAspect;      // the ratio a resize keeps, of the size less _toplevelAspectBase; zero for none
	CGSize _toplevelAspectBase;
	BOOL _toplevelShown;
	BOOL _toplevelAbove; // _NET_WM_STATE_ABOVE was asked for because of the level
	// The latest request that placed the window (see -_placeToplevel): its sequence number, how many requests of a
	// managed window the window manager has not answered yet, the sequence number of the first of those, and when
	// the latest of them was made.
	unsigned long _placeSerial;
	unsigned long _unansweredSerial;
	unsigned int _placementsUnanswered;
	CFAbsoluteTime _placedAt;
	unsigned long _shownSerial;  // of a window of the CGS layer: when it was shown, later ones higher
	BOOL _hasPendingExpose;      // an expose event of a series was received; _pendingExpose is their union (device pixels)
	CGRect _pendingExpose;
	BOOL _hasShadow;
	BOOL _contentsOpaque;
	CGSize _opaqueRegionSize;    // device size of the opaque region set on the window, zero for none
	CGFloat _cornerRadius;       // in points
	BOOL _roundedShapeSet;       // the bounding shape has rounded corners
	BOOL _shapeEmpty;
	BOOL _ignoresMouse;
	// Where the window takes the mouse (see -setToplevelTakesMouseWhereDrawn: in CGSWindow.h), all guarded by a lock of
	// CGSWindowX11.m: any thread can present.
	BOOL _mouseWhereDrawn;
	uint8_t* _drawnMask;         // of the backing that was presented last; NULL without one
	size_t _drawnPixelsWide, _drawnPixelsHigh, _drawnCell;
	CGSDrawnRect* _drawnRects;   // of that mask, in device pixels
	size_t _drawnRectCount;
	NSData* _drawnChildRects;    // what the UI layer gave, in points
	NSData* _inputRegion;        // XRectangles that the window has as its input region; nil: all of it takes the mouse
	BOOL _skipsTaskList;
	CGSToplevelTitlebarKind _titlebarKind;
	BOOL _darkFrame; // see -setToplevelDarkFrame:

	BOOL _holdsMenuInput;        // see -setToplevelHoldsInputForMenu:
	NSString* _menuService;      // see -setToplevelApplicationMenuServiceName:objectPath:
	NSString* _menuPath;
	// Ordering, focus and the window system's state of a toplevel window (see CGSWindow.h).
	CGSToplevelKind _toplevelKind;
	// The window this one was made transient for (WM_TRANSIENT_FOR), None if none.
	Window _transientForWindow;
	int _toplevelLevel;
	BOOL _toplevelStacksByLevel;
	unsigned long _plainFocusTime;  // the timestamp of a focus request for a window that is not a toplevel; else CurrentTime
	BOOL _wantsInputFocus;       // the focus was asked for before the window was viewable: asked again when it is
	BOOL _toplevelNonactivating; // the focus in it does not activate the application
	Window _focusBefore;         // which window was active when such a window asked for the focus
	BOOL _fullscreenRequested;   // what the window system was asked for, or last said
	BOOL _fullscreenReported;    // what the UI layer was last told
	BOOL _miniaturizedKnown;     // _miniaturized is what _NET_WM_STATE said; a change of the property drops it
	BOOL _miniaturized;
	BOOL _miniaturizedReported;
	BOOL _occluded;
	BOOL _configureKnown;        // the geometry of the last configure event, to tell a repeat from a change
	int _configureX, _configureY, _configureWidth, _configureHeight;

	// The window's input context, while it uses the input method (see CGSInputMethod.h); nil otherwise.
	CGSX11InputContext* _inputContext;
}

// Whether the window is a toplevel window of the UI layer, which handles the window system's events for it.
-(BOOL) isToplevel;
// Makes a focus request that waited for the window to appear (a window that is not a toplevel)
-(void) requestPendingFocus;
// The visual the window was made with (a toplevel window only; the window's depth is visualInfo->depth).
-(XVisualInfo*) visualInfo;
// Whether the display has a 32-bit visual with alpha for translucent toplevel windows.
+(BOOL) translucentVisualAvailableOnDisplay:(Display*) display;
-(instancetype) initToplevelWithAttributes:(const CGSToplevelAttributes*) attributes
								connection:(CGSConnection*) connection
								  windowID:(CGSWindowID) windowID;

// Whether the window is a display overlay (see -becomeDisplayOverlay:). Its input is the process' own, but
// belongs to no window of the application: its events name no window.
-(BOOL) isDisplayOverlay;
// Puts the window directly above or below another window of this backend (ICCCM: the request goes through the window manager).
-(CGError) _stackRelativeTo:(CGSWindow*) sibling mode:(int) mode;

// A toplevel window's reports of the window system (see CGSToplevelEvent): the user asked to close it.
-(void) windowSystemDidRequestClose;
// The display layout changed: a toplevel window follows a change of the backing scale (the window keeps its
// size in points) and reports it.
-(void) windowSystemLayoutChanged;

// The window system asked for the window to be painted again (an expose event): the contents are put on it.
-(void) windowSystemDidExpose:(const XExposeEvent*) event;
// The window changed place or size (a configure event): follows with the contents and reports the bounds.
// The window system configured the window; serial is the last request of this client the server had carried out.
-(void) windowSystemDidConfigure:(unsigned long) serial;
// The window manager set the frame extents of the window, as it does when asked to (see -_placeToplevel).
-(void) windowSystemDidSetFrameExtents:(unsigned long) serial;
// The window system's focus came to the window or left it (a FocusIn or FocusOut that is not a grab or the
// pointer passing over), the window was mapped (the manager has stacked it by now) or put in a manager's frame,
// or its _NET_WM_STATE changed.
-(void) windowSystemFocusChanged:(BOOL) gained;
// The text a key press makes as the window's input method composes it (nil: no input context, the keymap's).
// The window system's keyboard focus came to the window or left it: the window's input method follows (a
// FocusIn or FocusOut that is not a grab or the pointer passing over). Not only toplevel windows have one.
-(void) inputMethodFocusChanged:(BOOL) gained;
-(NSString*) inputMethodTextForKeyEvent:(XKeyEvent*) event keySym:(KeySym*) keySym;
-(void) windowSystemDidMap;
-(void) windowSystemDidReparent;
-(void) windowSystemStateChanged;
// A configure event that moved or sized the window: whether the geometry differs from the one before. Used to
// know when another client's window may cover this one.
-(BOOL) noteConfigureGeometryChanged:(const XConfigureEvent*) event;
// Whether another client's window covers this window, as the connection judged it (see
// -[CGSConnectionX11 _updateOcclusion]); posts the change.
-(void) setOccludedByWindowSystem:(BOOL) occluded;
// Whether the window is on the screen as far as the process knows, and takes part in stacking by level.
-(BOOL) takesPartInLevelStacking;
-(BOOL) isUnmanaged;
-(int) stackingLevel;

-(instancetype) initWithRegion:(CGSRegionRef) region
					connection:(CGSConnection*) connection
					  windowID:(CGSWindowID) windowID;

// Child windows were mapped, moved, reshaped or destroyed: what they cover is part of a shaped window's outline.
-(void) childWindowsDidChange;
@end

#endif
