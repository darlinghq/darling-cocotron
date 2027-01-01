/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

// Darling-specific. How a CAMetalLayer finds a native window to present to.
//
// QuartzCore sits below AppKit and does not know about windows. The window system backends
// (AppKit's X11 and Wayland ones) therefore implement CAMetalLayerSurfaceProvider on the
// subwindow object (CGSubWindow) that a layer context draws into; a CAMetalLayer whose
// context's subwindow conforms asks it for a native surface and presents to that through a
// Vulkan swapchain. When there is no provider, or the device cannot present to the
// surface, the layer presents through the layer context's OpenGL rendering instead.
//
// The layer needs a native surface whose pixels it alone draws. The provider creates one
// as a child of the subwindow, at the layer's place in the layer tree, and keeps it there
// as the layer's frame changes.

#ifdef __OBJC__

#import <CoreGraphics/CGGeometry.h>
#import <Foundation/Foundation.h>

@class CAMetalLayer;

typedef NS_ENUM(NSInteger, CANativeSurfaceKind) {
    CANativeSurfaceKindNone = 0,
    // An X11 window: display is the Display *, window the Window.
    CANativeSurfaceKindXlib = 1,
    // A Wayland surface: display is the wl_display *, surface the wl_surface *.
    CANativeSurfaceKindWayland = 2,
};

typedef struct CANativeSurface {
    CANativeSurfaceKind kind;
    void *display;
    unsigned long window;
    void *surface;
    // Size of the surface in device pixels; this is the size of the drawables
    // a Vulkan swapchain on it can give.
    CGSize pixelSize;
} CANativeSurface;

@protocol CAMetalLayerSurfaceProvider <NSObject>

// The size in device pixels that a surface covering `frame` (same coordinates as below) has.
- (CGSize) pixelSizeForMetalSurfaceFrame: (CGRect) frame;

// Creates the native surface for `layer`, covering `frame`: points, relative to
// the subwindow's content, origin at its lower left. Returns NO when none can be made.
- (BOOL) createMetalSurface: (CANativeSurface *) surface
                   forLayer: (CAMetalLayer *) layer
                      frame: (CGRect) frame;

// Moves and resizes the layer's surface; `surface` receives its new description.
// Returns NO when the layer has no surface.
- (BOOL) updateMetalSurface: (CANativeSurface *) surface
                   forLayer: (CAMetalLayer *) layer
                      frame: (CGRect) frame;

// Detaches and hides the layer's current surface from the layer mapping without
// destroying the underlying native surface object (wl_surface / X11 Window), so
// the layer can create a replacement surface while a retiring Vulkan swapchain
// still holds the old one. Called on the main thread.
- (void) detachMetalSurfaceForLayer: (CAMetalLayer *) layer;

// Thread-safe detachment of the layer pointer from provider tables/structs without
// issuing window-system calls, used before scheduling detachMetalSurface: on the
// main thread when teardown begins off the main thread (including in -dealloc).
- (void) clearMetalSurfaceLayer: (CAMetalLayer *) layer;

// Main-thread counterpart to clearMetalSurfaceLayer:, unmapping or detaching the
// native subsurface/viewport while keeping the underlying wl_surface / X11 Window alive.
- (void) detachMetalSurface: (CANativeSurface) surface;

// Destroys a previously created native surface by handle. Called on the main
// thread only after the Vulkan swapchain and VkSurfaceKHR on it are gone.
// Idempotent if the surface was already destroyed.
- (void) destroyMetalSurface: (CANativeSurface) surface;

@optional

// Whether an in-order (FIFO) present to the surface can block for as long as the surface is not shown.
// The layer then presents without waiting and paces -nextDrawable itself. NO when not implemented.
- (BOOL) metalSurfacePresentsCanStall;

@end

#endif
