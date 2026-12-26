/*
 * CAMetalLayer: a drawable that is recycled while the previous user of its slot is
 * still finishing its presented callback keeps its own state.
 *
 * A drawable's presented callback is called by the compositor on the main thread. The
 * callback gives the drawable's slot back to the layer, so another thread's -nextDrawable
 * may take the slot and present a new drawable from it at once, installing that
 * drawable's callback in the very function object the compositor is still running. The
 * compositor's callback has to go on using the drawable it was made for: it must not
 * release the new drawable's texture and C++ drawable, and the new drawable's own
 * callback must not be dropped.
 *
 * The recycling is made to happen at the worst point by stalling the main thread in
 * -[CAMetalLayerInternal releaseDrawable:] (right after it frees the slot) for long enough
 * for a second thread, which waits in -nextDrawable, to present the next drawable of the slot. On a real machine the same
 * happens when the main thread is preempted there.
 *
 * Needs a display (Xvfb is enough) and a Metal device (any Vulkan driver,
 * e.g. lavapipe). Prints SKIP and exits 0 without a device.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CABase.h>
#import <objc/runtime.h>
#include <stdatomic.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
	if (!ok) {
		fprintf(stderr, "FAIL: %s\n", what);
		failures++;
	}
}

static void spinUntil(BOOL (^done)(void), NSTimeInterval limit) {
	NSDate *end = [NSDate dateWithTimeIntervalSinceNow: limit];
	while (!done() && [end timeIntervalSinceNow] > 0) {
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
	}
}

static IMP originalReleaseDrawable;
static atomic_bool stallNextRelease;

// The slot is free once the original ran; stay here long enough for the thread that waits
// for a drawable to take the slot and present from it.
static void releaseDrawableThenStall(id self, SEL _cmd, NSUInteger index) {
	((void (*)(id, SEL, NSUInteger))originalReleaseDrawable)(self, _cmd, index);
	if ([NSThread isMainThread] && atomic_exchange(&stallNextRelease, false)) {
		usleep(500 * 1000);
	}
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}

		// The slot recycling under test is the compositor's; a layer presenting through a swapchain has no slots.
		CFPreferencesSetAppValue(CFSTR("CAMetalLayerForceOpenGL"), kCFBooleanTrue, kCFPreferencesCurrentApplication);

		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 64, 48)
			styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
		[window setReleasedWhenClosed: NO];
		NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 64, 48)];
		CAMetalLayer *layer = [CAMetalLayer layer];
		layer.device = device;
		layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
		layer.drawableSize = CGSizeMake(64, 48);
		layer.allowsNextDrawableTimeout = NO;
		host.layer = layer;
		host.wantsLayer = YES;
		[window setContentView: host];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];

		if (layer.maximumDrawableCount != 3) {
			printf("SKIP: the layer has %lu drawables, the test is written for 3\n", (unsigned long)layer.maximumDrawableCount);
			return 0;
		}

		Method method = class_getInstanceMethod([layer class], @selector(releaseDrawable:));
		if (method == NULL) {
			fprintf(stderr, "FAIL: the layer has no -releaseDrawable:\n");
			return 1;
		}
		originalReleaseDrawable = method_setImplementation(method, (IMP)releaseDrawableThenStall);

		// All three drawables are checked out, A among them; A's slot is the one the second
		// thread gets once the compositor reports A as presented.
		id<CAMetalDrawable> held = [layer nextDrawable];
		id<CAMetalDrawable> a = [layer nextDrawable];
		id<CAMetalDrawable> a2 = [layer nextDrawable];
		expect(held != nil && a != nil && a2 != nil, "the three drawables are available");

		// All three drawables are out, so this thread waits for one in -nextDrawable.
		__block id<CAMetalDrawable> b = nil;
		__block BOOL bPresentedHandlerRan = NO;
		__block BOOL bHadTextureWhenPresented = NO;
		__block BOOL workerDone = NO;
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
			@autoreleasepool {
				b = [[layer nextDrawable] retain];
				[b addPresentedHandler: ^(id<MTLDrawable> d) {
					bPresentedHandlerRan = YES;
					bHadTextureWhenPresented = [(id<CAMetalDrawable>)d texture] != nil;
				}];
				[b present];
				workerDone = YES;
			}
		});
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
		expect(!workerDone, "the second thread waits for a drawable");

		// The compositor shows A in one pass and reports it as presented in the next.
		atomic_store(&stallNextRelease, true);
		[a present];
		spinUntil(^{ return workerDone; }, 10);
		expect(b != nil, "the slot of the presented drawable was handed out again");
		// Let the compositor take the second thread's present as well.
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];

		// A layer that lost a drawable would wait for it for ever; make that a failure instead of a hang.
		layer.allowsNextDrawableTimeout = YES;

		// Presenting further drawables makes the compositor report the recycled one as presented.
		for (int i = 0; i < 6; ++i) {
			id<CAMetalDrawable> next = [layer nextDrawable];
			expect(next != nil, "the layer keeps handing out drawables");
			[next present];
			[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
		}
		spinUntil(^{ return bPresentedHandlerRan; }, 2);
		expect(bPresentedHandlerRan, "the recycled drawable's own presented callback ran");
		expect(bHadTextureWhenPresented, "the recycled drawable keeps its texture until it is shown");

		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
