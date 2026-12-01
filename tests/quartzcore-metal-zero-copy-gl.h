/*
 * Copyright (C) 2026 Darling developers
 *
 * The GL scenarios of quartzcore-metal-zero-copy.m: a GL view alone, a GL view next to a CAMetalLayer view, and the
 * documented gap of importing a GL texture into Metal. Included by that file only.
 */
#ifndef QUARTZCORE_METAL_ZERO_COPY_GL_H
#define QUARTZCORE_METAL_ZERO_COPY_GL_H

// A GL view in a window: clears to a colour, flushes, reads a pixel back. Returns whether the pixel is right.
static BOOL drawGLView(NSOpenGLView *view, float red, float green, float blue) {
	[[view openGLContext] makeCurrentContext];
	glClearColor(red, green, blue, 1);
	glClear(GL_COLOR_BUFFER_BIT);
	GLubyte pixel[4] = {};
	glReadPixels(2, 2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
	[[view openGLContext] flushBuffer];
	return pixel[0] == (GLubyte)(red * 255 + 0.5) && pixel[1] == (GLubyte)(green * 255 + 0.5) && pixel[2] == (GLubyte)(blue * 255 + 0.5);
}

static NSOpenGLView *makeGLView(NSRect frame) {
	NSOpenGLPixelFormatAttribute attributes[] = { NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0 };
	NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes: attributes];
	return [[NSOpenGLView alloc] initWithFrame: frame pixelFormat: format];
}

// A program that has GL views and no Metal: zero-copy changes nothing, creates no EGL or Vulkan resources, and the views draw.
static void scenarioGL(void) {
	[NSApplication sharedApplication];
	NSWindow *glWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 160, 120) styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	NSOpenGLView *view = makeGLView(NSMakeRect(0, 0, 160, 120));
	[glWindow setContentView: view];
	[glWindow orderFront: nil];
	spin(0.3);
	BOOL ok = YES;
	for (int i = 0; i < 20; i++) {
		ok = drawGLView(view, (i % 5) / 4.0, ((i + 2) % 5) / 4.0, ((i + 4) % 5) / 4.0) && ok;
		spin(0.02);
	}
	expect(ok, "a GL view draws the colours it was given");
	CAMetalZeroCopyStatus status;
	CAMetalZeroCopyGetStatus(&status);
	expect(status.images == 0 && !status.eglProbed && !status.selfTestRan && status.framesZeroCopy == 0 && status.framesOther == 0 && !status.failed,
		"no DMA-BUF image, no EGL probe, no self-test and no Metal frame: the zero-copy path did nothing");
	[glWindow close];
}

// A GL view next to a CAMetalLayer view in one window.
static void scenarioMixed(void) {
	[NSApplication sharedApplication];
	window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 120) styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
	NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 320, 120)];
	NSOpenGLView *glView = makeGLView(NSMakeRect(0, 0, 160, 120));
	NSView *metalHost = [[NSView alloc] initWithFrame: NSMakeRect(160, 0, 160, 120)];
	layer = [CAMetalLayer layer];
	layer.device = device;
	layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
	layer.framebufferOnly = NO;
	layer.opaque = NO;
	layer.drawableSize = CGSizeMake(64, 48);
	layer.allowsNextDrawableTimeout = YES;
	metalHost.layer = layer;
	metalHost.wantsLayer = YES;
	[root addSubview: glView];
	[root addSubview: metalHost];
	[window setContentView: root];
	[window orderFront: nil];
	spin(0.3);
	BOOL glOk = YES, metalOk = YES;
	for (int f = 1; f <= 30; f++) {
		glOk = drawGLView(glView, (f % 5) / 4.0, 0.5, 0.25) && glOk;
		metalOk = showAndCheck(f, f % 3 ? 0 : 10, @"mixed") && metalOk;
	}
	expect(glOk, "the GL view keeps drawing the colours it was given next to a Metal layer");
	expect(metalOk, "the Metal layer's frames are right next to a GL view");
	destroyLayer();
}

// Importing a GL-allocated texture into Metal is not part of this work (that is the IOSurface tier).
static void scenarioGLImport(void) {
	printf("STATE gl-import not-implemented\n"
	       "SKIP: a GL-allocated texture imported into Metal/Vulkan is not implemented by the zero-copy drawable path; "
	       "the IOSurface tier is where that direction belongs\n");
}

#endif
