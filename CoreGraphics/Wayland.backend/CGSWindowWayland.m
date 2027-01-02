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

#import "CGSWindowWayland.h"
#import "CGSSurfaceWayland.h"
#import "WaylandColor.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import "WaylandRender.h"
#import "WaylandToplevelRequests.h"

#import <CoreGraphics/CGSNativeConnection.h>
#import <CoreGraphics/CGSSurface.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSString.h>
#include <pthread.h>
#import <sys/mman.h>
#include <unistd.h>
#include <string.h>

static void destroyProxy(struct wl_proxy **proxy, uint32_t opcode);

// Numbers the windows' places in the order the process knows of them (see -orderRank).
static uint64_t sOrderCounter;

@implementation CGSWindowWayland

- (instancetype) initWithRegion: (CGSRegionRef) region
                     connection: (CGSConnection *) connection
                       windowID: (CGSWindowID) windowID
{
    self = [super initWithRegion: region connection: connection windowID: windowID];
    if (self == nil)
        return nil;

    _waylandConnection = (CGSConnectionWayland *) connection;
    _creationStamp = ++sOrderCounter;
    _frame = CGRectMake(0, 0, 1, 1);
    if (region != NULL)
        CGSRegionToRect(region, &_frame);
    if (!(_frame.size.width >= 1) || !(_frame.size.height >= 1)) {
        NSLog(@"CoreGraphics Wayland backend: refusing a %g x %g window",
              _frame.size.width, _frame.size.height);
        [self release];
        return nil;
    }

    union wl_argument args[2] = {{.o = NULL}};
    _surface = [_waylandConnection createObject: _waylandConnection->_compositor
                                         opcode: WP_COMPOSITOR_CREATE_SURFACE
                                      interface: &wl_surface_interface
                                      arguments: args
                                           kind: CGSWaylandObjectNone
                                         object: nil];
    if (_surface == NULL) {
        [self release];
        return nil;
    }
    [[_waylandConnection renderManager] observeSurface: _surface];

    // The role (and with it the initial commit) is made by -ensureRole once the level and style
    // are known.
    [self listingChanged];
    return self;
}

- (CGSWindowListing) listing {
    CGRect frame = _ui ? _uiFrame : _frame;
    // The windows of the UI layer that are ordered in have a place (see -[CGSConnectionWayland orderedToplevelWindowIDs]),
    // the others follow them.
    CGSWindowListing listing = {
        .x = frame.origin.x,
        .y = frame.origin.y,
        .width = frame.size.width,
        .height = frame.size.height,
        .alpha = [self listedAlpha],
        .place = _ui && [self isOrderedIn] ? [self orderRank] : 0,
        .level = _role == CGSWaylandRoleLayer ? kCGMainMenuWindowLevel
                 : _role == CGSWaylandRolePopup ? kCGPopUpMenuWindowLevel : kCGNormalWindowLevel,
        // A window ordered in by an application that is not active waits for activation before it is mapped (the compositor
        // would give it the focus); it is on screen as far as the window list goes, as on macOS.
        .onScreen = [self isOrderedIn] && !_uiMinimized,
        .yUp = _ui,
        .sharing = _sharingType,
        .ignoresMouse = [self ignoresMouse],
    };
    return listing;
}

- (BOOL) ignoresMouse {
    return _ui ? _uiIgnoresMouse : [super ignoresMouse];
}

- (BOOL) takesMouseAtPoint: (CGPoint) point {
    return ![self ignoresMouse] && [self inputRegionContainsPoint: CGPointMake(point.x + _uiContentOffset.x, point.y + _uiContentOffset.y)];
}

// The compositor tells other processes nothing of the window, so what they list of it is told here, at every change.
- (void) listingChanged {
    CGSWindowListing listing = [self listing];
    [self shareListing: &listing];
    [_waylandConnection frameChangedOfSurface: _surface];
}

- (void) setSharingType: (CGWindowSharingType) type {
    [super setSharingType: type];
    [self listingChanged];
}

- (void) colorManagerAvailable {
    if (_surface == NULL)
        return;
    WaylandColorManager *color = [_waylandConnection colorManager];
    if (_colorSurface == NULL) {
        _colorSurface = [color newColorSurfaceForSurface: _surface];
        if (_colorSurface != NULL) {
            // Direct CoreGraphics windows draw sRGB content; AppKit windows describe their
            // -colorSpace themselves through the native window.
            CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            if (srgb != NULL) {
                [color setColorSpace: srgb onSurface: _colorSurface];
                CGColorSpaceRelease(srgb);
            }
        }
    }
    if (_representationSurface == NULL)
        _representationSurface = [color newRepresentationSurfaceForSurface: _surface];
}

- (void) renderManagerAvailable {
    if (_surface != NULL)
        [[_waylandConnection renderManager] observeSurface: _surface];
}

- (CGPoint) toplevelContentOffset {
    return _uiContentOffset;
}

// The window's input method state is what the connection's text input sends to the compositor while this window has
// the text input focus (see CGSInputMethod.h).
- (void) inputMethodEnabledChanged {
    [_waylandConnection inputMethodWindowChanged: self];
}

- (void) inputMethodCursorRectChanged {
    [_waylandConnection inputMethodWindowChanged: self];
}

- (void) inputMethodSurroundingTextChanged {
    [_waylandConnection inputMethodWindowChanged: self];
}

- (void) inputMethodContentTypeChanged {
    [_waylandConnection inputMethodWindowChanged: self];
}

// A window that is destroyed while it is shown is taken off the screen first: the buffer it presented stays
// with the compositor until the surface unmaps, and the window waits for that buffer's release.
- (void) invalidate {
    if (_shown && _role != CGSWaylandRoleNone)
        [self orderWindow: kCGSOrderOut relativeTo: nil];
    [super invalidate];
}

- (void) dealloc {
    [_waylandConnection inputMethodWindowDestroyed: [self windowId]];
    // The surface's wl_egl_window references our wl_surface, so it has to go
    // first; -[CGSWindow dealloc] would only release _surfaces after this body.
    @synchronized (_surfaces) {
        [_surfaces removeAllObjects];
    }
    _surfaceObject = nil;

    [_title release];
    [_uiMenuService release];
    [_uiMenuPath release];
    WaylandColorManager *color = [_waylandConnection colorManager];
    [color destroyColorSurface: _colorSurface];
    [color destroyRepresentationSurface: _representationSurface];
    _colorSurface = NULL;
    _representationSurface = NULL;
    [self destroyRole];
    [self presentTeardown];
    free(_uiDrawnMask);
    free(_uiDrawnRects);
    free(_uiDrawnChildRects);
    if (_ui)
        pthread_mutex_destroy(&_uiFrameLock);
    [_uiInputRegion release];
    destroyProxy(&_alphaModifier, WP_ALPHA_MODIFIER_SURFACE_DESTROY);
    [[_waylandConnection renderManager] destroySurface: _surface];
    [_waylandConnection forgetDetachedPointerSurface: _surface];
    if (_surface != NULL)
        WaylandMarshal(_surface, WP_SURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    [_waylandConnection flush];
    if (_displayOverlay)
        [_waylandConnection pointerLockTargetMayHaveChanged];
    [super dealloc];
}

#pragma mark - Role

static void destroyProxy(struct wl_proxy **proxy, uint32_t opcode) {
    if (*proxy == NULL)
        return;
    WaylandMarshal(*proxy, opcode, NULL, WL_MARSHAL_FLAG_DESTROY, (union wl_argument[1]) {{.o = NULL}});
    *proxy = NULL;
}

- (CGSWaylandRole) role { return _role; }
- (BOOL) isShown { return _shown; }
- (BOOL) isActivated { return _activated; }
- (BOOL) isDisplayOverlay { return _displayOverlay; }

// Whether the window floats: above the normal level (and below the main menu) or with the floating
// style. See the comment in CGSWindowWayland.h.
- (BOOL) isFloating {
    return (_styleFlags & kCGSWindowStyleFloating) != 0 ||
           (_level > kCGNormalWindowLevel && _level < kCGMainMenuWindowLevel);
}

// A modal dialog or sheet: the level of the Window Manager's modal classes.
- (BOOL) isModalLevel {
    // A window of the UI layer is modal when that says so (-setToplevelModal:).
    return _uiModal || (_level >= kCGModalPanelWindowLevel && _level < kCGMainMenuWindowLevel);
}

- (BOOL) isDocumentLike {
    return _role == CGSWaylandRoleToplevel && ![self isFloating];
}

// The window a floating window or a popup belongs to: for a popup the menu bar when the popup comes out of it, else the
// window it comes out of (the window under the popup's top left corner: a menu of a window's own menu strip), else the
// window the user works in; for a floating window that window only. nil for none. The popup is placed relative to the
// window it is attached to, and a compositor places toplevel windows by itself, so only the window that the popup
// belongs to puts the popup next to what it comes out of.
- (CGSWindowWayland *) windowToAttachTo: (BOOL) allowBar {
    CGSWindowWayland *bar = nil, *active = nil, *any = nil, *under = nil, *underActive = nil, *floating = nil;
    BOOL popup = _level > kCGMainMenuWindowLevel;
    // A modal dialog or sheet is in front of every window of the program, the floating ones too, so it belongs to
    // the front floating window when there is one (a child of the document window would be a sibling of the floating
    // windows), else to the window the user works in.
    BOOL modal = [self isModalLevel];
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindow *candidate in windows) {
        CGSWindowWayland *window = (CGSWindowWayland *) candidate;
        if (window == self || !window->_shown || window->_role == CGSWaylandRoleNone ||
            window->_role == CGSWaylandRolePopup)
            continue;
        if (window->_role == CGSWaylandRoleLayer) {
            bar = window;
        } else {
            if (popup && CGRectContainsPoint(window->_frame, _frame.origin)) {
                under = window;
                if (window->_activated)
                    underActive = window;
            }
            // The list of windows has no order of its own: the front one is found by its rank.
            if (![window isFloating]) {
                if (window->_activated)
                    active = window;
                if (any == nil || [window orderRank] > [any orderRank])
                    any = window;
            } else if (modal && ![window isModalLevel]) {
                if (floating == nil || [window orderRank] > [floating orderRank])
                    floating = window;
            }
        }
    }
    CGSWindowWayland *result;
    if (allowBar && bar != nil && (under == nil || CGRectIntersectsRect(bar->_frame, _frame)))
        result = bar;
    else if (popup && underActive != nil)
        result = underActive;
    else if (popup && under != nil)
        result = under;
    else if (floating != nil)
        result = floating;
    else
        result = (allowBar && bar != nil) ? bar : active != nil ? active : any;
    [result retain];
    [windows release];
    return [result autorelease];
}

- (CGSWaylandRole) wantedRole {
    if (!_ui && [self rawOwner] != nil)
        return CGSWaylandRoleSubsurface;
    if (_level == kCGMainMenuWindowLevel && _waylandConnection->_layerShell != NULL)
        return CGSWaylandRoleLayer;
    if (_level > kCGMainMenuWindowLevel && [self windowToAttachTo: YES] != nil)
        return CGSWaylandRolePopup;
    return CGSWaylandRoleToplevel;
}

// Called before anything is asked of the new object that the compositor answers. The objects made of it inherit the queue.
- (void) useRoleQueue: (struct wl_proxy *) object {
    if (_roleQueue != NULL)
        WL.wl_proxy_set_queue(object, _roleQueue);
}

// The main thread takes the events of the role from now on.
- (void) handOverRole {
    struct wl_proxy *const objects[] = {_xdgSurface, _toplevel, _popup, _layerSurface};
    struct wl_event_queue *queue = _roleQueue;
    _roleQueue = NULL;
    [_waylandConnection handOverObjects: objects count: 4 ofQueue: queue];
}

- (void) createToplevelRole {
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
    _xdgSurface = [_waylandConnection createObject: _waylandConnection->_wmBase
                                            opcode: WP_WM_BASE_GET_XDG_SURFACE
                                         interface: &xdg_surface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectXdgSurface
                                            object: self];
    if (_xdgSurface == NULL)
        return;
    [self useRoleQueue: _xdgSurface];
    args[0].o = NULL;
    _toplevel = [_waylandConnection createObject: _xdgSurface
                                          opcode: WP_XDG_SURFACE_GET_TOPLEVEL
                                       interface: &xdg_toplevel_interface
                                       arguments: args
                                            kind: CGSWaylandObjectToplevel
                                          object: self];
    if (_toplevel == NULL)
        return;
    _role = CGSWaylandRoleToplevel;
    if (_title != nil) {
        union wl_argument title[1] = {{.s = [_title UTF8String]}};
        WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_TITLE, NULL, 0, title);
    }
    [self applyToplevelStyle: ~0u];
    [self updatePlasmaSurface];
}

// The menu bar: a strip along the top of the output the window lies on, as wide as the output and as high as the window,
// which other windows keep clear of. The bar of a logical screen (_CGSDisplaySetLogicalSize), which is a part in the
// middle of the output, is instead along the top of that part and as wide as it, and keeps nothing clear: the
// compositor centres the program's windows on the whole output, as the screen is.
- (void) createLayerRole {
    int32_t height = MAX(1, (int32_t) ceil(_frame.size.height));
    // The output has to be named, or the compositor chooses one.
    struct wl_proxy *output = [_waylandConnection outputProxyForDisplayRect: _frame];
    union wl_argument args[5] = {{.o = NULL}, {.o = (struct wl_object *) _surface}, {.o = (struct wl_object *) output},
                                 {.u = WP_LAYER_TOP}, {.s = "menubar"}};
    _layerSurface = [_waylandConnection createObject: _waylandConnection->_layerShell
                                              opcode: WP_LAYER_SHELL_GET_LAYER_SURFACE
                                           interface: &zwlr_layer_surface_v1_interface
                                           arguments: args
                                                kind: CGSWaylandObjectLayerSurface
                                              object: self];
    if (_layerSurface == NULL)
        return;
    [self useRoleQueue: _layerSurface];
    _role = CGSWaylandRoleLayer;
    CGPoint origin = CGPointZero;
    BOOL logical = _CGSDisplayGetLogicalOrigin(CGMainDisplayID(), &origin) == kCGErrorSuccess;
    union wl_argument anchor[1] = {{.u = logical ? WP_LAYER_ANCHOR_TOP
                                                 : (WP_LAYER_ANCHOR_TOP | WP_LAYER_ANCHOR_LEFT | WP_LAYER_ANCHOR_RIGHT)}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_ANCHOR, NULL, 0, anchor);
    int32_t width = logical ? MAX(1, (int32_t) ceil(_frame.size.width)) : 0;
    union wl_argument size[2] = {{.u = (uint32_t) width}, {.u = (uint32_t) height}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_SIZE, NULL, 0, size);
    if (logical) {
        // top, right, bottom, left
        union wl_argument margin[4] = {{.i = (int32_t) origin.y}, {.i = 0}, {.i = 0}, {.i = 0}};
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_MARGIN, NULL, 0, margin);
    }
    if (!logical)
        [self setReservesSpace: YES];
    // (-1: not moved by the zones that other surfaces keep clear)
    union wl_argument zone[1] = {{.i = logical ? -1 : height}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, NULL, 0, zone);
    // The bar takes no keyboard focus (the protocol default): the menus it opens are tracked with the
    // application's own input.
}

// Takes the grab for the pop-up, which is not mapped yet: the compositor then gives it the keys and dismisses it on a
// press elsewhere. Without the serial of a press there is no grab to take.
- (BOOL) grabPopupWithSerial: (uint32_t) serial {
    if (serial == 0 || [_waylandConnection seat] == NULL)
        return NO;
    union wl_argument args[2] = {{.o = (struct wl_object *) [_waylandConnection seat]}, {.u = serial}};
    WaylandMarshal(_popup, WP_POPUP_GRAB, NULL, 0, args);
    return YES;
}

// The grabbed pop-up that no other grabbed one belongs to: xdg-shell lets only its child take a further grab.
- (CGSWindowWayland *) topGrabbedPopup {
    NSArray *windows = [_waylandConnection copyAllWindows];
    CGSWindowWayland *top = nil;
    for (CGSWindowWayland *window in windows) {
        if (window == self || window->_role != CGSWaylandRolePopup || !window->_popupGrabbed)
            continue;
        BOOL parent = NO;
        for (CGSWindowWayland *other in windows)
            parent = parent || (other != self && other->_popupGrabbed && other->_popupParent == window);
        if (!parent) {
            top = window;
            break;
        }
    }
    [windows release];
    return top;
}

- (CGError) setToplevelHoldsInputForMenu: (BOOL) holds {
    // The UI layer passes a grab serial instead (-setToplevelPopupGrabSerial:).
    if (_ui)
        return [super setToplevelHoldsInputForMenu: holds];
    // Taken when the pop-up is made, which is when the window is first shown.
    _holdsMenuInput = holds;
    return kCGSErrorSuccess;
}

// A pop-up window: placed where it asked to be, relative to the window it belongs to, which is the
// layer surface of the menu bar or an xdg surface. Only a menu that asked for it is grabbed: the application orders the
// others out itself.
- (void) createPopupRole: (CGSWindowWayland *) parent {
    union wl_argument args[4] = {{.o = NULL}};
    struct wl_proxy *positioner = [_waylandConnection createObject: _waylandConnection->_wmBase
                                                            opcode: WP_WM_BASE_CREATE_POSITIONER
                                                         interface: &xdg_positioner_interface
                                                         arguments: args
                                                              kind: CGSWaylandObjectNone
                                                            object: nil];
    if (positioner == NULL)
        return;
    args[0].i = MAX(1, (int32_t) ceil(_frame.size.width));
    args[1].i = MAX(1, (int32_t) ceil(_frame.size.height));
    WaylandMarshal(positioner, WP_POSITIONER_SET_SIZE, NULL, 0, args);
    CGRect parentFrame = parent->_frame;
    int32_t x = (int32_t) floor(_frame.origin.x - parentFrame.origin.x);
    int32_t y = (int32_t) floor(_frame.origin.y - parentFrame.origin.y);
    // The anchor has to be inside the parent's geometry; what lies beyond it is an offset.
    int32_t anchorX = MAX(0, MIN(x, (int32_t) ceil(parentFrame.size.width) - 1));
    int32_t anchorY = MAX(0, MIN(y, (int32_t) ceil(parentFrame.size.height) - 1));
    args[0].i = anchorX;
    args[1].i = anchorY;
    args[2].i = args[3].i = 1;
    WaylandMarshal(positioner, WP_POSITIONER_SET_ANCHOR_RECT, NULL, 0, args);
    args[0].i = x - anchorX;
    args[1].i = y - anchorY;
    WaylandMarshal(positioner, WP_POSITIONER_SET_OFFSET, NULL, 0, args);
    args[0].u = WP_POSITIONER_ANCHOR_TOP_LEFT;
    WaylandMarshal(positioner, WP_POSITIONER_SET_ANCHOR, NULL, 0, args);
    args[0].u = WP_POSITIONER_GRAVITY_BOTTOM_RIGHT;
    WaylandMarshal(positioner, WP_POSITIONER_SET_GRAVITY, NULL, 0, args);
    args[0].u = WP_POSITIONER_SLIDE_X | WP_POSITIONER_SLIDE_Y | WP_POSITIONER_FLIP_X | WP_POSITIONER_FLIP_Y;
    WaylandMarshal(positioner, WP_POSITIONER_SET_CONSTRAINT_ADJUSTMENT, NULL, 0, args);

    args[0].o = NULL;
    args[1].o = (struct wl_object *) _surface;
    _xdgSurface = [_waylandConnection createObject: _waylandConnection->_wmBase
                                            opcode: WP_WM_BASE_GET_XDG_SURFACE
                                         interface: &xdg_surface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectXdgSurface
                                            object: self];
    if (_xdgSurface != NULL) {
        [self useRoleQueue: _xdgSurface];
        BOOL layerParent = parent->_layerSurface != NULL;
        args[0].o = NULL;
        args[1].o = layerParent ? NULL : (struct wl_object *) parent->_xdgSurface;
        args[2].o = (struct wl_object *) positioner;
        _popup = [_waylandConnection createObject: _xdgSurface
                                           opcode: WP_XDG_SURFACE_GET_POPUP
                                        interface: &xdg_popup_interface
                                        arguments: args
                                             kind: CGSWaylandObjectPopup
                                           object: self];
        if (_popup != NULL && layerParent) {
            // A popup of a layer surface has no xdg parent; the layer surface adopts it.
            args[0].o = (struct wl_object *) _popup;
            WaylandMarshal(parent->_layerSurface, WP_LAYER_SURFACE_GET_POPUP, NULL, 0, args);
        }
        if (_popup != NULL) {
            _popupParent = [parent retain];
            _role = CGSWaylandRolePopup;
            _popupConfigured = NO;
            if (_holdsMenuInput && !_grabRefused) {
                // A submenu is opened by the press that opened its menu.
                uint32_t serial = parent->_popupGrabbed ? parent->_popupSerial : [_waylandConnection pressSerial];
                _popupGrabbed = [self grabPopupWithSerial: serial];
                _popupSerial = serial;
            }
        }
    }
    WaylandMarshal(positioner, WP_POSITIONER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                   (union wl_argument[1]) {{.o = NULL}});
}

// Makes the role of the window, once. The initial commit carries no buffer: the compositor answers
// with a configure, and the first buffer maps the window.
- (BOOL) ensureRole {
    @synchronized (self) {
        if (_role != CGSWaylandRoleNone)
            return YES;
        // The role of a window of the UI layer is made when the UI layer shows it.
        if (_ui)
            return NO;

        CGSWaylandRole wanted = [self wantedRole];
        // The role of a wl_surface is permanent for its lifetime, and a subsurface and an xdg-shell role are different
        // roles: a window shown the other way than before gets a new surface, when it can (nothing of what it holds is
        // bound to the old one), and stays what it was otherwise.
        if (_surfaceKind != 0 && (wanted == CGSWaylandRoleSubsurface) != (_surfaceKind == 2) && ![self renewRawSurface])
            wanted = _surfaceKind == 2 ? CGSWaylandRoleSubsurface : CGSWaylandRoleToplevel;
        _roleQueue = [_waylandConnection newQueueOfThread];
        switch (wanted) {
        case CGSWaylandRoleLayer:
            [self createLayerRole];
            break;
        case CGSWaylandRolePopup: {
            CGSWindowWayland *parent = _holdsMenuInput ? [self topGrabbedPopup] : nil;
            if (parent == nil)
                parent = [self windowToAttachTo: YES];
            if (parent != nil)
                [self createPopupRole: parent];
            break;
        }
        case CGSWaylandRoleSubsurface:
            [self createRawSubsurfaceRole];
            break;
        default:
            break;
        }
        if (_role == CGSWaylandRoleNone && _surfaceKind != 2)
            [self createToplevelRole];
        if (_role == CGSWaylandRoleNone) {
            [self destroyRole];
            [self handOverRole];
            return NO;
        }
        _surfaceKind = _role == CGSWaylandRoleSubsurface ? 2 : 1;
        [self listingChanged];

        [self colorManagerAvailable];

        union wl_argument none[1] = {{.o = NULL}};
        WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
        _popupMaking = YES;
        int roundtrip = [_waylandConnection roundtripOnQueue: _roleQueue];
        [self handOverRole];
        _popupMaking = NO;
        if (roundtrip < 0) {
            NSLog(@"CoreGraphics Wayland backend: the connection failed while "
                  @"creating a window (error %d)",
                  WL.wl_display_get_error(_waylandConnection->_wlDisplay));
            return NO;
        }
        if (_role == CGSWaylandRoleToplevel)
            [self updateLevelParent];
        // The compositor refused the grab while the pop-up was being made: it is made again without one.
        if (_grabRefused && _popupGrabbed) {
            [self unmapPopup];
            return [self ensureRole];
        }
        return YES;
    }
}

// A pop-up can not be shown again once dismissed: its role goes, and the surface is left without a buffer.
- (void) unmapPopup {
    [self destroyRole];
    union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
}

// Pop-ups go from the top down: those of this window go before it, whichever order they are closed in.
- (void) dismissChildPopups {
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindowWayland *window in windows) {
        if (window == self || window->_role != CGSWaylandRolePopup || window->_popupParent != self ||
            (!window->_popupGrabbed && !_popupGrabbed))
            continue;
        [window retain];
        [window unmapPopup];
        CGSToplevelEvent event = {.kind = kCGSToplevelEventDismissed, .rect = CGRectNull};
        [window postToplevelEvent: &event];
        [window release];
    }
    [windows release];
}

- (void) setReservesSpace: (BOOL) reserves {
    if (_reservesSpace == reserves)
        return;
    _reservesSpace = reserves;
    _CGSMenuBarWindowReservesSpace(reserves);
}

- (void) destroyRole {
    [self dismissChildPopups];
    _popupGrabbed = NO;
    [self setReservesSpace: NO];
    [self presentSurfaceHidden];
    destroyProxy(&_uiAppMenu, WP_APPMENU_RELEASE);
    destroyProxy(&_uiPalette, WP_DECORATION_PALETTE_RELEASE);
    destroyProxy(&_decoration, WP_TOPLEVEL_DECORATION_DESTROY);
    [self leaveSubsurfaceRole];
    destroyProxy(&_plasmaSurface, WP_PLASMA_SURFACE_DESTROY);
    _uiPositionSent = NO;
    destroyProxy(&_toplevel, WP_TOPLEVEL_DESTROY);
    destroyProxy(&_popup, WP_POPUP_DESTROY);
    if (_uiLayerPlaced)
        _waylandConnection->_placedLayerCount--;
    _uiLayerPlaced = NO;
    destroyProxy(&_layerSurface, WP_LAYER_SURFACE_DESTROY);
    [self forgetLayerPlaces];
    destroyProxy(&_xdgSurface, WP_XDG_SURFACE_DESTROY);
    _activated = NO;
    _geometrySet = NO;
    [_popupParent release];
    _popupParent = nil;
    _levelParent = nil;
    _role = CGSWaylandRoleNone;
    [self listingChanged];
}

// A floating window is a child of the window the user works in, so that the compositor keeps it in
// front of that window; any other window has no parent. The compositor drops the relation when the
// parent is unmapped, so it is made again whenever a window is shown.
- (void) updateLevelParent {
    // A toplevel window of the UI layer is related to the window the UI layer names (-setToplevelParent:).
    if (_ui || _toplevel == NULL)
        return;
    CGSWindowWayland *parent = [self isFloating] ? [self windowToAttachTo: NO] : nil;
    // A window that belongs to another and could not be attached to it is related to it (to the toplevel of its tree).
    if (_ownerID != 0) {
        CGSWindow *owner = [_waylandConnection windowForId: _ownerID];
        parent = [owner isKindOfClass: [CGSWindowWayland class]] ? [(CGSWindowWayland *) owner subsurfaceRoot] : nil;
        if (parent == self)
            parent = nil;
    }
    if (parent != nil && parent->_toplevel == NULL)
        parent = nil;
    // Two windows can be named as each other's owner. A window that is its own ancestor is a protocol error, which
    // ends the connection: the relation that stands is kept, and this window gets no parent.
    int depth = 0;
    for (CGSWindowWayland *up = parent; up != nil && depth < 16; up = up->_levelParent, depth++)
        if (up == self) {
            parent = nil;
            break;
        }
    if (parent == _levelParent)
        return;
    _levelParent = parent;
    union wl_argument args[1] = {{.o = (struct wl_object *) (parent != nil ? parent->_toplevel : NULL)}};
    WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_PARENT, NULL, 0, args);
    [_waylandConnection flush];
}

- (void) reparentModalChildren {
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindowWayland *window in windows)
        if (window != self && !window->_ui && window->_role == CGSWaylandRoleToplevel && [window isModalLevel] &&
            window->_levelParent == self) {
            window->_levelParent = nil;
            [window updateLevelParent];
        }
    [windows release];
}

// A compositor that follows the xdg-shell rule that an unmapped toplevel goes back to its initial state
// (wlroots ones, sway) has forgotten the title, the size limits and the parent when the window is
// shown again: they are said again before its next buffer maps it.
- (void) restoreToplevelState {
    _unmappedToplevel = NO;
    if (_toplevel == NULL)
        return;
    if (_title != nil) {
        union wl_argument args[1] = {{.s = [_title UTF8String]}};
        WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_TITLE, NULL, 0, args);
    }
    [self applyToplevelStyle: kCGSWindowStyleFixedSize];
    _levelParent = nil;
    [self updateLevelParent];
    [_waylandConnection flush];
}

// Compositors that stack toplevels in the order they were mapped (wlroots ones, sway) do not move a child
// that was mapped before its parent in front of it when it is given that parent. The floating windows
// that are shown when a document window is shown for the first time are therefore mapped again, after it,
// which is also what keeps them in front of a document window that is opened later. This is done only for
// windows whose pixels the backend keeps and can put on the screen again (what a program draws into
// a window), as a window that renders through a GL surface has nothing to show after it was unmapped.
static void presentWindowContents(const void *bytes, size_t rowBytes, CGSize size, void *context);

// Reads nothing of the contents of a window: for asking whether it has any.
static void noContentsAction(const void *bytes, size_t rowBytes, CGSize size, void *context) {
}

- (void) mapFloatingWindowsAgain: (NSArray *) windows {
    for (CGSWindowWayland *window in windows) {
        if (window == self || window->_role != CGSWaylandRoleToplevel || !window->_shown ||
            ![window isFloating] || window->_levelParent != self)
            continue;
        if (![window withContentsFunction: noContentsAction context: NULL])
            continue;
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        [window orderWindow: kCGSOrderIn relativeTo: nil];
    }
}

- (void) mapModalWindowsAgain: (NSArray *) windows {
    for (CGSWindowWayland *window in windows) {
        if (window == self || window->_role != CGSWaylandRoleToplevel || !window->_shown || ![window isModalLevel] ||
            window->_levelParent != self)
            continue;
        if (![window withContentsFunction: noContentsAction context: NULL])
            continue;
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        [window orderWindow: kCGSOrderIn relativeTo: nil];
    }
}

// A compositor that knows no modal windows (wlroots ones, sway) puts the window the user clicks in front of the others,
// its own children included, so a click on another window of the program hides the modal dialog, while the program takes
// no clicks but the dialog's. A modal window is in front of every other window of its program: the modal windows are
// mapped again after such a click, which puts them in front. Done after the event that reported it was handled, once for
// a click that is reported both as a button press and as an activation. KWin (the plasma shell) keeps a child window in
// front of its parent itself. A modal window of the UI layer is mapped again by that layer, which is told to.
- (void) keepModalWindowsInFront {
    CGSWindowWayland *clicked = [self subsurfaceRoot];
    if (_modalRaisePending || clicked->_role != CGSWaylandRoleToplevel || !clicked->_shown ||
        [clicked isModalLevel] || _waylandConnection->_plasmaShell != NULL)
        return;
    _modalRaisePending = YES;
    [self performSelectorOnMainThread: @selector(mapModalWindowsInFront) withObject: nil waitUntilDone: NO];
}

// While a modal window is away to be mapped again, the compositor activates another window, as for any window that is
// closed. That activation is no click: the modal windows would be mapped again for it, and so on without an end. So
// activations say nothing from then on until a modal window is activated; a button press always counts.
- (void) activatedAmongModalWindows {
    if ([self isModalLevel])
        _waylandConnection->_modalWindowsReturning = NO;
    else if (!_waylandConnection->_modalWindowsReturning)
        [self keepModalWindowsInFront];
}

- (void) mapModalWindowsInFront {
    _modalRaisePending = NO;
    NSArray *windows = [_waylandConnection copyAllWindows];
    NSMutableArray *modals = [NSMutableArray array];
    for (CGSWindow *candidate in windows) {
        CGSWindowWayland *window = (CGSWindowWayland *) candidate;
        if (window->_role == CGSWaylandRoleToplevel && window->_shown && [window isModalLevel] &&
            (window->_ui || [window withContentsFunction: noContentsAction context: NULL])) {
            // In the order they were shown in, so that the last shown one is in front again.
            NSUInteger i = [modals count];
            while (i > 0 && ((CGSWindowWayland *) [modals objectAtIndex: i - 1])->_rawShownOrder > window->_rawShownOrder)
                i--;
            [modals insertObject: window atIndex: i];
        }
    }
    [windows release];
    if ([modals count] > 0)
        _waylandConnection->_modalWindowsReturning = YES;
    for (CGSWindowWayland *window in modals) {
        if (window->_ui) {
            [window postStateEvent: kCGSToplevelEventModalCovered state: YES];
            continue;
        }
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        [window orderWindow: kCGSOrderIn relativeTo: nil];
    }
}

// Where the window asked to be, for a compositor whose plasma shell lets a client say so; the other
// compositors place a toplevel themselves. The window is also kept out of task lists when it is a
// utility window.
- (void) updatePlasmaSurface {
    if (_toplevel == NULL || _waylandConnection->_plasmaShell == NULL)
        return;
    if (_plasmaSurface == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
        _plasmaSurface = [_waylandConnection createObject: _waylandConnection->_plasmaShell
                                                   opcode: WP_PLASMA_SHELL_GET_SURFACE
                                                interface: &org_kde_plasma_surface_interface
                                                arguments: args
                                                     kind: CGSWaylandObjectNone
                                                   object: nil];
        if (_plasmaSurface == NULL)
            return;
    }
    CGPoint where = [_waylandConnection compositorPointForDisplayPoint: _frame.origin];
    union wl_argument position[2] = {{.i = (int32_t) lround(where.x)}, {.i = (int32_t) lround(where.y)}};
    WaylandMarshal(_plasmaSurface, WP_PLASMA_SURFACE_SET_POSITION, NULL, 0, position);
    union wl_argument skip[1] = {{.u = (_styleFlags & kCGSWindowStyleUtility) ? 1 : 0}};
    if (_waylandConnection->_plasmaShellVersion >= 2)
        WaylandMarshal(_plasmaSurface, WP_PLASMA_SURFACE_SET_SKIP_TASKBAR, NULL, 0, skip);
    if (_waylandConnection->_plasmaShellVersion >= 5)
        WaylandMarshal(_plasmaSurface, WP_PLASMA_SURFACE_SET_SKIP_SWITCHER, NULL, 0, skip);
}

#pragma mark Windows of the Window Manager attached to their owner

static const CGFloat kTitleStripHeight = 22;

// The window that owns this one, when it can be shown attached to it: what a window of the Window Manager belongs to is
// the Window Manager's decision (see -setOwnerWindow:), and whether the attachment is possible is the compositor's (see
// -canShowAsSubsurfaceOf:, whose conditions are the same). Menus and the windows above them are popups.
- (CGSWindowWayland *) rawOwner {
    if (_ui || _ownerID == 0 || _level >= kCGMainMenuWindowLevel || _displayOverlay)
        return nil;
    if (_waylandConnection->_subcompositor == NULL || _waylandConnection->_plasmaShell != NULL)
        return nil;
    CGSWindow *window = [_waylandConnection windowForId: _ownerID];
    if (![window isKindOfClass: [CGSWindowWayland class]])
        return nil;
    CGSWindowWayland *owner = (CGSWindowWayland *) window;
    if (owner == self || owner->_ui || !owner->_shown ||
        (owner->_role != CGSWaylandRoleToplevel && owner->_role != CGSWaylandRoleSubsurface))
        return nil;
    int depth = 0;
    for (CGSWindowWayland *up = owner; up != nil && depth < 16; up = up->_subsurfaceParent, depth++)
        if (up == self)
            return nil;
    // A window of the same owner that could not be attached to it is a toplevel related to it, which the compositor keeps in
    // front of the owner and of everything attached to it. A window shown later is in front of that one (the Window Manager
    // puts a window it shows in front): it is attached to the last shown of those windows that it lies within.
    CGSWindowWayland *front = nil;
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindowWayland *window in windows) {
        if (window != self && !window->_ui && window->_shown && window->_role == CGSWaylandRoleToplevel &&
            window->_ownerID == _ownerID && window->_level < kCGMainMenuWindowLevel &&
            (_rawBelow == nil || window->_rawShownOrder < _rawBelow->_rawShownOrder) &&
            (front == nil || window->_rawShownOrder > front->_rawShownOrder) &&
            CGRectContainsRect(window->_frame, [self rawSurfaceRect]))
            front = window;
    }
    [windows release];
    if (front != nil)
        return front;
    // What is attached to a window shows only inside it (a compositor clips the surfaces of a toplevel to its geometry): the
    // window, with its title strip, has to lie within the owner. The others stay toplevels, related to the owner.
    if (!CGRectContainsRect(owner->_frame, [self rawSurfaceRect]))
        return nil;
    return owner;
}

// The conditions of -rawOwner, for a window that need not be shown yet. A window with a GL surface keeps the role it has.
- (BOOL) canAttachToOwnerWindow: (CGSWindow *) window {
    if (![window isKindOfClass: [CGSWindowWayland class]] || window == self)
        return NO;
    CGSWindowWayland *owner = (CGSWindowWayland *) window;
    if (_ui || owner->_ui || _level >= kCGMainMenuWindowLevel || owner->_level >= kCGMainMenuWindowLevel || _displayOverlay ||
        owner->_displayOverlay)
        return NO;
    if (_waylandConnection->_subcompositor == NULL || _waylandConnection->_plasmaShell != NULL)
        return NO;
    if (_surfaceObject != nil || [_surfaces count] > 0)
        return NO;
    return CGRectContainsRect(owner->_frame, [self rawSurfaceRect]);
}

- (CGRect) rawSurfaceRect {
    if (![self rawWantsTitleStrip])
        return _frame;
    return CGRectMake(_frame.origin.x, _frame.origin.y - kTitleStripHeight, _frame.size.width,
                      _frame.size.height + kTitleStripHeight);
}

// A window attached to its owner that lies outside it now (it was moved or resized past the owner's edge, or the owner got
// smaller) cannot stay attached: the role of a surface is permanent, so the window is taken off the screen and shown again
// as a toplevel of its own, with a new surface.
- (BOOL) rawLeaveIfOutside {
    if (_ui || _role != CGSWaylandRoleSubsurface || [self rawOwner] != nil)
        return NO;
    BOOL wasShown = _shown;
    [self orderWindow: kCGSOrderOut relativeTo: nil];
    [self destroyRole];
    if (wasShown)
        [self orderWindow: kCGSOrderIn relativeTo: nil];
    return YES;
}

- (CGPoint) rawOffsetInParent {
    CGSWindowWayland *parent = _subsurfaceParent;
    return CGPointMake(floor(_frame.origin.x - parent->_frame.origin.x), floor(_frame.origin.y - parent->_frame.origin.y));
}

// The window's frame is the client's: a strip above the content with the title and a close box, unless the window
// has no frame of the window system's kind.
- (BOOL) rawWantsTitleStrip {
    return !_ui && !(_styleFlags & (kCGSWindowStyleBorderless | kCGSWindowStyleUnmanaged));
}

- (void) createRawSubsurfaceRole {
    CGSWindowWayland *parent = [self rawOwner];
    if (parent == nil)
        return;
    union wl_argument args[3] = {{.o = NULL}, {.o = (struct wl_object *) _surface},
                                 {.o = (struct wl_object *) parent->_surface}};
    _subsurface = [_waylandConnection createObject: _waylandConnection->_subcompositor
                                            opcode: WP_SUBCOMPOSITOR_GET_SUBSURFACE
                                         interface: &wl_subsurface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectNone
                                            object: nil];
    if (_subsurface == NULL)
        return;
    _subsurfaceParent = [parent retain];
    _role = CGSWaylandRoleSubsurface;
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_DESYNC, NULL, 0, (union wl_argument[1]) {{.o = NULL}});
    _subsurfaceOffset = [self rawOffsetInParent];
    union wl_argument position[2] = {{.i = (int32_t) _subsurfaceOffset.x}, {.i = (int32_t) _subsurfaceOffset.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    [self attachedToRoot];
    [self commitSubsurfaceParent];
    [self updateTitleStrip];
    [self noteSubsurfaceCreated];
}

- (void) destroyTitleStrip {
    if (_titleSubsurface != NULL)
        WaylandMarshal(_titleSubsurface, WP_SUBSURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    _titleSubsurface = NULL;
    [_waylandConnection forgetDetachedPointerSurface: _titleSurface];
    if (_titleSurface != NULL)
        WaylandMarshal(_titleSurface, WP_SURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    _titleSurface = NULL;
    _titleDrawnSize = CGSizeZero;
    [_titleDrawn release];
    _titleDrawn = nil;
}

// The strip is a subsurface of the window's own surface, above its top edge, drawn when the title or the width change.
- (void) updateTitleStrip {
    if (_role != CGSWaylandRoleSubsurface || _ui || _waylandConnection->_shm == NULL)
        return;
    if (![self rawWantsTitleStrip]) {
        [self destroyTitleStrip];
        return;
    }
    int width = (int) _frame.size.width, height = (int) kTitleStripHeight;
    if (width < 1)
        return;
    NSString *title = _title != nil ? _title : @"";
    if (_titleSurface != NULL && CGSizeEqualToSize(_titleDrawnSize, CGSizeMake(width, height)) &&
        [_titleDrawn isEqualToString: title])
        return;
    if (_titleSurface == NULL) {
        union wl_argument surfaceArgs[2] = {{.o = NULL}};
        _titleSurface = [_waylandConnection createObject: _waylandConnection->_compositor
                                                  opcode: WP_COMPOSITOR_CREATE_SURFACE
                                               interface: &wl_surface_interface
                                               arguments: surfaceArgs
                                                    kind: CGSWaylandObjectNone
                                                  object: nil];
        if (_titleSurface == NULL)
            return;
        union wl_argument args[3] = {{.o = NULL}, {.o = (struct wl_object *) _titleSurface},
                                     {.o = (struct wl_object *) _surface}};
        _titleSubsurface = [_waylandConnection createObject: _waylandConnection->_subcompositor
                                                     opcode: WP_SUBCOMPOSITOR_GET_SUBSURFACE
                                                  interface: &wl_subsurface_interface
                                                  arguments: args
                                                       kind: CGSWaylandObjectNone
                                                     object: nil];
        if (_titleSubsurface == NULL) {
            [self destroyTitleStrip];
            return;
        }
        WaylandMarshal(_titleSubsurface, WP_SUBSURFACE_SET_DESYNC, NULL, 0, (union wl_argument[1]) {{.o = NULL}});
        union wl_argument position[2] = {{.i = 0}, {.i = -(int32_t) kTitleStripHeight}};
        WaylandMarshal(_titleSubsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                 kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(space);
    if (context == NULL)
        return;
    CGContextSetRGBFillColor(context, 0.86, 0.86, 0.86, 1);
    CGContextFillRect(context, CGRectMake(0, 0, width, height));
    CGContextSetRGBFillColor(context, 0.55, 0.55, 0.55, 1);
    CGContextFillRect(context, CGRectMake(0, 0, width, 1));
    if (!(_styleFlags & kCGSWindowStyleNoClose)) {
        CGContextSetRGBFillColor(context, 0.86, 0.33, 0.30, 1);
        CGContextFillEllipseInRect(context, CGRectMake(7, 5, 12, 12));
    }
    CGContextSetRGBFillColor(context, 0.1, 0.1, 0.1, 1);
    CGContextSelectFont(context, "Helvetica", 12, kCGEncodingMacRoman);
    NSData *text = [title dataUsingEncoding: NSMacOSRomanStringEncoding allowLossyConversion: YES];
    if ([text length] > 0)
        CGContextShowTextAtPoint(context, 28, 7, (const char *) [text bytes], [text length]);
    [self presentStrip: context width: width height: height];
    CGContextRelease(context);
    _titleDrawnSize = CGSizeMake(width, height);
    [_titleDrawn release];
    _titleDrawn = [title copy];
}

// The strip's pixels go to the compositor in a buffer of their own.
- (void) presentStrip: (CGContextRef) context width: (int) width height: (int) height {
    size_t rowBytes = CGBitmapContextGetBytesPerRow(context);
    const uint8_t *bytes = CGBitmapContextGetData(context);
    int stride = width * 4;
    size_t length = (size_t) stride * (size_t) height;
    if (bytes == NULL)
        return;
    int fd = WaylandCreateAnonymousFile(length);
    if (fd < 0)
        return;
    void *data = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        close(fd);
        return;
    }
    for (int row = 0; row < height; row++)
        memcpy((uint8_t *) data + (size_t) row * stride, bytes + row * rowBytes, stride);
    munmap(data, length);
    union wl_argument poolArgs[3] = {{.o = NULL}, {.h = fd}, {.i = (int32_t) length}};
    struct wl_proxy *pool = [_waylandConnection createObject: _waylandConnection->_shm
                                                      opcode: WP_SHM_CREATE_POOL
                                                   interface: &wl_shm_pool_interface
                                                   arguments: poolArgs
                                                        kind: CGSWaylandObjectNone
                                                      object: nil];
    close(fd);
    if (pool == NULL)
        return;
    union wl_argument bufferArgs[6] = {{.o = NULL}, {.i = 0}, {.i = width}, {.i = height}, {.i = stride},
                                       {.u = WP_SHM_FORMAT_XRGB8888}};
    struct wl_proxy *buffer = [_waylandConnection createObject: pool
                                                        opcode: WP_SHM_POOL_CREATE_BUFFER
                                                     interface: &wl_buffer_interface
                                                     arguments: bufferArgs
                                                          kind: CGSWaylandObjectBuffer
                                                        object: [self retain]];
    WaylandMarshal(pool, WP_SHM_POOL_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, (union wl_argument[1]) {{.o = NULL}});
    if (buffer == NULL) {
        [self release];
        return;
    }
    union wl_argument attach[3] = {{.o = (struct wl_object *) buffer}, {.i = 0}, {.i = 0}};
    WaylandMarshal(_titleSurface, WP_SURFACE_ATTACH, NULL, 0, attach);
    union wl_argument damage[4] = {{.i = 0}, {.i = 0}, {.i = width}, {.i = height}};
    WaylandMarshal(_titleSurface, WP_SURFACE_DAMAGE, NULL, 0, damage);
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_titleSurface, WP_SURFACE_COMMIT, NULL, 0, none);
    [_waylandConnection flush];
}

- (CGFloat) titleStripHeight {
    return kTitleStripHeight;
}

- (BOOL) isTitleStripSurface: (struct wl_proxy *) surface {
    return surface != NULL && surface == _titleSurface;
}

// A window that is shown with another owner, or none, than it is attached to now. Attached to another window: moved there
// at once. The other way round changes the role, which needs a new surface: the window is taken off the screen and shown
// again by the next ordering in, which the Window Manager does after naming the owner.
- (CGError) setOwnerWindow: (CGSWindowID) owner {
    if (_ui)
        return kCGErrorNotImplemented;
    if (owner == _ownerID)
        return kCGSErrorSuccess;
    _ownerID = owner;
    if (_role == CGSWaylandRoleSubsurface || (_role == CGSWaylandRoleToplevel && owner != 0)) {
        CGSWindowWayland *wanted = [self rawOwner];
        if (_role == CGSWaylandRoleSubsurface && wanted != nil) {
            [self attachRawTo: wanted];
        } else if ((_role == CGSWaylandRoleSubsurface) != (wanted != nil)) {
            [self orderWindow: kCGSOrderOut relativeTo: nil];
        } else if (_role == CGSWaylandRoleToplevel) {
            // Not attached (it lies outside its owner): related to it instead. A compositor without KWin's shell puts a window
            // that is shown over all others, also over one that becomes its child then: that one is mapped again, over it.
            CGSWindowWayland *before = _levelParent;
            [self updateLevelParent];
            if (_shown && _levelParent != nil && _levelParent != before && _levelParent->_rawShownOrder > _rawShownOrder &&
                _waylandConnection->_plasmaShell == NULL && [self withContentsFunction: noContentsAction context: NULL]) {
                [self orderWindow: kCGSOrderOut relativeTo: nil];
                [self orderWindow: kCGSOrderIn relativeTo: nil];
            }
            [_waylandConnection flush];
        }
    }
    return kCGSErrorSuccess;
}

// The subsurface role moves to another owner: the object is made again on the same surface, which the protocol allows
// for the same role.
- (void) attachRawTo: (CGSWindowWayland *) parent {
    if (parent == _subsurfaceParent)
        return;
    destroyProxy(&_subsurface, WP_SUBSURFACE_DESTROY);
    [_subsurfaceParent release];
    _subsurfaceParent = nil;
    union wl_argument args[3] = {{.o = NULL}, {.o = (struct wl_object *) _surface},
                                 {.o = (struct wl_object *) parent->_surface}};
    _subsurface = [_waylandConnection createObject: _waylandConnection->_subcompositor
                                            opcode: WP_SUBCOMPOSITOR_GET_SUBSURFACE
                                         interface: &wl_subsurface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectNone
                                            object: nil];
    if (_subsurface == NULL) {
        _role = CGSWaylandRoleNone;
        _shown = NO;
        [self listingChanged];
        return;
    }
    _subsurfaceParent = [parent retain];
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_DESYNC, NULL, 0, (union wl_argument[1]) {{.o = NULL}});
    _subsurfaceOffset = [self rawOffsetInParent];
    union wl_argument position[2] = {{.i = (int32_t) _subsurfaceOffset.x}, {.i = (int32_t) _subsurfaceOffset.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    [self attachedToRoot];
    [self commitSubsurfaceParent];
    [_waylandConnection flush];
    [self noteSubsurfaceCreated];
}

// A new wl_surface for a window whose role changes kind. What was made for the old one goes with it. Refused (NO) for a
// window with a GL surface, whose objects are bound to the surface.
- (BOOL) renewRawSurface {
    if (_ui || _surfaceObject != nil || [_surfaces count] > 0)
        return NO;
    [self destroyRole];
    destroyProxy(&_alphaModifier, WP_ALPHA_MODIFIER_SURFACE_DESTROY);
    WaylandColorManager *color = [_waylandConnection colorManager];
    [color destroyColorSurface: _colorSurface];
    [color destroyRepresentationSurface: _representationSurface];
    _colorSurface = NULL;
    _representationSurface = NULL;
    [self presentTeardown];
    [[_waylandConnection renderManager] destroySurface: _surface];
    [_waylandConnection forgetDetachedPointerSurface: _surface];
    if (_surface != NULL)
        WaylandMarshal(_surface, WP_SURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    union wl_argument args[2] = {{.o = NULL}};
    _surface = [_waylandConnection createObject: _waylandConnection->_compositor
                                         opcode: WP_COMPOSITOR_CREATE_SURFACE
                                      interface: &wl_surface_interface
                                      arguments: args
                                           kind: CGSWaylandObjectNone
                                         object: nil];
    if (_surface == NULL)
        return NO;
    [[_waylandConnection renderManager] observeSurface: _surface];
    _surfaceKind = 0;
    _unmappedToplevel = NO;
    if (_uiAlphaSet)
        [self applyUIAlpha];
    [_waylandConnection flush];
    return YES;
}

- (void) titleStripButtonPressed: (BOOL) pressed atPoint: (CGPoint) point {
    if (_role != CGSWaylandRoleSubsurface)
        return;
    if (!pressed) {
        [self endSubsurfaceDrag];
        return;
    }
    if (!(_styleFlags & kCGSWindowStyleNoClose) && CGRectContainsPoint(CGRectMake(7, 5, 12, 12), point)) {
        _CGSPostWindowEvent(kCGSWindowEventCloseRequested, self.windowId, CGRectNull);
        return;
    }
    // The grab is in the owner's surface, where nothing moves with the window.
    _subsurfaceDragging = YES;
    _subsurfaceGrab = CGPointMake(point.x + _subsurfaceOffset.x, point.y + _subsurfaceOffset.y - kTitleStripHeight);
    _subsurfaceGrabOffset = _subsurfaceOffset;
    [_waylandConnection setSubsurfaceDragWindow: self];
}

#pragma mark - Windows attached to their owner

// QUIRK-free by design: this follows what the compositor advertises, never the application. A compositor that gives
// clients no way to place a toplevel leaves exact placement to what a client can say relative to one of its own
// surfaces, and the windows macOS defines as belonging to another window (child windows, sheets, drawers, floating
// panels) are shown that way. KDE's plasma shell places any window, so there they stay toplevels.
- (CGRect) uiSurfaceRect {
    if (!_uiHasDecorationLayout || _role == CGSWaylandRoleNone)
        return _uiFrame;
    return CGRectMake(_uiFrame.origin.x - _uiContentOffset.x,
                      CGRectGetMaxY(_uiFrame) + _uiContentOffset.y - _uiDecorationLayout.size.height,
                      _uiDecorationLayout.size.width, _uiDecorationLayout.size.height);
}

- (BOOL) canShowAsSubsurfaceOf: (CGSWindow *) owner surfaceRect: (CGRect) surfaceRect {
    if (!_ui || ![owner isKindOfClass: [CGSWindowWayland class]] || owner == self)
        return NO;
    CGSWindowWayland *parent = (CGSWindowWayland *) owner;
    if (!parent->_shown || (parent->_role != CGSWaylandRoleToplevel && parent->_role != CGSWaylandRoleSubsurface))
        return NO;
    if (_waylandConnection->_subcompositor == NULL || _waylandConnection->_plasmaShell != NULL)
        return NO;
    // A window must not be attached to a window that is attached to it.
    int depth = 0;
    for (CGSWindowWayland *up = parent; up != nil && depth < 16; up = up->_subsurfaceParent, depth++)
        if (up == self)
            return NO;
    // What is attached to a window shows only inside it (a compositor clips the surfaces of a toplevel to its geometry).
    return CGRectContainsRect([parent uiSurfaceRect], surfaceRect);
}

- (CGSWindowWayland *) subsurfaceParent {
    return _role == CGSWaylandRoleSubsurface ? _subsurfaceParent : nil;
}

// Where the window's surface (its content and the frame the client draws around it) is in its owner's surface: the
// frames are in the UI layer's space, y up, and the surfaces start at the top left corner of their frames.
- (CGPoint) subsurfaceOffsetInParent {
    CGSWindowWayland *parent = _subsurfaceParent;
    CGPoint parentOffset = parent->_uiContentOffset;
    CGFloat x = (_uiFrame.origin.x - _uiContentOffset.x) - (parent->_uiFrame.origin.x - parentOffset.x);
    CGFloat y = (CGRectGetMaxY(parent->_uiFrame) + parentOffset.y) - (CGRectGetMaxY(_uiFrame) + _uiContentOffset.y);
    return CGPointMake(floor(x), floor(y));
}

- (void) createUISubsurfaceRole {
    CGSWindowWayland *parent = (CGSWindowWayland *) _uiHints.transientFor;
    union wl_argument args[3] = {{.o = NULL}, {.o = (struct wl_object *) _surface},
                                 {.o = (struct wl_object *) parent->_surface}};
    _subsurface = [_waylandConnection createObject: _waylandConnection->_subcompositor
                                            opcode: WP_SUBCOMPOSITOR_GET_SUBSURFACE
                                         interface: &wl_subsurface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectNone
                                            object: nil];
    if (_subsurface == NULL)
        return;
    _subsurfaceParent = [parent retain];
    _role = CGSWaylandRoleSubsurface;
    // Its contents do not wait for the owner's commits; only its place does.
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_DESYNC, NULL, 0, (union wl_argument[1]) {{.o = NULL}});
    _subsurfaceOffset = [self subsurfaceOffsetInParent];
    union wl_argument position[2] = {{.i = (int32_t) _subsurfaceOffset.x}, {.i = (int32_t) _subsurfaceOffset.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    [self attachedToRoot];
    [self commitSubsurfaceParent];
    [self noteSubsurfaceCreated];
}

// The owner's commit is what applies a subsurface's position and stacking.
- (void) commitSubsurfaceParent {
    if (_subsurfaceParent == nil || _subsurfaceParent->_surface == NULL)
        return;
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_subsurfaceParent->_surface, WP_SURFACE_COMMIT, NULL, 0, none);
}

// A window attached to its owner that no longer lies inside it (it was moved or resized past its edge, or the owner got smaller)
// cannot stay attached: the compositor would not show what is outside, and the role of a surface is permanent. It loses the role,
// and the UI layer shows it again, now as a toplevel of its own.
- (BOOL) leaveSubsurfaceIfOutside {
    if (_role != CGSWaylandRoleSubsurface || _subsurfaceParent == nil)
        return NO;
    if (CGRectContainsRect([_subsurfaceParent uiSurfaceRect], [self uiSurfaceRect]))
        return NO;
    _shown = NO;
    _uiConfigured = NO;
    [_waylandConnection surfaceUnmapped: _surface];
    [self destroyRole];
    union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
    [self postStateEvent: kCGSToplevelEventParentLost state: NO];
    return YES;
}

- (void) updateSubsurfacePosition {
    if (_role != CGSWaylandRoleSubsurface || _subsurface == NULL)
        return;
    if ([self leaveSubsurfaceIfOutside])
        return;
    CGPoint offset = [self subsurfaceOffsetInParent];
    if (CGPointEqualToPoint(offset, _subsurfaceOffset))
        return;
    _subsurfaceOffset = offset;
    union wl_argument position[2] = {{.i = (int32_t) offset.x}, {.i = (int32_t) offset.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    [self commitSubsurfaceParent];
    [_waylandConnection flush];
    [_waylandConnection pointerTargetsChanged];
}

// The windows attached to this one follow a change of where its surface starts.
- (void) updateSubsurfaceChildren {
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindowWayland *window in windows)
        if ([window isKindOfClass: [CGSWindowWayland class]] && window->_role == CGSWaylandRoleSubsurface &&
            window->_subsurfaceParent == self)
            [window updateSubsurfacePosition];
    [windows release];
}

// The window's role as a subsurface ends (the window is hidden, or its owner went): the keys go back to the root of the
// tree it was in and the subsurface is destroyed, which unmaps the window.
- (void) leaveSubsurfaceRole {
    if (_keySubsurface != nil) {
        CGSWindowWayland *key = _keySubsurface;
        _keySubsurface = nil;
        [key setSubsurfaceActivated: NO];
    }
    if (_role != CGSWaylandRoleSubsurface && _subsurface == NULL)
        return;
    CGSWindowWayland *root = _subsurfaceParent;
    while (root != nil && root->_role == CGSWaylandRoleSubsurface)
        root = root->_subsurfaceParent;
    // The compositor may leave the pointer on the surface of a window that goes: the pointer is then where it was in
    // the tree.
    if (root != nil) {
        CGPoint offset = [self offsetInSubsurfaceRoot];
        [_waylandConnection pointerSurface: _surface detachedFrom: root->_surface offset: offset];
        if (_titleSurface != NULL)
            [_waylandConnection pointerSurface: _titleSurface detachedFrom: root->_surface
                                        offset: CGPointMake(offset.x, offset.y - kTitleStripHeight)];
    }
    BOOL hadKeys = root != nil && root->_keySubsurface == self;
    if (hadKeys)
        root->_keySubsurface = nil;
    if (_subsurfaceDragging)
        [self endSubsurfaceDrag];
    [self destroyTitleStrip];
    destroyProxy(&_subsurface, WP_SUBSURFACE_DESTROY);
    [_subsurfaceParent release];
    _subsurfaceParent = nil;
    [_waylandConnection pointerTargetsChanged];
    if (hadKeys)
        [root restoreRootActivation];
}

// The restack of this window next to a sibling, for what a subsurface can say: above or below the window it is attached
// to, or next to another window attached to the same one. The other cases are the process' own order only.
- (void) placeSubsurfaceNextTo: (CGSWindowWayland *) sibling above: (BOOL) above {
    if (_role != CGSWaylandRoleSubsurface || _subsurface == NULL || sibling == nil || sibling->_surface == NULL)
        return;
    BOOL related = sibling == _subsurfaceParent ||
                   (sibling->_role == CGSWaylandRoleSubsurface && sibling->_subsurfaceParent == _subsurfaceParent);
    if (!related)
        return;
    [self noteSubsurfaceOrderNextTo: sibling above: above];
    union wl_argument args[1] = {{.o = (struct wl_object *) sibling->_surface}};
    WaylandMarshal(_subsurface, above ? WP_SUBSURFACE_PLACE_ABOVE : WP_SUBSURFACE_PLACE_BELOW, NULL, 0, args);
    [self commitSubsurfaceParent];
    [_waylandConnection flush];
    [_waylandConnection pointerTargetsChanged];
}

#pragma mark Hit testing of the surface tree

// A compositor gives the pointer to another surface only when the pointer moves. A window attached to its owner that is
// shown, moved or restacked under a pointer that stays still is not told, and the press goes to the surface that had the
// pointer before. The process knows its own tree of surfaces, so it finds the surface under the pointer itself.

// The windows attached to this one, the front one first. Those with a positive order are above this window.
- (NSArray *) subsurfaceChildrenFrontFirst {
    NSArray *windows = [_waylandConnection copyAllWindows];
    NSMutableArray *children = [NSMutableArray array];
    for (CGSWindowWayland *window in windows)
        if ([window isKindOfClass: [CGSWindowWayland class]] && window->_role == CGSWaylandRoleSubsurface &&
            window->_subsurfaceParent == self) {
            NSUInteger index = 0;
            while (index < [children count] &&
                   ((CGSWindowWayland *) [children objectAtIndex: index])->_subsurfaceOrder > window->_subsurfaceOrder)
                index++;
            [children insertObject: window atIndex: index];
        }
    [windows release];
    return children;
}

// A new subsurface is put above its parent and all of the parent's other subsurfaces.
- (void) noteSubsurfaceCreated {
    double top = 0;
    for (CGSWindowWayland *sibling in [_subsurfaceParent subsurfaceChildrenFrontFirst])
        if (sibling != self && sibling->_subsurfaceOrder > top)
            top = sibling->_subsurfaceOrder;
    _subsurfaceOrder = top + 1;
    [_waylandConnection pointerTargetsChanged];
}

- (void) noteSubsurfaceOrderNextTo: (CGSWindowWayland *) sibling above: (BOOL) above {
    // Next to the parent: below all that is above it, or above all that is below it.
    double mark = sibling == _subsurfaceParent ? 0 : sibling->_subsurfaceOrder;
    double next = above ? mark + 2 : mark - 2;
    for (CGSWindowWayland *other in [_subsurfaceParent subsurfaceChildrenFrontFirst]) {
        double order = other->_subsurfaceOrder;
        if (other != self && (above ? order > mark && order < next : order < mark && order > next))
            next = order;
    }
    _subsurfaceOrder = (mark + next) / 2;
}

// Where this window's surface is in the surface of the toplevel at the root of its tree.
- (CGPoint) offsetInSubsurfaceRoot {
    CGPoint offset = CGPointZero;
    int depth = 0;
    for (CGSWindowWayland *window = self;
         window->_role == CGSWaylandRoleSubsurface && window->_subsurfaceParent != nil && depth < 16;
         window = window->_subsurfaceParent, depth++) {
        offset.x += window->_subsurfaceOffset.x;
        offset.y += window->_subsurfaceOffset.y;
    }
    return offset;
}

- (BOOL) hasContentsOnSurface {
    return _uiCommittedSize.width >= 1 || _surfaceObject != nil;
}

- (BOOL) takesPointerAtPoint: (CGPoint) point {
    if (!_shown || (_ui && !_uiConfigured) || [self ignoresMouse])
        return NO;
    // A surface with no content is not shown, so it takes no input.
    if (_ui && ![self hasContentsOnSurface])
        return NO;
    CGSize size = _ui ? [self uiSurfaceRect].size : _frame.size;
    return point.x >= 0 && point.y >= 0 && point.x < size.width && point.y < size.height &&
           [self inputRegionContainsPoint: point];
}

// The surface of this window's tree at the point of this window's surface, and the point in that surface; NULL when the
// point is on none of them.
- (struct wl_proxy *) surfaceAtPoint: (CGPoint) point localPoint: (CGPoint *) local depth: (int) depth {
    if (depth > 16)
        return NULL;
    NSArray *children = [self subsurfaceChildrenFrontFirst];
    for (int above = 1; above >= 0; above--) {
        for (CGSWindowWayland *child in children) {
            if (!child->_shown || (child->_subsurfaceOrder > 0) != (above != 0))
                continue;
            CGPoint inChild = CGPointMake(point.x - child->_subsurfaceOffset.x, point.y - child->_subsurfaceOffset.y);
            struct wl_proxy *found = [child surfaceAtPoint: inChild localPoint: local depth: depth + 1];
            if (found != NULL)
                return found;
        }
        if (above == 0)
            break;
        // The title strip lies above the window's top edge (see -updateTitleStrip).
        if (_titleSurface != NULL && _shown && point.x >= 0 && point.x < _frame.size.width &&
            point.y >= -kTitleStripHeight && point.y < 0) {
            *local = CGPointMake(point.x, point.y + kTitleStripHeight);
            return _titleSurface;
        }
        if ([self takesPointerAtPoint: point]) {
            *local = point;
            return _surface;
        }
    }
    return NULL;
}

// Unless the client says otherwise, the geometry of a toplevel is the bounding box of its surface and the surfaces attached
// to it. A window attached to it that lies beside it (or above, with its title strip) would be taken by the compositor for a
// part of it, and so would a subsurface of its content that reaches past the window (a Metal layer whose view is larger
// than the content area, which is clipped on other platforms): the compositor would size and place the toplevel for the
// whole and answer every change of the box with a configure. A toplevel says that its geometry is its own surface.
- (void) updateWindowGeometryForSize: (CGSize) size {
    if (_xdgSurface == NULL || _role != CGSWaylandRoleToplevel || !(size.width >= 1) || !(size.height >= 1))
        return;
    if (_geometrySet && CGSizeEqualToSize(size, _geometrySize))
        return;
    union wl_argument geometry[4] = {{.i = 0}, {.i = 0}, {.i = (int32_t) ceil(size.width)}, {.i = (int32_t) ceil(size.height)}};
    WaylandMarshal(_xdgSurface, WP_XDG_SURFACE_SET_WINDOW_GEOMETRY, NULL, 0, geometry);
    _geometrySet = YES;
    _geometrySize = size;
}

// What the root of the tree the window is attached to shows of itself: the geometry is told when a window is attached.
- (void) attachedToRoot {
    CGSWindowWayland *root = [self subsurfaceRoot];
    if (root != self)
        [_waylandConnection pointerSurface: _surface attachedTo: root->_surface offset: [self offsetInSubsurfaceRoot]];
    if (root == self || root->_role != CGSWaylandRoleToplevel)
        return;
    CGSize size = root->_ui ? (root->_uiCommittedSize.width >= 1 ? root->_uiCommittedSize : root->_uiFrame.size)
                            : root->_frame.size;
    [root updateWindowGeometryForSize: size];
}

#pragma mark Keys and activation of windows attached to their owner

- (CGSWindowWayland *) subsurfaceRoot {
    CGSWindowWayland *root = self;
    int depth = 0;
    while (root->_role == CGSWaylandRoleSubsurface && root->_subsurfaceParent != nil && depth++ < 16)
        root = root->_subsurfaceParent;
    return root;
}

// What a configure of the window system for a window with no configure sequence of its own says.
- (void) postSubsurfaceConfigureActivated: (BOOL) activated {
    CGSToplevelEvent event = {.kind = kCGSToplevelEventConfigured, .rect = CGRectNull};
    memset(&_uiPending, 0, sizeof(_uiPending));
    _uiPending.activated = activated;
    _uiPending.popupX = (int32_t) _subsurfaceOffset.x;
    _uiPending.popupY = (int32_t) _subsurfaceOffset.y;
    event.configure = _uiPending;
    event.configure.decorationReported = true;
    event.configure.clientDecorated = true;
    _uiConfigureUnapplied = YES;
    [self postToplevelEvent: &event];
    [self applyConfiguredState];
}

- (void) setSubsurfaceActivated: (BOOL) activated {
    if (_role != CGSWaylandRoleSubsurface || activated == _uiActivated)
        return;
    [self postSubsurfaceConfigureActivated: activated];
}

// The root toplevel is reported with the compositor's activation again, after the window that had the keys let go of them.
- (void) restoreRootActivation {
    if (_role != CGSWaylandRoleToplevel)
        return;
    CGSToplevelEvent event = {.kind = kCGSToplevelEventConfigured, .rect = CGRectNull};
    _uiPending = _lastConfigure;
    _uiPending.activated = _rootActivated;
    event.configure = _uiPending;
    event.configure.answersDecorationRequest = false;
    _uiConfigureUnapplied = YES;
    [self postToplevelEvent: &event];
    [self applyConfiguredState];
}

- (void) takeKeyboardAsSubsurfaceWindow: (BOOL) subsurface {
    CGSWindowWayland *root = [self subsurfaceRoot];
    if (root->_role != CGSWaylandRoleToplevel)
        return;
    CGSWindowWayland *previous = root->_keySubsurface;
    if (subsurface && _role == CGSWaylandRoleSubsurface) {
        if (previous == self)
            return;
        root->_keySubsurface = self;
        if (previous != nil)
            [previous setSubsurfaceActivated: NO];
        else if (root->_rootActivated)
            [root deactivateRootForSubsurface];
        [self setSubsurfaceActivated: root->_rootActivated];
    } else if (previous != nil) {
        root->_keySubsurface = nil;
        [previous setSubsurfaceActivated: NO];
        [root restoreRootActivation];
    }
}

// The root stays the compositor's active window, but the window attached to it has the keys.
- (void) deactivateRootForSubsurface {
    CGSToplevelEvent event = {.kind = kCGSToplevelEventConfigured, .rect = CGRectNull};
    _uiPending = _lastConfigure;
    _uiPending.activated = false;
    event.configure = _uiPending;
    event.configure.answersDecorationRequest = false;
    _uiConfigureUnapplied = YES;
    [self postToplevelEvent: &event];
    [self applyConfiguredState];
}

- (struct wl_proxy *) keyboardTargetSurfaceForFocus: (struct wl_proxy *) focus {
    CGSWindowWayland *key = _keySubsurface;
    if (key != nil && key->_shown && key->_role == CGSWaylandRoleSubsurface && key->_surface != NULL)
        return key->_surface;
    return focus;
}

#pragma mark Moving a window attached to its owner

// The press on the frame the client draws: the close button acts and the rest of the title bar takes hold of the window.
// The edges do not resize it (the size is the application's). Every press and release on the frame is the frame's.
- (BOOL) handleSubsurfaceDecorationButton: (uint32_t) button pressed: (BOOL) pressed atPoint: (CGPoint) point {
    if (button != WP_BTN_LEFT)
        return YES;
    if (!pressed) {
        [self endSubsurfaceDrag];
        return YES;
    }
    // A press on the frame of a window makes it the one that has the keys.
    [self takeKeyboardAsSubsurfaceWindow: YES];
    const CGSToplevelDecorationLayout *layout = &_uiDecorationLayout;
    CGFloat border = layout->border;
    BOOL edge = point.y < border || point.y >= layout->size.height - border || point.x < border ||
                point.x >= layout->size.width - border;
    if (!edge && !CGRectIsNull(layout->closeButton) && CGRectContainsPoint(layout->closeButton, point)) {
        CGSToplevelEvent event = {.kind = kCGSToplevelEventCloseRequested, .rect = CGRectNull};
        [self postToplevelEvent: &event];
    } else if (!edge && (CGRectIsNull(layout->miniaturizeButton) || !CGRectContainsPoint(layout->miniaturizeButton, point)) &&
               (CGRectIsNull(layout->zoomButton) || !CGRectContainsPoint(layout->zoomButton, point))) {
        _subsurfaceDragging = YES;
        _subsurfaceGrab = CGPointMake(point.x + _subsurfaceOffset.x, point.y + _subsurfaceOffset.y);
        _subsurfaceGrabOffset = _subsurfaceOffset;
        [_waylandConnection setSubsurfaceDragWindow: self];
    }
    return YES;
}

- (BOOL) continueSubsurfaceDragToPoint: (CGPoint) point onSurface: (struct wl_proxy *) surface {
    if (!_subsurfaceDragging || _role != CGSWaylandRoleSubsurface)
        return NO;
    // The pointer's place in the owner's surface does not depend on where this window is. The title strip of a window
    // of the Window Manager lies above the window's surface.
    CGPoint inParent = CGPointMake(point.x + _subsurfaceOffset.x, point.y + _subsurfaceOffset.y);
    if ([self isTitleStripSurface: surface])
        inParent.y -= kTitleStripHeight;
    CGPoint offset = CGPointMake(floor(_subsurfaceGrabOffset.x + inParent.x - _subsurfaceGrab.x),
                                 floor(_subsurfaceGrabOffset.y + inParent.y - _subsurfaceGrab.y));
    if (CGPointEqualToPoint(offset, _subsurfaceOffset))
        return YES;
    // The frame follows, in the UI layer's space (y up) or the Window Manager's (y down), and the owner of the frame is told:
    // the UI layer through a configure, the Window Manager through the bounds event.
    CGFloat dx = offset.x - _subsurfaceOffset.x, dy = offset.y - _subsurfaceOffset.y;
    if (_ui) {
        _uiFrame.origin.x += dx;
        _uiFrame.origin.y -= dy;
        if ([self leaveSubsurfaceIfOutside]) {
            [self endSubsurfaceDrag];
            return YES;
        }
    } else {
        _frame.origin.x += dx;
        _frame.origin.y += dy;
        if ([self rawLeaveIfOutside]) {
            [self endSubsurfaceDrag];
            return YES;
        }
    }
    _subsurfaceOffset = offset;
    [self listingChanged];
    union wl_argument position[2] = {{.i = (int32_t) offset.x}, {.i = (int32_t) offset.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    [self commitSubsurfaceParent];
    if (!_ui) {
        _CGSPostWindowEvent(kCGSWindowEventBounds, self.windowId, _frame);
        [self updateRawSubsurfaceChildren];
        [_waylandConnection flush];
        return YES;
    }
    CGSToplevelEvent event = {.kind = kCGSToplevelEventConfigured, .rect = CGRectNull};
    _uiPending.popupX = (int32_t) offset.x;
    _uiPending.popupY = (int32_t) offset.y;
    event.configure = _uiPending;
    event.configure.decorationReported = true;
    event.configure.clientDecorated = true;
    event.configure.placementChanged = true;
    [self postToplevelEvent: &event];
    [_waylandConnection flush];
    return YES;
}

- (void) endSubsurfaceDrag {
    if (!_subsurfaceDragging)
        return;
    _subsurfaceDragging = NO;
    [_waylandConnection setSubsurfaceDragWindow: nil];
}

// The plasma surface of a toplevel of the UI layer, for a compositor with KDE's plasma shell: where the window
// asked to be (the compositor places a window only when it is told, and the UI layer's frame is the one place that
// says) and whether the task lists leave it out. The window's frame is in the UI layer's space (y up); the
// compositor takes the frame's top-left corner in its own layout, and for a window whose frame the client draws
// that corner is the one of the decoration around the content. A window that is fullscreen or maximized is the
// compositor's to place. Other compositors have no such protocol, and nothing is sent.
- (void) updateUIPlasmaSurface {
    if (!_ui || _role != CGSWaylandRoleToplevel || _toplevel == NULL || _waylandConnection->_plasmaShell == NULL)
        return;
    if (_plasmaSurface == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
        _plasmaSurface = [_waylandConnection createObject: _waylandConnection->_plasmaShell
                                                   opcode: WP_PLASMA_SHELL_GET_SURFACE
                                                interface: &org_kde_plasma_surface_interface
                                                arguments: args
                                                     kind: CGSWaylandObjectNone
                                                   object: nil];
        if (_plasmaSurface == NULL)
            return;
    }
    if (!_uiFullscreen && !_uiPending.maximized && !CGRectIsNull(_uiFrame)) {
        // Only a move by the application is sent: the compositor does not report where the user put the window, so
        // whatever is sent puts it back. A resize that keeps the top edge or the bottom edge is not a move (the
        // latter is also how the menu bar inside a window comes and goes).
        BOOL moved = !_uiPositionSent || !CGPointEqualToPoint(_uiContentOffset, _uiPositionOffset) ||
                     CGRectGetMinX(_uiFrame) != CGRectGetMinX(_uiPositionFrame) ||
                     (CGRectGetMinY(_uiFrame) != CGRectGetMinY(_uiPositionFrame) &&
                      CGRectGetMaxY(_uiFrame) != CGRectGetMaxY(_uiPositionFrame));
        _uiPositionFrame = _uiFrame;
        _uiPositionOffset = _uiContentOffset;
        if (moved) {
            CGFloat mainHeight = CGDisplayBounds(CGMainDisplayID()).size.height;
            CGPoint topLeft = CGPointMake(_uiFrame.origin.x - _uiContentOffset.x,
                                          mainHeight - CGRectGetMaxY(_uiFrame) - _uiContentOffset.y);
            CGPoint where = [_waylandConnection compositorPointForDisplayPoint: topLeft];
            union wl_argument position[2] = {{.i = (int32_t) lround(where.x)}, {.i = (int32_t) lround(where.y)}};
            WaylandMarshal(_plasmaSurface, WP_PLASMA_SURFACE_SET_POSITION, NULL, 0, position);
            _uiPositionSent = YES;
        }
    }
    union wl_argument skip[1] = {{.u = _uiSkipsTaskbar ? 1 : 0}};
    if (_waylandConnection->_plasmaShellVersion >= 2)
        WaylandMarshal(_plasmaSurface, WP_PLASMA_SURFACE_SET_SKIP_TASKBAR, NULL, 0, skip);
    if (_waylandConnection->_plasmaShellVersion >= 5)
        WaylandMarshal(_plasmaSurface, WP_PLASMA_SURFACE_SET_SKIP_SWITCHER, NULL, 0, skip);
}

- (void) setToplevelSkipsTaskbar: (BOOL) skip {
    if (_uiSkipsTaskbar == skip)
        return;
    _uiSkipsTaskbar = skip;
    [self updateUIPlasmaSurface];
    [_waylandConnection flush];
}

// The toplevel's state that follows the style bits in `mask`.
- (void) applyToplevelStyle: (uint32_t) mask {
    if (_toplevel == NULL)
        return;

    if ((mask & kCGSWindowStyleFixedSize)) {
        union wl_argument size[2] = {{.i = 0}, {.i = 0}};
        if (_styleFlags & kCGSWindowStyleFixedSize) {
            size[0].i = (int32_t) _frame.size.width;
            size[1].i = (int32_t) _frame.size.height;
        }
        WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_MIN_SIZE, NULL, 0, size);
        WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_MAX_SIZE, NULL, 0, size);
    }

    if ((mask & (kCGSWindowStyleBorderless | kCGSWindowStyleUnmanaged)) && _waylandConnection->_decorationManager != NULL) {
        // A window with a frame has the compositor draw it; one without says so, as compositors differ
        // on what a window that says nothing gets.
        if (_decoration == NULL) {
            union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _toplevel}};
            _decoration = [_waylandConnection createObject: _waylandConnection->_decorationManager
                                                    opcode: WP_DECORATION_MANAGER_GET_TOPLEVEL_DECORATION
                                                 interface: &zxdg_toplevel_decoration_v1_interface
                                                 arguments: args
                                                      kind: CGSWaylandObjectNone
                                                    object: nil];
        }
        if (_decoration != NULL) {
            BOOL framed = !(_styleFlags & (kCGSWindowStyleBorderless | kCGSWindowStyleUnmanaged));
            union wl_argument mode[1] = {{.u = framed ? WP_TOPLEVEL_DECORATION_MODE_SERVER_SIDE
                                                      : WP_TOPLEVEL_DECORATION_MODE_CLIENT_SIDE}};
            WaylandMarshal(_decoration, WP_TOPLEVEL_DECORATION_SET_MODE, NULL, 0, mode);
        }
    }
}

- (void) surfaceDestroyed: (CGSSurfaceWayland *) surface {
    if (_surfaceObject == surface)
        _surfaceObject = nil;
}

#pragma mark - Events

// Acknowledges a configure of the xdg surface or the layer surface, now or, while the window is being
// unmapped, when that is over.
- (void) acknowledgeConfigure: (uint32_t) serial {
    if (_unmapping) {
        _pendingConfigureSerial = serial;
        _hasPendingConfigure = YES;
        return;
    }
    union wl_argument ack[1] = {{.u = serial}};
    if (_layerSurface != NULL)
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_ACK_CONFIGURE, NULL, 0, ack);
    else if (_xdgSurface != NULL)
        WaylandMarshal(_xdgSurface, WP_XDG_SURFACE_ACK_CONFIGURE, NULL, 0, ack);
    [_waylandConnection flush];
}

- (void) handleEvent: (uint32_t) opcode
                kind: (CGSWaylandObjectKind) kind
           arguments: (union wl_argument *) args
{
    if (_ui) {
        [self handleToplevelEvent: opcode kind: kind arguments: args];
        return;
    }
    // Another thread may be ordering the window out.
    @synchronized (self) {
        [self handleRawEvent: opcode kind: kind arguments: args];
    }
}

- (void) handleRawEvent: (uint32_t) opcode
                   kind: (CGSWaylandObjectKind) kind
              arguments: (union wl_argument *) args
{
    if (kind == CGSWaylandObjectXdgSurface) {
        if (opcode == WP_XDG_SURFACE_EV_CONFIGURE) {
            [self acknowledgeConfigure: args[0].u];
            // The state takes effect with the next commit of the surface. An overlay draws to a subsurface and may
            // never commit its own surface again: KWin kept it an ordinary window below the menu bar's place.
            if (_displayOverlay && !_unmapping) {
                WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, NULL);
                [_waylandConnection flush];
            }
        }
        return;
    }

    if (kind == CGSWaylandObjectLayerSurface) {
        if (opcode == WP_LAYER_SURFACE_EV_CONFIGURE) {
            [self acknowledgeConfigure: args[0].u];
            // A zero extent leaves the size to the client, so the requested one stands.
            CGSize size = CGSizeMake(args[1].u != 0 ? args[1].u : _frame.size.width,
                                     args[2].u != 0 ? args[2].u : _frame.size.height);
            if (!CGSizeEqualToSize(size, _frame.size)) {
                _frame.size = size;
                [self listingChanged];
                [_surfaceObject windowResizedTo: size];
                [self resizeContentsTo: size];
                _CGSPostWindowEvent(kCGSWindowEventBounds, self.windowId, _frame);
            }
        }
        return;
    }

    if (kind == CGSWaylandObjectPopup) {
        if (opcode == WP_POPUP_EV_CONFIGURE) {
            _popupConfigured = YES;
            // The compositor may have moved the menu to fit it on the screen: the program is told where it is.
            if (_popupGrabbed && _popupParent != nil) {
                CGPoint origin = CGPointMake(_popupParent->_frame.origin.x + args[0].i,
                                             _popupParent->_frame.origin.y + args[1].i);
                if (!CGPointEqualToPoint(origin, _frame.origin)) {
                    _frame.origin = origin;
                    [self listingChanged];
                }
            }
        } else if (opcode == WP_POPUP_EV_DONE && _popupGrabbed) {
            if (_popupMaking || !_popupConfigured) {
                // Never seen: not a dismissal by the user, but a grab the compositor would not give.
                _grabRefused = YES;
                if (!_popupMaking) {
                    [self unmapPopup];
                    [self ensureRole];
                }
            } else {
                CGSToplevelEvent event = {.kind = kCGSToplevelEventDismissed, .rect = CGRectNull};
                [self postToplevelEvent: &event];
            }
        }
        // Otherwise the application's own ordering out follows.
        return;
    }

    if (kind != CGSWaylandObjectToplevel)
        return;

    if (opcode == WP_TOPLEVEL_EV_CONFIGURE) {
        // A zero extent means "pick your own size", so the requested one stands. A window of a fixed size has told the
        // compositor that its minimum and maximum size are the size it has (xdg_toplevel.set_min_size, set_max_size), so a
        // configure for another size is one the compositor sent before it saw a size change of the window (a window that
        // was made with one size and then resized): the size the window has stands.
        if (args[0].i > 0 && args[1].i > 0 && !(_styleFlags & kCGSWindowStyleFixedSize)) {
            CGSize size = CGSizeMake(args[0].i, args[1].i);
            if (!CGSizeEqualToSize(size, _frame.size)) {
                _frame.size = size;
                [self listingChanged];
                [_surfaceObject windowResizedTo: size];
                [self resizeContentsTo: size];
                _CGSPostWindowEvent(kCGSWindowEventBounds, self.windowId, _frame);
            }
        }

        BOOL activated = NO;
        struct wl_array *states = args[2].a;
        for (size_t i = 0; states != NULL && i < states->size / sizeof(uint32_t); i++) {
            if (WaylandArrayWord(states, i) == WP_TOPLEVEL_STATE_ACTIVATED)
                activated = YES;
        }
        if (activated != _activated) {
            _activated = activated;
            if (activated)
                [self bumpOrder];
            if (activated)
                [self activatedAmongModalWindows];
            _CGSPostWindowEvent(activated ? kCGSWindowEventActivated : kCGSWindowEventDeactivated,
                                self.windowId, CGRectNull);
        }
    } else if (opcode == WP_TOPLEVEL_EV_CLOSE) {
        _CGSPostWindowEvent(kCGSWindowEventCloseRequested, self.windowId, CGRectNull);
    }
}


#pragma mark - Toplevel windows of the UI layer

- (instancetype) initToplevelWithAttributes: (const CGSToplevelAttributes *) attributes
                                 connection: (CGSConnection *) connection
                                   windowID: (CGSWindowID) windowID
{
    self = [self initWithRegion: NULL connection: connection windowID: windowID];
    if (self == nil)
        return nil;
    _ui = YES;
    pthread_mutexattr_t recursive;
    pthread_mutexattr_init(&recursive);
    pthread_mutexattr_settype(&recursive, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&_uiFrameLock, &recursive);
    pthread_mutexattr_destroy(&recursive);
    _uiFrame = attributes->frame;
    [self listingChanged];
    return self;
}

- (struct wl_proxy *) xdgSurfaceProxy { return _xdgSurface; }
- (struct wl_proxy *) toplevelProxy { return _toplevel; }
- (struct wl_proxy *) popupProxy { return _popup; }
- (struct wl_proxy *) layerSurfaceProxy { return _layerSurface; }
- (void) setToplevelPopupGrabSerial: (uint32_t) serial { _uiPopupGrabSerial = serial; }
- (void) setToplevelContentOffset: (CGPoint) offset {
    BOOL changed = !CGPointEqualToPoint(offset, _uiContentOffset);
    _uiContentOffset = offset;
    if (changed && _role == CGSWaylandRoleToplevel) {
        [self updateUIPlasmaSurface];
        [_waylandConnection flush];
    }
    // What is attached to a window is at an offset from its surface, which this changes, and so is the window's own
    // place when it is attached to another one.
    if (changed) {
        [self updateSubsurfacePosition];
        [self updateSubsurfaceChildren];
    }
}
- (void) noteToplevelFrame: (CGRect) frame {
    _uiFrame = frame;
    [self listingChanged];
}
- (CGRect) toplevelFrame { return _ui ? _uiFrame : CGRectNull; }

- (CGError) setToplevelHints: (const CGSToplevelHints *) hints {
    if (!_ui || hints == NULL)
        return kCGErrorNotImplemented;
    _uiHints = *hints;
    // Committed with the surface's next contents.
    if (_uiLayerKeyboardOffered && _role == CGSWaylandRoleLayer && _uiHints.kind == kCGSToplevelKindPlaced)
        [self sendPlacedLayerKeyboard];
    return kCGSErrorSuccess;
}

- (CGError) reserveToplevelDockStrip {
    // The strip of a window shown as a layer surface is reserved with the surface.
    return _ui ? kCGSErrorSuccess : kCGErrorNotImplemented;
}

// The window's frame, whose origin is the one the UI layer asked for: it matters to a popup, which is placed relative to
// its parent, and to a window of the kind kCGSToplevelKindPlaced.
- (CGError) setToplevelFrame: (CGRect) frame {
    if (!_ui)
        return kCGErrorNotImplemented;
    BOOL moved = !CGPointEqualToPoint(frame.origin, _uiFrame.origin);
    BOOL sized = !CGSizeEqualToSize(frame.size, _uiFrame.size);
    _uiFrame = frame;
    [self listingChanged];
    if (_role == CGSWaylandRoleSubsurface && (moved || sized) && !_subsurfaceDragging) {
        [self updateSubsurfacePosition];
    } else if (_role == CGSWaylandRoleToplevel && (moved || sized) && _plasmaSurface != NULL) {
        [self updateUIPlasmaSurface];
        [_waylandConnection flush];
    } else if (_role == CGSWaylandRolePopup && (moved || sized) && WL.wl_proxy_get_version(_popup) >= 3) {
        struct wl_proxy *positioner = [self newUIPopupPositioner];
        union wl_argument args[2] = {{.o = (struct wl_object *) positioner}, {.u = ++_uiRepositionToken}};
        WaylandMarshal(_popup, WP_POPUP_REPOSITION, NULL, 0, args);
        WaylandMarshal(positioner, WP_POSITIONER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
        [_waylandConnection flush];
    } else if (_role == CGSWaylandRoleLayer && _uiHints.kind == kCGSToplevelKindPlaced) {
        // Also without a change: the displays the frame is measured from may have changed.
        [self movePlacedLayerSurface: sized];
    } else if (_role == CGSWaylandRoleLayer && sized) {
        [self updateUILayerSize];
    }
    // The windows attached to this one are still inside it, or lose the attachment.
    if (sized && (_role == CGSWaylandRoleToplevel || _role == CGSWaylandRoleSubsurface))
        [self updateSubsurfaceChildren];
    return kCGSErrorSuccess;
}

// The size limits as the window's geometry in the surface, in points (the UI layer adds what its own frame needs). A
// layer surface has its height from its frame instead.
- (CGError) setToplevelMinimumSize: (CGSize) minimum maximumSize: (CGSize) maximum {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiMinimumSize = minimum;
    _uiMaximumSize = maximum;
    _uiLimitsSet = YES;
    [self applyUIToplevelLimits];
    return kCGSErrorSuccess;
}

- (void) applyUIToplevelLimits {
    if (_toplevel == NULL || !_uiLimitsSet)
        return;
    union wl_argument min[2] = {{.i = (int32_t) _uiMinimumSize.width}, {.i = (int32_t) _uiMinimumSize.height}};
    union wl_argument max[2] = {{.i = (int32_t) _uiMaximumSize.width}, {.i = (int32_t) _uiMaximumSize.height}};
    // Double buffered: the compositor sees them with the surface's next commit.
    WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_MIN_SIZE, NULL, 0, min);
    WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_MAX_SIZE, NULL, 0, max);
}

// alpha-modifier-v1 multiplies the surface's per-pixel alpha. The protocol's factor is 0 for fully transparent and
// UINT32_MAX for fully opaque. Without the protocol the opacity is not applied (the compositor composites the window as
// it is); the UI layer decides what to do with a window that must be invisible (see -toplevelWindowSystemComposites).
- (CGError) setToplevelAlpha: (CGFloat) alpha {
    _uiAlpha = alpha > 0 ? (alpha < 1 ? alpha : 1) : 0;
    [self applyUIAlpha];
    [self listingChanged];
    return kCGSErrorSuccess;
}

- (CGFloat) listedAlpha {
    return _uiAlphaSet ? _uiAlpha : 1;
}

- (void) alphaModifierAvailable {
    if (_uiAlphaSet)
        [self applyUIAlpha];
}

- (void) setSurfaceCommitObserver: (id<CGSWaylandSurfaceCommitObserver>) observer {
    _surfaceCommitObserver = observer;
}

// While another thread is between the attach and the commit of a frame, its commit applies what is pending here, and
// one of ours would be a protocol error with explicit sync (no acquire point yet). Never waited for: the thread that
// presents may itself wait for something of the caller.
- (BOOL) commitPendingState {
    if (pthread_mutex_trylock(&_uiFrameLock) != 0)
        return NO;
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
    pthread_mutex_unlock(&_uiFrameLock);
    return YES;
}

- (void) commitUISurface {
    if (_surface == NULL)
        return;
    id token = [_surfaceCommitObserver willCommitParentSurface];
    const BOOL onMainThread = [NSThread isMainThread];
    if (_uiMouseWhereDrawn && onMainThread)
        [self updateInputRegion];
    // The commit of the other thread may be out already: ask for another one.
    if (![self commitPendingState] && _uiMouseWhereDrawn)
        [self frameOfOtherThreadCommitted];
    [_surfaceCommitObserver didCommitParentSurface: token];
    if (_uiMouseWhereDrawn && !onMainThread)
        [self frameOfOtherThreadCommitted];
    if (_uiLayerPlaced && !CGPointEqualToPoint(_uiLayerOrigin, _uiLayerCommittedOrigin))
        [self layerPlaceCommitted];
}

// Guards the places that wait for their sync, of every window.
static pthread_mutex_t sLayerPlaceLock = PTHREAD_MUTEX_INITIALIZER;

// The compositor measures the pointer in the surface from where the surface is for it then. It answers in order: the events
// before the answer to this sync were measured from the place before.
- (void) layerPlaceCommitted {
    union wl_argument args[1] = {{.o = NULL}};
    // Also made by a thread that draws, while the main thread dispatches the answers: this one is not read before the
    // proxy has its dispatcher and is in the list.
    struct wl_event_queue *held = [_waylandConnection holdEventReading];
    pthread_mutex_lock(&sLayerPlaceLock);
    struct wl_proxy *sync = [_waylandConnection createObject: (struct wl_proxy *) _waylandConnection->_wlDisplay
                                                      opcode: WP_DISPLAY_SYNC
                                                   interface: &wl_callback_interface
                                                   arguments: args
                                                        kind: CGSWaylandObjectLayerPlaceSync
                                                      object: self];
    _uiLayerCommittedOrigin = _uiLayerOrigin;
    _uiLayerPlaces = realloc(_uiLayerPlaces, (_uiLayerPlaceCount + 1) * sizeof(*_uiLayerPlaces));
    _uiLayerPlaces[_uiLayerPlaceCount++] = (struct CGSLayerPlace) {sync, _uiLayerOrigin};
    pthread_mutex_unlock(&sLayerPlaceLock);
    [_waylandConnection letEventsBeRead: held];
}

- (void) layerPlaceTaken: (struct wl_proxy *) sync {
    WL.wl_proxy_destroy(sync);
    pthread_mutex_lock(&sLayerPlaceLock);
    _uiLayerTakenOrigin = _uiLayerPlaces[0].origin;
    memmove(_uiLayerPlaces, _uiLayerPlaces + 1, --_uiLayerPlaceCount * sizeof(*_uiLayerPlaces));
    pthread_mutex_unlock(&sLayerPlaceLock);
}

- (void) forgetLayerPlaces {
    pthread_mutex_lock(&sLayerPlaceLock);
    for (unsigned i = 0; i < _uiLayerPlaceCount; i++)
        WL.wl_proxy_destroy(_uiLayerPlaces[i].sync);
    free(_uiLayerPlaces);
    _uiLayerPlaces = NULL;
    _uiLayerPlaceCount = 0;
    pthread_mutex_unlock(&sLayerPlaceLock);
}

- (BOOL) getPlacedLayerOrigin: (CGPoint *) origin {
    if (!_uiLayerPlaced)
        return NO;
    *origin = _uiLayerTakenOrigin;
    return YES;
}

- (void) applyUIAlpha {
    _uiAlphaSet = YES;
    if (_surface == NULL || _waylandConnection->_alphaModifierManager == NULL)
        return;
    if (_alphaModifier == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
        _alphaModifier = [_waylandConnection createObject: _waylandConnection->_alphaModifierManager
                                                   opcode: WP_ALPHA_MODIFIER_GET_SURFACE
                                                interface: &wp_alpha_modifier_surface_v1_interface
                                                arguments: args
                                                     kind: CGSWaylandObjectNone
                                                   object: nil];
        if (_alphaModifier == NULL)
            return;
    }
    union wl_argument value[1] = {{.u = (uint32_t) ((double) _uiAlpha * (double) UINT32_MAX)}};
    WaylandMarshal(_alphaModifier, WP_ALPHA_MODIFIER_SURFACE_SET_MULTIPLIER, NULL, 0, value);
    // The multiplier is double-buffered: a surface that shows content takes it with its next commit.
    if (_ui ? _uiConfigured : _shown) {
        [self commitUISurface];
        [_waylandConnection flush];
    }
}

- (CGError) setToplevelDecorated: (BOOL) decorated {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiDecorationRequest = decorated ? 1 : 2;
    [self applyUIDecoration];
    return kCGSErrorSuccess;
}

#pragma mark - Application menu

// The compositor is told the address of the menu while the window is a toplevel and has a manager for it; the object is
// released when either is gone.
- (void) applyApplicationMenu {
    if (_toplevel == NULL || _waylandConnection->_appMenuManager == NULL || _uiMenuService == nil || _uiMenuPath == nil) {
        destroyProxy(&_uiAppMenu, WP_APPMENU_RELEASE);
        return;
    }
    if (_uiAppMenu == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
        _uiAppMenu = [_waylandConnection createObject: _waylandConnection->_appMenuManager
                                               opcode: WP_APPMENU_MANAGER_CREATE
                                            interface: &org_kde_kwin_appmenu_interface
                                            arguments: args
                                                 kind: CGSWaylandObjectNone
                                               object: nil];
        if (_uiAppMenu == NULL)
            return;
    }
    // Both are ASCII: a unique bus name and an object path.
    union wl_argument address[2] = {{.s = [_uiMenuService UTF8String]}, {.s = [_uiMenuPath UTF8String]}};
    WaylandMarshal(_uiAppMenu, WP_APPMENU_SET_ADDRESS, NULL, 0, address);
    [_waylandConnection flush];
}

- (CGError) setToplevelApplicationMenuServiceName: (NSString *) service objectPath: (NSString *) path {
    if (!_ui)
        return kCGErrorNotImplemented;
    [_uiMenuService release];
    [_uiMenuPath release];
    _uiMenuService = [service copy];
    _uiMenuPath = [path copy];
    [self applyApplicationMenu];
    return kCGSErrorSuccess;
}

// The palette is the path of a colour scheme. Releasing the object gives the window the compositor's default again.
- (void) applyDarkFrame {
    const char *scheme = _uiDarkFrame ? [[CGSWindow hostDarkColorScheme] UTF8String] : NULL;
    if (_toplevel == NULL || _waylandConnection->_paletteManager == NULL || scheme == NULL) {
        if (_uiPalette != NULL) {
            destroyProxy(&_uiPalette, WP_DECORATION_PALETTE_RELEASE);
            [_waylandConnection flush];
        }
        return;
    }
    if (_uiPalette != NULL)
        return;
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
    _uiPalette = [_waylandConnection createObject: _waylandConnection->_paletteManager
                                           opcode: WP_DECORATION_PALETTE_MANAGER_CREATE
                                        interface: &org_kde_kwin_server_decoration_palette_interface
                                        arguments: args
                                             kind: CGSWaylandObjectNone
                                           object: nil];
    if (_uiPalette == NULL)
        return;
    union wl_argument palette[1] = {{.s = scheme}};
    WaylandMarshal(_uiPalette, WP_DECORATION_PALETTE_SET_PALETTE, NULL, 0, palette);
    [_waylandConnection flush];
}

- (CGError) setToplevelDarkFrame: (BOOL) dark {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiDarkFrame = dark;
    [self applyDarkFrame];
    return kCGSErrorSuccess;
}

- (void) unsetToplevelDecoration {
    _uiDecorationRequest = 3;
    [self applyUIDecoration];
}

// A window with no title bar leaves the frame to the compositor's choice; one that shows no title bar of its own declares
// that it draws its frame itself (compositors differ on the default for a window that says nothing); a standard title
// bar is the compositor's unless the UI layer prefers to draw it.
- (void) updateUIDecorationRequest {
    switch (_uiTitlebarKind) {
    case kCGSToplevelTitlebarNone: _uiDecorationRequest = 3; break;
    case kCGSToplevelTitlebarHidden: _uiDecorationRequest = 2; break;
    case kCGSToplevelTitlebarStandard: _uiDecorationRequest = _uiPrefersClientDecoration ? 2 : 1; break;
    }
    [self applyUIDecoration];
}

- (BOOL) toplevelAwaitsDecorationAnswer {
    if (_decoration == NULL || _uiDecorationRequest == 0 || _uiDecorationRequest == 3)
        return NO;
    // The request is for the client side when it is 2; the answer is the mode of the last decoration configure.
    return !_uiDecorationReported || (_uiDecorationRequest == 2) != _uiClientDecorated;
}

- (CGError) setToplevelTitlebarKind: (CGSToplevelTitlebarKind) kind {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiTitlebarKind = kind;
    [self updateUIDecorationRequest];
    return kCGSErrorSuccess;
}

- (CGSToplevelTitlebarKind) toplevelTitlebarKind {
    return _uiTitlebarKind;
}

- (CGError) setToplevelPrefersClientDecoration: (BOOL) prefers {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiPrefersClientDecoration = prefers;
    [self updateUIDecorationRequest];
    return kCGSErrorSuccess;
}

#pragma mark - Client-side frame

- (CGError) setToplevelClientDecorationLayout: (const CGSToplevelDecorationLayout *) layout {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiHasDecorationLayout = layout != NULL;
    if (layout != NULL)
        _uiDecorationLayout = *layout;
    return kCGSErrorSuccess;
}

- (BOOL) toplevelClientDecorationContainsPoint: (CGPoint) point {
    if (!_uiHasDecorationLayout)
        return NO;
    const CGSToplevelDecorationLayout *layout = &_uiDecorationLayout;
    CGFloat left = layout->border, top = layout->border + layout->titleHeight;
    return point.x < left || point.y < top || point.x >= layout->size.width - layout->border ||
           point.y >= layout->size.height - layout->border;
}

// The press on the frame: an edge resizes (a window that cannot be resized ignores it), a button acts, the rest of the
// title bar moves the window. Every button of the frame is the frame's, the press and the release.
- (BOOL) handleToplevelDecorationButton: (uint32_t) button pressed: (BOOL) pressed serial: (uint32_t) serial atPoint: (CGPoint) point {
    if (![self toplevelClientDecorationContainsPoint: point])
        return NO;
    if (_role == CGSWaylandRoleSubsurface)
        return [self handleSubsurfaceDecorationButton: button pressed: pressed atPoint: point];
    struct wl_proxy *seat = [_waylandConnection seat];
    if (!pressed || button != WP_BTN_LEFT || _toplevel == NULL || seat == NULL)
        return YES;
    const CGSToplevelDecorationLayout *layout = &_uiDecorationLayout;
    CGFloat border = layout->border;
    uint32_t edge = 0;
    if (point.y < border) edge |= 1;
    if (point.y >= layout->size.height - border) edge |= 2;
    if (point.x < border) edge |= 4;
    if (point.x >= layout->size.width - border) edge |= 8;
    union wl_argument args[3] = {{.o = (struct wl_object *) seat}, {.u = serial}, {.u = edge}};
    if (edge != 0) {
        if (layout->resizable) {
            WaylandMarshal(_toplevel, WP_TOPLEVEL_RESIZE, NULL, 0, args);
            [_waylandConnection pointerGrabGivenToCompositor];
        }
    } else if (!CGRectIsNull(layout->closeButton) && CGRectContainsPoint(layout->closeButton, point)) {
        CGSToplevelEvent event = {.kind = kCGSToplevelEventCloseRequested, .rect = CGRectNull};
        [self postToplevelEvent: &event];
    } else if (!CGRectIsNull(layout->miniaturizeButton) && CGRectContainsPoint(layout->miniaturizeButton, point)) {
        [self miniaturizeToplevel];
    } else if (!CGRectIsNull(layout->zoomButton) && CGRectContainsPoint(layout->zoomButton, point)) {
        union wl_argument none[1] = {{.o = NULL}};
        WaylandMarshal(_toplevel, _uiPending.maximized ? WP_TOPLEVEL_UNSET_MAXIMIZED : WP_TOPLEVEL_SET_MAXIMIZED, NULL, 0,
                       none);
    } else {
        WaylandMarshal(_toplevel, WP_TOPLEVEL_MOVE, NULL, 0, args);
        [_waylandConnection pointerGrabGivenToCompositor];
    }
    [_waylandConnection flush];
    return YES;
}

// xdg_toplevel.move for the left button press that is being held on the window, with the serial of that press.
- (CGError) beginToplevelMoveByWindowSystem {
    struct wl_proxy *seat = [_waylandConnection seat];
    uint32_t serial = _toplevel != NULL && seat != NULL ? [_waylandConnection heldLeftPressSerialForSurface: _surface] : 0;
    if (serial == 0)
        return kCGErrorFailure;
    union wl_argument args[2] = {{.o = (struct wl_object *) seat}, {.u = serial}};
    WaylandMarshal(_toplevel, WP_TOPLEVEL_MOVE, NULL, 0, args);
    [_waylandConnection pointerGrabGivenToCompositor];
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

// Tells the compositor which side draws the frame. Compositors differ on the default for a window that says nothing, so a
// window whose frame is its own says so.
- (void) applyUIDecoration {
    if (_toplevel == NULL || _waylandConnection->_decorationManager == NULL || _uiDecorationRequest == 0)
        return;
    if (_uiDecorationRequest == 3) {
        if (_decoration != NULL) {
            union wl_argument none[1] = {{.o = NULL}};
            WaylandMarshal(_decoration, WP_TOPLEVEL_DECORATION_UNSET_MODE, NULL, 0, none);
        }
        return;
    }
    if (_decoration == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _toplevel}};
        _decoration = [_waylandConnection createObject: _waylandConnection->_decorationManager
                                                opcode: WP_DECORATION_MANAGER_GET_TOPLEVEL_DECORATION
                                             interface: &zxdg_toplevel_decoration_v1_interface
                                             arguments: args
                                                  kind: CGSWaylandObjectDecoration
                                                object: self];
        if (_decoration == NULL)
            return;
    }
    union wl_argument mode[1] = {{.u = _uiDecorationRequest == 1 ? WP_TOPLEVEL_DECORATION_MODE_SERVER_SIDE
                                                                 : WP_TOPLEVEL_DECORATION_MODE_CLIENT_SIDE}};
    WaylandMarshal(_decoration, WP_TOPLEVEL_DECORATION_SET_MODE, NULL, 0, mode);
}

// An empty input region lets pointer input reach the surfaces below; no region restores the default.
- (CGError) setToplevelIgnoresMouseEvents: (BOOL) ignores {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiIgnoresMouse = ignores;
    [self listingChanged];
    [self setInputRegion: nil]; // the next commit gives it one again if the window has one
    struct wl_proxy *region = NULL;
    if (ignores) {
        union wl_argument regionArgs[1] = {{.o = NULL}};
        region = [_waylandConnection createObject: _waylandConnection->_compositor
                                           opcode: WP_COMPOSITOR_CREATE_REGION
                                        interface: &wl_region_interface
                                        arguments: regionArgs
                                             kind: CGSWaylandObjectNone
                                           object: nil];
    }
    union wl_argument inputArgs[1] = {{.o = (struct wl_object *) region}};
    WaylandMarshal(_surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, inputArgs);
    if (region != NULL)
        WaylandMarshal(region, WP_REGION_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    return kCGSErrorSuccess;
}

// A new native window with the surface's role gone: the wl_surface keeps its role for its lifetime, so a window that is
// shown with another role needs a new one. Whatever the UI layer made of the old surface (subsurfaces, extensions) is
// destroyed before this is called. The role has to be hidden.
- (CGError) recreateToplevelWithAttributes: (const CGSToplevelAttributes *) attributes {
    if (!_ui || attributes == NULL)
        return kCGErrorNotImplemented;
    if (_role != CGSWaylandRoleNone)
        return kCGErrorFailure;
    destroyProxy(&_alphaModifier, WP_ALPHA_MODIFIER_SURFACE_DESTROY);
    [self presentTeardown];
    [_waylandConnection forgetDetachedPointerSurface: _surface];
    if (_surface != NULL)
        WaylandMarshal(_surface, WP_SURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    union wl_argument args[2] = {{.o = NULL}};
    _surface = [_waylandConnection createObject: _waylandConnection->_compositor
                                         opcode: WP_COMPOSITOR_CREATE_SURFACE
                                      interface: &wl_surface_interface
                                      arguments: args
                                           kind: CGSWaylandObjectNone
                                         object: nil];
    if (_surface == NULL)
        return kCGErrorFailure;
    _uiFrame = attributes->frame;
    _uiIgnoresMouse = NO;
    [self forgetDrawnMask];
    [self listingChanged];
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

- (CGSWaylandRole) wantedUIRole {
    if ((_uiHints.kind == kCGSToplevelKindDock || _uiHints.kind == kCGSToplevelKindDesktop) &&
        _waylandConnection->_layerShell != NULL)
        return CGSWaylandRoleLayer;
    // Before version 4 a layer surface has the keyboard focus never or all the time, whatever the user clicks.
    if (_uiHints.kind == kCGSToplevelKindPlaced && _waylandConnection->_layerShell != NULL &&
        WL.wl_proxy_get_version(_waylandConnection->_layerShell) >= 4)
        return CGSWaylandRoleLayer;
    BOOL popupKind = _uiHints.kind == kCGSToplevelKindDropdownMenu || _uiHints.kind == kCGSToplevelKindPopupMenu ||
                     _uiHints.kind == kCGSToplevelKindTooltip;
    CGSWindowWayland *parent = (CGSWindowWayland *) _uiHints.transientFor;
    if (!popupKind && _uiHints.owned && [self canShowAsSubsurfaceOf: parent surfaceRect: _uiHints.ownedRect])
        return CGSWaylandRoleSubsurface;
    if (popupKind && parent != nil && (parent->_xdgSurface != NULL || parent->_layerSurface != NULL))
        return CGSWaylandRolePopup;
    return CGSWaylandRoleToplevel;
}

// The bar is anchored to the top, left and right edges, as tall as the window is, and keeps that strip free of other
// windows (the exclusive zone).
- (void) updateUILayerSize {
    if (_uiHints.kind == kCGSToplevelKindDesktop)
        return;   // anchored to all four edges, the compositor gives it the size of the output
    [self setReservesSpace: YES];
    int32_t height = MAX(1, (int32_t) ceil(_uiFrame.size.height));
    union wl_argument size[2] = {{.u = 0}, {.u = (uint32_t) height}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_SIZE, NULL, 0, size);
    union wl_argument zone[1] = {{.i = height}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, NULL, 0, zone);
}

// The frame in the display space (y down).
- (CGRect) uiDisplayFrame {
    CGFloat mainHeight = CGDisplayBounds(CGMainDisplayID()).size.height;
    return CGRectMake(_uiFrame.origin.x, mainHeight - CGRectGetMaxY(_uiFrame), _uiFrame.size.width, _uiFrame.size.height);
}

// A placed surface hangs on the top left corner of its output, with the distance to the frame as the margins (they may be
// negative, and larger than the output). Double buffered, as the size is.
- (void) placeLayerSurfaceInDisplay: (CGRect) display {
    CGRect frame = [self uiDisplayFrame];
    _uiLayerX = (int32_t) floor(frame.origin.x - display.origin.x);
    _uiLayerY = (int32_t) floor(frame.origin.y - display.origin.y);
    _uiLayerOrigin = CGPointMake(display.origin.x + _uiLayerX, display.origin.y + _uiLayerY);
    // top, right, bottom, left
    union wl_argument margin[4] = {{.i = _uiLayerY}, {.i = 0}, {.i = 0}, {.i = _uiLayerX}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_MARGIN, NULL, 0, margin);
    union wl_argument size[2] = {{.u = (uint32_t) MAX(1, ceil(frame.size.width))},
                                 {.u = (uint32_t) MAX(1, ceil(frame.size.height))}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_SIZE, NULL, 0, size);
}

- (BOOL) placedLayerSurfaceLeftOutput {
    CGRect display;
    return _uiLayerOutput != NULL &&
           [_waylandConnection outputProxyForPlacingRect: [self uiDisplayFrame] displayBounds: &display] != _uiLayerOutput;
}

- (void) movePlacedLayerSurface: (BOOL) sized {
    CGRect display;
    struct wl_proxy *output = [_waylandConnection outputProxyForPlacingRect: [self uiDisplayFrame] displayBounds: &display];
    if (output != _uiLayerOutput) {
        // A layer surface stays on the output it was made for, and compositors may show it nowhere else. Until the UI layer
        // shows it anew it is placed from there.
        CGSToplevelEvent event = {.kind = kCGSToplevelEventDisplayLeft, .rect = CGRectNull};
        [self postToplevelEvent: &event];
        display.origin = CGPointMake(_uiLayerOrigin.x - _uiLayerX, _uiLayerOrigin.y - _uiLayerY);
    }
    int32_t x = _uiLayerX, y = _uiLayerY;
    [self placeLayerSurfaceInDisplay: display];
    // A new size is committed with the contents of that size.
    if (!sized && (x != _uiLayerX || y != _uiLayerY)) {
        [self commitUISurface];
        [_waylandConnection flush];
    }
}

- (void) sendPlacedLayerKeyboard {
    union wl_argument mode[1] = {{.u = _uiHints.acceptsKeyboardInput ? WP_LAYER_KEYBOARD_ON_DEMAND : WP_LAYER_KEYBOARD_NONE}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY, NULL, 0, mode);
}

// A placed window that takes keyboard input has the keyboard when the user gives it to it, by a click: "on demand" (of
// protocol version 4, which the role needs). It is asked for only once the pointer is there: a compositor may give
// a surface that is mapped with it the focus at once, and showing the window is not to take the keyboard.
- (void) pointerEnteredSurfaceTree {
    if (_uiLayerKeyboardOffered || _role != CGSWaylandRoleLayer || _uiHints.kind != kCGSToplevelKindPlaced ||
        !_uiHints.acceptsKeyboardInput)
        return;
    _uiLayerKeyboardOffered = YES;
    [self sendPlacedLayerKeyboard];
    [self commitUISurface];
    [_waylandConnection flush];
}

// A window at its frame: over all other windows, moved by no other surface's exclusive zone (-1), and without the keyboard
// focus until the user gives it (see -pointerEnteredSurfaceTree).
- (void) createPlacedLayerRole {
    CGRect display;
    _uiLayerOutput = [_waylandConnection outputProxyForPlacingRect: [self uiDisplayFrame] displayBounds: &display];
    union wl_argument args[5] = {{.o = NULL}, {.o = (struct wl_object *) _surface}, {.o = (struct wl_object *) _uiLayerOutput},
                                 {.u = _uiHints.aboveFullscreen ? WP_LAYER_OVERLAY : WP_LAYER_TOP}, {.s = "window"}};
    _layerSurface = [_waylandConnection createObject: _waylandConnection->_layerShell
                                              opcode: WP_LAYER_SHELL_GET_LAYER_SURFACE
                                           interface: &zwlr_layer_surface_v1_interface
                                           arguments: args
                                                kind: CGSWaylandObjectLayerSurface
                                              object: self];
    if (_layerSurface == NULL)
        return;
    _role = CGSWaylandRoleLayer;
    _uiLayerKeyboardOffered = NO;
    union wl_argument anchor[1] = {{.u = WP_LAYER_ANCHOR_TOP | WP_LAYER_ANCHOR_LEFT}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_ANCHOR, NULL, 0, anchor);
    union wl_argument zone[1] = {{.i = -1}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, NULL, 0, zone);
    [self placeLayerSurfaceInDisplay: display];
    // It is nowhere else before.
    _uiLayerCommittedOrigin = _uiLayerTakenOrigin = _uiLayerOrigin;
    _uiLayerPlaced = YES;
    _waylandConnection->_placedLayerCount++;
}

- (void) createUILayerRole {
    if (_uiHints.kind == kCGSToplevelKindPlaced) {
        [self createPlacedLayerRole];
        return;
    }
    // The desktop background: the bottom layer, over all of the output and not moved by the exclusive zones of other
    // surfaces (-1); the bar is anchored to the top edge. Both name the output the frame lies on, or the
    // compositor would choose one.
    BOOL desktop = _uiHints.kind == kCGSToplevelKindDesktop;
    struct wl_proxy *output = [_waylandConnection outputProxyForDisplayRect: [self uiDisplayFrame]];
    union wl_argument args[5] = {{.o = NULL}, {.o = (struct wl_object *) _surface}, {.o = (struct wl_object *) output},
                                 {.u = desktop ? WP_LAYER_BACKGROUND : WP_LAYER_TOP}, {.s = desktop ? "desktop" : "menubar"}};
    _layerSurface = [_waylandConnection createObject: _waylandConnection->_layerShell
                                              opcode: WP_LAYER_SHELL_GET_LAYER_SURFACE
                                           interface: &zwlr_layer_surface_v1_interface
                                           arguments: args
                                                kind: CGSWaylandObjectLayerSurface
                                              object: self];
    if (_layerSurface == NULL)
        return;
    _role = CGSWaylandRoleLayer;
    union wl_argument anchor[1] = {{.u = desktop ? (WP_LAYER_ANCHOR_TOP | WP_LAYER_ANCHOR_BOTTOM | WP_LAYER_ANCHOR_LEFT | WP_LAYER_ANCHOR_RIGHT)
                                                 : (WP_LAYER_ANCHOR_TOP | WP_LAYER_ANCHOR_LEFT | WP_LAYER_ANCHOR_RIGHT)}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_ANCHOR, NULL, 0, anchor);
    if (desktop) {
        union wl_argument size[2] = {{.u = 0}, {.u = 0}};
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_SIZE, NULL, 0, size);
        union wl_argument zone[1] = {{.i = -1}};
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, NULL, 0, zone);
    } else {
        [self updateUILayerSize];
    }
    // The bar never takes the keyboard focus (the protocol default): a compositor that gives an on-demand surface the focus
    // when the pointer is over it would take it from the application's window, which then looks like the application losing
    // the focus, so the bar would hide, and show again once the focus came back, in a loop. The menus the bar opens grab
    // the keyboard themselves.
}

// The positioner of the pop-up: where the window's frame is relative to its parent's content. The frames are in the space
// of -setToplevelFrame: (y up), the pop-up's position in the parent's surface (y down); the parent's own frame, when it
// has one, starts at its content offset.
- (struct wl_proxy *) newUIPopupPositioner {
    CGSWindowWayland *parent = _popupParent;
    union wl_argument args[4] = {{.o = NULL}};
    struct wl_proxy *positioner = [_waylandConnection createObject: _waylandConnection->_wmBase
                                                            opcode: WP_WM_BASE_CREATE_POSITIONER
                                                         interface: &xdg_positioner_interface
                                                         arguments: args
                                                              kind: CGSWaylandObjectNone
                                                            object: nil];
    args[0].i = MAX(1, (int32_t) ceil(_uiFrame.size.width));
    args[1].i = MAX(1, (int32_t) ceil(_uiFrame.size.height));
    WaylandMarshal(positioner, WP_POSITIONER_SET_SIZE, NULL, 0, args);
    CGRect parentFrame = parent->_uiFrame;
    CGPoint offset = parent->_uiContentOffset;
    int32_t x = (int32_t) floor(_uiFrame.origin.x - parentFrame.origin.x + offset.x);
    int32_t y = (int32_t) floor(CGRectGetMaxY(parentFrame) - CGRectGetMaxY(_uiFrame) + offset.y);
    // A submenu can start beyond its parent edge. Keep the anchor inside the parent geometry, expressing the remaining
    // displacement as an offset.
    int32_t anchorX = MAX(0, MIN(x, (int32_t) ceil(parentFrame.size.width + 2 * offset.x) - 1));
    int32_t anchorY = MAX(0, MIN(y, (int32_t) ceil(parentFrame.size.height + offset.x + offset.y) - 1));
    args[0].i = anchorX;
    args[1].i = anchorY;
    args[2].i = args[3].i = 1;
    WaylandMarshal(positioner, WP_POSITIONER_SET_ANCHOR_RECT, NULL, 0, args);
    args[0].i = x - anchorX;
    args[1].i = y - anchorY;
    WaylandMarshal(positioner, WP_POSITIONER_SET_OFFSET, NULL, 0, args);
    args[0].u = WP_POSITIONER_ANCHOR_TOP_LEFT;
    WaylandMarshal(positioner, WP_POSITIONER_SET_ANCHOR, NULL, 0, args);
    args[0].u = WP_POSITIONER_GRAVITY_BOTTOM_RIGHT;
    WaylandMarshal(positioner, WP_POSITIONER_SET_GRAVITY, NULL, 0, args);
    args[0].u = WP_POSITIONER_SLIDE_X | WP_POSITIONER_SLIDE_Y | WP_POSITIONER_FLIP_X | WP_POSITIONER_FLIP_Y;
    // A menu scrolls: where it does not fit even when moved (a panel takes room of the screen, of which the client
    // is not told), the compositor may make it lower, and the configure says how high it is.
    if (_uiHints.kind == kCGSToplevelKindDropdownMenu || _uiHints.kind == kCGSToplevelKindPopupMenu)
        args[0].u |= WP_POSITIONER_RESIZE_Y;
    WaylandMarshal(positioner, WP_POSITIONER_SET_CONSTRAINT_ADJUSTMENT, NULL, 0, args);
    return positioner;
}

// A pop-up of the window the UI layer named. A pop-up that the UI layer gave a grab serial is grabbed, one that it
// gave none is not (a tool tip, a pop-up window of the application: they end when the UI layer hides them).
- (void) createUIPopupRole {
    CGSWindowWayland *parent = (CGSWindowWayland *) _uiHints.transientFor;
    _popupParent = [parent retain];
    union wl_argument args[3] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
    _xdgSurface = [_waylandConnection createObject: _waylandConnection->_wmBase
                                            opcode: WP_WM_BASE_GET_XDG_SURFACE
                                         interface: &xdg_surface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectXdgSurface
                                            object: self];
    if (_xdgSurface == NULL)
        return;
    struct wl_proxy *positioner = [self newUIPopupPositioner];
    // A popup of a layer surface has no xdg parent; the layer surface adopts it.
    BOOL layerParent = parent->_layerSurface != NULL;
    args[0].o = NULL;
    args[1].o = layerParent ? NULL : (struct wl_object *) parent->_xdgSurface;
    args[2].o = (struct wl_object *) positioner;
    _popup = [_waylandConnection createObject: _xdgSurface
                                       opcode: WP_XDG_SURFACE_GET_POPUP
                                    interface: &xdg_popup_interface
                                    arguments: args
                                         kind: CGSWaylandObjectPopup
                                       object: self];
    if (_popup != NULL && layerParent) {
        args[0].o = (struct wl_object *) _popup;
        WaylandMarshal(parent->_layerSurface, WP_LAYER_SURFACE_GET_POPUP, NULL, 0, args);
    }
    WaylandMarshal(positioner, WP_POSITIONER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                   (union wl_argument[1]) {{.o = NULL}});
    if (_popup == NULL)
        return;
    _role = CGSWaylandRolePopup;
    [self grabPopupWithSerial: _uiPopupGrabSerial];
}

- (void) createUIToplevelRole {
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
    _xdgSurface = [_waylandConnection createObject: _waylandConnection->_wmBase
                                            opcode: WP_WM_BASE_GET_XDG_SURFACE
                                         interface: &xdg_surface_interface
                                         arguments: args
                                              kind: CGSWaylandObjectXdgSurface
                                            object: self];
    if (_xdgSurface == NULL)
        return;
    args[0].o = NULL;
    _toplevel = [_waylandConnection createObject: _xdgSurface
                                          opcode: WP_XDG_SURFACE_GET_TOPLEVEL
                                       interface: &xdg_toplevel_interface
                                       arguments: args
                                            kind: CGSWaylandObjectToplevel
                                          object: self];
    if (_toplevel == NULL)
        return;
    _role = CGSWaylandRoleToplevel;
    // A new toplevel starts as the compositor makes it: windowed, not minimized.
    _uiFullscreenRequested = _uiFullscreen = _uiFullscreenSettling = NO;
    _uiSuspended = _uiActivated = NO;
    union wl_argument title[1] = {{.s = _title != nil ? [_title UTF8String] : ""}};
    WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_TITLE, NULL, 0, title);
    union wl_argument appID[1] = {{.s = [[[NSProcessInfo processInfo] processName] UTF8String]}};
    if (appID[0].s != NULL)
        WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_APP_ID, NULL, 0, appID);
    [self applyUIToplevelLimits];
    [self applyUIDecoration];
    [self applyApplicationMenu];
    [self applyDarkFrame];
    [self updateUIPlasmaSurface];
}

- (CGError) showToplevel {
    if (_role != CGSWaylandRoleNone) {
        _shown = YES;
        [self listingChanged];
        return kCGSErrorSuccess;
    }
    _uiMinimizeAdvertised = _uiMinimizeWaits = NO;
    _uiDecorationReported = NO;
    memset(&_uiPending, 0, sizeof(_uiPending));
    switch ([self wantedUIRole]) {
    case CGSWaylandRoleLayer:
        [self createUILayerRole];
        break;
    case CGSWaylandRolePopup:
        [self createUIPopupRole];
        break;
    case CGSWaylandRoleSubsurface:
        [self createUISubsurfaceRole];
        break;
    default:
        [self createUIToplevelRole];
        break;
    }
    if (_role == CGSWaylandRoleNone) {
        [self destroyRole];
        return kCGErrorFailure;
    }
    _shown = YES;
    [self listingChanged];
    [self presentSurfaceShown];
    CGSToplevelEvent event = {.kind = kCGSToplevelEventWillShow, .rect = CGRectNull};
    [self postToplevelEvent: &event];
    // The initial commit has no buffer: content follows the first configure.
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
    [_waylandConnection flush];
    // A subsurface has no configure sequence of its own: the window system's answer is made here, for a window that is
    // shown (the client chooses the size) with a frame it draws itself.
    if (_role == CGSWaylandRoleSubsurface) {
        _uiConfigured = YES;
        [_waylandConnection pointerTargetsChanged];
        [self postSubsurfaceConfigureActivated: NO];
    }
    return kCGSErrorSuccess;
}

// Unmapping an xdg surface requires a new configure sequence before it can be shown again, so the role objects are
// destroyed and created again when the window is shown. The wl_surface stays: what the UI layer attached to it keeps
// its place.
- (CGError) hideToplevel {
    [_waylandConnection inputMethodWindowUnmapped: self];
    [_waylandConnection surfaceUnmapped: _surface];
    _shown = NO;
    _uiHeldBack = NO;
    _uiConfigured = NO;
    [self listingChanged];
    if (_role == CGSWaylandRoleNone)
        return kCGSErrorSuccess;
    // The toplevel is gone, and so is what the compositor did to it.
    [self endMinimized];
    _uiActivated = _uiSuspended = NO;
    _uiFullscreenRequested = _uiFullscreen = _uiFullscreenSettling = NO;
    BOOL focusHeld = _role == CGSWaylandRoleToplevel && [_waylandConnection holdKeyboardFocusOfWindow: self];
    [self destroyRole];
    if (focusHeld)
        [_waylandConnection letHeldKeyboardFocusGo];
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindow *window in windows)
        if ([window isKindOfClass: [CGSWindowWayland class]])
            [(CGSWindowWayland *) window relatedToplevelHidden: self];
    [windows release];
    union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
    _uiPending.popupX = _uiPending.popupY = 0;
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

// What the compositor sends the window's objects is told to the UI layer: the pieces of a configure sequence are
// gathered, and the sequence's end (xdg_surface.configure) is acknowledged and reported with all of them.
- (void) handleToplevelEvent: (uint32_t) opcode
                        kind: (CGSWaylandObjectKind) kind
                   arguments: (union wl_argument *) args
{
    switch (kind) {
    case CGSWaylandObjectXdgSurface:
        if (opcode == WP_XDG_SURFACE_EV_CONFIGURE) {
            union wl_argument ack[1] = {{.u = args[0].u}};
            WaylandMarshal(_xdgSurface, WP_XDG_SURFACE_ACK_CONFIGURE, NULL, 0, ack);
            _uiConfigureSerial = args[0].u;
            // The new place of a popup takes effect with the next commit, and a popup that only moves draws nothing. One
            // that gets another size commits when it has drawn it.
            BOOL moves = _role == CGSWaylandRolePopup && _uiConfigured && _uiPending.width == (int32_t) _uiCommittedSize.width &&
                         _uiPending.height == (int32_t) _uiCommittedSize.height;
            [self postConfigured];
            if (moves && _surface != NULL && _role == CGSWaylandRolePopup)
                WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, NULL);
        }
        break;

    case CGSWaylandObjectLayerSurface:
        if (opcode == WP_LAYER_SURFACE_EV_CONFIGURE) {
            union wl_argument ack[1] = {{.u = args[0].u}};
            WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_ACK_CONFIGURE, NULL, 0, ack);
            // A zero size leaves the choice to the client.
            memset(&_uiPending, 0, sizeof(_uiPending));
            _uiPending.width = (int32_t) args[1].u;
            _uiPending.height = (int32_t) args[2].u;
            [self postConfigured];
        } else if (opcode == WP_LAYER_SURFACE_EV_CLOSED) {
            CGSToplevelEvent event = {.kind = kCGSToplevelEventDismissed, .rect = CGRectNull};
            [self postToplevelEvent: &event];
        }
        break;

    case CGSWaylandObjectToplevel:
        if (opcode == WP_TOPLEVEL_EV_CONFIGURE) {
            _uiPending.width = args[0].i;
            _uiPending.height = args[1].i;
            struct wl_array *states = args[2].a;
            _uiPending.activated = _uiPending.maximized = _uiPending.fullscreen = _uiPending.suspended = false;
            _uiPending.tiled = _uiPending.resizing = false;
            for (size_t i = 0; states != NULL && i < states->size / sizeof(uint32_t); i++) {
                    switch (WaylandArrayWord(states, i)) {
                    case WP_TOPLEVEL_STATE_ACTIVATED: _uiPending.activated = true; break;
                    case WP_TOPLEVEL_STATE_MAXIMIZED: _uiPending.maximized = true; break;
                    case WP_TOPLEVEL_STATE_FULLSCREEN: _uiPending.fullscreen = true; break;
                    case WP_TOPLEVEL_STATE_SUSPENDED: _uiPending.suspended = true; break;
                    case WP_TOPLEVEL_STATE_RESIZING: _uiPending.resizing = true; break;
                    case WP_TOPLEVEL_STATE_TILED_LEFT:
                    case WP_TOPLEVEL_STATE_TILED_RIGHT:
                    case WP_TOPLEVEL_STATE_TILED_TOP:
                    case WP_TOPLEVEL_STATE_TILED_BOTTOM: _uiPending.tiled = true; break;
                    }
                }
        } else if (opcode == WP_TOPLEVEL_EV_CLOSE) {
            CGSToplevelEvent event = {.kind = kCGSToplevelEventCloseRequested, .rect = CGRectNull};
            [self postToplevelEvent: &event];
        } else if (opcode == WP_TOPLEVEL_EV_WM_CAPABILITIES) {
            // Applies with the configure that follows it.
            _uiPending.minimizeAdvertised = false;
            for (size_t i = 0; args[0].a != NULL && i < args[0].a->size / sizeof(uint32_t); i++)
                if (WaylandArrayWord(args[0].a, i) == WP_TOPLEVEL_CAPABILITY_MINIMIZE)
                    _uiPending.minimizeAdvertised = true;
            _uiMinimizeAdvertised = _uiPending.minimizeAdvertised;
        }
        break;

    case CGSWaylandObjectDecoration:
        if (opcode == WP_TOPLEVEL_DECORATION_EV_CONFIGURE) {
            _uiDecorationReported = YES;
            _uiSawDecorationConfigure = YES;
            _uiClientDecorated = args[0].u != WP_TOPLEVEL_DECORATION_MODE_SERVER_SIDE;
        }
        break;

    case CGSWaylandObjectPopup:
        if (opcode == WP_POPUP_EV_CONFIGURE) {
            _uiPending.popupX = args[0].i;
            _uiPending.popupY = args[1].i;
            _uiPending.width = args[2].i;
            _uiPending.height = args[3].i;
        } else if (opcode == WP_POPUP_EV_DONE) {
            CGSToplevelEvent event = {.kind = kCGSToplevelEventDismissed, .rect = CGRectNull};
            [self postToplevelEvent: &event];
        }
        break;

    default:
        break;
    }
}

- (void) postConfigured {
    CGSToplevelEvent event = {.kind = kCGSToplevelEventConfigured, .rect = CGRectNull};
    event.configure = _uiPending;
    event.configure.minimizeAdvertised = _uiMinimizeAdvertised;
    event.configure.decorationReported = _uiDecorationReported;
    event.configure.clientDecorated = _uiClientDecorated;
    BOOL first = !_uiConfigured;
    if (_role == CGSWaylandRoleToplevel) {
        // The windows attached to this one share its activation: the keys go to the one that has them.
        _rootActivated = _uiPending.activated;
        if (_keySubsurface != nil) {
            event.configure.activated = false;
            _uiPending.activated = false;
        }
    }
    // The configure that completes a decoration answer is the compositor's handling of a request of ours (not the
    // first configure, which maps the window), and so is the one that follows it with the next serial and the same
    // size: a compositor that draws the title bar takes it out of the old frame and sends the result twice.
    BOOL answers = !first && (_uiSawDecorationConfigure ||
                              (_uiAnswerSerial != 0 && _uiConfigureSerial == _uiAnswerSerial + 1 &&
                               _uiPending.width == _uiAnswerWidth && _uiPending.height == _uiAnswerHeight));
    event.configure.answersDecorationRequest = answers;
    if (answers) {
        _uiAnswerSerial = _uiConfigureSerial;
        _uiAnswerWidth = _uiPending.width;
        _uiAnswerHeight = _uiPending.height;
    } else {
        _uiAnswerSerial = 0;
    }
    _uiSawDecorationConfigure = NO;
    _uiConfigured = YES;
    [_waylandConnection pointerTargetsChanged];
    // The UI layer applies what the configure says before the backing is shown again (see -toplevelConfigureApplied).
    _uiConfigureUnapplied = YES;
    _lastConfigure = event.configure;
    [self postToplevelEvent: &event];
    [self applyConfiguredState];
    if (_uiMinimizeWaits) {
        _uiMinimizeWaits = NO;
        [self miniaturizeToplevel];
    }
    if (_role == CGSWaylandRoleToplevel && _keySubsurface != nil)
        [_keySubsurface setSubsurfaceActivated: _rootActivated];
    // What the window drew while it waited for the configure is shown now.
    if (first && [self withContentsFunction: noContentsAction context: NULL])
        [self presentRect: CGRectMake(0, 0, _frame.size.width, _frame.size.height)];
}


#pragma mark - Order, relation, focus, minimizing and fullscreen

// The window's place in the order the process knows of its windows: the window that was activated or ordered to the front
// last comes first, then the windows that never were, the older one in front (xdg-shell tells a client nothing of the
// stacking, so this is the order that follows what the compositor told).
- (uint64_t) orderRank {
    const uint64_t base = UINT64_C(1) << 62;
    return _orderStamp != 0 ? base + _orderStamp : base - _creationStamp;
}

- (void) bumpOrder {
    _orderStamp = ++sOrderCounter;
    [self listingChanged];
}

- (BOOL) isOrderedIn {
    return _shown || _uiHeldBack;
}

- (BOOL) isUIToplevel {
    return _ui;
}

- (BOOL) isMinimizedByRequest {
    return _uiMinimized;
}

- (void) postStateEvent: (CGSToplevelEventKind) kind state: (BOOL) state {
    CGSToplevelEvent event = {.kind = kind, .rect = CGRectNull, .state = state};
    [self postToplevelEvent: &event];
}

// What the end of a configure sequence says of the window, as the changes of its state: the keyboard focus, being covered,
// being fullscreen, and an answer to a request for fullscreen. The window is shown again when it is activated.
- (void) applyConfiguredState {
    BOOL toplevel = _role == CGSWaylandRoleToplevel;
    BOOL activated = (toplevel || _role == CGSWaylandRoleSubsurface) && _uiPending.activated;
    BOOL suspended = toplevel && _uiPending.suspended;
    BOOL fullscreen = toplevel && _uiPending.fullscreen;
    if (activated != _uiActivated) {
        _uiActivated = activated;
        if (activated) {
            [self bumpOrder];
            // The compositor made a toplevel of the process the active one: the process has the focus, as a keyboard
            // enter would tell. A seat that has no keyboard (yet) never sends that enter.
            _CGSNativeFocusReport(YES);
            [self activatedAmongModalWindows];
            // Only the change to activated shows a restore: a configure that repeats the state of a window that was active
            // when it was minimized may already be on its way.
            [self endMinimized];
        }
        [self postStateEvent: activated ? kCGSToplevelEventFocusGained : kCGSToplevelEventFocusLost state: activated];
    }
    if (suspended != _uiSuspended) {
        _uiSuspended = suspended;
        [self postStateEvent: kCGSToplevelEventOcclusionChanged state: suspended];
    }
    if (fullscreen != _uiFullscreen) {
        if (!_uiFullscreenSettling && _uiFullscreenRequested == _uiFullscreen)
            _uiFullscreenRequested = fullscreen;
        _uiFullscreen = fullscreen;
        [self postStateEvent: kCGSToplevelEventFullscreenChanged state: fullscreen];
    }
    if (_uiFullscreenSettling && fullscreen == _uiFullscreenRequested) {
        _uiFullscreenSettling = NO;
        ++_uiSettleToken;
        [self postStateEvent: kCGSToplevelEventFullscreenSettled state: fullscreen];
        [self presentBackingIfPossible];
    }
}

- (CGError) setToplevelLevel: (int) level {
    if (!_ui)
        return kCGErrorNotImplemented;
    // xdg-shell can relate windows but not stack them by level: what the level means is the UI layer's decision, which it
    // makes known with -setToplevelParent:.
    _uiLevel = level;
    return kCGSErrorSuccess;
}

- (CGError) setToplevelStacksByLevel: (BOOL) stacks {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiStacksByLevel = stacks;
    return kCGSErrorSuccess;
}

- (CGError) restackToplevelForLevels {
    return _ui ? kCGSErrorSuccess : kCGErrorNotImplemented;
}

// The compositor stacks the windows of a client as it likes; the only thing a client knows is the order it activated or
// asked for them in. Ordering in front of all windows is recorded as the newest activation. Ordering next to another
// window of the process changes the order the process keeps (what -orderedToplevelWindowIDs lists), not the
// compositor's stacking, which a client cannot set. A sibling that is not an ordered-in window of the UI layer is
// treated like no sibling.
- (CGError) orderToplevelAbove: (CGSWindow *) sibling {
    if (!_ui)
        return kCGErrorNotImplemented;
    if (sibling == nil || ![sibling isKindOfClass: [CGSWindowWayland class]]) {
        [self bumpOrder];
        return kCGSErrorSuccess;
    }
    [self placeSubsurfaceNextTo: (CGSWindowWayland *) sibling above: YES];
    return [_waylandConnection orderToplevel: self nextTo: (CGSWindowWayland *) sibling above: YES];
}

- (CGError) orderToplevelBelow: (CGSWindow *) sibling {
    if (!_ui || sibling == nil || ![sibling isKindOfClass: [CGSWindowWayland class]])
        return kCGErrorNotImplemented;
    [self placeSubsurfaceNextTo: (CGSWindowWayland *) sibling above: NO];
    return [_waylandConnection orderToplevel: self nextTo: (CGSWindowWayland *) sibling above: NO];
}

- (CGError) setToplevelHeldBack: (BOOL) heldBack {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiHeldBack = heldBack;
    [self listingChanged];
    return kCGSErrorSuccess;
}

- (BOOL) toplevelHoldsKeyboardFocus {
    return _ui && _shown && _uiActivated;
}

- (BOOL) toplevelIsOccluded {
    return _ui && _shown && _uiSuspended;
}

#pragma mark Parent

- (CGSWindow *) toplevelParent {
    return _ui ? _levelParent : nil;
}

- (CGError) setToplevelModal: (BOOL) modal {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiModal = modal;
    return kCGSErrorSuccess;
}

- (CGError) setToplevelParentToWindowManagerWindow {
    if (!_ui)
        return kCGErrorNotImplemented;
    CGSWindowWayland *active = nil, *newest = nil;
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindow *candidate in windows) {
        if (![candidate isKindOfClass: [CGSWindowWayland class]])
            continue;
        CGSWindowWayland *window = (CGSWindowWayland *) candidate;
        if (window->_ui || !window->_shown || [window isFloating])
            continue;
        window = [window subsurfaceRoot];
        if (window->_role != CGSWaylandRoleToplevel)
            continue;
        if (window->_activated)
            active = window;
        if (newest == nil || window.windowId > newest.windowId)
            newest = window;
    }
    CGSWindowWayland *parent = active != nil ? active : newest;
    [windows release];  // the connection still holds the windows
    return parent != nil ? [self setToplevelParent: parent] : kCGErrorFailure;
}

- (CGError) setToplevelParent: (CGSWindow *) parentWindow {
    if (!_ui)
        return kCGErrorNotImplemented;
    if (_toplevel == NULL)
        return kCGErrorFailure;
    CGSWindowWayland *parent = (CGSWindowWayland *) parentWindow;
    if (parent != nil) {
        if (![parent isKindOfClass: [CGSWindowWayland class]] || parent == self || parent->_toplevel == NULL)
            return kCGErrorIllegalArgument;
        // A window must not be its own ancestor: that is a protocol error.
        int depth = 0;
        for (CGSWindowWayland *up = parent->_levelParent; up != nil && depth < 16; up = up->_levelParent, depth++)
            if (up == self)
                return kCGErrorIllegalArgument;
    }
    if (parent == _levelParent)
        return kCGSErrorSuccess;
    _levelParent = parent;
    WaylandToplevelSetParent(_toplevel, parent != nil ? parent->_toplevel : NULL);
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

// The compositor reparents the windows that were children of the hidden one itself.
// A window of the Window Manager that other windows were attached to is hidden: they lose their role and are shown
// again by the next ordering in, which names their new owner.
- (void) rawWindowHidden {
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindowWayland *window in windows) {
        if (![window isKindOfClass: [CGSWindowWayland class]] || window->_ui || window->_role != CGSWaylandRoleSubsurface ||
            window->_subsurfaceParent != self)
            continue;
        window->_shown = NO;
        [_waylandConnection surfaceUnmapped: window->_surface];
        [window destroyRole];
        union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
        union wl_argument none[1] = {{.o = NULL}};
        WaylandMarshal(window->_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
        WaylandMarshal(window->_surface, WP_SURFACE_COMMIT, NULL, 0, none);
    }
    [windows release];
}

- (void) updateRawSubsurfacePosition {
    if (_role != CGSWaylandRoleSubsurface || _subsurface == NULL)
        return;
    if ([self rawLeaveIfOutside])
        return;
    CGPoint offset = [self rawOffsetInParent];
    if (CGPointEqualToPoint(offset, _subsurfaceOffset))
        return;
    _subsurfaceOffset = offset;
    union wl_argument position[2] = {{.i = (int32_t) offset.x}, {.i = (int32_t) offset.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    [self commitSubsurfaceParent];
    [_waylandConnection flush];
}

// The windows attached to this one keep their own places on the screen when this one is moved.
- (void) updateRawSubsurfaceChildren {
    NSArray *windows = [_waylandConnection copyAllWindows];
    for (CGSWindowWayland *window in windows)
        if ([window isKindOfClass: [CGSWindowWayland class]] && !window->_ui && window->_role == CGSWaylandRoleSubsurface &&
            window->_subsurfaceParent == self)
            [window updateRawSubsurfacePosition];
    [windows release];
}

- (void) relatedToplevelHidden: (CGSWindowWayland *) hidden {
    // A window attached to the hidden one has nothing to be attached to: its role goes with the owner, and the UI layer
    // shows it again, attached to another window or on its own.
    if (_ui && _role == CGSWaylandRoleSubsurface && _subsurfaceParent == hidden) {
        _shown = NO;
        _uiConfigured = NO;
        [_waylandConnection surfaceUnmapped: _surface];
        [self destroyRole];
        union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
        union wl_argument none[1] = {{.o = NULL}};
        WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
        WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
        [self postStateEvent: kCGSToplevelEventParentLost state: NO];
        return;
    }
    if (!_ui || _levelParent != hidden)
        return;
    _levelParent = nil;
    [self postStateEvent: kCGSToplevelEventParentLost state: NO];
}

#pragma mark Fullscreen

- (CGError) setToplevelFullscreen: (BOOL) fullscreen force: (BOOL) force {
    return [self setToplevelFullscreen: fullscreen onOutput: NULL force: force];
}

- (CGError) setToplevelFullscreen: (BOOL) fullscreen onOutput: (struct wl_proxy *) output force: (BOOL) force {
    if (!_ui || _toplevel == NULL)
        return kCGErrorNotImplemented;
    if (fullscreen == _uiFullscreenRequested && !force)
        return kCGSErrorSuccess;
    _uiFullscreenRequested = fullscreen;
    if (fullscreen)
        WaylandToplevelSetFullscreen(_toplevel, output);
    else
        WaylandToplevelUnsetFullscreen(_toplevel);
    if (_uiConfigured)
        [self beginFullscreenSettle];
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

// After set_fullscreen or unset_fullscreen the client waits for the configure that answers it before it commits again:
// the compositor decides the size. A commit sent before the answer arrives has the size the window gets from the
// application's own side of the change (the title bar goes away, for instance), and a compositor that lets a client's size
// count for a floating window (sway) then sends one more configure with that size and the fullscreen state, which wins over
// the real fullscreen size. The wait ends with a configure that brings the requested state, or after a second when the
// compositor answers nothing.
- (void) beginFullscreenSettle {
    _uiFullscreenSettling = YES;
    NSUInteger token = ++_uiSettleToken;
#if __BLOCKS__
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self fullscreenSettleExpired: [NSNumber numberWithUnsignedInteger: token]];
    });
#else
    [self performSelector: @selector(fullscreenSettleExpired:)
               withObject: [NSNumber numberWithUnsignedInteger: token]
               afterDelay: 1.0
                  inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
#endif
}

// A second after the change of fullscreen was asked for: the wait for the compositor's answer ends, unless it ended or
// began again meanwhile.
- (void) fullscreenSettleExpired: (NSNumber *) token {
    if (_uiSettleToken != [token unsignedIntegerValue] || !_uiFullscreenSettling)
        return;
    _uiFullscreenSettling = NO;
    [self postStateEvent: kCGSToplevelEventFullscreenSettled state: _uiFullscreen];
    [self presentBackingIfPossible];
}

- (BOOL) toplevelFullscreenRequested {
    return _ui && _uiFullscreenRequested;
}

- (BOOL) toplevelIsFullscreen {
    return _ui && _shown && _uiFullscreen;
}

- (BOOL) toplevelFullscreenSettling {
    return _ui && _uiFullscreenSettling;
}

#pragma mark Minimizing

// xdg-shell has no request to undo set_minimized and no event that says a toplevel is minimized, so the window keeps the
// state itself. GUESS: the compositor minimizes the window when asked (it may ignore the request, and then the window is
// reported miniaturized until it is shown again). The state is kept only when something can bring the window back
// (xdg-activation) and the compositor advertised that it minimizes (a compositor that did not ignores the request, so the
// window would be reported miniaturized while it stays on screen). Otherwise the request is sent as before and the window
// keeps being reported as not miniaturized. GUESS: a compositor that predates the capabilities event (xdg_toplevel before
// version 5) minimizes.
- (BOOL) compositorMinimizes {
    return WL.wl_proxy_get_version(_toplevel) < 5 || _uiMinimizeAdvertised;
}

- (CGError) miniaturizeToplevel {
    if (!_ui || _toplevel == NULL)
        return kCGErrorNotImplemented;
    if (_uiMinimized)
        return kCGSErrorSuccess;
    // The capabilities come before the first configure. Until then it is not known what the request would do, and a window
    // that is not on the screen yet could not be brought back.
    if (!_uiConfigured && ![self compositorMinimizes]) {
        _uiMinimizeWaits = YES;
        return kCGSErrorSuccess;
    }
    WaylandToplevelSetMinimized(_toplevel);
    [_waylandConnection flush];
    if (_waylandConnection->_activation == NULL || ![self compositorMinimizes])
        return kCGSErrorSuccess;
    _uiMinimized = YES;
    [self listingChanged];
#if __BLOCKS__
    [_waylandConnection performAfterDispatch: ^{
        [self postMiniaturizedState];
    }];
#else
    [_waylandConnection performAfterDispatchTarget: self
                                            action: @selector(postMiniaturizedState)
                                            object: nil
                                             other: nil];
#endif
    return kCGSErrorSuccess;
}

// Asks the compositor to activate the toplevel (xdg-activation-v1), which it may refuse.
- (CGError) requestToplevelKeyboardFocus {
    if (!_ui)
        return kCGErrorNotImplemented;
    if (_role == CGSWaylandRoleLayer && _uiHints.kind == kCGSToplevelKindPlaced)
        [self requestKeyboardForLayerSurface];
    else
        [_waylandConnection requestActivationOfWindow: self];
    return kCGSErrorSuccess;
}

// The same request for a window that is not a toplevel of the UI layer. The compositor cannot be asked whether any
// window has the focus, so only the active process asks; a window that is not mapped yet is left to the compositor,
// which decides about the focus of new toplevels by itself.
- (CGError) requestPlainKeyboardFocus: (BOOL) active {
    if (_ui)
        return kCGErrorIllegalArgument;
    if (active && [self isShown] && [self role] == CGSWaylandRoleToplevel)
        [_waylandConnection requestActivationOfWindow: self];
    return kCGSErrorSuccess;
}

// A layer surface gets the keyboard focus on demand from now on: KWin gives it to a surface that starts to accept it at
// once, other compositors at the user's next click on it. The surface may accept it already, so that is taken back first.
// Never "exclusive": the wlroots compositors then keep the keyboard on the surface whatever the user clicks, for as long
// as the surface is there, also when its program hangs.
- (void) requestKeyboardForLayerSurface {
    if (_uiLayerKeyboardOffered) {
        _uiHints.acceptsKeyboardInput = false;
        [self sendPlacedLayerKeyboard];
        [self commitUISurface];
    }
    _uiHints.acceptsKeyboardInput = _uiLayerKeyboardOffered = true;
    [self sendPlacedLayerKeyboard];
    [self commitUISurface];
    [_waylandConnection flush];
}

// The only client-side way to bring a minimized toplevel back is to ask for its activation (xdg-activation-v1); the
// compositor decides, and may only mark the window as wanting attention. The window counts as shown again from the
// request on. If no request could be made (one is waiting for its token) the state stays, and asking again later works. A
// restore the compositor does itself (its task bar) ends the state when a configure changes the window to activated (see
// -applyConfiguredState); a compositor that never reports the window deactivated cannot be told.
- (CGError) deminiaturizeToplevel {
    if (!_ui)
        return kCGErrorNotImplemented;
    _uiMinimizeWaits = NO;
    if (_uiMinimized && [_waylandConnection requestRestoreOfWindow: self])
        [self endMinimized];
    return kCGSErrorSuccess;
}

- (BOOL) toplevelIsMiniaturized {
    return _ui && _uiMinimized;
}

// The window is shown again (activated by the compositor, or mapped anew): tells the UI layer.
- (void) endMinimized {
    if (!_uiMinimized)
        return;
    _uiMinimized = NO;
    [self listingChanged];
#if __BLOCKS__
    [_waylandConnection performAfterDispatch: ^{
        [self postDeminiaturizedState];
    }];
#else
    [_waylandConnection performAfterDispatchTarget: self
                                            action: @selector(postDeminiaturizedState)
                                            object: nil
                                             other: nil];
#endif
}

// The state events of minimizing, once the events are dispatched: only if the state is still the one they report.
- (void) postMiniaturizedState {
    if (_uiMinimized)
        [self postStateEvent: kCGSToplevelEventMiniaturized state: YES];
}

- (void) postDeminiaturizedState {
    if (!_uiMinimized)
        [self postStateEvent: kCGSToplevelEventDeminiaturized state: NO];
}

#pragma mark - CGSWindow

- (void *) nativeWindow {
    return _surface;
}

// Whether a surface of this window is a subsurface of its wl_surface
- (BOOL) takesSubsurfaces {
    if (_waylandConnection->_subcompositor == NULL)
        return NO;
    return _role == CGSWaylandRoleToplevel || (_ui && _role == CGSWaylandRoleNone);
}

- (CGSSurface *) createSurface {
    // The surfaces of a toplevel window are subsurfaces (any number); the surface of any other window is the
    // window's own, and there is one
    BOOL sub = [self takesSubsurfaces];
    if (!sub && _surfaceObject != nil) {
        NSLog(@"CoreGraphics Wayland backend: window %d already has a surface; "
              @"more than one surface per window needs subsurfaces, which a toplevel window has",
              (int) self.windowId);
        return nil;
    }

    // A window of the UI layer that was not shown yet has no role. It can be given a drawable already: the subsurface is
    // of its wl_surface, which keeps it when the role is made, and is seen once the window is shown.
    if (![self ensureRole] && !(_ui && [self takesSubsurfaces]))
        return nil;
    sub = [self takesSubsurfaces];
    CGSSurfaceID surfaceID = _nextSurfaceId++;
    CGSSurfaceWayland *surface =
            [[CGSSurfaceWayland alloc] initWithWindow: self surfaceID: surfaceID];
    if (surface == nil)
        return nil;

    @synchronized (_surfaces) {
        [_surfaces setObject: surface
                      forKey: [NSNumber numberWithInt: surfaceID]];
    }
    if (!sub)
        _surfaceObject = surface;
    [surface release];
    return surface;
}

// kCGSOrderAbove without a sibling is the front of the process' windows of the level. The compositor stacks toplevels,
// but the order within a toplevel's surfaces is ours: this window (and what it is attached to) goes above the other
// attached windows, and the windows attached to it that are not of a higher level go below it.
- (void) raiseAmongAttachedWindows {
    int depth = 0;
    for (CGSWindowWayland *window = self; window->_role == CGSWaylandRoleSubsurface && depth < 16;
         window = window->_subsurfaceParent, depth++) {
        CGSWindowWayland *front = nil;
        for (CGSWindowWayland *sibling in [window->_subsurfaceParent subsurfaceChildrenFrontFirst])
            if (sibling != window && sibling->_shown && sibling->_level <= window->_level) {
                front = sibling;
                break;
            }
        if (front != nil && front->_subsurfaceOrder > MAX(window->_subsurfaceOrder, 0))
            [window placeSubsurfaceNextTo: front above: YES];
        else if (window->_subsurfaceOrder < 0)
            [window placeSubsurfaceNextTo: window->_subsurfaceParent above: YES];
    }
    // Back one first: each goes directly below this window, so their order among themselves is kept.
    for (CGSWindowWayland *child in [[self subsurfaceChildrenFrontFirst] reverseObjectEnumerator])
        if (child->_subsurfaceOrder > 0 && child->_level <= _level)
            [child placeSubsurfaceNextTo: self above: NO];
}

- (CGError) orderWindow: (CGSWindowOrderingMode) place
             relativeTo: (CGSWindow *) window
{
    if (_ui) {
        if (place == kCGSOrderOut)
            return [self hideToplevel];
        if (place == kCGSOrderIn || place == kCGSOrderAbove)
            return [self showToplevel];
        return kCGErrorNotImplemented;
    }
    // A window of the Window Manager that is shown behind another one of the process is not attached to that one, nor to the
    // windows shown after it (see -rawOwner), and it is put below the window when both are attached to the same one.
    if (window != nil && place == kCGSOrderBelow && [window isKindOfClass: [CGSWindowWayland class]] &&
        !((CGSWindowWayland *) window)->_ui && ((CGSWindowWayland *) window)->_shown && window != self) {
        CGSWindowWayland *sibling = (CGSWindowWayland *) window;
        _rawBelow = sibling;
        CGError error = [self orderWindow: kCGSOrderIn relativeTo: nil];
        _rawBelow = nil;
        if (error == kCGSErrorSuccess)
            [self placeSubsurfaceNextTo: sibling above: NO];
        return error;
    }
    if (window != nil) {
        // Wayland gives a client no say in how its toplevels stack: the caller shows the window instead (the Carbon
        // Window Manager does, which asks for a place relative to another window whenever it shows one). Said once.
        static BOOL said;
        if (!said) {
            said = YES;
            NSLog(@"CoreGraphics Wayland backend: relative window ordering is not available on Wayland");
        }
        return kCGErrorNotImplemented;
    }

    switch (place) {
    case kCGSOrderOut: {
        [_waylandConnection inputMethodWindowUnmapped: self];
        [_waylandConnection surfaceUnmapped: _surface];
        _shown = NO;
        _activated = NO;
        [self listingChanged];
        // The pointer lock held for an overlay that goes away is made on a window again.
        if (_displayOverlay)
            [_waylandConnection pointerLockTargetMayHaveChanged];
        if (_role == CGSWaylandRoleNone)
            return kCGSErrorSuccess;
        if (_role == CGSWaylandRoleSubsurface) {
            // The windows attached to this one lose what they were attached to.
            [self rawWindowHidden];
            [self destroyRole];
            union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
            union wl_argument none[1] = {{.o = NULL}};
            WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
            WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
            [_waylandConnection flush];
            return kCGSErrorSuccess;
        }
        if (_role == CGSWaylandRoleToplevel)
            [self rawWindowHidden];
        // The events of the role are the main thread's, which may be waiting for this one, so the answer that is needed to
        // show the same role again cannot be waited for on another thread.
        BOOL main = pthread_main_np() != 0;
        if (_role == CGSWaylandRolePopup || !main) {
            // A popup cannot be shown again: its role is made anew when the window is next shown.
            @synchronized (self) {
                [self destroyRole];
            }
            if (!main) {
                _unmappedToplevel = NO;
                [self reparentModalChildren];
            }
            union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
            union wl_argument none[1] = {{.o = NULL}};
            WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
            WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
            [_waylandConnection flush];
            return kCGSErrorSuccess;
        }
        // Attaching a null buffer unmaps the toplevel, which also returns the
        // xdg_surface to the unconfigured state. xdg-shell then requires the
        // initial commit procedure again before the next buffer, so the empty
        // commit and the wait for its configure happen here rather than leaving
        // the next eglSwapBuffers to attach into an unconfigured surface.
        union wl_argument attach[3] = {{.o = NULL}, {.i = 0}, {.i = 0}};
        union wl_argument none[1] = {{.o = NULL}};
        // What the compositor sent so far is acknowledged before the window is unmapped
        if (WL.wl_display_roundtrip(_waylandConnection->_wlDisplay) < 0)
            return kCGErrorFailure;
        _unmapping = YES;
        _unmappedToplevel = YES;
        [self setReservesSpace: NO];
        WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
        WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
        WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
        int result = WL.wl_display_roundtrip(_waylandConnection->_wlDisplay);
        _unmapping = NO;
        if (_hasPendingConfigure) {
            _hasPendingConfigure = NO;
            [self acknowledgeConfigure: _pendingConfigureSerial];
        }
        // The compositor dropped the parent of the hidden window's children: a modal dialog gets another one.
        [self reparentModalChildren];
        if (result < 0) {
            NSLog(@"CoreGraphics Wayland backend: the connection failed while "
                  @"hiding window %d", (int) self.windowId);
            return kCGErrorFailure;
        }
        return kCGSErrorSuccess;
    }

    case kCGSOrderIn:
    case kCGSOrderAbove:
        // A window shown with another owner than it is attached to now (or none) is moved, or shown again: the role
        // of a surface is permanent, so another kind of role is made on a new surface.
        if (_role == CGSWaylandRoleSubsurface || _role == CGSWaylandRoleToplevel) {
            CGSWindowWayland *wanted = [self rawOwner];
            if ((_role == CGSWaylandRoleSubsurface) != (wanted != nil)) {
                [self orderWindow: kCGSOrderOut relativeTo: nil];
                // A toplevel keeps its role objects while it is hidden; the other kind of role needs them gone.
                [self destroyRole];
            } else if (wanted != nil && wanted != _subsurfaceParent)
                [self attachRawTo: wanted];
        }
        if (![self ensureRole])
            return kCGErrorFailure;
        BOOL wasShown = _shown;
        _shown = YES;
        [self listingChanged];
        static unsigned long shownOrder;
        _rawShownOrder = ++shownOrder;
        if (place == kCGSOrderAbove)
            [self raiseAmongAttachedWindows];
        BOOL restored = _unmappedToplevel;
        if (restored)
            [self restoreToplevelState];
        // A floating window that was shown before the window it floats over gets that parent now.
        if ([self isDocumentLike]) {
            NSArray *windows = [_waylandConnection copyAllWindows];
            for (CGSWindowWayland *window in windows)
                if (window != self && !window->_ui && window->_role == CGSWaylandRoleToplevel)
                    [window updateLevelParent];
            [windows release];
        } else if (![self isModalLevel]) {
            // A modal dialog that was shown before the floating window it now belongs to gets that parent too.
            NSArray *windows = [_waylandConnection copyAllWindows];
            for (CGSWindowWayland *window in windows)
                if (window != self && !window->_ui && window->_role == CGSWaylandRoleToplevel && [window isModalLevel])
                    [window updateLevelParent];
            [windows release];
        }
        // A toplevel is mapped by its first committed buffer. A window that a program draws into (or has drawn into)
        // shows its contents, or a blank window while it has drawn none; the others appear when
        // their surface swaps.
        if (_usesContents || [self withContentsFunction: noContentsAction context: NULL])
            [self _showBlankContentsIfNone];
        if (restored) {
            // KWin takes the parent of a shown-again toplevel only when it changes
            CGSWindowWayland *parent = _levelParent;
            if (parent != nil && _toplevel != NULL) {
                union wl_argument none[1] = {{.o = NULL}};
                WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_PARENT, NULL, 0, none);
                _levelParent = nil;
                [self updateLevelParent];
            }
        }
        if (!wasShown && [self isDocumentLike] && _usesContents) {
            NSArray *windows = [_waylandConnection copyAllWindows];
            [self mapFloatingWindowsAgain: windows];
            [windows release];
        }
        // The same for a modal dialog that was shown before the floating window it now belongs to.
        if (!wasShown && [self isFloating] && ![self isModalLevel] && _usesContents) {
            NSArray *windows = [_waylandConnection copyAllWindows];
            [self mapModalWindowsAgain: windows];
            [windows release];
        }
        // The pointer of the relative mouse mode is locked to an overlay while there is one.
        if (_displayOverlay)
            [_waylandConnection pointerLockTargetMayHaveChanged];
        return kCGSErrorSuccess;

    case kCGSOrderBelow:
    default:
        NSLog(@"CoreGraphics Wayland backend: window ordering mode %d is not "
              @"available on Wayland", (int) place);
        return kCGErrorNotImplemented;
    }
}

- (CGError) becomeDisplayOverlay: (void **) drawable {
    if (drawable == NULL)
        return kCGErrorIllegalArgument;

    // The overlay is a toplevel that covers the output, whatever level it has. The compositor draws no
    // frame for it: a toplevel that asks for server-side decoration keeps its title bar above the content
    // on some compositors even when fullscreen, which puts the surface below the output's origin by the
    // height of the bar and shifts the pointer's surface coordinates with it.
    BOOL hadRole = _role != CGSWaylandRoleNone;
    _styleFlags |= kCGSWindowStyleBorderless | kCGSWindowStyleUnmanaged;
    if (!hadRole) {
        _level = kCGNormalWindowLevel;
        if (![self ensureRole])
            return kCGErrorFailure;
    }
    if (_toplevel == NULL)
        return kCGErrorFailure;
    if (hadRole)
        [self applyToplevelStyle: kCGSWindowStyleBorderless | kCGSWindowStyleUnmanaged];

    // The surface keeps the default input region (all of it): the overlay takes the pointer and the keys of
    // the display it covers. The pointer decoder makes events of them like those of any window,
    // but they name no window of the application (a captured display's do not either).
    _displayOverlay = YES;

    // A toplevel is mapped by the first buffer committed to its own surface, and the overlay's GL surfaces are
    // subsurfaces: the overlay gets a transparent buffer when it is ordered in, as a window that is drawn into.
    _usesContents = YES;
    _styleFlags |= kCGSWindowStyleTransparent;

    // The window covers the display its frame is the bounds of, so the toplevel goes fullscreen on that
    // display's output; a frame that is no display's leaves the choice to the compositor.
    union wl_argument fullscreenArgs[1] = {{.o = (struct wl_object *) [_waylandConnection outputProxyForDisplayRect: _frame]}};
    WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_FULLSCREEN, NULL, 0, fullscreenArgs);
    [_waylandConnection flush];

    CGSSurface *surface = [self createSurface];
    if (surface == nil)
        return kCGErrorFailure;
    *drawable = [surface nativeWindow];
    return *drawable != NULL ? kCGSErrorSuccess : kCGErrorFailure;
}

- (CGError) moveTo: (const CGPoint *) point {
    if (point == NULL)
        return kCGErrorIllegalArgument;
    // A window that is attached to its owner is placed relative to it, exactly.
    if (!_ui && _ownerID != 0 && _role != CGSWaylandRoleLayer && _role != CGSWaylandRolePopup &&
        _level < kCGMainMenuWindowLevel && _waylandConnection->_subcompositor != NULL &&
        _waylandConnection->_plasmaShell == NULL) {
        _frame.origin = *point;
        [self listingChanged];
        if (_role == CGSWaylandRoleSubsurface) {
            [self updateRawSubsurfacePosition];
            [self updateRawSubsurfaceChildren];
        }
        return kCGSErrorSuccess;
    }
    // A Wayland client cannot place its own toplevels (xdg_toplevel.move only starts an interactive
    // drag, which is not what this asks for); a compositor with KDE's plasma shell takes a position.
    // The role of a layer surface or a popup fixes where it is.
    if (_waylandConnection->_plasmaShell == NULL || _role == CGSWaylandRoleLayer || _role == CGSWaylandRolePopup) {
        // A toplevel that is not on the screen has no place there: the compositor chooses one when the window
        // is mapped. Until then a move is taken as asked, so that the origin -getRect: reports as the requested
        // one (which the window's pointer locations are measured from) is the last one asked for, and not the
        // one the window was made with.
        if (!_shown && !_ui && [self wantedRole] == CGSWaylandRoleToplevel) {
            _frame.origin = *point;
            [self listingChanged];
            return kCGSErrorSuccess;
        }
        return kCGErrorNotImplemented;
    }
    _frame.origin = *point;
    [self listingChanged];
    if (_role == CGSWaylandRoleToplevel) {
        [self updatePlasmaSurface];
        [_waylandConnection flush];
    }
    return kCGSErrorSuccess;
}

// Where the compositor places the window, the origin is what was asked for when the window was made. A caller that
// keeps the window's content in place while it grows or shrinks at the top (a menu strip) says so here, so that
// the following -setRegion: is a resize and the content's origin stays as reported.
- (CGError) recordOrigin: (const CGPoint *) point {
    if (point == NULL)
        return kCGErrorIllegalArgument;
    // Only for a toplevel of the Window Manager that -moveTo: cannot place.
    BOOL attachable = _ownerID != 0 && _level < kCGMainMenuWindowLevel && _waylandConnection->_subcompositor != NULL;
    if (_ui || _role == CGSWaylandRoleLayer || _role == CGSWaylandRolePopup || _role == CGSWaylandRoleSubsurface ||
        attachable || _waylandConnection->_plasmaShell != NULL)
        return kCGErrorNotImplemented;
    _frame.origin = *point;
    [self listingChanged];
    // The windows attached to this one keep their places, which are relative to the origin.
    [self updateRawSubsurfaceChildren];
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

- (CGError) setRegion: (CGSRegionRef) region {
    if (region == NULL)
        return kCGErrorIllegalArgument;

    CGRect rect;
    CGSRegionToRect(region, &rect);
    if (!(rect.size.width >= 1) || !(rect.size.height >= 1))
        return kCGErrorIllegalArgument;

    if (!CGPointEqualToPoint(rect.origin, _frame.origin)) {
        // A resize that also moves would otherwise silently apply half of what was asked.
        if ([self moveTo: &rect.origin] != kCGSErrorSuccess)
            return kCGErrorNotImplemented;
    }

    if (!CGSizeEqualToSize(rect.size, _frame.size)) {
        _frame.size = rect.size;
        [self listingChanged];
        // A window of a fixed size may be no other size than it is now: the limits follow the new size
        if (_styleFlags & kCGSWindowStyleFixedSize)
            [self applyToplevelStyle: kCGSWindowStyleFixedSize];
        [_surfaceObject windowResizedTo: rect.size];
        [self updateWindowGeometryForSize: rect.size];
        [self resizeContentsTo: rect.size];
        if (_role == CGSWaylandRoleSubsurface)
            [self updateTitleStrip];
        if (!_ui && ![self rawLeaveIfOutside])
            [self updateRawSubsurfaceChildren];
    }
    return kCGSErrorSuccess;
}

- (CGError) getRect: (CGRect *) outRect {
    if (outRect == NULL)
        return kCGErrorIllegalArgument;
    if (_ui) {
        // The UI layer's frame (y up) as the list of windows has it: y down from the top of the main display.
        CGFloat top = CGDisplayBounds(CGMainDisplayID()).size.height;
        *outRect = CGRectMake(_uiFrame.origin.x, top - CGRectGetMaxY(_uiFrame), _uiFrame.size.width,
                              _uiFrame.size.height);
        return kCGSErrorSuccess;
    }
    // The size is the compositor's; the origin is the one that was requested,
    // because Wayland never tells a client where its toplevel ended up.
    *outRect = _frame;
    return kCGSErrorSuccess;
}

- (CGError) setProperty: (CFStringRef) key value: (CFTypeRef) value {
    if (key != NULL && CFStringCompare(key, kCGSWindowTitle, 0) == kCFCompareEqualTo) {
        NSString *title = (NSString *) value;
        if (value != NULL && ![title isKindOfClass: [NSString class]])
            return kCGErrorTypeCheck;

        [_title release];
        _title = [title copy];
        [self shareTitle: _title];

        if (_toplevel != NULL) {
            union wl_argument args[1] = {{.s = _title ? [_title UTF8String] : ""}};
            WaylandMarshal(_toplevel, WP_TOPLEVEL_SET_TITLE, NULL, 0, args);
            [_waylandConnection flush];
        }
        if (_role == CGSWaylandRoleSubsurface)
            [self updateTitleStrip];
        return kCGSErrorSuccess;
    }

    NSLog(@"CoreGraphics Wayland backend: window property %@ is not supported",
          (NSString *) key);
    return kCGErrorNotImplemented;
}

- (CGError) getProperty: (CFStringRef) key value: (CFTypeRef *) value {
    if (value == NULL)
        return kCGErrorIllegalArgument;

    if (key != NULL && CFStringCompare(key, kCGSWindowTitle, 0) == kCFCompareEqualTo) {
        *value = _title ? CFRetain((CFTypeRef) _title) : NULL;
        return kCGSErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

- (BOOL) toplevelContentContainsSurfacePoint: (CGPoint) point {
    if (!_ui || (_uiContentOffset.x == 0 && _uiContentOffset.y == 0))
        return YES;
    return point.x >= _uiContentOffset.x && point.y >= _uiContentOffset.y &&
           point.x < _uiContentOffset.x + _uiFrame.size.width && point.y < _uiContentOffset.y + _uiFrame.size.height;
}

- (CGPoint) frameOrigin {
    return _frame.origin;
}

#pragma mark - Contents and style

- (void) bufferReleased: (struct wl_proxy *) buffer opcode: (uint32_t) opcode {
    if (opcode != WP_BUFFER_EV_RELEASE)
        return;
    [[_waylandConnection renderManager] bufferDestroyed: buffer];
    WaylandMarshal(buffer, WP_BUFFER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                   (union wl_argument[1]) {{.o = NULL}});
    [_waylandConnection flush];
    // The reference -presentRect: took for the buffer
    [self release];
}

// A buffer is made for each presentation, from a shared memory file the contents are copied to, and
// destroyed once the compositor has released it.
- (void) presentRect: (CGRect) rect {
    // A window with a drawable surface (the GL layer draws to it, and its swaps attach the buffers) is presented by
    // that surface: a buffer of the window's drawn contents would replace what it drew
    if (_surfaceObject != nil)
        return;
    // A toplevel is mapped by its first committed buffer, so a window that was never ordered in (or was ordered out) is not presented: what it
    // has drawn is shown when it is ordered in (-orderWindow:relativeTo: with kCGSOrderIn presents the contents). A window that is not shown
    // stays off the screen, as it does on the X11 backend.
    if (!_shown && !_ui)
        return;
    if (_waylandConnection->_shm == NULL || _surface == NULL || ![self ensureRole])
        return;
    // A buffer follows the configure that answers the initial commit.
    if (_ui && !_uiConfigured)
        return;

    [self withContentsFunction: presentWindowContents context: self];
}

// What the window has drawn, put on the compositor: a buffer of the contents is made, attached and committed.
static void presentWindowContents(const void *bytes, size_t rowBytes, CGSize size, void *context) {
    [(CGSWindowWayland *) context presentContents: bytes rowBytes: rowBytes size: size];
}

- (void) presentContents: (const void *) bytes rowBytes: (size_t) rowBytes size: (CGSize) size {
    int width = (int) size.width, height = (int) size.height;
    int stride = width * 4;
    size_t length = (size_t) stride * (size_t) height;

    int fd = WaylandCreateAnonymousFile(length);
    if (fd < 0)
        return;
    void *data = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        close(fd);
        return;
    }
    for (int row = 0; row < height; row++)
        memcpy((uint8_t *) data + (size_t) row * stride, (const uint8_t *) bytes + row * rowBytes, stride);
    munmap(data, length);

    union wl_argument poolArgs[3] = {{.o = NULL}, {.h = fd}, {.i = (int32_t) length}};
    struct wl_proxy *pool = [_waylandConnection createObject: _waylandConnection->_shm
                                                      opcode: WP_SHM_CREATE_POOL
                                                   interface: &wl_shm_pool_interface
                                                   arguments: poolArgs
                                                        kind: CGSWaylandObjectNone
                                                      object: nil];
    close(fd);
    if (pool == NULL)
        return;

    BOOL opaque = !(_styleFlags & kCGSWindowStyleTransparent);
    union wl_argument bufferArgs[6] = {{.o = NULL}, {.i = 0}, {.i = width}, {.i = height},
                                       {.i = stride},
                                       {.u = opaque ? WP_SHM_FORMAT_XRGB8888 : WP_SHM_FORMAT_ARGB8888}};
    // The window is kept alive until the compositor releases the buffer
    struct wl_proxy *buffer = [_waylandConnection createObject: pool
                                                        opcode: WP_SHM_POOL_CREATE_BUFFER
                                                     interface: &wl_buffer_interface
                                                     arguments: bufferArgs
                                                          kind: CGSWaylandObjectBuffer
                                                        object: [self retain]];
    WaylandMarshal(pool, WP_SHM_POOL_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                   (union wl_argument[1]) {{.o = NULL}});
    if (buffer == NULL) {
        [self release];
        return;
    }

    union wl_argument attach[3] = {{.o = (struct wl_object *) buffer}, {.i = 0}, {.i = 0}};
    WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
    union wl_argument damage[4] = {{.i = 0}, {.i = 0}, {.i = width}, {.i = height}};
    WaylandMarshal(_surface, WP_SURFACE_DAMAGE, NULL, 0, damage);
    // The fifo barrier must be set before the commit that presents the frame.
    [[_waylandConnection renderManager] beginFrameForSurface: _surface buffer: buffer];
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, none);
    [_waylandConnection flush];
}

// The window of a program that draws into it is mapped by a blank buffer: white, or transparent for a
// window with the transparent style
- (void) _showBlankContentsIfNone {
    // What the window has drawn is shown again, as a window that was ordered out lost its buffer
    if ([self withContentsFunction: noContentsAction context: NULL]) {
        [self presentRect: CGRectMake(0, 0, _frame.size.width, _frame.size.height)];
        return;
    }

    size_t width = (size_t) _frame.size.width, height = (size_t) _frame.size.height;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef blank = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
            kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(space);
    if (blank == NULL)
        return;
    if (!(_styleFlags & kCGSWindowStyleTransparent)) {
        CGContextSetRGBFillColor(blank, 1, 1, 1, 1);
        CGContextFillRect(blank, CGRectMake(0, 0, width, height));
    }
    CGImageRef image = CGBitmapContextCreateImage(blank);
    CGContextRelease(blank);
    if (image != NULL) {
        [self drawImage: image atPoint: CGPointZero];
        CGImageRelease(image);
    }
}

- (CGError) setStyle: (uint32_t) styleFlags {
    if (_ui)
        return kCGErrorNotImplemented;
    uint32_t changed = _styleFlags ^ styleFlags;
    _usesContents = YES;
    [super setStyle: styleFlags];

    if (changed & kCGSWindowStyleIgnoresMouse) {
        [self listingChanged];
        // An empty input region lets pointer input reach the surfaces below; no region restores the default.
        struct wl_proxy *region = NULL;
        if (styleFlags & kCGSWindowStyleIgnoresMouse) {
            union wl_argument regionArgs[1] = {{.o = NULL}};
            region = [_waylandConnection createObject: _waylandConnection->_compositor
                                               opcode: WP_COMPOSITOR_CREATE_REGION
                                            interface: &wl_region_interface
                                            arguments: regionArgs
                                                 kind: CGSWaylandObjectNone
                                               object: nil];
        }
        union wl_argument inputArgs[1] = {{.o = (struct wl_object *) region}};
        WaylandMarshal(_surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, inputArgs);
        if (region != NULL)
            WaylandMarshal(region, WP_REGION_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                           (union wl_argument[1]) {{.o = NULL}});
    }

    if (_role == CGSWaylandRoleToplevel) {
        [self applyToplevelStyle: changed];
        if (changed & (kCGSWindowStyleFloating | kCGSWindowStyleUtility)) {
            [self updateLevelParent];
            [self updatePlasmaSurface];
        }
    }
    // The other styles (borderless, no focus, unmanaged) leave the compositor nothing to ask.
    if (_role == CGSWaylandRoleSubsurface)
        [self updateTitleStrip];
    [_waylandConnection flush];
    return kCGSErrorSuccess;
}

- (CGError) setLevel: (CGWindowLevel) level {
    if (_ui)
        return kCGErrorNotImplemented;
    CGWindowLevel previous = _level;
    [super setLevel: level];
    if (_role == CGSWaylandRoleNone || level == previous)
        return kCGSErrorSuccess;
    // The role of a surface is permanent, so the level can only change what a toplevel is related to
    if (_role == CGSWaylandRoleToplevel) {
        [self updateLevelParent];
        [_waylandConnection flush];
    } else if (_role == CGSWaylandRoleLayer ? level != kCGMainMenuWindowLevel
                                            : level <= kCGMainMenuWindowLevel) {
        NSLog(@"CoreGraphics Wayland backend: window %d was shown as a %s, the level %d would make it "
              @"something else", (int) self.windowId, _role == CGSWaylandRoleLayer ? "menu bar" : "popup",
              (int) level);
    }
    return kCGSErrorSuccess;
}

@end
