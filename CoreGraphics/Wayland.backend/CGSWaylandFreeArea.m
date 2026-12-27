// Copyright (C) 2026 Darling contributors

#import "CGSWaylandFreeArea.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import <CoreGraphics/CGSNativeConnection.h>

// Farther up and left than any output reaches.
static const int32_t kFaraway = -100000;

static void destroyProxy(struct wl_proxy **proxy, uint32_t opcode) {
    if (*proxy != NULL)
        WaylandMarshal(*proxy, opcode, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
    *proxy = NULL;
}

@implementation CGSWaylandFreeArea

- (struct wl_proxy *) create: (const struct wl_interface *) interface from: (struct wl_proxy *) factory
                      opcode: (uint32_t) opcode arguments: (union wl_argument *) args listen: (BOOL) listen
{
    return [_connection createObject: factory opcode: opcode interface: interface arguments: args
                                kind: listen ? CGSWaylandObjectFreeArea : CGSWaylandObjectNone object: self];
}

- (struct wl_proxy *) createSurface {
    union wl_argument args[1] = {{.o = NULL}};
    return [self create: &wl_surface_interface from: _connection->_compositor opcode: WP_COMPOSITOR_CREATE_SURFACE
              arguments: args listen: NO];
}

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection output: (struct wl_proxy *) output {
    if ((self = [super init]) == nil)
        return nil;
    _connection = connection;
    for (int i = 0; i < 2; i++) {
        _surfaces[i] = [self createSurface];
        union wl_argument args[5] = {{.o = NULL}, {.o = (struct wl_object *) _surfaces[i]}, {.o = (struct wl_object *) output},
                                     {.u = WP_LAYER_BACKGROUND}, {.s = "free-area"}};
        _layerSurfaces[i] = [self create: &zwlr_layer_surface_v1_interface from: connection->_layerShell
                                  opcode: WP_LAYER_SHELL_GET_LAYER_SURFACE arguments: args listen: YES];
        union wl_argument size[2] = {{.u = 0}, {.u = 0}};
        WaylandMarshal(_layerSurfaces[i], WP_LAYER_SURFACE_SET_SIZE, NULL, 0, size);
        union wl_argument anchor[1] = {{.u = WP_LAYER_ANCHOR_TOP | WP_LAYER_ANCHOR_BOTTOM | WP_LAYER_ANCHOR_LEFT |
                                             WP_LAYER_ANCHOR_RIGHT}};
        WaylandMarshal(_layerSurfaces[i], WP_LAYER_SURFACE_SET_ANCHOR, NULL, 0, anchor);
        // -1: not moved by the zones of other surfaces, 0: kept clear of them
        union wl_argument zone[1] = {{.i = i - 1}};
        WaylandMarshal(_layerSurfaces[i], WP_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, NULL, 0, zone);
        WaylandMarshal(_surfaces[i], WP_SURFACE_COMMIT, NULL, 0, NULL);
    }
    return self;
}

- (CGRect) areaInBounds: (CGRect) bounds withMenuBars: (BOOL) hasMenuBars {
    // The new size of an output and its free area are not told together. (Sizes at a fractional scale are rounded.)
    if (fabs(_outputSize.width - bounds.size.width) > 1 || fabs(_outputSize.height - bounds.size.height) > 1)
        return CGRectZero;
    CGRect area = CGRectOffset(_area, bounds.origin.x, bounds.origin.y);
    if (hasMenuBars) {
        area.origin.y -= _menuBars;
        area.size.height += _menuBars;
    }
    return CGRectIntersection(area, bounds);
}

- (void) destroyPopup: (int) i {
    destroyProxy(&_popups[i], WP_POPUP_DESTROY);
    destroyProxy(&_popupXdgSurfaces[i], WP_XDG_SURFACE_DESTROY);
    destroyProxy(&_popupSurfaces[i], WP_SURFACE_DESTROY);
}

- (void) stop {
    [NSObject cancelPreviousPerformRequestsWithTarget: self];
    for (int i = 0; i < 2; i++) {
        [self destroyPopup: i];
        destroyProxy(&_layerSurfaces[i], WP_LAYER_SURFACE_DESTROY);
        destroyProxy(&_surfaces[i], WP_SURFACE_DESTROY);
    }
}

- (void) askForPositions {
    union wl_argument args[4] = {{.o = NULL}};
    struct wl_proxy *positioner = [self create: &xdg_positioner_interface from: _connection->_wmBase
                                        opcode: WP_WM_BASE_CREATE_POSITIONER arguments: args listen: NO];
    args[0].i = args[1].i = 1;
    WaylandMarshal(positioner, WP_POSITIONER_SET_SIZE, NULL, 0, args);
    args[0].i = args[1].i = 0;
    args[2].i = args[3].i = 1;
    WaylandMarshal(positioner, WP_POSITIONER_SET_ANCHOR_RECT, NULL, 0, args);
    args[0].i = args[1].i = kFaraway;
    WaylandMarshal(positioner, WP_POSITIONER_SET_OFFSET, NULL, 0, args);
    args[0].u = WP_POSITIONER_SLIDE_X | WP_POSITIONER_SLIDE_Y;
    WaylandMarshal(positioner, WP_POSITIONER_SET_CONSTRAINT_ADJUSTMENT, NULL, 0, args);

    [NSObject cancelPreviousPerformRequestsWithTarget: self];
    for (int i = 0; i < 2; i++) {
        [self destroyPopup: i];
        _popupSurfaces[i] = [self createSurface];
        union wl_argument surface[2] = {{.o = NULL}, {.o = (struct wl_object *) _popupSurfaces[i]}};
        _popupXdgSurfaces[i] = [self create: &xdg_surface_interface from: _connection->_wmBase
                                     opcode: WP_WM_BASE_GET_XDG_SURFACE arguments: surface listen: NO];
        union wl_argument popup[3] = {{.o = NULL}, {.o = NULL}, {.o = (struct wl_object *) positioner}};
        _popups[i] = [self create: &xdg_popup_interface from: _popupXdgSurfaces[i]
                           opcode: WP_XDG_SURFACE_GET_POPUP arguments: popup listen: YES];
        union wl_argument child[1] = {{.o = (struct wl_object *) _popups[i]}};
        WaylandMarshal(_layerSurfaces[i], WP_LAYER_SURFACE_GET_POPUP, NULL, 0, child);
        WaylandMarshal(_popupSurfaces[i], WP_SURFACE_COMMIT, NULL, 0, NULL);
    }
    destroyProxy(&positioner, WP_POSITIONER_DESTROY);
}

- (CGRect) toldArea {
    return (CGRect) {{_popupPositions[0].x - _popupPositions[1].x, _popupPositions[0].y - _popupPositions[1].y}, _sizes[1]};
}

- (CGFloat) menuBarsAbove: (CGRect) area {
    if (area.origin.y < kCGSMenuBarWindowHeight)
        return 0;
    return MIN(_CGSMenuBarWindowCount() * kCGSMenuBarWindowHeight, area.origin.y);
}

- (void) update {
    CGRect area = [self toldArea];
    CGFloat menuBars = [self menuBarsAbove: area];
    BOOL outputChanged = !CGSizeEqualToSize(_outputSize, _sizes[0]);
    if (!outputChanged && CGRectEqualToRect(area, _area) && menuBars == _menuBars)
        return;
    @synchronized (_connection) {
        _outputSize = _sizes[0];
        _area = area;
        _menuBars = menuBars;
        [_connection invalidateScreens];
    }
    id observer = [CGSConnection nativeObserver];
    if (outputChanged && [observer respondsToSelector: @selector(nativeConnectionDisplayFreeAreaKnown)])
        [observer nativeConnectionDisplayFreeAreaKnown];
}

// While the menu bar goes from one process to another, or a process with one ends, the space and the count of the bars change
// a moment apart. A new top edge of what the panels leave free is believed when it comes out twice.
- (void) checkTop {
    CGRect area = [self toldArea];
    CGFloat top = area.origin.y - [self menuBarsAbove: area];
    if (top == _area.origin.y - _menuBars || top == _nextTop) {
        [self update];
        return;
    }
    _nextTop = top;
    [self checkTopLater];
}

- (void) checkTopLater {
    [self performSelector: @selector(checkTop) withObject: nil afterDelay: 0.25
                  inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) popup: (int) i isAt: (CGPoint) position {
    [self destroyPopup: i];
    _popupPositions[i] = position;
    // Both are needed, and a compositor that left them where they asked to be has not told anything.
    if (i == 0 || position.x == kFaraway || position.y == kFaraway)
        return;
    [NSObject cancelPreviousPerformRequestsWithTarget: self];
    _nextTop = -1;
    // The same as before says nothing about the count: wlroots repeats itself when a bar is made, before it has space.
    CGRect area = [self toldArea];
    if (CGRectEqualToRect(area, _area) && CGSizeEqualToSize(_sizes[0], _outputSize))
        return;
    if (area.origin.x != _area.origin.x || area.size.width != _area.size.width || CGRectGetMaxY(area) != CGRectGetMaxY(_area))
        [self update];
    [self checkTopLater];
}

- (void) handleEvent: (uint32_t) opcode proxy: (struct wl_proxy *) proxy arguments: (union wl_argument *) args {
    if (proxy == _popups[0] || proxy == _popups[1]) {
        if (opcode == WP_POPUP_EV_CONFIGURE)
            [self popup: proxy == _popups[1] isAt: CGPointMake(args[0].i, args[1].i)];
    } else if (opcode == WP_LAYER_SURFACE_EV_CLOSED) {
        // The output is going away.
        [self stop];
    } else {
        union wl_argument ack[1] = {{.u = args[0].u}};
        WaylandMarshal(proxy, WP_LAYER_SURFACE_ACK_CONFIGURE, NULL, 0, ack);
        _sizes[proxy == _layerSurfaces[1]] = CGSizeMake(args[1].u, args[2].u);
        if (_sizes[0].width > 0 && _sizes[1].width > 0)
            [self askForPositions];
    }
}

@end
