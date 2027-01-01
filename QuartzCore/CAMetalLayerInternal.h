/*
 * This file is part of Darling.
 *
 * Copyright (C) 2022 Darling developers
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

#import <QuartzCore/CAMetalLayer.h>

#import <OpenGL/gl.h>
#import <OpenGL/CGLTypes.h>

#import <QuartzCore/CAMetalLayerSurface.h>

#include <memory>
#include <array>
#include <atomic>
#include <condition_variable>
#include <mutex>
#include <unordered_map>

#import <dispatch/dispatch.h>

#include "CAMetalPresentationScheduler.h"

class CAMetalDrawableActual;
class CAMetalDrawableBase;

namespace IndiumKit {
	class Layer;
};

@interface CAMetalLayerInternal : CAMetalLayer {
	id<MTLDevice> _device;
	MTLPixelFormat _pixelFormat;
	CGColorSpaceRef _colorspace;
	// whether the application assigned the colorspace, which a later pixelFormat then leaves alone
	BOOL _colorspaceAssigned;
	BOOL _framebufferOnly;
	CGSize _drawableSize;
	BOOL _drawableSizeExplicitlySet;
	BOOL _presentsWithTransaction;
	BOOL _displaySyncEnabled;
	BOOL _wantsExtendedDynamicRangeContent;
	CAEDRMetadata* _EDRMetadata;
	NSUInteger _maximumDrawableCount;
	BOOL _allowsNextDrawableTimeout;
	NSDictionary* _developerHUDProperties;

	std::array<std::shared_ptr<CAMetalDrawableActual>, 3> _drawables;
	std::array<NSUInteger, 3> _queuedDrawables;
	NSUInteger _queuedDrawableCount;
	// how many queued presents the render passes have taken, under _drawableCondition
	NSUInteger _takenPresentCount;
	uint8_t _usableDrawablesBitmap;
	NSCondition* _drawableCondition;
	// Hidden composited drawables do not reach the display's pacing. Guarded by _drawableCondition.
	CFTimeInterval _hiddenDrawableInterval;
	CFTimeInterval _lastHiddenDrawableTime;
	// YES while the main thread waits for a drawable in -nextDrawable; guarded by _drawableCondition.
	BOOL _mainThreadWaitingForDrawable;
	std::shared_ptr<CAMetalDrawableActual> _lastPresentedDrawable;
	// The last frame presented while the layer was in no window, and the serial queue that reports such frames as
	// dropped; guarded by _drawableCondition.
	std::shared_ptr<CAMetalDrawableActual> _frameWithoutWindow;
	dispatch_queue_t _dropQueue;

	GLuint _tex;
	// Whether _tex holds a frame: a texture that was just made reads as magenta on some drivers (Asahi, Mesa), and is
	// not drawn until a drawable was copied into it.
	BOOL _texWritten;
	// The layer came into its window with a frame that was presented before. Its own plane would be empty until the
	// next present, so such a layer is composited until its drawables change size or it leaves the window.
	BOOL _showsFrameFromBefore;

	// Whether the drawables share their images with GL as DMA-BUFs (CAMetalZeroCopy.h): when the path is turned off, the
	// next render pass makes them again for the CPU path.
	BOOL _drawablesUseDMABuf;
	// The colours at the quadrant centres of the last composited frame, and how many frames were sampled; only filled
	// with the CAMetalLayerZeroCopyTestVerify default (a test default: honoured with the zero-copy flag off too, as it only samples). Guarded by @synchronized(self).
	uint32_t _compositedSamples[4];
	uint64_t _compositedSampleCount;

	// the GL context _glImportsSemaphores was found for
	CGLContextObj _semaphoreProbeContext;
	BOOL _glImportsSemaphores;

	// For a subclass of CAMetalLayer, which is the layer in the tree while this one does its Metal work: that
	// layer (weak). nil where this layer is in the tree itself.
	CAMetalLayer* _owner;

	// Presenting through a Vulkan swapchain on a native window instead of through the layer context's
	// OpenGL rendering: the swapchain's layer (null in the OpenGL mode), the provider of the native
	// surface it presents to, that surface, and where it was last placed. Guarded by @synchronized(self).
	std::shared_ptr<IndiumKit::Layer> _swapchainLayer;
	// the colorspace and extended dynamic range setting the swapchain was last given
	uint8_t _swapchainColorSpace; // an IndiumKit::ColorSpace
	BOOL _swapchainExtendedDynamicRange;
	// The time between drawables where the swapchain itself does not wait for the display, else 0, and the time
	// from which the next may be handed out. Guarded by _drawableCondition.
	CFTimeInterval _swapchainFrameInterval;
	CFTimeInterval _swapchainNextFrameTime;
	id<CAMetalLayerSurfaceProvider> _surfaceProvider;
	CANativeSurface _nativeSurface;
	CGRect _surfaceFrame;
	// Drawables handed out and not presented yet, and the next drawable ID; guarded by _drawableCondition.
	NSUInteger _swapchainOutstanding;
	NSUInteger _nextSwapchainDrawableID;
	// The window and device a swapchain could not be made for; not tried again until either changes.
	id _refusedSubwindow;
	id _refusedDevice;
	// The window and device the last render pass looked for a swapchain with, and whether the layer
	// could be shown on its own plane then.
	id _attemptedSubwindow;
	id _attemptedDevice;
	BOOL _attemptedPlane;
	// Whether the layer, where it is in its tree, may be shown on a native surface of its own above the
	// composited tree (CALayerCanPresentOnOwnPlane). Decided by every render pass, on the main thread.
	BOOL _planeAllowed;

	std::mutex _presentationMutex;
	std::condition_variable _presentationCondition;
	std::unique_ptr<CAMetalPresentationScheduler> _presentationScheduler;
	std::unordered_map<uint64_t, std::shared_ptr<CAMetalDrawableBase>> _scheduledPresentations;
	uint64_t _nextPresentationToken;
	std::atomic<uint64_t> _presentationEpoch;
	dispatch_source_t _presentationTimer;
	CFTimeInterval _armedPresentationDeadline;
}

- (id<CAMetalDrawable>)nextDrawableForLayer: (CAMetalLayer*)layer;
- (void)setOwner: (CAMetalLayer*)owner;
- (void)setHiddenDrawableRefreshRate: (uint32_t)millihertz;
- (void)queuePresent: (CAMetalDrawableActual*)drawable;
- (void)releaseDrawable: (CAMetalDrawableActual*)drawable;
// A drawable from the swapchain is no longer in use.
- (void)releaseSwapchainDrawable;
// Whether the layer presents through a swapchain on a native window.
- (BOOL)presentsThroughSwapchain;
- (CALayer*)layerInTree;

- (uint64_t)presentationEpoch;
- (uint64_t)scheduleDrawable: (std::shared_ptr<CAMetalDrawableBase>)drawable
                      timing: (CAMetalPresentationScheduler::Timing)timing
                       value: (CFTimeInterval)value
                       ready: (BOOL)ready;
- (void)presentationReady: (uint64_t)token;
- (void)cancelPresentation: (uint64_t)token;
- (void)presentationFinished: (uint64_t)token time: (CFTimeInterval)time;
- (void)finishCompositedPresent: (BOOL)displayed;
- (void)dropQueuedPresents;

- (BOOL)hasQueuedDrawables;

- (void)prepareRender;

// For tests: the RGBA bytes (red in the low byte) of the layer's last composited frame at the centres of its four
// quadrants (top left, top right, bottom left, bottom right) and the number of frames sampled, or NO when there is none
// (CAMetalLayerZeroCopyTestVerify is not set or nothing was composited yet).
- (BOOL)copyCompositedSamples: (uint32_t*)samples count: (uint64_t*)count;

@end

@interface CAMetalLayer (DARLING_INTERNAL)
- (void)prepareRender;
- (BOOL)hasQueuedDrawables;
@end
