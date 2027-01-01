// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Exercises scheduled presents in a window and cancellation of pending frames.
// Needs a window system and a Metal device. Exits 77 without either.

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CABase.h>
#import <QuartzCore/CAMetalLayer.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(test) do { if (!(test)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #test); ++failures; } } while (0)

static void pump(void)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}

static BOOL waitFor(dispatch_semaphore_t first, dispatch_semaphore_t second, CFTimeInterval deadline)
{
	BOOL firstDone = NO;
	BOOL secondDone = second == NULL;
	while (CACurrentMediaTime() < deadline) {
		firstDone = firstDone || dispatch_semaphore_wait(first, DISPATCH_TIME_NOW) == 0;
		secondDone = secondDone || dispatch_semaphore_wait(second, DISPATCH_TIME_NOW) == 0;
		if (firstDone && secondDone) {
			return YES;
		}
		pump();
	}
	return NO;
}

static CAMetalLayer* newLayer(id<MTLDevice> device)
{
	CAMetalLayer* layer = [[CAMetalLayer alloc] init];
	layer.device = device;
	layer.drawableSize = CGSizeMake(64, 48);
	layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
	return layer;
}

static id<MTLCommandBuffer> clearDrawable(id<MTLCommandQueue> queue, id<CAMetalDrawable> drawable)
{
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = drawable.texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(0.25, 0.5, 0.75, 1);
	[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
	return commands;
}

static void testWindow(id<MTLDevice> device, BOOL transactions, BOOL displaySync)
{
	NSWindow* window = [[NSWindow alloc] initWithContentRect: NSMakeRect(10, 10, 64, 48)
		styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	window.releasedWhenClosed = NO;
	NSView* view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 64, 48)];
	CAMetalLayer* layer = newLayer(device);
	layer.presentsWithTransaction = transactions;
	layer.displaySyncEnabled = displaySync;
	view.layer = layer;
	view.wantsLayer = YES;
	window.contentView = view;
	[window orderFront: nil];
	for (unsigned i = 0; i < 10; ++i) {
		pump();
	}

	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<CAMetalDrawable> first = [layer nextDrawable];
	id<CAMetalDrawable> second = [layer nextDrawable];
	CHECK(first != nil && second != nil);
	if (first && second) {
		dispatch_semaphore_t firstDone = dispatch_semaphore_create(0);
		dispatch_semaphore_t secondDone = dispatch_semaphore_create(0);
		__block CFTimeInterval firstTime = 0;
		__block CFTimeInterval secondTime = 0;
		dispatch_retain(firstDone);
		dispatch_retain(secondDone);
		[first addPresentedHandler: ^(id<MTLDrawable> drawable) {
			firstTime = drawable.presentedTime;
			dispatch_semaphore_signal(firstDone);
			dispatch_release(firstDone);
		}];
		[second addPresentedHandler: ^(id<MTLDrawable> drawable) {
			secondTime = drawable.presentedTime;
			dispatch_semaphore_signal(secondDone);
			dispatch_release(secondDone);
		}];

		id<MTLCommandBuffer> firstCommands = clearDrawable(queue, first);
		id<MTLCommandBuffer> secondCommands = clearDrawable(queue, second);
		const CFTimeInterval due = CACurrentMediaTime() + 0.5;
		[firstCommands presentDrawable: first atTime: due];
		[secondCommands presentDrawable: second afterMinimumDuration: 0.15];
		[secondCommands commit];
		[firstCommands commit];
		[firstCommands waitUntilCompleted];
		CHECK(firstCommands.status == MTLCommandBufferStatusCompleted);
		CHECK(CACurrentMediaTime() < due);
		CHECK(waitFor(firstDone, secondDone, due + 2.0));
		CHECK(firstTime >= due && secondTime >= firstTime + 0.15);

		// The direct request gives the second drawable its own minimum display time.
		id<CAMetalDrawable> third = [layer nextDrawable];
		CHECK(third != nil);
		if (third) {
			id<MTLCommandBuffer> commands = clearDrawable(queue, third);
			[commands commit];
			[commands waitUntilScheduled];
			dispatch_semaphore_t done = dispatch_semaphore_create(0);
			__block CFTimeInterval thirdTime = 0;
			dispatch_retain(done);
			[third addPresentedHandler: ^(id<MTLDrawable> drawable) {
				thirdTime = drawable.presentedTime;
				dispatch_semaphore_signal(done);
				dispatch_release(done);
			}];
			[third presentAfterMinimumDuration: 0.1];
			CHECK(waitFor(done, NULL, CACurrentMediaTime() + 2.0));
			CHECK(thirdTime >= secondTime + 0.1);
			dispatch_release(done);

			id<CAMetalDrawable> fourth = [layer nextDrawable];
			CHECK(fourth != nil);
			if (fourth) {
				id<MTLCommandBuffer> commands = clearDrawable(queue, fourth);
				[commands commit];
				[commands waitUntilScheduled];
				dispatch_semaphore_t done = dispatch_semaphore_create(0);
				__block CFTimeInterval fourthTime = 0;
				dispatch_retain(done);
				[fourth addPresentedHandler: ^(id<MTLDrawable> drawable) {
					fourthTime = drawable.presentedTime;
					dispatch_semaphore_signal(done);
					dispatch_release(done);
				}];
				[fourth presentAtTime: CACurrentMediaTime() - 1];
				CHECK(waitFor(done, NULL, CACurrentMediaTime() + 2.0));
				CHECK(fourthTime >= thirdTime);
				dispatch_release(done);
			}
		}
		dispatch_release(firstDone);
		dispatch_release(secondDone);
	}
	[window close];
	[queue release];
	[layer release];
	[view release];
	[window release];
}

static void testCancellation(id<MTLDevice> device)
{
	for (unsigned operation = 0; operation < 2; operation++) {
		CAMetalLayer* layer = newLayer(device);
		dispatch_semaphore_t done = dispatch_semaphore_create(0);
		__block CFTimeInterval time = -1;
		@autoreleasepool {
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			CHECK(drawable != nil);
			if (drawable) {
				dispatch_retain(done);
				[drawable addPresentedHandler: ^(id<MTLDrawable> result) {
					time = result.presentedTime;
					dispatch_semaphore_signal(done);
					dispatch_release(done);
				}];
			}
			[drawable presentAtTime: CACurrentMediaTime() + 30.0];
		}
		if (operation == 0) {
			layer.drawableSize = CGSizeMake(80, 48);
		} else {
			layer.device = nil;
		}
		CHECK(waitFor(done, NULL, CACurrentMediaTime() + 2.0));
		CHECK(time == 0);
		if (operation == 0) {
			CHECK([layer nextDrawable] != nil);
		}
		[layer release];
		dispatch_release(done);
	}
}

// Keep the layer composited so the context flush must return pool slots.
static NSWindow* newCompositedWindow(CAMetalLayer* layer)
{
	NSWindow* window = [[NSWindow alloc] initWithContentRect: NSMakeRect(10, 10, 64, 48)
		styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	window.releasedWhenClosed = NO;
	NSView* view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 64, 48)];
	layer.opacity = 0.99;
	view.layer = layer;
	view.wantsLayer = YES;
	window.contentView = view;
	[view release];
	[window orderFront: nil];
	for (unsigned i = 0; i < 10; ++i) {
		pump();
	}
	return window;
}

static BOOL renderFrames(CAMetalLayer* layer, id<MTLCommandQueue> queue, NSUInteger frames,
                         dispatch_semaphore_t done, unsigned* callbacks, unsigned* displayed)
{
	for (NSUInteger i = 0; i < frames; ++i) {
		@autoreleasepool {
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (!drawable) {
				return NO;
			}
			[drawable addPresentedHandler: ^(id<MTLDrawable> result) {
				if (result.presentedTime > 0) {
					__atomic_add_fetch(displayed, 1, __ATOMIC_RELAXED);
				}
				__atomic_add_fetch(callbacks, 1, __ATOMIC_RELEASE);
				dispatch_semaphore_signal(done);
			}];
			id<MTLCommandBuffer> commands = clearDrawable(queue, drawable);
			[commands presentDrawable: drawable];
			[commands commit];
			[commands waitUntilScheduled];
		}
	}
	return YES;
}

static void testDrawablePoolWithoutRunLoop(id<MTLDevice> device)
{
	for (NSUInteger slots = 2; slots <= 3; ++slots) {
		for (unsigned worker = 0; worker <= 1; ++worker) {
			CAMetalLayer* layer = newLayer(device);
			layer.maximumDrawableCount = slots;
			NSWindow* window = newCompositedWindow(layer);
			id<MTLCommandQueue> queue = [device newCommandQueue];
			dispatch_semaphore_t presented = dispatch_semaphore_create(0);
			unsigned* callbacks = calloc(1, sizeof(unsigned));
			unsigned* displayed = calloc(1, sizeof(unsigned));
			const NSUInteger frames = slots + 2;
			BOOL acquired = NO;
			if (worker) {
				dispatch_semaphore_t rendered = dispatch_semaphore_create(0);
				__block BOOL workerAcquired = NO;
				dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
					workerAcquired = renderFrames(layer, queue, frames, presented, callbacks, displayed);
					dispatch_semaphore_signal(rendered);
				});
				BOOL finished = waitFor(rendered, NULL, CACurrentMediaTime() + 8.0);
				CHECK(finished);
				if (!finished) {
					exit(1);
				}
				acquired = workerAcquired;
				dispatch_release(rendered);
			} else {
				acquired = renderFrames(layer, queue, frames, presented, callbacks, displayed);
			}
			CHECK(acquired);
			if (acquired) {
				BOOL complete = YES;
				CFTimeInterval limit = CACurrentMediaTime() + 2.0;
				for (NSUInteger i = 0; i < frames; ++i) {
					complete = waitFor(presented, NULL, limit) && complete;
				}
				CHECK(complete);
				CHECK(__atomic_load_n(callbacks, __ATOMIC_ACQUIRE) == frames);
				CHECK(__atomic_load_n(displayed, __ATOMIC_RELAXED) > 0);
				if (!complete) {
					exit(1);
				}
				free(callbacks);
				free(displayed);
				dispatch_release(presented);
			}
			[window close];
			[queue release];
			[layer release];
			[window release];
		}
	}
}

static void testHiddenWindowContinues(id<MTLDevice> device)
{
	CAMetalLayer* layer = newLayer(device);
	layer.maximumDrawableCount = 2;
	NSWindow* window = newCompositedWindow(layer);
	id<MTLCommandQueue> queue = [device newCommandQueue];
	[window.contentView setHidden: YES];
	[window orderOut: nil];

	dispatch_semaphore_t presented = dispatch_semaphore_create(0);
	unsigned callbacks = 0;
	unsigned displayed = 0;
	const NSUInteger frames = 5;
	BOOL acquired = renderFrames(layer, queue, frames, presented, &callbacks, &displayed);
	CHECK(acquired);
	if (!acquired) {
		exit(1);
	}
	BOOL complete = YES;
	CFTimeInterval limit = CACurrentMediaTime() + 2.0;
	for (NSUInteger i = 0; i < frames; ++i) {
		complete = waitFor(presented, NULL, limit) && complete;
	}
	CHECK(complete);
	if (!complete) {
		exit(1);
	}
	CHECK(__atomic_load_n(&callbacks, __ATOMIC_ACQUIRE) == frames);
	CHECK(__atomic_load_n(&displayed, __ATOMIC_RELAXED) == 0);
	dispatch_release(presented);
	[window close];
	[queue release];
	[layer release];
	[window release];
}

@interface PresentationLifetimeLayer : CAMetalLayer
{
@public
	dispatch_semaphore_t destroyed;
}
@end

@implementation PresentationLifetimeLayer
- (void)dealloc
{
	dispatch_semaphore_t done = destroyed;
	[super dealloc];
	dispatch_semaphore_signal(done);
}
@end

static void testDrawableLayerLifetime(id<MTLDevice> device)
{
	dispatch_semaphore_t destroyed = dispatch_semaphore_create(0);
	dispatch_semaphore_t presented = dispatch_semaphore_create(0);
	__block BOOL ownsLayer = NO;
	__block CFTimeInterval time = -1;
	@autoreleasepool {
		PresentationLifetimeLayer* layer = [PresentationLifetimeLayer new];
		layer->destroyed = destroyed;
		layer.device = device;
		layer.drawableSize = CGSizeMake(64, 48);
		id<CAMetalDrawable> drawable = [layer nextDrawable];
		CHECK(drawable != nil && drawable.layer == layer);
		void* identity = layer;
		[layer release];
		CHECK((void*)drawable.layer == identity);
		[drawable addPresentedHandler: ^(id<MTLDrawable> result) {
			ownsLayer = (void*)[(id<CAMetalDrawable>)result layer] == identity;
			time = result.presentedTime;
			dispatch_semaphore_signal(presented);
		}];
		[drawable presentAtTime: CACurrentMediaTime() + 0.05];
	}
	BOOL finished = waitFor(presented, destroyed, CACurrentMediaTime() + 2.0);
	CHECK(finished && ownsLayer && time == 0);
	if (!finished) {
		exit(1);
	}
	dispatch_release(destroyed);
	dispatch_release(presented);
}

static void testPresentedHandlerCanAcquire(id<MTLDevice> device)
{
	CAMetalLayer* layer = newLayer(device);
	layer.maximumDrawableCount = 2;
	NSWindow* window = newCompositedWindow(layer);
	id<MTLCommandQueue> queue = [device newCommandQueue];
	@autoreleasepool {
		id<CAMetalDrawable> first = [layer nextDrawable];
		id<CAMetalDrawable> held = [layer nextDrawable];
		CHECK(first != nil && held != nil);
		if (first && held) {
			dispatch_semaphore_t done = dispatch_semaphore_create(0);
			__block BOOL acquired = NO;
			[first addPresentedHandler: ^(id<MTLDrawable> drawable) {
				@autoreleasepool {
					acquired = [(id<CAMetalDrawable>)drawable layer] == layer && [layer nextDrawable] != nil;
				}
				dispatch_semaphore_signal(done);
			}];
			id<MTLCommandBuffer> commands = clearDrawable(queue, first);
			[commands presentDrawable: first];
			[commands commit];
			BOOL finished = waitFor(done, NULL, CACurrentMediaTime() + 3.0);
			CHECK(finished && acquired);
			if (!finished) {
				exit(1);
			}
			dispatch_release(done);
		}
	}
	[window close];
	[queue release];
	[layer release];
	[window release];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device || [NSScreen screens].count == 0) {
			puts("SKIP no Metal device or screen");
			return 77;
		}
		testCancellation(device);
		testDrawableLayerLifetime(device);
		testPresentedHandlerCanAcquire(device);
		testDrawablePoolWithoutRunLoop(device);
		testHiddenWindowContinues(device);
		testWindow(device, NO, YES);
		testWindow(device, YES, NO);
	}
	puts(failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
