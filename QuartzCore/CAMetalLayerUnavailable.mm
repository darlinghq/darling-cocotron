/*
This file is part of Darling.

Copyright (C) 2026 Darling contributors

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

// A Metal layer on a host without Metal: the layer keeps the properties a caller sets and
// vends no drawable, because a drawable comes from a Metal device this build has none of.
// The full layer (render and swap through a device) is CAMetalLayer.mm, built when Metal is.
//
// The class's instance layout is fixed by the public header (a legacy ivar pad), so the values
// live in a side object associated with the layer rather than in ivars of this implementation.
//
// Contract: QuartzCore/CAMetalLayer.h. nextDrawable returns nil, and -hasQueuedDrawables
// (the private query the layer context uses before presenting) then reports nothing queued,
// so a client drawing with Metal is shown nothing rather than a stale frame.

#import <QuartzCore/CAMetalLayer.h>
#import <Foundation/NSRaise.h>
#import <objc/runtime.h>

@interface _CAMetalLayerFallbackState : NSObject {
	id<MTLDevice> _device;
	MTLPixelFormat _pixelFormat;
	CGColorSpaceRef _colorspace;
	BOOL _framebufferOnly;
	CGSize _drawableSize;
	BOOL _presentsWithTransaction;
	BOOL _displaySyncEnabled;
	BOOL _wantsExtendedDynamicRangeContent;
	CAEDRMetadata* _EDRMetadata;
	NSUInteger _maximumDrawableCount;
	BOOL _allowsNextDrawableTimeout;
	NSDictionary* _developerHUDProperties;
}
@property(retain) id<MTLDevice> device;
@property MTLPixelFormat pixelFormat;
@property CGColorSpaceRef colorspace;
@property BOOL framebufferOnly;
@property CGSize drawableSize;
@property BOOL presentsWithTransaction;
@property BOOL displaySyncEnabled;
@property BOOL wantsExtendedDynamicRangeContent;
@property(retain) CAEDRMetadata* EDRMetadata;
@property NSUInteger maximumDrawableCount;
@property BOOL allowsNextDrawableTimeout;
@property(copy) NSDictionary* developerHUDProperties;
@end

@implementation _CAMetalLayerFallbackState

@synthesize device = _device;
@synthesize pixelFormat = _pixelFormat;
@synthesize colorspace = _colorspace;
@synthesize framebufferOnly = _framebufferOnly;
@synthesize drawableSize = _drawableSize;
@synthesize presentsWithTransaction = _presentsWithTransaction;
@synthesize displaySyncEnabled = _displaySyncEnabled;
@synthesize wantsExtendedDynamicRangeContent = _wantsExtendedDynamicRangeContent;
@synthesize EDRMetadata = _EDRMetadata;
@synthesize maximumDrawableCount = _maximumDrawableCount;
@synthesize allowsNextDrawableTimeout = _allowsNextDrawableTimeout;
@synthesize developerHUDProperties = _developerHUDProperties;

- (instancetype) init
{
	self = [super init];
	if (self == nil)
		return nil;
	_framebufferOnly = YES;
	_displaySyncEnabled = YES;
	_maximumDrawableCount = 3;
	_allowsNextDrawableTimeout = YES;
	return self;
}

- (void) dealloc
{
	if (_colorspace != NULL)
		CGColorSpaceRelease(_colorspace);
	[super dealloc];
}

- (void) setColorspace: (CGColorSpaceRef) colorspace
{
	if (colorspace == _colorspace)
		return;
	if (_colorspace != NULL)
		CGColorSpaceRelease(_colorspace);
	_colorspace = colorspace != NULL ? CGColorSpaceRetain(colorspace) : NULL;
}

@end

static char kFallbackStateKey;

static _CAMetalLayerFallbackState* layerState(CAMetalLayer* layer)
{
	_CAMetalLayerFallbackState* state = objc_getAssociatedObject(layer, &kFallbackStateKey);
	if (state == nil)
	{
		state = [[_CAMetalLayerFallbackState alloc] init];
		objc_setAssociatedObject(layer, &kFallbackStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		[state release];
	}
	return state;
}

@implementation CAMetalLayer

- (id<MTLDevice>) device { return layerState(self).device; }
- (void) setDevice: (id<MTLDevice>) device { layerState(self).device = device; }

- (id<MTLDevice>) preferredDevice { return layerState(self).device; }

- (MTLPixelFormat) pixelFormat { return layerState(self).pixelFormat; }
- (void) setPixelFormat: (MTLPixelFormat) pixelFormat { layerState(self).pixelFormat = pixelFormat; }

- (CGColorSpaceRef) colorspace { return layerState(self).colorspace; }
- (void) setColorspace: (CGColorSpaceRef) colorspace { layerState(self).colorspace = colorspace; }

- (BOOL) framebufferOnly { return layerState(self).framebufferOnly; }
- (void) setFramebufferOnly: (BOOL) framebufferOnly { layerState(self).framebufferOnly = framebufferOnly; }

- (CGSize) drawableSize { return layerState(self).drawableSize; }
- (void) setDrawableSize: (CGSize) drawableSize { layerState(self).drawableSize = drawableSize; }

- (BOOL) presentsWithTransaction { return layerState(self).presentsWithTransaction; }
- (void) setPresentsWithTransaction: (BOOL) value { layerState(self).presentsWithTransaction = value; }

- (BOOL) displaySyncEnabled { return layerState(self).displaySyncEnabled; }
- (void) setDisplaySyncEnabled: (BOOL) value { layerState(self).displaySyncEnabled = value; }

- (BOOL) wantsExtendedDynamicRangeContent { return layerState(self).wantsExtendedDynamicRangeContent; }
- (void) setWantsExtendedDynamicRangeContent: (BOOL) value { layerState(self).wantsExtendedDynamicRangeContent = value; }

- (CAEDRMetadata*) EDRMetadata { return layerState(self).EDRMetadata; }
- (void) setEDRMetadata: (CAEDRMetadata*) metadata { layerState(self).EDRMetadata = metadata; }

- (NSUInteger) maximumDrawableCount { return layerState(self).maximumDrawableCount; }
- (void) setMaximumDrawableCount: (NSUInteger) count { layerState(self).maximumDrawableCount = count; }

- (BOOL) allowsNextDrawableTimeout { return layerState(self).allowsNextDrawableTimeout; }
- (void) setAllowsNextDrawableTimeout: (BOOL) value { layerState(self).allowsNextDrawableTimeout = value; }

- (NSDictionary*) developerHUDProperties { return layerState(self).developerHUDProperties; }
- (void) setDeveloperHUDProperties: (NSDictionary*) properties { layerState(self).developerHUDProperties = properties; }

// There is no Metal device to take a drawable from.
- (id<CAMetalDrawable>) nextDrawable
{
	return nil;
}

// The private queries CALayerContext makes on any CAMetalLayer: nothing has been queued for
// presentation and there is nothing to prepare.
- (BOOL) hasQueuedDrawables
{
	return NO;
}

- (void) prepareRender
{
}

@end