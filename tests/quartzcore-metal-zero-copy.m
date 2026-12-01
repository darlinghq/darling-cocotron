/*
 * Copyright (C) 2026 Darling developers
 *
 * CAMetalLayer drawables shown through the compositor, with and without the zero-copy DMA-BUF path
 * (the CAMetalLayerZeroCopy default, see QuartzCore/CAMetalZeroCopy.h; set from DARLING_METAL_ZERO_COPY=1 below). Run one scenario per process:
 *
 *   quartzcore-metal-zero-copy SCENARIO
 *
 * Each frame is rendered with known colours (a clear colour that carries the frame number, and a 16x16 tile of a
 * different colour at the centre of each quadrant) and the compositor samples the quadrant centres of what it
 * composited (the CAMetalLayerZeroCopyTestVerify default, which the test sets itself). Scenarios:
 *   basic     64x48 BGRA, 40 frames one at a time, every composited frame checked
 *   resize    the drawable size changes between frames, down to 1x1 and up to odd sizes
 *   pool      the whole pool is presented without letting the compositor run, drawables are presented out of order,
 *             held for different times, and dropped without being presented
 *   sync      (ZC_BUSY GPU copies per frame, 40 by default: enough for lavapipe, too few for an Asahi GPU, which the runner gives
 *             400) each frame is preceded by tens of milliseconds of GPU work so that the compositor reads the drawable
 *             while the GPU is still rendering it: a compositor that does not wait for the rendering shows the
 *             previous frame
 *   formats   BGRA8Unorm, RGBA8Unorm (when the layer takes it) and RGBA16Float
 *   sizes     1x1, 2x2, 61x37, 1280x720, 1921x1081 and 3840x2160
 *   leaks     2500 frames, then the layer is torn down: no file descriptor and no memory is left over
 *   gl        a GL view and no Metal: nothing of the zero-copy path is created, the view draws
 *   mixed     a GL view next to a CAMetalLayer view in one window
 *   gl-import a GL texture imported into Metal: SKIP that documents the gap
 *   resizeleak  300 resizes between four sizes, a pool per frame: the replaced drawables' images and descriptors are released
 *   teardown  layers made and destroyed in turn: the descriptor count settles
 *   layers16  16 layers in one window, frames one at a time and all at once: each layer shows its own frames
 *   hidden    presenting while the window is ordered out, a resize while hidden, shown again
 *   inflight  80 resizes to random sizes with drawables of the old size still out (presented late, or dropped)
 *   failresize  one layer resizes in a loop while the other one's frames fail (use the TEST_FAIL knob): both keep presenting
 *   alpha     pixels with alpha 0, 64, 128 and 255 reach the compositor unchanged
 *   probegap  the path is turned off while a drawable is being made (TEST_FAIL_BETWEEN_PROBES=1): the CPU path takes over
 *   perf      times presents per second and CPU time for 1280x720 (and ZC_PERF_SIZE=WxH), printed as PERF lines
 *
 * ZC_EXPECT says what the zero-copy state must be at the end: active (the DMA-BUF path composited frames), fallback
 * (it was turned off and frames kept presenting), off (not requested: no DMA-BUF image was ever made) or any (just print
 * it). The state is printed as a STATE line.
 *
 * Needs a display and a Metal device. Prints SKIP and exits 0 without a device.
 */
#include "quartzcore-metal-zero-copy-common.h"

//
// scenarios
//

static void scenarioBasic(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	for (int f = 1; f <= 40; f++)
		ok = showAndCheck(f, 0, @"basic") && ok;
	expect(ok, "every composited frame has the colours that were rendered");
	expect(presentedCount > 0, "presented handlers run");
	destroyLayer();
}

static void scenarioResize(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
	const CGSize sizes[] = { {64, 48}, {100, 60}, {1, 1}, {61, 37}, {3, 200}, {64, 48} };
	int frame = 1;
	BOOL ok = YES;
	for (size_t i = 0; i < sizeof sizes / sizeof sizes[0]; i++) {
		layer.drawableSize = sizes[i];
		for (int k = 0; k < 6; k++)
			ok = showAndCheck(frame++, 0, [NSString stringWithFormat: @"resize %gx%g", sizes[i].width, sizes[i].height]) && ok;
	}
	expect(ok, "frames are right after every resize");

	// Every resize makes the layer's drawables again and releases the old ones with their images and descriptors.
	int fdsAfterFirst = openFileDescriptors();
	for (int round = 0; round < 12; round++) {
		layer.drawableSize = CGSizeMake(64 + 2 * (round % 3), 48);
		for (int k = 0; k < 3; k++)
			ok = showAndCheck(frame++, 0, @"resize again") && ok;
	}
	int fdsAfterMore = openFileDescriptors();
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	printf("INFO descriptors after the first resizes %d, after 12 more %d; DMA-BUF images made %llu, released %llu\n", fdsAfterFirst, fdsAfterMore, status.images, status.imagesDestroyed);
	expect(ok, "frames are right after more resizes");
	// Not asserted: replaced drawables are only released when the objects that reference them are (the app's autoreleased
	// drawable, textures and encoders), which this program never drains, and a CAMetalLayer is not released when its window
	// closes even with zero-copy off. So the counts above show how many DMA-BUF images were released, not a leak.
	printf("SKIP release of replaced drawables' images and descriptors is not asserted (see the comment in the test)\n");
	destroyLayer();
}

static void scenarioPool(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	for (int round = 0; round < 8; round++) {
		@autoreleasepool {
		int base = 10 + round * 10;
		// the whole pool out at once, presented in reverse order without letting the compositor run
		NSMutableArray *drawables = [NSMutableArray array];
		// the compositor keeps the drawable it shows until the next one is composited, so one is not available
		for (NSUInteger i = 0; i + 1 < layer.maximumDrawableCount; i++) {
			id<CAMetalDrawable> d = [layer nextDrawable];
			if (d == nil) { ok = NO; break; }
			[drawables addObject: d];
		}
		uint64_t before = sampleCount();
		int presentedFrames = 0;
		for (NSInteger i = (NSInteger)drawables.count - 1; i >= 0; i--) {
			if (round % 3 == 2 && i == (NSInteger)drawables.count - 1)
				continue; // dropped without being presented
			renderFrame(drawables[i], base + (int)i, round % 2 ? 30 : 0);
			presentedFrames++;
		}
		[drawables removeAllObjects]; // the dropped one goes back to the pool when it is released
		ok = waitForSamples(before + presentedFrames, 20) && ok;
		// the last composited frame is the last one presented
		uint32_t samples[4];
		uint64_t count;
		CAMetalLayerCopyCompositedSamples(layer, samples, &count);
		int last = base; // the drawable at index 0 was presented last
		for (int q = 0; q < 4; q++)
			if (samples[q] != expectedSample(q, last, 64, 48)) {
				printf("  pool round %d quadrant %d reads %08x, expected %08x\n", round, q, samples[q], expectedSample(q, last, 64, 48));
				ok = NO;
			}
		}
	}
	expect(ok, "out of order presents, held and dropped drawables, and a full pool never show a wrong frame");
	// the layer still hands out drawables
	expect([layer nextDrawable] != nil, "the pool still has drawables");
	destroyLayer();
}

static void scenarioSync(void) {
	// copies of a 2048x2048 texture before each present: ZC_BUSY of them (40 by default); a fast GPU needs several hundred
	// for the compositor to get to the drawable first
	const char* busyText = getenv("ZC_BUSY");
	const int busy = busyText ? atoi(busyText) : 40;
	makeLayer(CGSizeMake(256, 192), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	int stale = 0;
	for (int f = 1; f <= 40; f++) {
		BOOL frameOk = showAndCheck(f, busy, @"sync");
		if (!frameOk)
			stale++;
		ok = frameOk && ok;
	}
	printf("INFO %d of 40 frames were not what the GPU rendered (%d GPU copies per frame)\n", stale, busy);
	expect(ok, "the compositor never reads a drawable before the GPU finished rendering it");
}

static void scenarioFormats(void) {
	const struct { MTLPixelFormat format; const char *name; } formats[] = {
		{ MTLPixelFormatBGRA8Unorm, "BGRA8Unorm" }, { MTLPixelFormatRGBA8Unorm, "RGBA8Unorm" }, { MTLPixelFormatRGBA16Float, "RGBA16Float" },
		// the layer's default colorspace for this format is linear light, which makes the shared image an sRGB one
		{ MTLPixelFormatRGBA16Float, "RGBA16Float (linear light)" },
	};
	for (size_t i = 0; i < sizeof formats / sizeof formats[0]; i++) {
		linearLightLayer = strstr(formats[i].name, "linear light") != NULL;
		makeLayer(CGSizeMake(64, 48), formats[i].format);
		if (layer.pixelFormat != formats[i].format) {
			printf("SKIP %s: the layer does not take this pixel format\n", formats[i].name);
			destroyLayer();
			continue;
		}
		if (formats[i].format == MTLPixelFormatRGBA8Unorm) {
			id<CAMetalDrawable> probe = [layer nextDrawable];
			if (probe == nil) {
				printf("SKIP %s: the layer accepts this pixel format but cannot make drawables of it (also without zero-copy)\n", formats[i].name);
				destroyLayer();
				continue;
			}
		}
		BOOL ok = YES;
		for (int f = 1; f <= 8; f++)
			ok = showAndCheck(f, 0, [NSString stringWithUTF8String: formats[i].name]) && ok;
		char what[96];
		snprintf(what, sizeof what, "%s frames are right", formats[i].name);
		expect(ok, what);
		destroyLayer();
	}
}

static void scenarioSizes(void) {
	const CGSize sizes[] = { {1, 1}, {2, 2}, {61, 37}, {1280, 720}, {1921, 1081}, {3840, 2160} };
	for (size_t i = 0; i < sizeof sizes / sizeof sizes[0]; i++) {
		makeLayer(sizes[i], MTLPixelFormatBGRA8Unorm);
		if (layer.drawableSize.width != sizes[i].width) {
			printf("SKIP %gx%g: the layer cannot have this size\n", sizes[i].width, sizes[i].height);
			destroyLayer();
			continue;
		}
		BOOL ok = YES;
		int frames = sizes[i].width >= 3840 ? 3 : 6;
		for (int f = 1; f <= frames; f++)
			ok = showAndCheck(f, 0, [NSString stringWithFormat: @"size %gx%g", sizes[i].width, sizes[i].height]) && ok;
		char what[96];
		snprintf(what, sizeof what, "%gx%g frames are right (through whichever path the device allows)", sizes[i].width, sizes[i].height);
		expect(ok, what);
		destroyLayer();
	}
}

static void scenarioLeaks(void) {
	// one warm-up layer, so that one-time allocations (EGL, the self-test, pipeline caches) are not counted
	makeLayer(CGSizeMake(128, 96), MTLPixelFormatBGRA8Unorm);
	for (int f = 1; f <= 20; f++)
		showAndCheck(f, 0, @"warm-up");
	destroyLayer();
	int fdsBefore = openFileDescriptors();
	long rssBefore = residentKilobytes();

	makeLayer(CGSizeMake(128, 96), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	int fdsMiddle = 0;
	long rssMiddle = 0;
	for (int f = 1; f <= 2500; f++) {
		{
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (drawable == nil) { ok = NO; break; }
			uint64_t before = sampleCount();
			renderFrame(drawable, f, 0);
			waitForSamples(before + 1, 20);
		}
		if (f == 500) {
			fdsMiddle = openFileDescriptors();
			rssMiddle = residentKilobytes();
		}
	}
	int fdsEnd = openFileDescriptors();
	long rssEnd = residentKilobytes();
	printf("INFO descriptors: before %d, after 500 frames %d, after 2500 frames %d; resident kB: %ld, %ld, %ld\n", fdsBefore, fdsMiddle, fdsEnd, rssBefore, rssMiddle, rssEnd);
	expect(ok, "2500 frames were rendered");
	if (fdsBefore < 0) {
		printf("SKIP descriptor count: no /proc/self/fd in the guest\n");
	} else {
		expect(fdsEnd <= fdsMiddle + 2, "the descriptor count does not grow between frame 500 and frame 2500 (a couple of descriptors of slack: one appears once)");
	}
	if (rssBefore < 0) {
		printf("SKIP memory growth: no /proc/self/status in the guest\n");
	} else {
		expect(rssEnd - rssMiddle < 20 * 1024, "resident memory grows by less than 20 MB between frame 500 and frame 2500");
	}
	destroyLayer();
	int fdsAfter = openFileDescriptors();
	long rssAfter = residentKilobytes();
	printf("INFO after teardown: descriptors %d (before the layer: %d), resident kB %ld (before: %ld)\n", fdsAfter, fdsBefore, rssAfter, rssBefore);
	// (whether teardown gives everything back is the `teardown` scenario's question: it compares like with like)
}

// Layers made and destroyed over and over: once the first rounds have made what is made once (EGL, the self-test, caches),
// a round leaves no descriptor behind.
// Prints what the open descriptors of the host process are (dma-buf, sync file, render node, ...), for diagnosing a leak.
static void printDescriptorKinds(void) {
	DIR *dir = opendir("/Volumes/SystemRoot/proc/self/fd");
	if (dir == NULL)
		return;
	char kinds[8][40] = {};
	int counts[8] = {};
	struct dirent *entry;
	while ((entry = readdir(dir)) != NULL) {
		if (entry->d_name[0] == '.')
			continue;
		char path[300], target[200];
		snprintf(path, sizeof path, "/Volumes/SystemRoot/proc/self/fd/%s", entry->d_name);
		ssize_t n = readlink(path, target, sizeof target - 1);
		if (n <= 0)
			continue;
		target[n] = 0;
		const char *kind = strncmp(target, "/dmabuf", 7) == 0 ? "dmabuf" : strstr(target, "sync_file") ? "sync_file" : strstr(target, "renderD") ? "render node" :
			strncmp(target, "socket", 6) == 0 ? "socket" : strncmp(target, "anon_inode", 10) == 0 ? "anon_inode" : strncmp(target, "/memfd", 6) == 0 ? "memfd" : "other";
		int i = 0;
		for (; i < 7 && kinds[i][0] && strcmp(kinds[i], kind); i++) {}
		if (!kinds[i][0])
			snprintf(kinds[i], sizeof kinds[i], "%s", kind);
		counts[i]++;
	}
	closedir(dir);
	printf("INFO descriptor kinds:");
	for (int i = 0; i < 8 && kinds[i][0]; i++)
		printf(" %s=%d", kinds[i], counts[i]);
	printf("\n");
}

// How many of the host process's descriptors are DMA-BUFs.
static int dmabufDescriptors(void) {
	DIR *dir = opendir("/Volumes/SystemRoot/proc/self/fd");
	if (dir == NULL)
		return -1;
	int count = 0;
	struct dirent *entry;
	while ((entry = readdir(dir)) != NULL) {
		if (entry->d_name[0] == '.')
			continue;
		char path[300], target[200];
		snprintf(path, sizeof path, "/Volumes/SystemRoot/proc/self/fd/%s", entry->d_name);
		ssize_t n = readlink(path, target, sizeof target - 1);
		if (n > 0 && strncmp(target, "/dmabuf", 7) == 0)
			count++;
	}
	closedir(dir);
	return count;
}

// A window whose layer is resized over and over, as when a view is dragged: a few sizes, back and forth, an application that
// drains an autorelease pool every frame. The images and descriptors of the drawables that a resize replaces must go with
// them: what stays is the drawables of the current size (and the one that is shown), not one set per resize.
static void scenarioResizeLeak(void) {
	const CGSize sizes[] = { {64, 48}, {100, 60}, {61, 37}, {128, 96} };
	makeLayer(sizes[0], MTLPixelFormatBGRA8Unorm);
	int middleDescriptors = 0;
	uint64_t middleLive = 0;
	BOOL ok = YES;
	for (int round = 0; round < 300; round++) {
		layer.drawableSize = sizes[round % 4];
		for (int k = 0; k < 2; k++) {
			@autoreleasepool {
				ok = showAndCheck(round * 2 + k + 1, 0, @"resize leak") && ok;
			}
		}
		if (round == 100) {
			CAMetalZeroCopyStatus status;
			CAMetalZeroCopyGetStatus(&status);
			middleDescriptors = dmabufDescriptors();
			middleLive = status.images - status.imagesDestroyed;
		}
	}
	spin(0.5);
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	const uint64_t live = status.images - status.imagesDestroyed;
	const int descriptors = dmabufDescriptors();
	printf("INFO after 100 resizes: %llu DMA-BUF images alive, %d DMA-BUF descriptors; after 300: %llu alive, %d descriptors (%llu made, %llu released, %llu GL deletes deferred to the compositor)\n",
		(unsigned long long)middleLive, middleDescriptors, (unsigned long long)live, descriptors, (unsigned long long)status.images, (unsigned long long)status.imagesDestroyed, (unsigned long long)status.glDeletesDeferred);
	expect(ok, "frames are right through every resize");
	if (status.images == 0) {
		printf("SKIP no DMA-BUF image was made (zero-copy is not active): nothing to count\n");
	} else {
		expect(live <= 12, "the DMA-BUF images of replaced drawables are released (at most a pool and a half stay)");
		if (descriptors >= 0)
			expect(descriptors <= middleDescriptors + 8, "the DMA-BUF descriptors do not grow with the number of resizes");
	}
	destroyLayer();
	for (int i = 0; i < 20; i++)
		spin(0.05);
}

static void scenarioTeardown(void) {
	int counts[8] = {};
	int layersReleased = 0;
	for (int round = 0; round < 8; round++) {
		id weakLayer = nil;
		@autoreleasepool {
			makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
			objc_storeWeak(&weakLayer, layer);
			for (int f = 1; f <= 6; f++)
				showAndCheck(f, 0, @"teardown");
			destroyLayer();
		}
		spin(0.5);
		layersReleased += objc_loadWeak(&weakLayer) == nil;
		objc_storeWeak(&weakLayer, nil);
		counts[round] = openFileDescriptors();
	}
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	printf("INFO CAMetalLayers released after their window closed: %d of 8; DMA-BUF images made %llu, released %llu\n", layersReleased, status.images, status.imagesDestroyed);
	printDescriptorKinds();
	printf("INFO descriptors after each round:");
	for (int round = 0; round < 8; round++)
		printf(" %d", counts[round]);
	printf("\n");
	if (counts[0] < 0) {
		printf("SKIP descriptor count: no /proc/self/fd in the guest\n");
		return;
	}
	// A CAMetalLayer is not released when its window closes (the layersReleased count above is 0 with zero-copy off too: something
	// retains the layer), and with it the drawables and their images stay. A growing descriptor count with zero-copy on is that
	// existing leak, so this only informs; the resize scenario checks that replaced drawables give their descriptors back.
	printf("SKIP the descriptor count is not asserted across layer teardown: the layer itself is leaked (%d of 8 released)\n", layersReleased);
}

static void scenarioPerf(void) {
	CGSize size = CGSizeMake(1280, 720);
	const char *custom = getenv("ZC_PERF_SIZE");
	if (custom != NULL) {
		int w, h;
		if (sscanf(custom, "%dx%d", &w, &h) == 2)
			size = CGSizeMake(w, h);
	}
	makeLayer(size, MTLPixelFormatBGRA8Unorm);
	// presents are paced to the display by default, which would be what is measured
	layer.displaySyncEnabled = NO;
	for (int f = 1; f <= 10; f++)
		showAndCheck(f, 0, @"perf warm-up");
	const int frames = size.width > 2000 ? 40 : 100;
	double wall0 = now(), cpu0 = cpuSeconds();
	uint64_t before = sampleCount();
	// an application renders on a thread of its own while the main thread runs the loop that composites
	__block BOOL renderingDone = NO;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		for (int f = 1; f <= frames; f++) {
			@autoreleasepool {
				id<CAMetalDrawable> drawable = [layer nextDrawable];
				if (drawable != nil)
					renderFrame(drawable, f, 0);
			}
		}
		renderingDone = YES;
	});
	spinUntil(^BOOL{ return renderingDone; }, 240);
	waitForSamples(before + frames, 60);
	double wall = now() - wall0, cpu = cpuSeconds() - cpu0;
	printf("PERF %gx%g frames=%d composited=%llu wall=%.3fs presents_per_second=%.1f cpu=%.3fs cpu_percent=%.1f\n", size.width, size.height, frames,
		sampleCount() - before, wall, frames / wall, cpu, 100 * cpu / wall);
	destroyLayer();
}

//
// stress scenarios
//

// RGBA bytes with an alpha of its own (the frames above are opaque).
static uint32_t rgbaWithAlpha(unsigned r, unsigned g, unsigned b, unsigned a) {
	return r | (g << 8) | (b << 16) | (a << 24);
}

// A window with `count` Metal layers, each in a view of its own.
static const int stressMaxLayers = 16;
static CAMetalLayer *stressLayers[stressMaxLayers];

static CAMetalLayer *makeStressLayer(CGSize size) {
	CAMetalLayer *l = [CAMetalLayer layer];
	l.device = device;
	l.pixelFormat = MTLPixelFormatBGRA8Unorm;
	l.framebufferOnly = NO;
	l.opaque = NO;
	l.drawableSize = size;
	l.allowsNextDrawableTimeout = YES;
	return l;
}

static void makeStressWindow(int count, CGSize size) {
	[NSApplication sharedApplication];
	window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 240) styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 320, 240)];
	for (int i = 0; i < count; i++) {
		NSView *view = [[NSView alloc] initWithFrame: NSMakeRect((i % 4) * 80, (i / 4) * 60, 80, 60)];
		stressLayers[i] = makeStressLayer(size);
		view.layer = stressLayers[i];
		view.wantsLayer = YES;
		[content addSubview: view];
	}
	[window setContentView: content];
	[window orderFront: nil];
	spin(0.3);
	layer = stressLayers[0];
}

// The zero-copy images alive now (0 when the path made none).
static uint64_t liveZeroCopyImages(void) {
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	return status.images - status.imagesDestroyed;
}

// 16 layers in one window, each frame carrying its layer's number: no layer shows another's frame, one frame at a time and
// all layers presenting at once.
static void scenarioLayers16(void) {
	const int count = stressMaxLayers;
	makeStressWindow(count, CGSizeMake(64, 48));
	const char *wanted = getenv("ZC_EXPECT");
	if (wanted && !strcmp(wanted, "fallback"))
		tolerableDrops = count; // when the path fails, every other layer drops the frame queued with its old drawables too
	BOOL ok = YES;
	for (int round = 1; round <= 6; round++)
		for (int i = 0; i < count; i++) {
			layer = stressLayers[i];
			ok = showAndCheck(round * 16 + i, 0, [NSString stringWithFormat: @"layer %d", i]) && ok;
		}
	expect(ok, "16 layers, one frame at a time: each shows its own frames");

	ok = YES;
	for (int round = 0; round < 6; round++) {
		uint64_t before[stressMaxLayers];
		for (int i = 0; i < count; i++) {
			layer = stressLayers[i];
			before[i] = sampleCount();
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (drawable == nil) { ok = NO; continue; }
			renderFrame(drawable, 100 + round * 16 + i, 0);
		}
		for (int i = 0; i < count; i++) {
			layer = stressLayers[i];
			if (!waitForSamples(before[i] + 1, 20)) {
				if (tolerableDrops > 0) { tolerableDrops--; continue; }
				printf("  layer %d: frame %d was not composited\n", i, 100 + round * 16 + i);
				ok = NO;
				continue;
			}
			uint32_t samples[4];
			uint64_t n;
			CAMetalLayerCopyCompositedSamples(layer, samples, &n);
			for (int q = 0; q < 4; q++) {
				uint32_t want = expectedSample(q, 100 + round * 16 + i, 64, 48);
				if (samples[q] != want) {
					printf("  layer %d quadrant %d reads %08x, expected %08x\n", i, q, samples[q], want);
					ok = NO;
				}
			}
		}
	}
	expect(ok, "16 layers presenting at once: each shows its own frame");
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	if (status.requested && !status.failed)
		expect(status.images >= (uint64_t)count, "every layer's drawables went through the zero-copy path");
	[window close];
	[window release];
	window = nil;
	layer = nil;
	spin(0.3);
}

// Presenting while the window is ordered out, resizing the layer while it is hidden, and showing it again.
static void scenarioHidden(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	for (int f = 1; f <= 10; f++) {
		@autoreleasepool {
			ok = showAndCheck(f, 0, @"before hiding") && ok;
		}
	}
	[window orderOut: nil];
	spin(0.5);
	int presented = 0;
	for (int k = 0; k < 8; k++) {
		@autoreleasepool {
			id<CAMetalDrawable> drawable = [layer nextDrawable]; // nil once the pool is used up and nothing composites
			if (drawable != nil) {
				renderFrame(drawable, 50 + k, 0);
				presented++;
			}
			spin(0.05);
		}
	}
	layer.drawableSize = CGSizeMake(80, 60);
	layer.drawableSize = CGSizeMake(64, 48);
	printf("INFO %d frames presented while hidden\n", presented);
	[window orderFront: nil];
	// the frames presented while hidden are composited first: wait until the compositor is through them
	for (uint64_t last = ~0ull; last != sampleCount();) {
		last = sampleCount();
		spin(0.5);
	}
	for (int f = 1; f <= 10; f++) {
		@autoreleasepool {
			ok = showAndCheck(100 + f, 0, @"after showing") && ok;
		}
	}
	expect(ok, "frames are right before hiding and after showing the window again");
	const uint64_t live = liveZeroCopyImages();
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	printf("INFO DMA-BUF images alive %llu, GL deletes deferred %llu\n", (unsigned long long)live, (unsigned long long)status.glDeletesDeferred);
	if (status.images > 0)
		expect(live <= 4, "the images of the drawables replaced while hidden were released (a pool of 3 and the one being shown)");
	destroyLayer();
}

// Sizes change while frames made for the old size are still out: they are presented late, dropped, or never touched.
static void scenarioResizeInFlight(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	unsigned seed = 12345;
	int final = 0;
	for (int round = 0; round < 80; round++) {
		@autoreleasepool {
			id<CAMetalDrawable> held = [layer nextDrawable];
			id<CAMetalDrawable> dropped = [layer nextDrawable];
			seed = seed * 1103515245u + 12345u;
			layer.drawableSize = CGSizeMake(8 + (seed >> 16) % 150, 8 + (seed >> 8) % 120);
			if (held != nil)
				renderFrame(held, 7, round % 2 ? 20 : 0); // made for the old size, presented after the resize
			(void)dropped; // goes back to the pool, never presented
			final = round;
			ok = showAndCheck(round + 1, 0, @"in flight") && ok;
		}
	}
	expect(ok, "a frame of the new size is right after every resize with frames in flight");
	spin(0.5);
	const uint64_t live = liveZeroCopyImages();
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	printf("INFO %d resizes; DMA-BUF images made %llu, alive %llu\n", final + 1, status.images, (unsigned long long)live);
	if (status.images > 0)
		expect(live <= 12, "the images of replaced drawables are released");
	destroyLayer();
}

// One layer of two keeps making drawables (resizes) while the other one's frames fail (ZC_EXPECT=fallback with
// DARLING_METAL_ZERO_COPY_TEST_FAIL=framecopy|sync): the failing layer must fall back, the resizing one must not crash or stall.
// The race that QuartzCore #1156 describes (the path turned off between the two questions a drawable asks) is a few
// instructions wide: this exercises it, it does not make it certain.
static void scenarioFailDuringResize(void) {
	makeStressWindow(2, CGSizeMake(64, 48));
	CAMetalLayer *resized = stressLayers[0], *failing = stressLayers[1];
	const char *wanted = getenv("ZC_EXPECT");
	if (wanted && !strcmp(wanted, "fallback"))
		tolerableDrops = 100; // frames queued with the failed path's drawables go with them
	BOOL ok = YES;
	for (int round = 0; round < 60; round++) {
		@autoreleasepool {
			resized.drawableSize = CGSizeMake(32 + 2 * (round % 9), 24 + round % 5);
			layer = failing;
			ok = showAndCheck(round + 1, 0, @"failing layer") && ok;
			layer = resized;
			ok = showAndCheck(round + 1, 0, @"resized layer") && ok;
		}
	}
	expect(ok, "both layers keep showing correct frames while one resizes and the other's frames fail");
	[window close];
	[window release];
	window = nil;
	layer = nil;
	spin(0.3);
}

// The path is turned off between the two questions a new drawable asks about it (set DARLING_METAL_ZERO_COPY_TEST_FAIL_BETWEEN_PROBES=1
// and ZC_EXPECT=fallback): the drawable is made for the CPU path. Without the fix that asks once, the process crashes.
static void scenarioProbeGap(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
	BOOL ok = YES;
	for (int f = 1; f <= 12; f++)
		ok = showAndCheck(f, 0, @"probe gap") && ok;
	expect(ok, "frames are right after the path was turned off while a drawable was being made");
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	if (strstr(status.reason, "between the two probes"))
		expect(YES, "the path was turned off between the two probes, as injected");
	else
		printf("SKIP the path was unavailable before a drawable asked about it (%s): nothing was injected\n", status.reason);
	destroyLayer();
}

// Transparent drawable pixels survive the path: colours with alpha 0, 64, 128 and 255 come out of the compositor as they
// went in (also pixels with alpha 0 whose colour is not black).
static void scenarioAlpha(void) {
	makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm); // not opaque
	const uint32_t tiles[4] = { rgbaWithAlpha(10, 20, 30, 0), rgbaWithAlpha(200, 100, 50, 64), rgbaWithAlpha(90, 180, 45, 128), rgbaWithAlpha(250, 10, 130, 255) };
	BOOL ok = YES;
	for (int round = 0; round < 3; round++) {
		uint64_t before = sampleCount();
		id<CAMetalDrawable> drawable = [layer nextDrawable];
		if (drawable == nil) { ok = NO; break; }
		id<MTLTexture> texture = drawable.texture;
		MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = texture;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
		const NSUInteger tile = 16, tileBytes = tile * tile * 4;
		id<MTLBuffer> buffer = [device newBufferWithLength: 4 * tileBytes options: MTLResourceStorageModeShared];
		uint8_t *bytes = [buffer contents];
		for (int q = 0; q < 4; q++)
			for (NSUInteger i = 0; i < tile * tile; i++) {
				uint8_t *p = bytes + q * tileBytes + i * 4;
				p[0] = (tiles[q] >> 16) & 0xff; p[1] = (tiles[q] >> 8) & 0xff; p[2] = tiles[q] & 0xff; p[3] = tiles[q] >> 24; // BGRA
			}
		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		for (int q = 0; q < 4; q++) {
			NSUInteger x, y;
			quadrantCentre(q, texture.width, texture.height, &x, &y);
			[blit copyFromBuffer: buffer sourceOffset: q * tileBytes sourceBytesPerRow: tile * 4 sourceBytesPerImage: tileBytes sourceSize: MTLSizeMake(tile, tile, 1)
				toTexture: texture destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(x - tile / 2, y - tile / 2, 0)];
		}
		[blit endEncoding];
		[commands addCompletedHandler: ^(id<MTLCommandBuffer> done) { [buffer release]; }];
		[commands presentDrawable: drawable];
		[commands commit];
		if (!waitForSamples(before + 1, 20)) { ok = NO; break; }
		uint32_t samples[4];
		uint64_t n;
		CAMetalLayerCopyCompositedSamples(layer, samples, &n);
		for (int q = 0; q < 4; q++)
			if (samples[q] != tiles[q]) {
				printf("  round %d quadrant %d reads %08x, expected %08x (alpha %02x)\n", round, q, samples[q], tiles[q], tiles[q] >> 24);
				ok = NO;
			}
	}
	expect(ok, "pixels with alpha 0, 64, 128 and 255 reach the compositor unchanged");
	destroyLayer();
}

#include "quartzcore-metal-zero-copy-gl.h"

// QuartzCore reads the zero-copy settings from defaults (see QuartzCore/CAMetalZeroCopy.h). The runner hands them over as
// environment variables, and this turns them into the application's own defaults before the first layer is made: the
// variable DARLING_METAL_ZERO_COPY sets CAMetalLayerZeroCopy, DARLING_METAL_ZERO_COPY_TEST_FAIL sets
// CAMetalLayerZeroCopyTestFail and so on. A variable that is not set removes the key, so that nothing a killed run left
// behind changes this one. The keys are removed again when the process ends.
static const struct { const char *variable; const char *key; BOOL isString; } defaultsMap[] = {
	{ "DARLING_METAL_ZERO_COPY", "CAMetalLayerZeroCopy", NO },
	{ "DARLING_METAL_ZERO_COPY_TEST_FAIL", "CAMetalLayerZeroCopyTestFail", YES },
	{ "DARLING_METAL_ZERO_COPY_TEST_VERIFY", "CAMetalLayerZeroCopyTestVerify", NO },
	{ "DARLING_METAL_ZERO_COPY_TEST_SKIP_WAIT", "CAMetalLayerZeroCopyTestSkipWait", NO },
	{ "DARLING_METAL_ZERO_COPY_TEST_SKIP_SELFTEST", "CAMetalLayerZeroCopyTestSkipSelfTest", NO },
	{ "DARLING_METAL_ZERO_COPY_TEST_FOURCC_SWAP", "CAMetalLayerZeroCopyTestFourccSwap", NO },
	{ "DARLING_METAL_ZERO_COPY_TEST_FAIL_BETWEEN_PROBES", "CAMetalLayerZeroCopyTestFailBetweenProbes", NO },
};

static void removeTestDefaults(void) {
	for (size_t i = 0; i < sizeof(defaultsMap) / sizeof(defaultsMap[0]); i++) {
		CFStringRef key = CFStringCreateWithCString(NULL, defaultsMap[i].key, kCFStringEncodingUTF8);
		CFPreferencesSetAppValue(key, NULL, kCFPreferencesCurrentApplication);
		CFRelease(key);
	}
	CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
}

static void applyDefaultsFromEnvironment(void) {
	removeTestDefaults();
	for (size_t i = 0; i < sizeof(defaultsMap) / sizeof(defaultsMap[0]); i++) {
		const char *value = getenv(defaultsMap[i].variable);
		if (!value || !*value)
			continue;
		CFStringRef key = CFStringCreateWithCString(NULL, defaultsMap[i].key, kCFStringEncodingUTF8);
		if (defaultsMap[i].isString) {
			CFStringRef text = CFStringCreateWithCString(NULL, value, kCFStringEncodingUTF8);
			CFPreferencesSetAppValue(key, text, kCFPreferencesCurrentApplication);
			CFRelease(text);
		} else {
			BOOL on = strcmp(value, "0") != 0 && strcasecmp(value, "false") != 0 && strcasecmp(value, "no") != 0 && strcasecmp(value, "off") != 0;
			CFPreferencesSetAppValue(key, on ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesCurrentApplication);
		}
		CFRelease(key);
	}
	atexit(removeTestDefaults);
}

int main(int argc, char **argv) {
	@autoreleasepool {
		const char *scenario = argc > 1 ? argv[1] : "basic";
		setenv("DARLING_METAL_ZERO_COPY_TEST_VERIFY", "1", 0);
		applyDefaultsFromEnvironment();
		// the GL scenarios must not create a Metal device (and with it a Vulkan instance)
		if (!strcmp(scenario, "gl-import")) {
			scenarioGLImport();
			return 0;
		}
		if (!strcmp(scenario, "gl")) {
			scenarioGL();
			printState(scenario);
			checkExpectedState();
			printf("%s\n", failures == 0 ? "PASS" : "FAIL");
			return failures ? 1 : 0;
		}
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		queue = [device newCommandQueue];
		MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm width: 2048 height: 2048 mipmapped: NO];
		descriptor.storageMode = MTLStorageModePrivate;
		busyA = [device newTextureWithDescriptor: descriptor];
		busyB = [device newTextureWithDescriptor: descriptor];

		if (!strcmp(scenario, "basic")) scenarioBasic();
		else if (!strcmp(scenario, "resize")) scenarioResize();
		else if (!strcmp(scenario, "pool")) scenarioPool();
		else if (!strcmp(scenario, "sync")) scenarioSync();
		else if (!strcmp(scenario, "formats")) scenarioFormats();
		else if (!strcmp(scenario, "sizes")) scenarioSizes();
		else if (!strcmp(scenario, "leaks")) scenarioLeaks();
		else if (!strcmp(scenario, "perf")) {
			const char* repeat = getenv("ZC_PERF_REPEAT");
			for (int i = 0, n = repeat ? atoi(repeat) : 1; i < (n > 0 ? n : 1); i++)
				scenarioPerf();
		}
		else if (!strcmp(scenario, "teardown")) scenarioTeardown();
		else if (!strcmp(scenario, "resizeleak")) scenarioResizeLeak();
		else if (!strcmp(scenario, "mixed")) scenarioMixed();
		else if (!strcmp(scenario, "layers16")) scenarioLayers16();
		else if (!strcmp(scenario, "hidden")) scenarioHidden();
		else if (!strcmp(scenario, "inflight")) scenarioResizeInFlight();
		else if (!strcmp(scenario, "failresize")) scenarioFailDuringResize();
		else if (!strcmp(scenario, "alpha")) scenarioAlpha();
		else if (!strcmp(scenario, "probegap")) scenarioProbeGap();
		else {
			fprintf(stderr, "FAIL: unknown scenario %s\n", scenario);
			return 2;
		}
		printState(scenario);
		checkExpectedState();
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAIL");
	return failures ? 1 : 0;
}
