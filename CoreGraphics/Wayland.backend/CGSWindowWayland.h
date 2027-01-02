/* CoreGraphics Wayland backend: a window-server window.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

// A window on its own wl_surface. What role the surface gets follows what the window is, which
// the window level and the style bits say (the same reduction AppKit's Wayland backend makes of
// NSWindow levels, see AppKit/DarlingWindowLevelPolicy.h):
//  - a window at the main menu level (the menu bar) is a layer-shell surface along the top of the
//    output that keeps that strip free, when the compositor has wlr-layer-shell;
//  - a window above the main menu level (menus, pop-up windows) is an xdg_popup of the menu bar
//    when that is shown, else of the window the user works in, placed at the position it asked for;
//  - every other window is an xdg_toplevel; one above the normal level or with the floating style
//    (floating palettes, utility and modal windows) is made a child of the window the user works
//    in, which keeps it in front of that window, and is where the window asked to be when the
//    compositor lets a client say so (KDE's plasma shell). The compositor frames the windows
//    that have a frame (xdg-decoration).
// The role of a surface cannot change, so it is made when the window is first used (shown or given
// a surface), from the level and the style set by then.
//
// An xdg_toplevel on its own wl_surface. The window carries no pixels itself:
// content arrives through its CGSSurface, which wraps the same wl_surface in a
// wl_egl_window so that CGL can render and swap into it. A Wayland toplevel is
// mapped by its first committed buffer, so the window becomes visible when the
// first swap happens, not when it is created or ordered in.

#ifndef CGSWINDOWWAYLAND_H
#define CGSWINDOWWAYLAND_H

#import <CoreGraphics/CGSWindow.h>
#import "WaylandLibrary.h"
#ifdef WAYLAND_HAS_IOSURFACE
#import <IOSurface/IOSurfaceRef.h>
#endif
#import "CGSConnectionWayland.h"

@class CGSSurfaceWayland, WaylandColorManager;

@protocol CGSWaylandSurfaceCommitObserver <NSObject>
- (id) willCommitParentSurface;
- (void) didCommitParentSurface: (id) token;
@end

// One of the two reusable buffers a UI layer window presents its backing with (see CGSWindowWaylandPresent.m).
struct CGSWaylandPresentBuffer {
    struct wl_proxy *buffer;
    void *data;           // wl_shm mapping; NULL for a dma-buf buffer
    size_t size;
#ifdef WAYLAND_HAS_IOSURFACE
    IOSurfaceRef surface; // the dma-buf's memory, retained while the buffer lives; NULL for wl_shm
#endif
    int32_t width, height;
    uint32_t format;      // wl_shm format, used to reuse a matching buffer
    BOOL busy;            // attached and not yet released by the compositor
    BOOL explicitSync;    // committed with a release point: the compositor sends no wl_buffer.release for it
    CGRect dirty;         // backing-pixel region not yet copied into this slot; CGRectNull when up to date
};

typedef enum {
    CGSWaylandRoleNone = 0, // not made yet
    CGSWaylandRoleToplevel,
    CGSWaylandRoleLayer,
    CGSWaylandRolePopup,
    // A wl_subsurface of the window that owns it, at an exact offset from it (see -canShowAsSubsurfaceOf:).
    CGSWaylandRoleSubsurface,
} CGSWaylandRole;

@interface CGSWindowWayland : CGSWindow {
@public
    CGSConnectionWayland *_waylandConnection; // Not retained; it owns us.
    struct wl_proxy *_surface;

@protected
    struct wl_proxy *_xdgSurface;
    struct wl_proxy *_toplevel;
    struct wl_proxy *_layerSurface;
    struct wl_proxy *_popup;
    struct wl_proxy *_decoration;
    struct wl_proxy *_plasmaSurface;
    struct wl_proxy *_subsurface;
    // The window a subsurface window is attached to (retained: the subsurface needs it to outlive the role).
    CGSWindowWayland *_subsurfaceParent;
    // The subsurface window of this window's surface tree that has the keyboard (not retained), nil for the window itself.
    CGSWindowWayland *_keySubsurface;
    // A subsurface window being moved by its title bar: where the pointer took hold, in the parent's surface, and the
    // offset the window had then.
    BOOL _subsurfaceDragging;
    CGPoint _subsurfaceGrab, _subsurfaceGrabOffset;
    // The offset in the parent's surface that was sent last.
    CGPoint _subsurfaceOffset;
    // The place among the windows attached to the same one: above it when positive, below when negative.
    double _subsurfaceOrder;
    // The window system's activation of the toplevel at the root of the tree, which subsurface windows share.
    BOOL _rootActivated;
    // A window of the Window Manager (not the UI layer's): the window it belongs to, and the strip above it that the
    // client draws as its title bar when it is attached to that window.
    CGSWindowID _ownerID;
    // The window geometry told to the compositor (a toplevel that has windows attached to it), and its size.
    BOOL _geometrySet;
    CGSize _geometrySize;
    // What kind of role the wl_surface has had (it is permanent): 0 none, 1 an xdg-shell role, 2 a subsurface.
    int _surfaceKind;
    struct wl_proxy *_titleSurface, *_titleSubsurface;
    CGSize _titleDrawnSize;
    NSString *_titleDrawn;
    CGSToplevelConfigure _lastConfigure; // the last configure the compositor sent a toplevel, for reporting it again
    CGSWaylandRole _role;
    // While a thread that is not the main one makes the role: the queue the events of the role's objects come on.
    struct wl_event_queue *_roleQueue;
    // The window a popup belongs to (retained: the compositor needs it to outlive the popup).
    CGSWindowWayland *_popupParent;
    // A menu that is tracked (-setToplevelHoldsInputForMenu:): its pop-up takes a grab, with the serial it was taken with.
    BOOL _holdsMenuInput, _popupGrabbed, _popupConfigured, _popupMaking, _grabRefused;
    uint32_t _popupSerial;
    // The window a floating window is a child of (not retained, see -updateLevelParent).
    CGSWindowWayland *_levelParent;
    BOOL _shown; // ordered in and not ordered out since
    BOOL _uiModal;           // see -setToplevelModal:
    BOOL _modalRaisePending; // -keepModalWindowsInFront has its work queued
    unsigned long _rawShownOrder; // a window of the Window Manager: when it was last ordered in, counting up
    CGSWindowWayland *_rawBelow; // while it is ordered in behind that window, not retained
    // While the window is being unmapped the configures that arrive include ones the compositor sent
    // before it saw the unmapping, and acknowledging those is a protocol error: only the last one, the
    // answer to the empty commit, is acknowledged, when the unmapping is over.
    BOOL _unmapping;
    // The layer surface is a menu bar that keeps its space free.
    BOOL _reservesSpace;
    // The toplevel was unmapped by ordering it out; the compositor forgets its title, size limits and parent then.
    BOOL _unmappedToplevel;
    BOOL _hasPendingConfigure;
    uint32_t _pendingConfigureSerial;
    // Per-surface color objects, when the compositor offers the protocols.
    struct wl_proxy *_colorSurface, *_representationSurface;
    // The rect the caller asked for. Wayland never reports where the compositor
    // put a toplevel, so the origin stays the requested one; the size follows
    // the compositor's configure once it sends a non-zero one.
    CGRect _frame;
    NSString *_title;
    CGSSurfaceWayland *_surfaceObject; // Not retained; held by _surfaces.
    BOOL _activated;
    BOOL _usesContents; // a program draws into the window with -drawImage:atPoint: (it set a style)
    BOOL _displayOverlay; // -becomeDisplayOverlay: made this window the cover of a display

    // A toplevel window of the UI layer (see CGSWindow.h, -[CGSConnection newToplevelWindowWithAttributes:]): the
    // UI layer says what the window is and when it is shown, the window system's objects follow. The role is made
    // when the window is shown, from the hints, and is destroyed when the window is hidden.
    BOOL _ui;
    CGRect _uiFrame; // in the space of -setToplevelFrame:
    CGSToplevelHints _uiHints;
    // A kCGSToplevelKindPlaced surface: its output (only to compare with), and what the compositor was told last.
    struct wl_proxy *_uiLayerOutput;
    BOOL _uiLayerKeyboardOffered; // a placed window was told it may have the keyboard
    int32_t _uiLayerX, _uiLayerY;
    BOOL _uiLayerPlaced; // there is such a surface now
    // Where its top left corner is in the display space: as asked for, as last committed, and as the compositor has it in
    // the events read now. In between are the commits it has not answered the sync of yet, oldest first.
    CGPoint _uiLayerOrigin, _uiLayerCommittedOrigin, _uiLayerTakenOrigin;
    struct CGSLayerPlace { struct wl_proxy *sync; CGPoint origin; } *_uiLayerPlaces;
    unsigned _uiLayerPlaceCount;
    CGSize _uiMinimumSize, _uiMaximumSize;
    BOOL _uiLimitsSet;
    // Who draws the window's frame, as asked: 0 not asked, 1 the compositor, 2 the client, 3 asked to leave it open.
    int _uiDecorationRequest;
    // What the compositor said about the frame, once it said.
    BOOL _uiDecorationReported, _uiClientDecorated;
    // A decoration configure (the compositor's answer to a set_mode request) came since the last xdg_surface configure.
    BOOL _uiSawDecorationConfigure;
    // The serial and size of the last xdg_surface configure that answered a decoration request (0 for none), so
    // that the configure the compositor sends right after it with the same size (one that draws the title bar sends
    // two) is recognized as part of the answer.
    uint32_t _uiAnswerSerial, _uiConfigureSerial;
    int32_t _uiAnswerWidth, _uiAnswerHeight;
    // The window's frame drawn by the UI layer inside the surface: where the content starts, in points from the top left
    // corner of the surface.
    CGPoint _uiContentOffset;
    // The address of the window's application menu (see -setToplevelApplicationMenuServiceName:objectPath:) and the
    // org_kde_kwin_appmenu object that tells the compositor, while the window is a toplevel and there is a manager.
    NSString *_uiMenuService, *_uiMenuPath;
    struct wl_proxy *_uiAppMenu;
    // Whether the compositor is asked for a dark frame (see -setToplevelDarkFrame:), and the
    // org_kde_kwin_server_decoration_palette object that asks, while the window is a toplevel and there is a manager.
    BOOL _uiDarkFrame;
    struct wl_proxy *_uiPalette;
    // What the window shows of a title bar and who draws the frame (see -setToplevelTitlebarKind:), and the frame the
    // UI layer draws inside the surface (see -setToplevelClientDecorationLayout:).
    CGSToplevelTitlebarKind _uiTitlebarKind;
    BOOL _uiPrefersClientDecoration;
    BOOL _uiHasDecorationLayout;
    CGSToplevelDecorationLayout _uiDecorationLayout;
    uint32_t _uiPopupGrabSerial;
    uint32_t _uiRepositionToken;
    // What the events of the configure sequence in progress said.
    CGSToplevelConfigure _uiPending;
    BOOL _uiMinimizeAdvertised;
    BOOL _uiPositionSent; // the plasma surface was told where the window is; the frame and offset seen last:
    CGRect _uiPositionFrame;
    CGPoint _uiPositionOffset;
    BOOL _uiSkipsTaskbar; // the task lists leave the window out (plasma shell)
    BOOL _uiIgnoresMouse;
    // Where the window takes the mouse when that is where it draws something: the mask of the backing that was committed last
    // (NULL: none yet, the whole window takes it), and the rectangles of it and of the child surfaces. Only the main thread
    // uses this, but for what is named below.
    BOOL _uiMouseWhereDrawn;
    uint8_t *_uiDrawnMask;
    size_t _uiDrawnMaskWidth, _uiDrawnMaskHeight, _uiDrawnCell; // cells, and pixels of one
    CGSDrawnRect *_uiDrawnRects, *_uiDrawnChildRects;
    size_t _uiDrawnRectCount, _uiDrawnChildRectCount;
    CGRect _uiDrawnStale;     // the part of the backing that the mask is not up to date with, in pixels
    CFAbsoluteTime _uiDrawnPause; // the mask is not updated before this
    double _uiDrawnTook;          // the last update, in seconds
    BOOL _uiDrawnUpdatePending;
    CGRect _uiDrawnElsewhere;     // the part of the backing that another thread presented since
    int _uiDrawnElsewherePending; // the main thread was asked to look at it (atomic)
    // The input region the surface has: the rectangles, or nil for all of it. Read by any thread.
    // Recursive. Held by the thread that presents a frame from the attach to the commit, so that the main thread's commit
    // of other state does not fall in between.
    pthread_mutex_t _uiFrameLock;
    NSData *_uiInputRegion;
    // The compositor's first configure of the role was acknowledged: content may be attached.
    BOOL _uiConfigured;
    // alpha-modifier-v1's object for the surface, and the opacity the UI layer asked for.
    struct wl_proxy *_alphaModifier;
    CGFloat _uiAlpha;
    BOOL _uiAlphaSet;

    // What the UI layer asked the window to show (see -presentBackingBytes:... in CGSWindow.h): the backing kept until it is shown
    // or replaced, with the damage accumulated meanwhile; the two buffers and the frame callback of the last frame; the
    // fractional-scale and viewport objects of the surface and the scale the backing was drawn at.
    id _uiBacking;
    const uint8_t *_uiBackingBytes;
    size_t _uiBackingWidth, _uiBackingHeight, _uiBackingRowBytes;
    CGRect _uiBackingDamage; // in backing pixels; CGRectNull while there is none
    BOOL _uiBackingPending, _uiBackingOpaque;
    unsigned _uiBackingMarks; // counts what was marked, to tell a frame marked during a present
    struct CGSWaylandPresentBuffer _uiBuffers[2];
    struct wl_proxy *_uiFrameCallback;
    BOOL _uiReleasePollPending; // a look at the release points of the buffers is scheduled
    int _uiPresentRunning, _uiPresentWanted; // one thread presents at a time (atomic), see -presentBackingIfPossible
    // The UI layer applied a configure of this showing, and the last one it was told of is not applied yet.
    BOOL _uiConfigureApplied, _uiConfigureUnapplied;
    struct wl_proxy *_uiFractionalScale, *_uiViewport;
    uint32_t _uiPreferredScale120, _uiBackingScale120;
    int32_t _uiBufferScale;
    CGSize _uiLogicalSize;
    CGSize _uiCommittedSize; // the logical size of the last committed frame
    struct wl_proxy *_uiSizeSync; // sent before the commit of that size, until the compositor answers

    // Relation, order, focus, minimizing and fullscreen of the window (see CGSWindow.h). What the compositor said of the
    // window is kept as of the configure that said it; what the UI layer asked for is kept as asked.
    int _uiLevel;
    BOOL _uiStacksByLevel;
    // Ordered in by the UI layer but kept from the compositor (see -setToplevelHeldBack:).
    BOOL _uiHeldBack;
    // The order the process knows of its windows: the window activated or ordered to the front last comes first, the
    // others follow in the order they were made (see -[CGSConnectionWayland orderedToplevelWindowIDs]).
    uint64_t _orderStamp, _creationStamp;
    BOOL _uiActivated, _uiSuspended;
    BOOL _uiMinimized;
    BOOL _uiMinimizeWaits; // to be minimized when the first configure arrives
    // Fullscreen: what was asked for, what the compositor said, and whether a change waits for its answer.
    BOOL _uiFullscreenRequested, _uiFullscreen, _uiFullscreenSettling;
    NSUInteger _uiSettleToken;
    id<CGSWaylandSurfaceCommitObserver> _surfaceCommitObserver; // not retained
}

- (instancetype) initToplevelWithAttributes: (const CGSToplevelAttributes *) attributes
                                 connection: (CGSConnection *) connection
                                   windowID: (CGSWindowID) windowID;

- (void) handleEvent: (uint32_t) opcode
                kind: (CGSWaylandObjectKind) kind
           arguments: (union wl_argument *) args;

// The order of the window among the process' windows (see the connection's -orderedToplevelWindowIDs): larger is further
// in front. A window that was never ordered or activated is behind those that were, the older window in front.
- (uint64_t) orderRank;
// The window was clicked or activated: the program's modal windows go back in front of it.
- (void) keepModalWindowsInFront;
// Makes the window the first in the order of the process' windows.
- (void) bumpOrder;
// Whether the UI layer ordered the window in: shown, or held back from the compositor.
- (BOOL) isOrderedIn;
// Whether the window is a toplevel window of the UI layer (see CGSWindow.h).
- (BOOL) isUIToplevel;
// Whether the window would be shown as a subsurface of `owner` instead of a toplevel: its owner has an xdg or
// subsurface role on screen, the compositor has subsurfaces, and no way for a client to place toplevels (KDE's plasma shell;
// a zone protocol would be asked here too). The windows a compositor places by itself are left to it.
- (BOOL) canShowAsSubsurfaceOf: (CGSWindow *) owner surfaceRect: (CGRect) surfaceRect;
// The window that owns this one and can have it attached as a subsurface (a Window Manager window), nil when none; and the
// rectangle its surface takes with the title strip. Declared here because callers precede the definitions and a CGRect result
// must be known to the compiler.
- (CGSWindowWayland *) rawOwner;
- (CGRect) rawSurfaceRect;
// Where the window's surface is, in the UI layer's space: the frame with what the client draws around it.
- (CGRect) uiSurfaceRect;
// The window that owns this subsurface window, nil when it is not one.
- (CGSWindowWayland *) subsurfaceParent;
// This window, shown as a subsurface, is the one that gets the keys of the tree it belongs to (YES), or the toplevel
// at the root of the tree gets them again (NO, for the window that is called on, or for any window of the tree).
- (void) takeKeyboardAsSubsurfaceWindow: (BOOL) subsurface;
// The surface a key event of the keyboard focus `focus` is for: the focus itself, or the surface of the subsurface
// window of its tree that has the keys.
- (struct wl_proxy *) keyboardTargetSurfaceForFocus: (struct wl_proxy *) focus;
// A subsurface window is being moved by its title bar: the pointer moved to `point` in the surface that has the pointer
// focus (YES when this took the motion), and the press ended.
- (BOOL) continueSubsurfaceDragToPoint: (CGPoint) point onSurface: (struct wl_proxy *) surface;
- (void) endSubsurfaceDrag;
// The window whose title strip the surface is, for the pointer that is over it (nil when it is no title strip).
- (CGFloat) titleStripHeight;
- (CGSWindowWayland *) subsurfaceRoot;
// Hit testing of the windows attached to this one, for the pointer (see CGSWindowWayland.m).
- (void) commitSubsurfaceParent;
// The pointer came into the window or one attached to it, or a button was pressed there.
- (void) pointerEnteredSurfaceTree;
- (CGPoint) offsetInSubsurfaceRoot;
- (struct wl_proxy *) surfaceAtPoint: (CGPoint) point localPoint: (CGPoint *) local depth: (int) depth;
- (BOOL) isTitleStripSurface: (struct wl_proxy *) surface;
// The press or release of the left button on the title strip: the close box acts, the rest takes hold of the window.
- (void) titleStripButtonPressed: (BOOL) pressed atPoint: (CGPoint) point;
- (void) setSubsurfaceActivated: (BOOL) activated;
- (void) updateWindowGeometryForSize: (CGSize) size;
- (void) restoreRootActivation;
// Whether the compositor's task lists leave the toplevel out (only a compositor with KDE's plasma shell can be told).
- (void) setToplevelSkipsTaskbar: (BOOL) skip;
// The window was asked to be activated through xdg-activation and the compositor did not minimize it any more (see
// -[CGSConnectionWayland requestActivationOfWindow:from:]).
- (BOOL) isMinimizedByRequest;
// Whether the compositor minimizes toplevels when asked (see -miniaturizeToplevel).
- (BOOL) compositorMinimizes;
// A toplevel of this connection was hidden: windows that were related to it lose the relation, as the compositor
// drops it.
- (void) relatedToplevelHidden: (CGSWindowWayland *) hidden;
// Asks the compositor to fullscreen the window on an output (a wl_output, NULL: its choice) or to leave fullscreen. The
// UI layer chooses the output, as it knows what the window's surface entered (see -setToplevelFullscreen:force:, which lets
// the compositor choose).
- (CGError) setToplevelFullscreen: (BOOL) fullscreen onOutput: (struct wl_proxy *) output force: (BOOL) force;

// The role the window has, CGSWaylandRoleNone before it is first used.
- (CGSWaylandRole) role;
// Whether a surface made for the window (-createSurface) is a subsurface of its wl_surface
- (BOOL) takesSubsurfaces;
- (BOOL) isShown;
- (BOOL) isActivated;
// Whether the window is a display overlay (see -becomeDisplayOverlay:). Its input is the process' own but
// belongs to no window of the application: its events name no window.
- (BOOL) isDisplayOverlay;
// Whether the window is one that other windows stay in front of: not floating, not a popup.
- (BOOL) isDocumentLike;
// Makes a floating window a child of the current document window when it has none.
- (void) updateLevelParent;
- (void) mapFloatingWindowsAgain: (NSArray *) windows;
- (void) restoreToplevelState;

- (void) surfaceDestroyed: (CGSSurfaceWayland *) surface;
// A wl_buffer of the window's contents was released (or not used any more) by the compositor.
- (void) bufferReleased: (struct wl_proxy *) buffer opcode: (uint32_t) opcode;
// A color global arrived after the window was made: create its per-surface objects now.
- (void) colorManagerAvailable;
- (void) renderManagerAvailable;
// Where the window is, as far as the connection knows (the rect that was asked for).
- (CGPoint) frameOrigin;
// Where the window's content starts in the surface, when the UI layer draws the window's frame inside it (see
// -setToplevelContentOffset:).
- (CGPoint) toplevelContentOffset;
// Whether the point of the surface (in points from its top left corner) is in the window's content and not in the frame
// the UI layer draws around it.
- (BOOL) toplevelContentContainsSurfacePoint: (CGPoint) point;

// The window's objects of the window system, for the UI layer that owns the window's content and what the protocol
// has beyond CGSWindow.h (the toplevel's fullscreen, parent and move requests, the objects that must be made
// before the first commit); NULL while the window is not shown or has not that role. They are valid until the window is
// ordered out, and are the UI layer's to use, not to destroy.
- (struct wl_proxy *) xdgSurfaceProxy;
- (struct wl_proxy *) toplevelProxy;
- (struct wl_proxy *) popupProxy;
// Whether the compositor was given contents of the window since it was shown (the UI layer's backing, or a surface that is
// drawn by other means, whose frames are not seen here).
- (BOOL) hasContentsOnSurface;
- (struct wl_proxy *) layerSurfaceProxy;
// Whether the frame lies on another output than the one the last kCGSToplevelKindPlaced surface was made for.
- (BOOL) placedLayerSurfaceLeftOutput;
// Where the top left corner of a kCGSToplevelKindPlaced surface is, in the display space, for the compositor when it sent
// the event that is read now. NO for any other window.
- (BOOL) getPlacedLayerOrigin: (CGPoint *) origin;
- (void) layerPlaceTaken: (struct wl_proxy *) sync;
// The pop-up grab: the serial of the input event that entitles the pop-up to a grab, set before the window is shown (0:
// no grab).
- (void) setToplevelPopupGrabSerial: (uint32_t) serial;
// Where the window's content starts inside its surface when the UI layer draws a frame of its own, in points from the
// top left corner: pop-ups of the window are placed relative to the content.
- (void) setToplevelContentOffset: (CGPoint) offset;
// Tells the compositor where the window's application menu is, or that there is none (the appmenu manager came or went).
- (void) applyApplicationMenu;
// Asks the compositor for a dark frame, or takes the request back (also when the palette manager came or went).
- (void) applyDarkFrame;
// Replaces CGSWindow's -setToplevelFrame: for a frame the window system itself reported (the UI layer's window
// follows it): remembers it without asking the window system for it.
- (void) noteToplevelFrame: (CGRect) frame;
// Tells the window system that the frame is not decided by the UI layer (the compositor's choice: used when the
// window has no title bar).
- (void) unsetToplevelDecoration;
// A pointer button was pressed or released over the window's surface at a point of it (points from its top left corner):
// whether it is the frame's (see -setToplevelClientDecorationLayout:), which then acts on a press of the left button with
// the compositor's serial (resize, move, close, miniaturize, zoom) and takes the button.
- (BOOL) handleToplevelDecorationButton: (uint32_t) button pressed: (BOOL) pressed serial: (uint32_t) serial atPoint: (CGPoint) point;
// The alpha-modifier global arrived after the window was made: the window's opacity is told now.
- (void) alphaModifierAvailable;
// The opacity the window lists in CGWindowListCopyWindowInfo().
- (CGFloat) listedAlpha;
// What the window lists say of the window, in this process and in the others.
- (CGSWindowListing) listing;
- (void) setSurfaceCommitObserver: (id<CGSWaylandSurfaceCommitObserver>) observer;
- (void) commitUISurface;
// Commits what is pending for the surface. NO if another thread is in the middle of a frame: the commit of that one may
// apply it, or may be out already, so the caller has to come back. Waits for nothing.
- (BOOL) commitPendingState;

@end

// Presenting the UI layer's backing (CGSWindowWaylandPresent.m).
@interface CGSWindowWayland (Present)
- (void) createPresentScaleObjects;
- (void) destroyPresentScaleObjects;
- (void) preferredScaleChanged: (uint32_t) scale120;
- (void) presentBufferEvent: (uint32_t) opcode proxy: (struct wl_proxy *) proxy;
- (void) frameCallbackDone: (struct wl_proxy *) callback;
- (void) sizeSyncDone: (struct wl_proxy *) sync;
// Shows the backing if there is one waiting and the window is ready for a frame.
- (void) presentBackingIfPossible;
// Where the window takes the mouse (see -setToplevelTakesMouseWhereDrawn: in CGSWindow.h), in points of the surface.
- (void) setInputRegion: (NSData *) rects;
- (BOOL) inputRegionContainsPoint: (CGPoint) point;
- (void) updateInputRegion;
- (void) frameOfOtherThreadCommitted;
- (void) forgetDrawnMask;
// The window is shown (a new role) or hidden (the role is gone, the surface unmapped), or going away.
- (void) presentSurfaceShown;
- (void) presentSurfaceHidden;
- (void) presentTeardown;
@end

#endif
