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

#define GL_GLEXT_PROTOTYPES 1
#import "CAMetalLayerInternal.h"
#import "CAMetalZeroCopy.h"
#import "CAMetalDrawableInternal.h"
#import "CAEDRMetadataInternal.h"
#import <objc/runtime.h>
#import <Foundation/NSRaise.h>
#import <Metal/MTLDeviceInternal.h>
#import <QuartzCore/CALayerContext.h>
#import <CoreGraphics/CGColorSpace.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <QuartzCore/CABase.h>
#import <Metal/stubs.h>

#import <Metal/MTLDeviceInternal.h>
#import <QuartzCore/CAMetalLayerSurface.h>
#import "CALayerPlane.h"

#if DARLING_METAL_ENABLED
#include <indium-kit/layer.hpp>
#import <dispatch/dispatch.h>
#endif

#include <algorithm>
#include <atomic>
#include <mutex>
#include <optional>
#include <time.h>
#include <unordered_map>
#include <utility>
#include "CAMetalLogLimiter.h"

#import "CALayerInternal.h"

static void reportGLErrors(void) {
#if 0
	GLenum err;

	while ((err = glGetError()) != GL_NO_ERROR) {
		printf("*** OPENGL ERROR: %d ***\n", err);
	}
#endif
};

@implementation CAMetalLayer

// The device, drawables and the rest of the Metal state have no archived form.
- (void)encodeWithCoder:(NSCoder *)coder
{
	[NSException raise: NSInvalidArchiveOperationException format: @"Cannot archive %@: Metal layers cannot be archived", self];
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
	[self release];
	[NSException raise: NSInvalidUnarchiveOperationException format: @"Metal layers cannot be unarchived"];
	return nil;
}

- (void)_setMetalLayerDefaults
{
	// Unlike plain CALayers, CAMetalLayer and its subclasses are opaque by default.
	NS_EXTRA(CALayer, self)->_opaque = YES;
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		[self _setMetalLayerDefaults];
	}
	return self;
}

- (instancetype)initWithLayer:(id)layer
{
	self = [super initWithLayer:layer];
	if (self != nil) {
		[self _setMetalLayerDefaults];
	}
	return self;
}

#if DARLING_METAL_ENABLED

static const char kCAMetalLayerInternalKey = 0;

- (CAMetalLayerInternal *)_metalInternal
{
	if ([self isMemberOfClass:[CAMetalLayerInternal class]]) {
		return (CAMetalLayerInternal *)self;
	}
	CAMetalLayerInternal *internal = (CAMetalLayerInternal *)objc_getAssociatedObject(self, &kCAMetalLayerInternalKey);
	if (!internal) {
		@synchronized(self) {
			internal = (CAMetalLayerInternal *)objc_getAssociatedObject(self, &kCAMetalLayerInternalKey);
			if (!internal) {
				internal = [[CAMetalLayerInternal alloc] init];
				[internal setOwner:self];
				[internal setOpaque:[self isOpaque]];
				if (NS_EXTRA(CALayer, self)->_context) {
					[internal _setContext:NS_EXTRA(CALayer, self)->_context];
				}
				if (!CGSizeEqualToSize(NS_EXTRA(CALayer, self)->_bounds.size, CGSizeZero)) {
					[internal setBounds:NS_EXTRA(CALayer, self)->_bounds];
				}
				objc_setAssociatedObject(self, &kCAMetalLayerInternalKey, internal, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
				[internal release];
			}
		}
	}
	return internal;
}

+ (instancetype)allocWithZone: (NSZone*)zone
{
	if (self == [CAMetalLayer class]) {
		return [CAMetalLayerInternal allocWithZone: zone];
	} else {
		return [super allocWithZone: zone];
	}
}

- (void)setOpaque:(BOOL)opaque
{
	BOOL normalized = opaque ? YES : NO;
	BOOL changed = NO;
	if ([self class] != [CAMetalLayerInternal class]) {
		@synchronized(self) {
			changed = (([self isOpaque] ? YES : NO) != normalized);
			[super setOpaque:normalized];
			CAMetalLayerInternal *internal = (CAMetalLayerInternal *)objc_getAssociatedObject(self, &kCAMetalLayerInternalKey);
			if (internal) {
				NS_EXTRA(CALayer, internal)->_opaque = normalized;
			}
		}
	} else {
		changed = (([self isOpaque] ? YES : NO) != normalized);
		[super setOpaque:normalized];
	}
	if (changed) {
		[self _startContextTimer];
	}
}

- (void)setBounds:(CGRect)bounds
{
	[super setBounds:bounds];
	if ([self class] != [CAMetalLayerInternal class]) {
		CAMetalLayerInternal *internal = [self _metalInternal];
		[internal setBounds:bounds];
	}
}

- (void)_setContext:(CALayerContext *)context
{
	[super _setContext:context];
	if ([self class] != [CAMetalLayerInternal class]) {
		CAMetalLayerInternal *internal = [self _metalInternal];
		if (CGSizeEqualToSize([internal drawableSize], CGSizeZero) && !CGSizeEqualToSize(NS_EXTRA(CALayer, self)->_bounds.size, CGSizeZero)) {
			[internal setDrawableSize:NS_EXTRA(CALayer, self)->_bounds.size];
		}
		[internal _setContext:context];
	}
}

- (void)removeFromSuperlayer
{
	if ([self class] != [CAMetalLayerInternal class]) {
		[[self _metalInternal] removeFromSuperlayer];
	}
	[super removeFromSuperlayer];
}

- (void)_finishMetalPresent: (BOOL)displayed
{
	[[self _metalInternal] finishCompositedPresent: displayed];
}

- (void)_dropQueuedMetalPresents
{
	[[self _metalInternal] dropQueuedPresents];
}

- (void)_setHiddenDrawableRefreshRate: (uint32_t)millihertz
{
	CAMetalLayerInternal* internal = [self isMemberOfClass: [CAMetalLayerInternal class]]
		? (CAMetalLayerInternal*)self : objc_getAssociatedObject(self, &kCAMetalLayerInternalKey);
	[internal setHiddenDrawableRefreshRate: millihertz];
}

// Darling's own, which its tests ask: whether the layer is shown on a native surface of its own.
- (BOOL)presentsThroughSwapchain
{
	return [[self _metalInternal] presentsThroughSwapchain];
}

- (void)prepareRender
{
	if ([self class] != [CAMetalLayerInternal class]) {
		[[self _metalInternal] prepareRender];
	}
}

- (BOOL)hasQueuedDrawables
{
	if ([self class] != [CAMetalLayerInternal class]) {
		return [[self _metalInternal] hasQueuedDrawables];
	}
	return NO;
}

- (BOOL)_drawLayerContents:(CGRect)bounds opacity:(CGFloat)opacity flipped:(BOOL)flipped
{
	if ([self class] != [CAMetalLayerInternal class]) {
		return [[self _metalInternal] _drawLayerContents:bounds opacity:opacity flipped:flipped];
	}
	return NO;
}

- (unsigned long)_drawnContentsState
{
	if ([self class] != [CAMetalLayerInternal class]) {
		return [[self _metalInternal] _drawnContentsState];
	}
	return 0;
}

- (BOOL)_drawLayerContents:(CGRect)bounds opacity:(CGFloat)opacity
{
	return [self _drawLayerContents:bounds opacity:opacity flipped:NO];
}

- (NSNumber *)_textureId
{
	if ([self class] != [CAMetalLayerInternal class]) {
		return [[self _metalInternal] _textureId];
	}
	return nil;
}

// As for any layer, a delegate that implements -displayLayer: does the whole job of -display.
- (void)display
{
	id delegate = [self delegate];
	if ([delegate respondsToSelector:@selector(displayLayer:)]) {
		[delegate displayLayer:self];
		return;
	}
	if ([self class] != [CAMetalLayerInternal class]) {
		[[self _metalInternal] display];
	} else {
		[super display];
	}
}

- (id<MTLDevice>)device
{
	return [[self _metalInternal] device];
}

- (void)setDevice: (id<MTLDevice>)device
{
	[[self _metalInternal] setDevice:device];
}

- (id<MTLDevice>)preferredDevice
{
	return [[self _metalInternal] preferredDevice];
}

- (MTLPixelFormat)pixelFormat
{
	return [[self _metalInternal] pixelFormat];
}

- (void)setPixelFormat: (MTLPixelFormat)pixelFormat
{
	[[self _metalInternal] setPixelFormat:pixelFormat];
}

- (CGColorSpaceRef)colorspace
{
	return [[self _metalInternal] colorspace];
}

- (void)setColorspace: (CGColorSpaceRef)colorspace
{
	[[self _metalInternal] setColorspace:colorspace];
}

- (BOOL)framebufferOnly
{
	return [[self _metalInternal] framebufferOnly];
}

- (void)setFramebufferOnly: (BOOL)framebufferOnly
{
	[[self _metalInternal] setFramebufferOnly:framebufferOnly];
}

- (CGSize)drawableSize
{
	return [[self _metalInternal] drawableSize];
}

- (void)setDrawableSize: (CGSize)drawableSize
{
	[[self _metalInternal] setDrawableSize:drawableSize];
}

- (BOOL)presentsWithTransaction
{
	return [[self _metalInternal] presentsWithTransaction];
}

- (void)setPresentsWithTransaction: (BOOL)presentsWithTransaction
{
	[[self _metalInternal] setPresentsWithTransaction:presentsWithTransaction];
}

- (BOOL)displaySyncEnabled
{
	return [[self _metalInternal] displaySyncEnabled];
}

- (void)setDisplaySyncEnabled: (BOOL)displaySyncEnabled
{
	[[self _metalInternal] setDisplaySyncEnabled:displaySyncEnabled];
}

- (BOOL)wantsExtendedDynamicRangeContent
{
	return [[self _metalInternal] wantsExtendedDynamicRangeContent];
}

- (void)setWantsExtendedDynamicRangeContent: (BOOL)wantsExtendedDynamicRangeContent
{
	[[self _metalInternal] setWantsExtendedDynamicRangeContent:wantsExtendedDynamicRangeContent];
}

- (CAEDRMetadata*)EDRMetadata
{
	return [[self _metalInternal] EDRMetadata];
}

- (void)setEDRMetadata: (CAEDRMetadata*)EDRMetadata
{
	[[self _metalInternal] setEDRMetadata:EDRMetadata];
}

- (NSUInteger)maximumDrawableCount
{
	return [[self _metalInternal] maximumDrawableCount];
}

- (void)setMaximumDrawableCount: (NSUInteger)maximumDrawableCount
{
	[[self _metalInternal] setMaximumDrawableCount:maximumDrawableCount];
}

- (BOOL)allowsNextDrawableTimeout
{
	return [[self _metalInternal] allowsNextDrawableTimeout];
}

- (void)setAllowsNextDrawableTimeout: (BOOL)allowsNextDrawableTimeout
{
	[[self _metalInternal] setAllowsNextDrawableTimeout:allowsNextDrawableTimeout];
}

- (NSDictionary*)developerHUDProperties
{
	return [[self _metalInternal] developerHUDProperties];
}

- (void)setDeveloperHUDProperties: (NSDictionary*)developerHUDProperties
{
	[[self _metalInternal] setDeveloperHUDProperties:developerHUDProperties];
}

- (id<CAMetalDrawable>)nextDrawable
{
	return [[self _metalInternal] nextDrawableForLayer: self];
}

// The drawables need no residency calls here, so the set has nothing in it; an application adds it to
// its queue as it would the real one.
- (id<MTLResidencySet>)residencySet
{
	static const char key = 0;
	id<MTLResidencySet> set = nil;

	@synchronized(self) {
		set = objc_getAssociatedObject(self, &key);
		if (set == nil && self.device != nil) {
			set = [self.device newResidencySetWithDescriptor: [[MTLResidencySetDescriptor new] autorelease] error: NULL];
			objc_setAssociatedObject(self, &key, set, OBJC_ASSOCIATION_RETAIN);
			[set release];
		}
	}
	return set;
}

#else

// Without Metal the accessors are forwarded like every other method; leave
// them to the runtime so that no instance variables are synthesized for them,
// which would clash with those of CAMetalLayerInternal.
@dynamic device, preferredDevice, pixelFormat, colorspace, framebufferOnly, drawableSize,
	presentsWithTransaction, displaySyncEnabled, wantsExtendedDynamicRangeContent, EDRMetadata,
	maximumDrawableCount, allowsNextDrawableTimeout, developerHUDProperties, residencySet;

MTL_UNSUPPORTED_CLASS

#endif

@end


#if DARLING_METAL_ENABLED

namespace {

struct DeferredProviderSurfaceCall {
	id<CAMetalLayerSurfaceProvider> provider;
	CANativeSurface surface;
	bool destroy;
};

void dispatchMainProvider(id<CAMetalLayerSurfaceProvider> provider, CANativeSurface surface, bool destroy) {
	if (provider == nil) {
		return;
	}
	if ([NSThread isMainThread]) {
		if (destroy) {
			[provider destroyMetalSurface: surface];
		} else {
			[provider detachMetalSurface: surface];
		}
		[provider release];
	} else {
		auto* ctx = new DeferredProviderSurfaceCall { provider, surface, destroy };
		dispatch_async_f(dispatch_get_main_queue(), ctx, [](void* raw) {
			NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
			auto* c = static_cast<DeferredProviderSurfaceCall*>(raw);
			if (c->destroy) {
				[c->provider destroyMetalSurface: c->surface];
			} else {
				[c->provider detachMetalSurface: c->surface];
			}
			[c->provider release];
			delete c;
			[pool release];
		});
	}
}

std::mutex& swapchainMutexMapLock() {
	static auto* m = new std::mutex;
	return *m;
}

std::unordered_map<const void*, std::shared_ptr<std::recursive_mutex>>& swapchainMutexMap() {
	static auto* map = new std::unordered_map<const void*, std::shared_ptr<std::recursive_mutex>>;
	return *map;
}

std::shared_ptr<std::recursive_mutex> swapchainTransitionMutex(const void* layer) {
	std::lock_guard<std::mutex> guard(swapchainMutexMapLock());
	auto& slot = swapchainMutexMap()[layer];
	if (!slot) {
		slot = std::make_shared<std::recursive_mutex>();
	}
	return slot;
}

void eraseSwapchainTransitionMutex(const void* layer) {
	std::lock_guard<std::mutex> guard(swapchainMutexMapLock());
	swapchainMutexMap().erase(layer);
}

struct CAMetalNativeSurfaceOwner {
	id<CAMetalLayerSurfaceProvider> provider;
	CANativeSurface surface;
	std::atomic<bool> armed { true };

	CAMetalNativeSurfaceOwner(id<CAMetalLayerSurfaceProvider> p, CANativeSurface s)
		: provider([p retain]), surface(s)
	{}

	CAMetalNativeSurfaceOwner(const CAMetalNativeSurfaceOwner&) = delete;
	CAMetalNativeSurfaceOwner& operator=(const CAMetalNativeSurfaceOwner&) = delete;

	void releaseSurface() {
		if (!armed.exchange(false, std::memory_order_acq_rel)) {
			return;
		}
		id<CAMetalLayerSurfaceProvider> p = provider;
		provider = nil;
		dispatchMainProvider(p, surface, true);
	}

	~CAMetalNativeSurfaceOwner() {
		releaseSurface();
	}
};

struct ObjCReleaseGuard {
	id obj;
	~ObjCReleaseGuard() {
		[obj release];
	}
};

// Makes a GL context current and keeps it bound to this thread until the end of the scope. A context that other threads
// use as well stays bound between two GL calls only inside CGLLockContext, and is bound by the first call, not before.
struct GLContextHold {
	CGLContextObj context;
	CGLContextObj previous;

	explicit GLContextHold(CGLContextObj glContext) : context(CGLRetainContext(glContext)), previous(CGLGetCurrentContext()) {
		CGLLockContext(context);
		CGLSetCurrentContext(context);
		glGetError();
	}
	~GLContextHold() {
		CGLSetCurrentContext(previous);
		CGLUnlockContext(context);
		CGLReleaseContext(context);
	}
	GLContextHold(const GLContextHold&) = delete;
	GLContextHold& operator=(const GLContextHold&) = delete;
};

} // namespace

static Indium::PixelFormat indiumPixelFormat(MTLPixelFormat pixelFormat) {
	switch (pixelFormat) {
		case MTLPixelFormatBGRA8Unorm:      return Indium::PixelFormat::BGRA8Unorm;
		case MTLPixelFormatBGRA8Unorm_sRGB: return Indium::PixelFormat::BGRA8Unorm_sRGB;
		case MTLPixelFormatRGBA16Float:     return Indium::PixelFormat::RGBA16Float;
		case MTLPixelFormatRGB10A2Unorm:    return Indium::PixelFormat::RGB10A2Unorm;
		case MTLPixelFormatBGR10A2Unorm:    return Indium::PixelFormat::BGR10A2Unorm;
		case MTLPixelFormatBGRA10_XR:       return Indium::PixelFormat::BGRA10_XR;
		case MTLPixelFormatBGRA10_XR_sRGB:  return Indium::PixelFormat::BGRA10_XR_sRGB;
		case MTLPixelFormatBGR10_XR:        return Indium::PixelFormat::BGR10_XR;
		case MTLPixelFormatBGR10_XR_sRGB:   return Indium::PixelFormat::BGR10_XR_sRGB;
		default:                            return Indium::PixelFormat::Invalid;
	}
};

static IndiumKit::HdrTransferFunction hdrTransferFunctionForColorSpace(CGColorSpaceRef space) {
	if (space == nullptr) {
		return IndiumKit::HdrTransferFunction::None;
	}
	if (CGColorSpaceIsHLGBased(space)) {
		return IndiumKit::HdrTransferFunction::HLG;
	}
	if (CGColorSpaceUsesITUR_2100TF(space)) {
		return IndiumKit::HdrTransferFunction::PQ;
	}
	return IndiumKit::HdrTransferFunction::None;
}

// The color space of a layer's swapchain, from the layer's colorspace: the names that mean sRGB primaries or the
// linear light of Display P3 or BT.2020 (with or without the extended range); anything else, and no colorspace,
// is presented as sRGB, as before colorspaces were passed on. The gamut of a Display P3 or BT.2020 colorspace
// that is not linear is not converted either.
static IndiumKit::ColorSpace indiumColorSpace(CGColorSpaceRef space) {
	if (space == nullptr) {
		return IndiumKit::ColorSpace::SRGB;
	}
	CFStringRef name = CGColorSpaceCopyName(space);
	IndiumKit::ColorSpace result = IndiumKit::ColorSpace::SRGB;
	if (name != nullptr) {
		auto is = [&](CFStringRef other) { return CFEqual(name, other); };
		if (is(kCGColorSpaceExtendedSRGB)) {
			result = IndiumKit::ColorSpace::ExtendedSRGB;
		} else if (is(kCGColorSpaceExtendedLinearSRGB) || is(kCGColorSpaceLinearSRGB)) {
			result = IndiumKit::ColorSpace::ExtendedLinearSRGB;
		} else if (is(kCGColorSpaceExtendedLinearDisplayP3) || is(kCGColorSpaceLinearDisplayP3)) {
			result = IndiumKit::ColorSpace::ExtendedLinearDisplayP3;
		} else if (is(kCGColorSpaceExtendedLinearITUR_2020) || is(kCGColorSpaceLinearITUR_2020)) {
			result = IndiumKit::ColorSpace::ExtendedLinearITUR2020;
		}
		CFRelease(name);
	}
	return result;
}

// Whether the values of a layer with this colorspace are linear light, which a composited 8-bit copy has to encode.
static BOOL colorspaceIsLinearLight(CGColorSpaceRef space) {
	IndiumKit::ColorSpace result = indiumColorSpace(space);
	return result == IndiumKit::ColorSpace::ExtendedLinearSRGB || result == IndiumKit::ColorSpace::ExtendedLinearDisplayP3
	    || result == IndiumKit::ColorSpace::ExtendedLinearITUR2020;
}

// Gives a swapchain the layer's pixel format and color space. Each is checked against the other's current value, so the
// order that is valid for the swapchain's current settings is the one that works.
static BOOL configureSwapchain(IndiumKit::Layer& swapchain, Indium::PixelFormat pixelFormat, IndiumKit::ColorSpace space, BOOL extendedDynamicRange) {
	if (swapchain.setColorSpace(space, extendedDynamicRange) && swapchain.setPixelFormat(pixelFormat)) {
		return YES;
	}
	return swapchain.setPixelFormat(pixelFormat) && swapchain.setColorSpace(space, extendedDynamicRange);
}

// The swapchain takes chromaticities as CIE xy and luminances in nits; CAEDRMetadata hands them over in
// the units of CAEDRHDRDescription (xy times a million, minimum luminance times ten thousand).
static IndiumKit::HdrMetadata indiumHdrMetadata(CAEDRMetadata* edrMetadata, CGColorSpaceRef colorspace) {
	IndiumKit::HdrMetadata metadata;

	if (edrMetadata == nil) {
		// An HDR colorspace without EDR metadata still describes the transfer function of the pixels;
		// the unknown metadata values are left as zero, which Vulkan treats as unknown as well.
		metadata.transfer = hdrTransferFunctionForColorSpace(colorspace);
		return metadata;
	}

	CAEDRHDRDescription hdr = {};
	[edrMetadata copyHDRDescription: &hdr];
	if (hdr.transfer == CAEDRTransferHDR10) {
		metadata.transfer = IndiumKit::HdrTransferFunction::PQ;
	} else if (hdr.transfer == CAEDRTransferHLG) {
		// Vulkan's HdrMetadataEXT has no ambient viewing environment fields; the transfer function
		// carried by the swapchain's color space is what matters for HLG presentation.
		metadata.transfer = IndiumKit::HdrTransferFunction::HLG;
	} else {
		metadata.transfer = hdrTransferFunctionForColorSpace(colorspace);
	}
	if (hdr.hasMasteringDisplayPrimaries) {
		const int32_t* p = hdr.masteringDisplayPrimaries;
		metadata.displayPrimaryRed = { p[0] / 1e6f, p[1] / 1e6f };
		metadata.displayPrimaryGreen = { p[2] / 1e6f, p[3] / 1e6f };
		metadata.displayPrimaryBlue = { p[4] / 1e6f, p[5] / 1e6f };
		metadata.whitePoint = { p[6] / 1e6f, p[7] / 1e6f };
	}
	if (hdr.hasMasteringLuminance) {
		metadata.maxLuminance = float(hdr.masteringMaxLuminance);
		metadata.minLuminance = hdr.masteringMinLuminance / 10000.0f;
	}
	if (hdr.hasMaxCLL) {
		metadata.maxContentLightLevel = float(hdr.maxCLL);
	}
	if (hdr.hasMaxFALL) {
		metadata.maxFrameAverageLightLevel = float(hdr.maxFALL);
	}
	return metadata;
}

// CAMetalLayerForceOpenGL makes every Metal layer present through the layer context's OpenGL
// rendering even where it could present through a swapchain on its own native window. The
// application's own value wins; otherwise the user's org.darlinghq.QuartzCore domain decides, so
// it can be set for all applications. NO when unset. Read once per process.
static BOOL forcesOpenGLPresentation(void) {
	static BOOL value;
	static dispatch_once_t once;

	dispatch_once(&once, ^{
		CFStringRef key = CFSTR("CAMetalLayerForceOpenGL");
		Boolean valid = false;
		Boolean flag = CFPreferencesGetAppBooleanValue(key, kCFPreferencesCurrentApplication, &valid);

		if (!valid)
			flag = CFPreferencesGetAppBooleanValue(key, CFSTR("org.darlinghq.QuartzCore"), &valid);
		value = valid && flag;
	});
	return value;
}

#endif

static CFTimeInterval displayFrameInterval(void) {
	double rate = 0;
	CGDisplayModeRef mode = CGDisplayCopyDisplayMode(CGMainDisplayID());

	if (mode != NULL) {
		rate = CGDisplayModeGetRefreshRate(mode);
		CGDisplayModeRelease(mode);
	}
	return 1.0 / (rate > 0 && isfinite(rate) ? rate : 60.0);
}

// The dispatch source holds the weak reference until its handler has finished.
struct CAMetalPresentationTimerTarget {
	CAMetalLayerInternal* layer = nil;

	explicit CAMetalPresentationTimerTarget(CAMetalLayerInternal* target) { objc_storeWeak(&layer, target); }
	~CAMetalPresentationTimerTarget() { objc_storeWeak(&layer, nil); }
};

@interface CAMetalLayerInternal (PresentationScheduling)
- (void)presentationTimerFired;
- (void)cancelScheduledPresentations;
- (void)armPresentationTimerLocked;
- (void)submitScheduledDrawable: (std::shared_ptr<CAMetalDrawableBase>)drawable token: (uint64_t)token;
@end

@implementation CAMetalLayerInternal

#if DARLING_METAL_ENABLED

@synthesize presentsWithTransaction = _presentsWithTransaction;
@synthesize displaySyncEnabled = _displaySyncEnabled;
@synthesize allowsNextDrawableTimeout = _allowsNextDrawableTimeout;

@synthesize developerHUDProperties = _developerHUDProperties;

// TODO: use CGL here instead of direct OpenGL calls
//       (once we CGL-ify the rest of QuartzCore)

- (void)_setMetalInternalDefaults
{
	_pixelFormat = MTLPixelFormatBGRA8Unorm;
	_framebufferOnly = YES;
	_drawableSize = NS_EXTRA(CALayer, self)->_bounds.size; // TODO: multiply by contentsScale, once we add that to CALayer
	_displaySyncEnabled = YES;
	_maximumDrawableCount = 3;
	_allowsNextDrawableTimeout = YES;
	_developerHUDProperties = [NSDictionary new];

	_drawableCondition = [NSCondition new];
	_presentationScheduler = std::make_unique<CAMetalPresentationScheduler>();
	_nextPresentationToken = 1;
	_presentationEpoch = 0;
	_armedPresentationDeadline = CAMetalPresentationScheduler::noDeadline();
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		[self _setMetalInternalDefaults];
	}
	return self;
}

- (instancetype)initWithLayer:(id)layer
{
	self = [super initWithLayer:layer];
	if (self != nil) {
		[self _setMetalInternalDefaults];
	}
	return self;
}

- (void)dealloc
{
	if (_presentationTimer != NULL) {
		dispatch_source_cancel(_presentationTimer);
		dispatch_release(_presentationTimer);
		_presentationTimer = NULL;
	}
	auto dropped = std::move(_scheduledPresentations);
	for (const auto& entry : dropped) {
		entry.second->drop();
	}
	[self tearDownSwapchain];
	eraseSwapchainTransitionMutex(self);
	objc_storeWeak(&_owner, nil);
	[_device release];
	if (_colorspace) {
		CGColorSpaceRelease(_colorspace);
	}
	[_EDRMetadata release];
	[_developerHUDProperties release];
	[_drawableCondition release];
	if (_dropQueue != NULL) {
		dispatch_release(_dropQueue);
	}

	reportGLErrors();
	if (_tex != 0) {
		glDeleteTextures(1, &_tex);
		reportGLErrors();
	}

	[super dealloc];
}

//
// properties
//

- (id<MTLDevice>)device
{
	return [[_device retain] autorelease];
}

- (void)setDevice: (id<MTLDevice>)device
{
	if (_device == device) {
		return;
	}
	id<MTLDevice> old = _device;
	_device = [device retain];
	[old release];
	[self recreateDrawables];
}

- (id<MTLDevice>)preferredDevice
{
	return [MTLCreateSystemDefaultDevice() autorelease];
}

- (MTLPixelFormat)pixelFormat
{
	return _pixelFormat;
}

// The name of the colorspace setting a pixel format gives a layer, or NULL for a format that sets none.
static CFStringRef defaultColorspaceName(MTLPixelFormat pixelFormat)
{
	switch (pixelFormat) {
		case MTLPixelFormatBGRA10_XR:
		case MTLPixelFormatBGRA10_XR_sRGB:
		case MTLPixelFormatBGR10_XR:
		case MTLPixelFormatBGR10_XR_sRGB:
			return kCGColorSpaceExtendedSRGB;
		case MTLPixelFormatRGBA16Float:
			return kCGColorSpaceExtendedLinearSRGB;
		case MTLPixelFormatBGRA8Unorm:
		case MTLPixelFormatRGB10A2Unorm:
			return kCGColorSpaceSRGB;
		default:
			return NULL;
	}
}

- (void)setPixelFormat: (MTLPixelFormat)pixelFormat
{
	_pixelFormat = pixelFormat;
	// QUIRK: setting pixelFormat sets the layer's colorspace to the default of that format (ExtendedSRGB for the four extended-range
	// formats, ExtendedLinearSRGB for RGBA16Float, SRGB for BGRA8Unorm and RGB10A2Unorm), also when it changes from one format to another,
	// unless the application assigned a non-nil colorspace (even one equal to a default), which every later pixelFormat keeps, whether it
	// was assigned before or after the first pixelFormat; assigning nil reads nil at once and the next pixelFormat applies the default
	// again. A new layer has none, and wantsExtendedDynamicRangeContent never changes it. Not documented. Evidence: black-box
	// observation on macOS 27.0.1 arm64 (tier 2). Test: tests/quartzcore-metal-layer-colorspace.m
	CFStringRef name = defaultColorspaceName(pixelFormat);
	@synchronized(self) {
		if (name != NULL && !_colorspaceAssigned) {
			CGColorSpaceRef space = CGColorSpaceCreateWithName(name);
			if (space != NULL) {
				CGColorSpaceRef old = _colorspace;
				_colorspace = space;
				if (old) CGColorSpaceRelease(old);
			}
		}
	}
	[self recreateDrawables];
}

- (CGColorSpaceRef)colorspace
{
	// TODO: retain and autorelease this? it's technically an objc object
	return _colorspace;
}

- (void)setColorspace: (CGColorSpaceRef)colorspace
{
	BOOL changed = NO;
	@synchronized(self) {
		_colorspaceAssigned = colorspace != NULL;
		BOOL equal = _colorspace == colorspace ||
		             (_colorspace != NULL && colorspace != NULL && CFEqual(_colorspace, colorspace));
		if (!equal) {
			CGColorSpaceRef old = _colorspace;
			_colorspace = CGColorSpaceRetain(colorspace);
			if (old) CGColorSpaceRelease(old);
			changed = YES;
		}
	}
	if (changed) {
		[self recreateDrawables];
	}
}

- (BOOL)wantsExtendedDynamicRangeContent
{
	@synchronized(self) {
		return _wantsExtendedDynamicRangeContent;
	}
}

- (CAEDRMetadata *)EDRMetadata
{
	@synchronized(self) {
		return [[_EDRMetadata retain] autorelease];
	}
}

- (void)setWantsExtendedDynamicRangeContent: (BOOL)wants
{
	BOOL changed = NO;
	@synchronized(self) {
		if (_wantsExtendedDynamicRangeContent != wants) {
			_wantsExtendedDynamicRangeContent = wants;
			changed = YES;
		}
	}
	if (changed) {
		[self recreateDrawables];
	}
}

- (void)setEDRMetadata: (CAEDRMetadata *)metadata
{
	CAEDRMetadata *old;
	@synchronized(self) {
		old = _EDRMetadata;
		_EDRMetadata = [metadata retain];
	}
	BOOL changed = old != metadata && ![old isEqual: metadata];
	[old release];
	if (changed) {
		[self recreateDrawables];
	}
}

- (BOOL)framebufferOnly
{
	return _framebufferOnly;
}

- (void)setFramebufferOnly: (BOOL)framebufferOnly
{
	_framebufferOnly = framebufferOnly;
	[self recreateDrawables];
}

- (CGSize)drawableSize
{
	return _drawableSize;
}

- (void)setDrawableSize: (CGSize)drawableSize
{
	if (CGSizeEqualToSize(_drawableSize, drawableSize)) {
		return;
	}
	_drawableSizeExplicitlySet = YES;
	_drawableSize = drawableSize;
	[self recreateDrawables];
}

- (NSUInteger)maximumDrawableCount
{
	return _maximumDrawableCount;
}

- (void)setMaximumDrawableCount: (NSUInteger)maximumDrawableCount
{
	if (maximumDrawableCount < 2 || maximumDrawableCount > 3) {
		@throw [NSException exceptionWithName: NSInvalidArgumentException reason: @"Attempt to set maximumDrawableCount to an invalid value" userInfo: nil];
	}
	_maximumDrawableCount = maximumDrawableCount;
	[self recreateDrawables];
}

//
// overridden properties
//

- (void)setBounds: (CGRect)value
{
	CGSize oldSize = NS_EXTRA(CALayer, self)->_bounds.size;
	[super setBounds: value];

	if (!_drawableSizeExplicitlySet) {
		if (CGSizeEqualToSize(_drawableSize, CGSizeZero) || CGSizeEqualToSize(_drawableSize, oldSize)) {
			if (!CGSizeEqualToSize(_drawableSize, value.size)) {
				_drawableSize = value.size;
				[self recreateDrawables];
			}
		}
	}
}

//
// methods
//

// Reports the oldest queued present as dropped, which recycles its drawable. Called with the drawable lock
// held, which it gives up while the drawable's presented handlers run.
- (void)dropOldestQueuedPresent
{
	std::shared_ptr<CAMetalDrawableActual> superseded = _drawables[_queuedDrawables[0]];
	--_queuedDrawableCount;
	std::copy(_queuedDrawables.begin() + 1, _queuedDrawables.end(), _queuedDrawables.begin());
	[_drawableCondition unlock];
	superseded->didDrop();
	superseded.reset();
	[_drawableCondition lock];
}

- (void)setHiddenDrawableRefreshRate: (uint32_t)millihertz
{
	[_drawableCondition lock];
	_hiddenDrawableInterval = millihertz ? 1000.0 / millihertz : 0;
	[_drawableCondition broadcast];
	[_drawableCondition unlock];
}

- (id<CAMetalDrawable>)nextDrawableForLayer: (CAMetalLayer*)layer
{
	if ([self presentsThroughSwapchain]) {
		return [self nextSwapchainDrawableForLayer: layer];
	}

	std::shared_ptr<CAMetalDrawableActual> drawable = nullptr;

	[_drawableCondition lock];

	NSDate* endTime = [NSDate dateWithTimeIntervalSinceNow: 1];
	NSDate* dropTime = [NSDate dateWithTimeIntervalSinceNow: 1.0 / 30];

	BOOL creationFailed = NO;

	for (;;) {
		if (_usableDrawablesBitmap != 0) {
			if (_hiddenDrawableInterval == 0) {
				break;
			}
			// Hidden compositing recycles without a paced swap. Limit acquisition to one per display interval.
			// Test: test/guest/metal_layer_hidden_pacing.m.
			const CFTimeInterval now = CACurrentMediaTime();
			NSTimeInterval delay = _lastHiddenDrawableTime + _hiddenDrawableInterval - now;
			if (delay <= 0) {
				_lastHiddenDrawableTime = now;
				break;
			}
			if (_allowsNextDrawableTimeout) {
				delay = std::min(delay, [endTime timeIntervalSinceNow]);
				if (delay <= 0) {
					[_drawableCondition unlock];
					return nil;
				}
			}
			[_drawableCondition waitUntilDate: [NSDate dateWithTimeIntervalSinceNow: delay]];
			continue;
		}
		// A layer in no window has drawables too. They are made for the first caller that asks, since most layers get
		// a window before that. Evidence: black-box observation on macOS 26.7.3 (tier 2).
		// Test: tests/quartzcore-metal-layer-no-window.m
		if (NS_EXTRA(CALayer, self)->_context == nil && !_drawables[0] && !creationFailed && _device && _drawableSize.width > 0 && _drawableSize.height > 0) {
			CGLContextObj prev = CGLGetCurrentContext();
			CGLSetCurrentContext(NULL);
			[self createDrawablesInGLContext: NULL];
			CGLSetCurrentContext(prev);
			creationFailed = !_drawables[0];
			continue;
		}

		if (![NSThread isMainThread]) {
			// A busy main thread takes no queued present. After about two frames without a drawable, the
			// frame being made now supersedes the oldest queued present. A frame the GPU has not finished
			// is not dropped, as the wait for
			// it is what keeps this thread from getting ahead of the GPU.
			// Test: tests/quartzcore-metal-layer-busy-main-thread.m
			if ([dropTime timeIntervalSinceNow] > 0) {
				[_drawableCondition waitUntilDate: dropTime];
			} else if (_queuedDrawableCount > 0 && _drawables[_queuedDrawables[0]]->texture()->waitForRendering(0)) {
				[self dropOldestQueuedPresent];
			} else if (_allowsNextDrawableTimeout && [endTime timeIntervalSinceNow] <= 0) {
				break;
			} else {
				// neither a present nor the end of the rendering wakes this thread
				[_drawableCondition waitUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
			}
			continue;
		}

		// The main thread can flush a pending frame instead of waiting for itself.
		// Retain the context while the drawable lock is released for the pass.
		BOOL needsFlush;
		@synchronized(self) {
			needsFlush = _lastPresentedDrawable != nullptr;
		}
		if (_queuedDrawableCount > 0 || needsFlush) {
			CALayerContext* context = [NS_EXTRA(CALayer, self)->_context retain];
			if (context != nil) {
				NSUInteger queuedBefore = _queuedDrawableCount;
				NSUInteger takenBefore = _takenPresentCount;
				[_drawableCondition unlock];
				BOOL rendered = [context renderPendingPresents];
				if (!rendered && needsFlush) {
					[self finishCompositedPresent: NO];
				}
				[context release];
				[_drawableCondition lock];
				// Presents queued while the pass ran must neither hide that it took one nor be slept through: the
				// wait below is not woken for them.
				if (_usableDrawablesBitmap != 0 || _takenPresentCount != takenBefore || _queuedDrawableCount > queuedBefore) {
					continue;
				}
				if (_queuedDrawableCount > 0) {
					// No pass took this frame. Supersede it so the caller can keep rendering.
					[self dropOldestQueuedPresent];
					continue;
				}
			}
		}

		// While this wait lasts, -queuePresent: wakes it, so that a present queued by another thread
		// after the check above is rendered here too: the main thread cannot run the block that would do it.
		BOOL timedOut = NO;
		_mainThreadWaitingForDrawable = YES;
		if (_allowsNextDrawableTimeout) {
			timedOut = ![_drawableCondition waitUntilDate: endTime];
		} else {
			[_drawableCondition wait];
		}
		_mainThreadWaitingForDrawable = NO;
		if (timedOut) {
			break;
		}
	}

	if (_usableDrawablesBitmap == 0) {
		// timeout reached
		[_drawableCondition unlock];
		return nil;
	}

	uint8_t drawableID = UINT8_MAX;

	for (uint8_t i = 0; i < _maximumDrawableCount; ++i) {
		if (_usableDrawablesBitmap & (1u << i)) {
			drawableID = i;
			break;
		}
	}

	if (drawableID == UINT8_MAX) {
		// shouldn't happen, but just in case
		[_drawableCondition unlock];
		return nil;
	}

	_usableDrawablesBitmap &= ~(1u << drawableID);

	drawable = _drawables[drawableID];

	[_drawableCondition unlock];

	return [[[CAMetalDrawableInternal alloc] initWithLayer: layer drawable: drawable] autorelease];
}


//
// presenting through a swapchain on a native window
//

// Where the layer is in its context's native window: points, origin at the lower left. Only used while
// the layer may be on its own plane, which it is only when nothing between it and the root is transformed.
- (CGRect)frameInContext
{
	return CALayerPlaneFrameInRoot([self layerInTree], [NS_EXTRA(CALayer, self)->_context layer]);
}

- (void)setOwner: (CAMetalLayer*)owner
{
	objc_storeWeak(&_owner, owner);
}

// The layer whose place and state in the tree say how this one is shown.
- (CALayer*)layerInTree
{
	CALayer* owner = objc_loadWeak(&_owner);
	return owner != nil ? owner : self;
}

- (BOOL)presentsThroughSwapchain
{
	@synchronized(self) {
		return _swapchainLayer != nullptr;
	}
}

- (void)armPresentationTimerLocked
{
	const CFTimeInterval deadline = _presentationScheduler->deadline(0);
	if (deadline == _armedPresentationDeadline) {
		return;
	}
	_armedPresentationDeadline = deadline;
	if (_presentationTimer == NULL) {
		auto target = std::make_shared<CAMetalPresentationTimerTarget>(self);
		_presentationTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
		                                           dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0));
		dispatch_source_set_event_handler(_presentationTimer, ^{
			@autoreleasepool {
				CAMetalLayerInternal* layer = objc_loadWeak(&target->layer);
				[layer presentationTimerFired];
			}
		});
		dispatch_resume(_presentationTimer);
	}
	const CFTimeInterval delay = deadline > 0 ? std::max(0.0, deadline - CACurrentMediaTime()) : 0;
	const CFTimeInterval limit = static_cast<double>(INT64_MAX / 2) / 1e9;
	const dispatch_time_t when = std::isfinite(deadline)
		? dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(std::ceil(std::min(delay, limit) * 1e9)))
		: DISPATCH_TIME_FOREVER;
	dispatch_source_set_timer(_presentationTimer, when, DISPATCH_TIME_FOREVER, 0);
}

- (uint64_t)presentationEpoch
{
	return _presentationEpoch.load();
}

- (uint64_t)scheduleDrawable: (std::shared_ptr<CAMetalDrawableBase>)drawable
                      timing: (CAMetalPresentationScheduler::Timing)timing
                       value: (CFTimeInterval)value
                       ready: (BOOL)ready
{
	uint64_t token;
	bool submit;
	{
		std::lock_guard lock(_presentationMutex);
		if (drawable->presentationEpoch() != _presentationEpoch) {
			return 0;
		}
		token = _nextPresentationToken++;
		if (token == 0) {
			token = _nextPresentationToken++;
		}
		drawable->setPresentationToken(token);
		_presentationScheduler->enqueue({ token, timing, value, ready != NO });
		submit = ready && _presentationScheduler->takeImmediate(token);
		if (!submit) {
			_scheduledPresentations.emplace(token, drawable);
		}
	}
	if (submit) {
		[self submitScheduledDrawable: std::move(drawable) token: token];
	} else if (ready) {
		[self presentationReady: token];
	}
	return token;
}

- (void)presentationReady: (uint64_t)token
{
	std::shared_ptr<CAMetalDrawableBase> drawable;
	uint64_t due = 0;
	{
		std::unique_lock lock(_presentationMutex);
		_presentationScheduler->makeReady(token);
		// A synchronous caller only waits for an earlier backend handoff.
		while (_presentationScheduler->isSynchronous(token)) {
			due = _presentationScheduler->takeImmediate(token);
			if (due) {
				break;
			}
			_presentationCondition.wait(lock);
		}
		if (!due) {
			due = _presentationScheduler->takeUnblockedImmediate();
		}
		if (due) {
			drawable = std::move(_scheduledPresentations.at(due));
			_scheduledPresentations.erase(due);
		}
		[self armPresentationTimerLocked];
	}
	if (drawable) {
		[self submitScheduledDrawable: std::move(drawable) token: due];
	}
}

- (void)presentationTimerFired
{
	std::shared_ptr<CAMetalDrawableBase> drawable;
	uint64_t due;
	{
		std::lock_guard lock(_presentationMutex);
		due = _presentationScheduler->takeDue(CACurrentMediaTime());
		if (due) {
			drawable = std::move(_scheduledPresentations.at(due));
			_scheduledPresentations.erase(due);
		}
		_armedPresentationDeadline = CAMetalPresentationScheduler::noDeadline();
		[self armPresentationTimerLocked];
	}
	if (drawable) {
		[self submitScheduledDrawable: std::move(drawable) token: due];
	}
}

- (void)submitScheduledDrawable: (std::shared_ptr<CAMetalDrawableBase>)drawable token: (uint64_t)token
{
	while (drawable) {
		std::shared_ptr<CAMetalDrawableBase> next;
		bool returned = false;
		@try {
			if (drawable->presentationEpoch() == [self presentationEpoch]) {
				drawable->presentNow();
			} else {
				drawable->drop();
			}
			returned = true;
		} @finally {
			std::lock_guard lock(_presentationMutex);
			_presentationScheduler->submitted(token);
			if (_presentationScheduler->pendingCount()) {
				if (returned && (token = _presentationScheduler->takeUnblockedImmediate())) {
					next = std::move(_scheduledPresentations.at(token));
					_scheduledPresentations.erase(token);
				}
				[self armPresentationTimerLocked];
				_presentationCondition.notify_all();
			}
		}
		drawable = std::move(next);
	}
}

- (void)presentationFinished: (uint64_t)token time: (CFTimeInterval)time
{
	std::lock_guard lock(_presentationMutex);
	// A synchronous backend callback can reenter presentation after the handoff.
	_presentationScheduler->submitted(token);
	_presentationScheduler->presented(token, time);
	if (_presentationScheduler->pendingCount()) {
		[self armPresentationTimerLocked];
		_presentationCondition.notify_all();
	}
}

- (void)cancelPresentation: (uint64_t)token
{
	std::shared_ptr<CAMetalDrawableBase> dropped;
	{
		std::lock_guard lock(_presentationMutex);
		if (_presentationScheduler->cancel(token)) {
			dropped = std::move(_scheduledPresentations.at(token));
			_scheduledPresentations.erase(token);
			[self armPresentationTimerLocked];
			_presentationCondition.notify_all();
		}
	}
	if (dropped) {
		// Retirement can destroy the request on the command buffer's handler thread.
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			@autoreleasepool {
				dropped->drop();
				[self presentationReady: 0];
			}
		});
	}
}

- (void)cancelScheduledPresentations
{
	std::vector<std::shared_ptr<CAMetalDrawableBase>> dropped;
	{
		std::lock_guard lock(_presentationMutex);
		++_presentationEpoch;
		for (uint64_t token : _presentationScheduler->cancelPending()) {
			dropped.push_back(std::move(_scheduledPresentations.at(token)));
			_scheduledPresentations.erase(token);
		}
		[self armPresentationTimerLocked];
		_presentationCondition.notify_all();
	}
	@synchronized(self) {
		if (_lastPresentedDrawable) {
			dropped.push_back(std::move(_lastPresentedDrawable));
		}
	}

	// A handler may reenter the layer. Let recreation finish without waiting for it.
	if (!dropped.empty()) {
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			@autoreleasepool {
				for (const auto& drawable : dropped) {
					drawable->drop();
				}
			}
		});
	}
}

// Drops the swapchain and detaches the native surface it presented to; actual
// native surface destruction is deferred until VkSwapchainKHR and VkSurfaceKHR
// have both been destroyed.
- (void)tearDownSwapchain
{
	auto scMutex = swapchainTransitionMutex(self);
	std::unique_lock<std::recursive_mutex> scLock(*scMutex);

	std::shared_ptr<IndiumKit::Layer> swapchain;
	id<CAMetalLayerSurfaceProvider> provider = nil;
	CANativeSurface detachedSurface = {};

	@synchronized(self) {
		swapchain = std::move(_swapchainLayer);
		_swapchainLayer = nullptr;
		provider = _surfaceProvider;
		_surfaceProvider = nil;
		detachedSurface = _nativeSurface;
		_nativeSurface = (CANativeSurface) {};
	}

	// Detach from the layer mapping before dropping our swapchain reference so an
	// immediate replacement surface for this layer gets a fresh native surface, while
	// CAMetalNativeSurfaceOwner destroys the detached native surface after VkSurfaceKHR.
	if (provider) {
		if ([NSThread isMainThread]) {
			[provider detachMetalSurfaceForLayer: self];
			[provider release];
		} else {
			[provider clearMetalSurfaceLayer: self];
			dispatchMainProvider(provider, detachedSurface, false);
		}
	}
	swapchain.reset();

	[_drawableCondition lock];
	[_drawableCondition broadcast];
	[_drawableCondition unlock];
}

// Moves the native surface to where the layer is now, when that changed.
- (void)syncSurfaceFrame
{
	if (![NSThread isMainThread]) {
		return;
	}

	auto scMutex = swapchainTransitionMutex(self);
	std::unique_lock<std::recursive_mutex> scLock(*scMutex);

	std::shared_ptr<IndiumKit::Layer> swapchain;
	id<CAMetalLayerSurfaceProvider> provider = nil;
	CGRect frame = [self frameInContext];

	@synchronized(self) {
		swapchain = _swapchainLayer;
		if (!swapchain || CGRectEqualToRect(frame, _surfaceFrame)) {
			return;
		}
		provider = [_surfaceProvider retain];
	}

	CANativeSurface surface = {};
	BOOL updated = [provider updateMetalSurface: &surface forLayer: self frame: frame];

	if (updated) {
		@synchronized(self) {
			if (_swapchainLayer == swapchain && _surfaceProvider == provider) {
				_surfaceFrame = frame;
				_nativeSurface = surface;
			}
		}
	}
	[provider release];
}

// Sets up, keeps in step with the layer's properties, or drops the swapchain, and says whether the layer
// presents through one. Called without the drawable lock held. It presents through a swapchain when the
// layer may be on a plane of its own (nothing is drawn over it, see -prepareRender), the context's native
// window can give it a surface of its own, the device can present to that, and the drawables are the size
// of that surface (a swapchain cannot give any other size).
- (BOOL)updateSwapchain
{
	auto scMutex = swapchainTransitionMutex(self);
	std::unique_lock<std::recursive_mutex> scLock(*scMutex);

	// Window-system surface providers (X11/Wayland) and CALayer::_context require main-thread
	// access. If settings changed off the main thread, tear down safely and let the next
	// main-thread render pass set the swapchain up again.
	if (![NSThread isMainThread]) {
		std::shared_ptr<IndiumKit::Layer> swapchain;
		@synchronized(self) {
			swapchain = _swapchainLayer;
		}
		if (swapchain) {
			swapchain.reset();
			[self tearDownSwapchain];
		}
		_attemptedSubwindow = nil;
		return NO;
	}

	CALayerContext* context = NS_EXTRA(CALayer, self)->_context;
	id subwindow = [context subwindow];
	BOOL possible = !forcesOpenGLPresentation() && _planeAllowed && _device != nil && context != nil &&
	                _drawableSize.width >= 1 && _drawableSize.height >= 1 &&
	                [subwindow conformsToProtocol: @protocol(CAMetalLayerSurfaceProvider)];
	Indium::PixelFormat pixelFormat = indiumPixelFormat(_pixelFormat);
	IndiumKit::HdrMetadata hdrMetadata;
	if (_wantsExtendedDynamicRangeContent) {
		hdrMetadata = indiumHdrMetadata(_EDRMetadata, _colorspace);
	}

	if (possible && (pixelFormat == Indium::PixelFormat::Invalid || (subwindow == _refusedSubwindow && _device == _refusedDevice))) {
		possible = NO;
	}

	std::shared_ptr<IndiumKit::Layer> swapchain;
	id<CAMetalLayerSurfaceProvider> provider = nil;
	@synchronized(self) {
		swapchain = _swapchainLayer;
		provider = [_surfaceProvider retain];
	}
	ObjCReleaseGuard providerGuard { provider };

	// a different window or device than the swapchain was made for starts over
	if (swapchain && (!possible || subwindow != provider)) {
		swapchain.reset();
		[self tearDownSwapchain];
	}

	if (!possible) {
		return NO;
	}

	CGRect frame = [self frameInContext];

	// A swapchain cannot give drawables of any other size than its window's, so a layer that asks for
	// another (a drawableSize that differs from the view's size in pixels) is left to the OpenGL path.
	CGSize pixelSize = [subwindow pixelSizeForMetalSurfaceFrame: frame];
	if (fabs(pixelSize.width - _drawableSize.width) >= 1 || fabs(pixelSize.height - _drawableSize.height) >= 1) {
		if (swapchain) {
			swapchain.reset();
			[self tearDownSwapchain];
		}
		return NO;
	}

	CANativeSurface surface = {};

	const IndiumKit::ColorSpace colorSpace = indiumColorSpace(_colorspace);
	if (swapchain) {
		if (![subwindow updateMetalSurface: &surface forLayer: self frame: frame]) {
			swapchain.reset();
			[self tearDownSwapchain];
			return NO;
		}
		// a pixel format or colorspace that changed since the swapchain was set up
		if (swapchain->pixelFormat() != pixelFormat || _swapchainColorSpace != static_cast<uint8_t>(colorSpace) || _swapchainExtendedDynamicRange != _wantsExtendedDynamicRangeContent) {
			if (!configureSwapchain(*swapchain, pixelFormat, colorSpace, _wantsExtendedDynamicRangeContent)) {
				// the surface cannot present it that way: composite it, as for a first setup that fails
				swapchain.reset();
				[self tearDownSwapchain];
				return NO;
			}
			_swapchainColorSpace = static_cast<uint8_t>(colorSpace);
			_swapchainExtendedDynamicRange = _wantsExtendedDynamicRangeContent;
		}
	} else {
		if (![subwindow createMetalSurface: &surface forLayer: self frame: frame]) {
			_refusedSubwindow = subwindow;
			_refusedDevice = _device;
			return NO;
		}

		auto surfaceOwner = std::make_shared<CAMetalNativeSurfaceOwner>(subwindow, surface);
		VkSurfaceKHR vulkanSurface = VK_NULL_HANDLE;
		auto device = ((MTLDeviceInternal*)_device).device;

		if (surface.kind == CANativeSurfaceKindXlib) {
			vulkanSurface = IndiumKit::createXlibSurface(surface.display, surface.window);
		} else if (surface.kind == CANativeSurfaceKindWayland) {
			vulkanSurface = IndiumKit::createWaylandSurface(surface.display, surface.surface);
		}

		if (vulkanSurface != VK_NULL_HANDLE && !IndiumKit::canPresent(device, vulkanSurface)) {
			IndiumKit::destroySurface(vulkanSurface);
			vulkanSurface = VK_NULL_HANDLE;
		}

		if (vulkanSurface != VK_NULL_HANDLE) {
			swapchain = IndiumKit::Layer::make(vulkanSurface, device, surface.pixelSize.width, surface.pixelSize.height, [surfaceOwner]() {
				surfaceOwner->releaseSurface();
			});
			if (!swapchain) {
				// the layer takes the surface only when it succeeds
				IndiumKit::destroySurface(vulkanSurface);
			}
		}

		// Set the transfer function before the format: a surface may only offer an HDR pixel format
		// together with its HDR color space.
		if (swapchain) {
			swapchain->setHdrMetadata(hdrMetadata);
		}

		if (swapchain && !configureSwapchain(*swapchain, pixelFormat, colorSpace, _wantsExtendedDynamicRangeContent)) {
			swapchain.reset();
		}
		if (swapchain) {
			_swapchainColorSpace = static_cast<uint8_t>(colorSpace);
			_swapchainExtendedDynamicRange = _wantsExtendedDynamicRangeContent;
		}

		if (!swapchain) {
			// this device cannot present to this window system, or not in this format: do not try again
			// until the window or the device changes; surfaceOwner destroys the native surface once
			// vulkanSurface (and any failing swapchain) is already gone.
			_refusedSubwindow = subwindow;
			_refusedDevice = _device;
			return NO;
		}

		@synchronized(self) {
			_swapchainLayer = swapchain;
			_surfaceProvider = [subwindow retain];
		}
		if (surface.kind == CANativeSurfaceKindXlib) {
			// A full-window layer context may have borrowed the parent's
			// GL drawable earlier this frame. Give it another render to
			// select the subwindow's drawable below the native Metal child.
			[context startTimerIfNeeded];
		}
	}

	swapchain->setFramebufferSize(surface.pixelSize.width, surface.pixelSize.height);
	swapchain->setImageCount(_maximumDrawableCount);
	swapchain->setFramebufferOnly(_framebufferOnly);
	swapchain->setDisplayRefreshRate([subwindow respondsToSelector: @selector(refreshMillihertz)] ? [subwindow refreshMillihertz] : 0);
	// Where an in-order present can block for ever (see metalSurfacePresentsCanStall) the swapchain replaces the
	// queued frame instead, and -nextDrawable keeps to the display's rate.
	const BOOL stalls = [subwindow respondsToSelector: @selector(metalSurfacePresentsCanStall)] &&
	                    [(id<CAMetalLayerSurfaceProvider>)subwindow metalSurfacePresentsCanStall];
	swapchain->setDisplaySyncEnabled(stalls ? false : _displaySyncEnabled);
	[_drawableCondition lock];
	_swapchainFrameInterval = stalls && _displaySyncEnabled ? displayFrameInterval() : 0;
	[_drawableCondition unlock];
	// Also covers a metadata-only change on a swapchain that was not recreated here.
	swapchain->setHdrMetadata(hdrMetadata);

	@synchronized(self) {
		if (_swapchainLayer == swapchain) {
			_surfaceFrame = frame;
			_nativeSurface = surface;
		}
	}

	return YES;
}

- (id<CAMetalDrawable>)nextSwapchainDrawableForLayer: (CAMetalLayer*)layer
{
	const uint64_t epoch = [self presentationEpoch];
	std::shared_ptr<IndiumKit::Layer> swapchain;
	@synchronized(self) {
		swapchain = _swapchainLayer;
	}
	if (!swapchain) {
		return nil;
	}

	NSDate* endTime = [NSDate dateWithTimeIntervalSinceNow: 1];

	// at most maximumDrawableCount drawables are out at once; the one that would be the next waits
	// for a present of another
	[_drawableCondition lock];
	while (_swapchainOutstanding >= _maximumDrawableCount) {
		if (_allowsNextDrawableTimeout) {
			if (![_drawableCondition waitUntilDate: endTime]) {
				[_drawableCondition unlock];
				return nil;
			}
		} else {
			[_drawableCondition wait];
		}
	}
	++_swapchainOutstanding;
	NSUInteger drawableID = _nextSwapchainDrawableID++;

	CFTimeInterval delay = 0;
	if (_swapchainFrameInterval > 0 && !swapchain->displayStalled()) {
		const CFTimeInterval now = CACurrentMediaTime();
		const CFTimeInterval due = std::max(_swapchainNextFrameTime, now);
		delay = due - now;
		_swapchainNextFrameTime = due + _swapchainFrameInterval;
	}
	[_drawableCondition unlock];

	if (delay > 0) {
		const NSTimeInterval remaining = [endTime timeIntervalSinceNow];
		[NSThread sleepForTimeInterval: _allowsNextDrawableTimeout ? std::max(0.0, std::min(delay, remaining)) : delay];
	}

	std::shared_ptr<IndiumKit::Drawable> drawable;

	for (;;) {
		NSTimeInterval remaining = [endTime timeIntervalSinceNow];
		uint64_t timeout = remaining > 0 ? (uint64_t)(remaining * 1e9) : 0;
		drawable = swapchain->nextDrawable(timeout);

		if (drawable || _allowsNextDrawableTimeout) {
			break;
		}

		// without a timeout the call waits for as long as the layer is on its swapchain
		endTime = [NSDate dateWithTimeIntervalSinceNow: 1];
		@synchronized(self) {
			if (swapchain != _swapchainLayer) {
				break;
			}
		}
	}

	if (!drawable) {
		[self releaseSwapchainDrawable];
		return nil;
	}

	auto wrapped = std::make_shared<CAMetalSwapchainDrawable>(self, epoch, drawable, drawableID);
	return [[[CAMetalDrawableInternal alloc] initWithLayer: layer drawable: wrapped] autorelease];
}

- (void)releaseSwapchainDrawable
{
	[_drawableCondition lock];
	if (_swapchainOutstanding > 0) {
		--_swapchainOutstanding;
	}
	[_drawableCondition broadcast];
	[_drawableCondition unlock];
}

- (void)queuePresent: (CAMetalDrawableActual*)drawable
{
	std::shared_ptr<CAMetalDrawableActual> overflowed;
	const NSUInteger drawableID = drawable->drawableID();

	[_drawableCondition lock];
	if (_drawables[drawableID].get() != drawable || drawable->presentationEpoch() != [self presentationEpoch]) {
		[_drawableCondition unlock];
		drawable->didDrop();
		return;
	}
	if (NS_EXTRA(CALayer, self)->_context == nil) {
		// No window shows the frame, so it is reported as dropped once the GPU is done with it, but a window that the
		// layer gets later does (see -_setContext:). It keeps its place in the pool until the next frame replaces it.
		std::shared_ptr<CAMetalDrawableActual> frame = _drawables[drawableID];
		if (frame) {
			std::shared_ptr<CAMetalDrawableActual> superseded = std::move(_frameWithoutWindow);
			_frameWithoutWindow = frame;
			frame->keepSlot();
			if (_dropQueue == NULL) {
				_dropQueue = dispatch_queue_create("CAMetalLayer dropped frames", NULL);
			}
			// in order, so the superseded frame was reported before another one can take its place
			dispatch_async(_dropQueue, ^{
				frame->texture()->waitForRendering();
				if (superseded) {
					superseded->giveBackSlot();
				}
				frame->didDrop();
			});
		}
		[_drawableCondition unlock];
		return;
	}
	// Every entry names a drawable that is still checked out, since -nextDrawable
	// cleared its _usableDrawablesBitmap bit and -releaseDrawable: only sets it
	// back after a -prepareRender already popped the entry. So the queue cannot
	// outgrow the pool, but that bound lives in -nextDrawable and _queuedDrawables
	// is a fixed array, so check it here rather than write blind.
	if (_queuedDrawableCount < _drawables.size()) {
		_queuedDrawables[_queuedDrawableCount] = drawableID;
		++_queuedDrawableCount;
		if (_mainThreadWaitingForDrawable) {
			// Broadcast, because other threads may wait on the same condition.
			[_drawableCondition broadcast];
		}
	} else {
		overflowed = _drawables[drawableID];
	}
	[_drawableCondition unlock];

	if (overflowed) {
		// Report the present as dropped, which fires the drawable's presented
		// handlers and recycles the slot. Outside the lock, because those handlers
		// end in -releaseDrawable:, which relocks it.
		overflowed->didDrop();
	}

	// Get the presented drawable composited. Not through -display: presenting
	// does not ask the delegate to display the layer again.
	[self _startContextTimer];
}

// Reports the drawable shown by the last composited present as presented, which
// recycles it. Called without the drawable lock held, since recycling takes it.
- (void)finishCompositedPresent: (BOOL)shown
{
	std::shared_ptr<CAMetalDrawableActual> displayed;

	@synchronized(self) {
		displayed = std::move(_lastPresentedDrawable);
		_lastPresentedDrawable = nullptr;
	}

	if (displayed) {
		if (shown && displayed->presentationEpoch() == [self presentationEpoch]) {
			displayed->didPresent();
		} else {
			displayed->didDrop();
		}
	}
}

- (void)dropQueuedPresents
{
	// A paused display cannot complete these frames in a flush.
	std::array<std::shared_ptr<CAMetalDrawableActual>, 3> dropped;
	[_drawableCondition lock];
	const NSUInteger count = _queuedDrawableCount;
	for (NSUInteger i = 0; i < count; ++i) {
		dropped[i] = _drawables[_queuedDrawables[i]];
	}
	_queuedDrawableCount = 0;
	[_drawableCondition unlock];

	[self finishCompositedPresent: NO];
	for (NSUInteger i = 0; i < count; ++i) {
		dropped[i]->didDrop();
	}
}

- (void)releaseDrawable: (CAMetalDrawableActual*)drawable
{
	const NSUInteger drawableID = drawable->drawableID();
	[_drawableCondition lock];
	if (_drawables[drawableID].get() == drawable && drawable->presentationEpoch() == [self presentationEpoch]) {
		_usableDrawablesBitmap |= 1u << drawableID;
		[_drawableCondition signal];
	}
	[_drawableCondition unlock];
}

// Creates the texture the compositor draws the layer from, in the current GL
// context.
- (void)createRenderTexture
{
	_texWritten = NO;
	reportGLErrors();
	glCreateTextures(GL_TEXTURE_2D, 1, &_tex);
	reportGLErrors();
	glTextureStorage2D(_tex, 1, GL_RGBA8, _drawableSize.width, _drawableSize.height);
	reportGLErrors();
	glTextureParameteri(_tex, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	glTextureParameteri(_tex, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
	glTextureParameteri(_tex, GL_TEXTURE_WRAP_S, GL_REPEAT);
	glTextureParameteri(_tex, GL_TEXTURE_WRAP_T, GL_REPEAT);
	reportGLErrors();
}

// Makes the drawables, for display through the GL context, or for a layer that is in no window (NULL).
// The current GL context has to be that one. Called with the drawable lock held.
- (void)createDrawablesInGLContext: (CGLContextObj)glContext
{
	Indium::PixelFormat pixelFormat = indiumPixelFormat(_pixelFormat);

	// A drawable the device cannot make is left out rather than ending the process:
	// -nextDrawable then has fewer drawables to hand out, or none, and returns nil
	// when it runs out, as it does when the layer has no device.
	for (size_t i = 0; i < _maximumDrawableCount; ++i) {
		try {
			_drawables[i] = std::make_shared<CAMetalDrawableActual>(self, _drawableSize, i, pixelFormat, colorspaceIsLinearLight(_colorspace), ((MTLDeviceInternal*)self.device).device, glContext, glContext != NULL && _glImportsSemaphores);
		} catch (const std::exception& e) {
			NSLog(@"CAMetalLayer: cannot create a %gx%g drawable: %s", _drawableSize.width, _drawableSize.height, e.what());
			break;
		}
		_usableDrawablesBitmap |= 1u << i;
	}

	_drawablesUseDMABuf = _drawables[0] && _drawables[0]->texture()->usesDMABuf();
}

- (void)recreateDrawables
{
	[self cancelScheduledPresentations];
	// decided before the drawable lock is taken, as dropping a swapchain takes it
	BOOL swapchain = [self updateSwapchain];

	// The GL context is taken before the drawable lock. The main thread can have the context bound when it takes that lock
	// in -prepareRender, so a thread that waited for the context with the lock held would block it.
	// Test: tests/quartzcore-metal-layer-change-while-rendering.m
	const auto drawableContext = [&]() -> CGLContextObj {
		const BOOL possible = !swapchain && _device && _drawableSize.width > 0 && _drawableSize.height > 0;
		return possible ? NS_EXTRA(CALayer, self)->_context.glContext : NULL;
	};
	CGLContextObj glContext = drawableContext();
	std::optional<GLContextHold> hold;
	if (glContext) {
		hold.emplace(glContext);
	}
	decltype(_drawables) dropped; // goes after the lock

	[_drawableCondition lock];

	if (hold && NS_EXTRA(CALayer, self)->_context.glContext != glContext) {
		// The layer got another context during the wait for this one: -_setContext: makes the drawables for that one.
		[_drawableCondition unlock];
		return;
	}

	if (!hold && drawableContext()) {
		// Another thread completed what drawables need before this one had the lock, and may have made them already.
		// Dropping those without making new ones would leave the layer without any.
		[_drawableCondition unlock];
		[self recreateDrawables];
		return;
	}

	// The old drawables no longer belong to this pool. Notify outside its lock.
	std::vector<std::shared_ptr<CAMetalDrawableActual>> queued;
	for (NSUInteger i = 0; i < _queuedDrawableCount; ++i) {
		queued.push_back(_drawables[_queuedDrawables[i]]);
	}
	_queuedDrawableCount = 0;
	std::swap(_drawables, dropped);
	_usableDrawablesBitmap = 0;

	// With GL current, release the idle images before allocating their replacements. Pending
	// frames keep their own references until their handlers can run outside the drawable lock.
	if (hold) {
		dropped = {};
	}

	// The device, size or presentation path can have changed during the wait for the context.
	const BOOL rebuild = hold && drawableContext();
	if (rebuild) {
		CAMetalZeroCopyFlushDeferredGLObjects(glContext);

		// ask the context once whether it can wait on the drawables' semaphores
		if (_semaphoreProbeContext != glContext) {
			_glImportsSemaphores = CAMetalDrawableGLImportsSemaphores();
			_semaphoreProbeContext = glContext;
		}

		[self createDrawablesInGLContext: glContext];

		for (size_t i = 0; i < _maximumDrawableCount; ++i) {
			[_drawableCondition signal];
		}
	} else if (!swapchain) {
		// A layer without a context gets its drawables in -nextDrawable.
		[_drawableCondition broadcast];
	}
	[_drawableCondition unlock];

	if (!queued.empty()) {
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			@autoreleasepool {
				for (const auto& frame : queued) {
					frame->didDrop();
				}
			}
		});
	}
	if (!rebuild) {
		return;
	}

	@synchronized(self) {
		// resize the render texture
		if (_tex != 0) {
			reportGLErrors();
			glDeleteTextures(1, &_tex);
			[self createRenderTexture];
			_showsFrameFromBefore = NO;
		}
	}
}

// Whether a present is queued that -prepareRender has not composited yet. The
// render timer uses this to keep drawing between consecutive presents.
- (BOOL)hasQueuedDrawables
{
	[_drawableCondition lock];
	BOOL queued = _queuedDrawableCount > 0;
	[_drawableCondition unlock];
	if (queued) {
		return YES;
	}
	// A frame already copied into the layer texture still needs the window flush.
	@synchronized(self) {
		return _lastPresentedDrawable != nullptr;
	}
}

- (void)prepareRender
{
	// The native surface sits above everything the layer context composites, so the layer goes on it only
	// while that looks the same as compositing it: nothing drawn over it, no transform, opacity or clip
	// that a plane cannot show. Decided again every pass, as views move, hide and stack differently.
	CALayerContext* context = NS_EXTRA(CALayer, self)->_context;
	_planeAllowed = !forcesOpenGLPresentation() && !_showsFrameFromBefore && CALayerCanPresentOnOwnPlane([self layerInTree], [context layer]);

	if ([self presentsThroughSwapchain]) {
		if (_planeAllowed) {
			// A layer on a native window has no frame to composite, but it may have moved with its view.
			[self syncSurfaceFrame];
			return;
		}
		// Covered or changed in a way a plane cannot show: back to compositing, with the drawables
		// it presents from now on.
		_attemptedPlane = NO;
		[self recreateDrawables];
	} else {
		// The layer's context gets its native window after the layer was configured, so the first render
		// pass in a window is where a swapchain can be set up; it is tried again when the window or the
		// device changes, or when the layer becomes uncovered.
		id subwindow = [context subwindow];
		if (subwindow != nil && _planeAllowed &&
		    (subwindow != _attemptedSubwindow || _device != _attemptedDevice || !_attemptedPlane)) {
			_attemptedSubwindow = subwindow;
			_attemptedDevice = _device;
			_attemptedPlane = YES;
			[self recreateDrawables];
			if ([self presentsThroughSwapchain]) {
				return;
			}
		} else if (!_planeAllowed) {
			_attemptedPlane = NO;
		}
	}

	// The zero-copy path failed (and said why): the drawables made for it are made again for the CPU path.
	if (_drawablesUseDMABuf && CAMetalZeroCopyFailed()) {
		_drawablesUseDMABuf = NO;
		[self recreateDrawables];
	}

	std::shared_ptr<CAMetalDrawableActual> drawable = nullptr;
	BOOL drawableShown = NO;

	[_drawableCondition lock];
	if (_queuedDrawableCount > 0) {
		drawable = _drawables[_queuedDrawables[0]];
		--_queuedDrawableCount;
		++_takenPresentCount;
		std::copy(_queuedDrawables.begin() + 1, _queuedDrawables.end(), _queuedDrawables.begin());
	}
	[_drawableCondition unlock];

	if (drawable) {
		if (!drawable->texture()->usesDMABuf()) {
			CAMetalDrawableWarnIfDisplayedOnAnotherDevice(std::dynamic_pointer_cast<Indium::PrivateDevice>(((MTLDeviceInternal*)_device).device));
		}

		// wait for the drawable to be fully rendered before copying it to the render texture
		// (this is a GPU-side wait)
		// A drawable that cannot be synchronized (the device was lost) is not copied: the frame is skipped,
		// and the drawable still goes through the presented bookkeeping below so the queue does not stall.
		try {
			drawable->synchronizeRender();

			reportGLErrors();
			const BOOL shared = drawable->texture()->usesDMABuf();
			if (shared) {
				// an imported image can be refused by the copy while it imports and reads back fine: look at the copy itself
				CAMetalZeroCopyClearGLErrors();
			}
			if (drawable->texture()->usesCPUUpload()) {
				// glCopyImageSubData fails (GL_INVALID_VALUE/OPERATION) for every texture pair in the legacy 2.1 CGL context
				// on Asahi/Mesa, so the CPU-upload pixels go straight into the layer texture
				drawable->texture()->uploadToGL(_tex);
			} else {
				glCopyImageSubData(drawable->texture()->glTexture(), GL_TEXTURE_2D, 0, 0, 0, 0, _tex, GL_TEXTURE_2D, 0, 0, 0, 0, _drawableSize.width, _drawableSize.height, 1);
			}
			if (shared) {
				std::string why;
				if (CAMetalZeroCopyCopyFailed(why)) {
					CAMetalZeroCopyFail(why);
					throw CAMetalZeroCopyFallback();
				}
			}
			_texWritten = YES;
			drawableShown = YES;
			reportGLErrors();
			// The copy is the only read of the drawable's image: give it back to Vulkan.
			drawable->handBack();
			if (CAMetalZeroCopyVerifyEnabled()) {
				[self sampleCompositedFrame];
			}
		} catch (const CAMetalZeroCopyFallback&) {
			// CAMetalZeroCopyFail logged why; the frame is skipped and the drawables are made again for the CPU path.
		} catch (const std::exception& e) {
			// A device that is lost fails every frame after this one: say so, then once in a while.
			static std::mutex limiterLock;
			static CAMetalLogLimiter limiter = {};
			uint64_t heldBack = 0;
			bool report;
			{
				std::lock_guard<std::mutex> guard(limiterLock);
				struct timespec now;
				clock_gettime(CLOCK_MONOTONIC, &now);
				report = CAMetalLogLimiterAllow(&limiter, now.tv_sec + now.tv_nsec / 1e9, 10.0, &heldBack);
			}
			if (report) {
				if (heldBack > 0) {
					NSLog(@"CAMetalLayer: skipping a frame: %s (%llu frames skipped since the last report)", e.what(), (unsigned long long)heldBack);
				} else {
					NSLog(@"CAMetalLayer: skipping a frame: %s", e.what());
				}
			}
		}
	}

	if (drawable) {
		if (drawableShown) {
			std::shared_ptr<CAMetalDrawableActual> unflushed;
			@synchronized(self) {
				unflushed = std::exchange(_lastPresentedDrawable, std::move(drawable));
			}
			if (unflushed) {
				unflushed->didDrop();
			}
		} else {
			drawable->didDrop();
		}
	}
}

// Reads the colours at the centres of the four quadrants of the layer's texture, for tests (see -copyCompositedSamples:).
- (void)sampleCompositedFrame
{
	const GLsizei width = _drawableSize.width, height = _drawableSize.height;
	if (_tex == 0 || width <= 0 || height <= 0) {
		return;
	}
	uint32_t samples[4] = {};
	for (int quadrant = 0; quadrant < 4; ++quadrant) {
		const GLint x = (quadrant % 2 == 0 ? width / 4 : 3 * width / 4);
		const GLint y = (quadrant / 2 == 0 ? height / 4 : 3 * height / 4);
		glGetTextureSubImage(_tex, 0, MIN(x, width - 1), MIN(y, height - 1), 0, 1, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, sizeof(samples[quadrant]), &samples[quadrant]);
	}
	reportGLErrors();
	@synchronized(self) {
		memcpy(_compositedSamples, samples, sizeof(samples));
		++_compositedSampleCount;
	}
}

- (BOOL)copyCompositedSamples: (uint32_t*)samples count: (uint64_t*)count
{
	@synchronized(self) {
		if (_compositedSampleCount == 0) {
			return NO;
		}
		memcpy(samples, _compositedSamples, sizeof(_compositedSamples));
		*count = _compositedSampleCount;
	}
	return YES;
}

- (NSNumber*)_textureId
{
	return [NSNumber numberWithUnsignedInt: _tex];
}

// Each present that was taken, and what else -_drawLayerContents:opacity:flipped: goes by.
- (unsigned long)_drawnContentsState
{
	[_drawableCondition lock];
	unsigned long state = _takenPresentCount;
	[_drawableCondition unlock];
	state = state * 31 + _tex;
	return state * 4 + (_texWritten ? 2 : 0) + ([self presentsThroughSwapchain] ? 1 : 0);
}

// -prepareRender copies the queued drawable into _tex, so drawing the layer is
// just binding that texture and emitting the quad. Its texture parameters were
// set when it was created, and must be left alone: the contents path binds the
// same texture (via -_textureId) and reallocates it with -glTexImage2D.
- (BOOL)_drawLayerContents: (CGRect)bounds opacity: (CGFloat)opacity flipped: (BOOL)flipped
{
	// The layer's native window shows the frames, over what the tree draws beneath it.
	if ([self presentsThroughSwapchain])
		return YES;

	// nothing was copied into _tex yet: it would draw as whatever the driver leaves in a new texture
	if (_tex == 0 || !_texWritten)
		return NO;

	reportGLErrors();

	glEnable(GL_TEXTURE_2D);
	glEnableClientState(GL_TEXTURE_COORD_ARRAY);
	glBindTexture(GL_TEXTURE_2D, _tex);

	// An opaque layer's content has no transparency, whatever alpha the app
	// rendered into its drawables. Sampling alpha as 1 keeps the compositor's
	// blending and alpha test from making such pixels see-through or dropping
	// them.
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_A, [self isOpaque] ? GL_ONE : GL_ALPHA);

	// Texture row 0 (t = 0) is the top of the Metal drawable. When CARenderer
	// has flipped the y-axis on screen (flipped == YES, e.g. inside a flipped
	// NSView or geometryFlipped ancestor), vertex y = 0 is the visual top so
	// it maps to t = 0; otherwise vertex y = 0 is the visual bottom (t = 1).
	const GLfloat textureVertices[4 * 2] = {
		0, flipped ? 0.0f : 1.0f,
		1, flipped ? 0.0f : 1.0f,
		0, flipped ? 1.0f : 0.0f,
		1, flipped ? 1.0f : 0.0f,
	};
	const GLfloat vertices[4 * 2] = {0, 0, (GLfloat) bounds.size.width, 0,
									 0, (GLfloat) bounds.size.height,
									 (GLfloat) bounds.size.width,
									 (GLfloat) bounds.size.height};

	GLint prevEnvMode = GL_MODULATE;
	glGetTexEnviv(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, &prevEnvMode);
	glTexCoordPointer(2, GL_FLOAT, 0, textureVertices);
	glVertexPointer(2, GL_FLOAT, 0, vertices);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
	glColor4f(opacity, opacity, opacity, opacity);
	glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, prevEnvMode);

	glDisableClientState(GL_TEXTURE_COORD_ARRAY);
	glDisable(GL_TEXTURE_2D);

	reportGLErrors();

	return YES;
}

// A Metal layer's content is whatever the app last rendered through -nextDrawable,
// so -drawInContext: has nothing to draw and rasterising it would only produce
// a blank bitmap, which the contents path would then upload over _tex. A delegate
// that implements -displayLayer: is asked to display the layer, as for any layer.
- (void)display
{
	id delegate = [self delegate];
	if ([delegate respondsToSelector:@selector(displayLayer:)])
		[delegate displayLayer:self];
	else
		[self _startContextTimer];
}

//
// overridden methods
//

- (void)removeFromSuperlayer
{
	[self finishCompositedPresent: NO];
	[super removeFromSuperlayer];
}

- (void)_setContext: (CALayerContext*)context
{
	CALayerContext* previous = NS_EXTRA(CALayer, self)->_context;

	[super _setContext: context];

	// Sublayer changes set the same context again; keep the drawables then.
	if (context == previous) {
		return;
	}
	[self setHiddenDrawableRefreshRate: [context hiddenMetalRefreshRate]];

	[self finishCompositedPresent: NO];

	// The render texture and the drawables' GL objects live in the previous
	// context, so they cannot be used in the new one. Release them with that
	// context current.
	CGLContextObj prev = CGLGetCurrentContext();
	if (previous.glContext) {
		CGLSetCurrentContext(previous.glContext);
		CAMetalZeroCopyFlushDeferredGLObjects(previous.glContext);
		if (_tex != 0) {
			glDeleteTextures(1, &_tex);
		}
	}
	_tex = 0;
	_semaphoreProbeContext = NULL;
	// the next render pass decides it for the new context, and tries for a plane again
	_planeAllowed = NO;
	_attemptedPlane = NO;

	// Drop the old drawables and, once there is a GL context, make new ones in
	// it. A layer is usually configured (device, drawableSize) before it is put
	// in a window, and then this is the first point where its drawables can
	// exist.
	[self recreateDrawables];
	CGLSetCurrentContext(prev);

	if (!context.glContext) {
		return;
	}

	// create our textures now using the context's CGLContext
	CGLSetCurrentContext(context.glContext);
	[self createRenderTexture];
	_showsFrameFromBefore = NO;
	// the last frame that was presented without a window shows now
	[_drawableCondition lock];
	std::shared_ptr<CAMetalDrawableActual> frame = std::move(_frameWithoutWindow);
	_frameWithoutWindow = nullptr;
	[_drawableCondition unlock];
	if (frame) {
		auto texture = frame->texture();
		if (texture->width() == (size_t)_drawableSize.width && texture->height() == (size_t)_drawableSize.height && texture->waitForRendering()) {
			texture->uploadToGL(_tex);
			_texWritten = YES;
			// extended range values need the plane more than the first frame does: composited frames hold 0 to 1
			_showsFrameFromBefore = !_wantsExtendedDynamicRangeContent;
		}
	}
	CGLSetCurrentContext(prev);
}

#else

MTL_UNSUPPORTED_CLASS

#endif

@end

#if DARLING_METAL_ENABLED

// For tests (see CAMetalZeroCopy.h): the samples of the last frame that `layer` composited.
extern "C" BOOL CAMetalLayerCopyCompositedSamples(CAMetalLayer* layer, uint32_t* samples, uint64_t* count) {
	if (![layer respondsToSelector: @selector(copyCompositedSamples:count:)]) {
		return NO;
	}
	return [(CAMetalLayerInternal*)layer copyCompositedSamples: samples count: count];
}

#endif
