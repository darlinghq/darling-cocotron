/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * CAMetalLayer shows its frames when OpenGL refuses the memory of a drawable's Vulkan image. The library
 * quartzcore-metal-drawable-import-failure-lib.c hands glImportMemoryFdEXT a handle type that the function does not
 * take, so that the host's OpenGL raises GL_INVALID_ENUM and the drawable's texture gets no storage. The layer has to
 * notice and copy the pixels through the CPU: the compositor samples the quadrant centres of what it composited (the
 * CAMetalLayerZeroCopyTestVerify default, set here) and they must have the colours that were rendered, not black.
 *
 * Needs a display and a Metal device. Prints SKIP and exits 0 without a device, and when the layer never tried to
 * import the memory (OpenGL lacks the extensions or runs on another GPU).
 */
#include "quartzcore-metal-zero-copy-common.h"

extern int forcedImportFailures(void);

int main(void) {
	@autoreleasepool {
		CFStringRef verify = CFSTR("CAMetalLayerZeroCopyTestVerify");
		CFPreferencesSetAppValue(verify, kCFBooleanTrue, kCFPreferencesCurrentApplication);
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		queue = [device newCommandQueue];
		makeLayer(CGSizeMake(64, 48), MTLPixelFormatBGRA8Unorm);
		BOOL ok = YES;
		for (int f = 1; f <= 12; f++)
			ok = showAndCheck(f, 0, @"import failure") && ok;
		// new drawables after a resize do not try the import again
		int tried = forcedImportFailures();
		layer.drawableSize = CGSizeMake(100, 60);
		for (int f = 13; f <= 24; f++)
			ok = showAndCheck(f, 0, @"after a resize") && ok;
		int triedAfterResize = forcedImportFailures();
		destroyLayer();
		CFPreferencesSetAppValue(verify, NULL, kCFPreferencesCurrentApplication);
		CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
		if (tried == 0) {
			printf("SKIP: the layer did not import the drawable's memory into OpenGL\n");
			return 0;
		}
		expect(ok, "every composited frame has the colours that were rendered");
		expect(tried == 1 && triedAfterResize == 1, "the import is tried once and no more");
		printf("%s\n", failures == 0 ? "PASS" : "FAIL");
		return failures ? 1 : 0;
	}
}
