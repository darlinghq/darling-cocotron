// Copyright (C) 2026 Darling contributors
//
// The part of an output that the desktop's panels leave free. No protocol tells it, but where the compositor offers
// wlr-layer-shell, a layer surface anchored to all edges with exclusive zone 0 is given the size of it, again on every
// change, without ever being mapped; one with zone -1 is given the size of the whole output. The place of the free area
// follows from two pop-ups that ask for the same faraway point, one relative to each surface: the compositor moves both to
// the same place, so the positions it answers with differ by the way from the output's corner to the free area.

#import "CGSConnectionWayland.h"

@interface CGSWaylandFreeArea : NSObject {
    CGSConnectionWayland *_connection; // not retained: the connection owns this object
    // 0: over the whole output, 1: over the free area; the pop-ups only while their answer is awaited
    struct wl_proxy *_surfaces[2], *_layerSurfaces[2];
    struct wl_proxy *_popupSurfaces[2], *_popupXdgSurfaces[2], *_popups[2];
    CGPoint _popupPositions[2];
    CGSize _sizes[2];
    // What was made of the answers: the size of the output, the free area in it (y down), and how much of what is reserved
    // above it is for menu bars of this system.
    CGSize _outputSize;
    CGRect _area;
    CGFloat _menuBars;
    CGFloat _nextTop; // a new top edge that came out once, or -1
}

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection output: (struct wl_proxy *) output;
// The free area of the output, whose bounds are given, or an empty rectangle while it is not known. The menu bars of this
// system reserve their space the way a panel does: for the output they are on, their height is given back.
- (CGRect) areaInBounds: (CGRect) bounds withMenuBars: (BOOL) hasMenuBars;
- (void) handleEvent: (uint32_t) opcode proxy: (struct wl_proxy *) proxy arguments: (union wl_argument *) args;
- (void) stop;

@end
