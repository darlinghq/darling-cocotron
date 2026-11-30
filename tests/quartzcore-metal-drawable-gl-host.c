// Host test of the OpenGL side of a Metal drawable's CPU upload (QuartzCore/CAMetalDrawableGLProbe.h).
// It runs on a surfaceless Mesa EGL context of the host: no display, no window, no Darling.
//
//   cc tests/quartzcore-metal-drawable-gl-host.c -o /tmp/metal-drawable-gl-host -lEGL -lGL
//   /tmp/metal-drawable-gl-host              # the host's default GPU driver
//   LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe /tmp/metal-drawable-gl-host
//
// Exit status 0 when every check passes, 1 when one fails, 2 when there is no usable context.
//
// Mesa's Asahi driver (Apple GPUs) reports one device but raises GL_INVALID_OPERATION
// when asked for its UUID. A drawable that was left with that error pending
// then failed to allocate its texture, though nothing was wrong with the allocation.
#define GL_GLEXT_PROTOTYPES 1
#define EGL_EGLEXT_PROTOTYPES 1
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/gl.h>
#include <GL/glext.h>
#include <stdio.h>
#include <stdlib.h>

#include "../QuartzCore/CAMetalDrawableGLProbe.h"

static int failures = 0;

static void expect(bool condition, const char* what) {
	printf("  %-4s %s\n", condition ? "ok" : "FAIL", what);
	if (!condition) {
		++failures;
	}
}

int main(void) {
	PFNEGLGETPLATFORMDISPLAYEXTPROC getPlatformDisplay = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
	EGLDisplay display = getPlatformDisplay ? getPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL) : EGL_NO_DISPLAY;
	EGLint major, minor;
	if (display == EGL_NO_DISPLAY || !eglInitialize(display, &major, &minor) || !eglBindAPI(EGL_OPENGL_API)) {
		fprintf(stderr, "no surfaceless EGL display\n");
		return 2;
	}
	const EGLint configAttributes[] = { EGL_SURFACE_TYPE, 0, EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE };
	EGLConfig config;
	EGLint configCount = 0;
	if (!eglChooseConfig(display, configAttributes, &config, 1, &configCount) || configCount < 1) {
		fprintf(stderr, "no EGL config\n");
		return 2;
	}
	// A context without attributes is what Darling's CGL makes for the default pixel format.
	EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, NULL);
	if (context == EGL_NO_CONTEXT || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) {
		fprintf(stderr, "no current context\n");
		return 2;
	}
	printf("GL_RENDERER=%s\nGL_VERSION=%s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));

	// A UUID that no GPU has, as the Vulkan device does not match the GL one.
	const uint8_t otherDevice[GL_UUID_SIZE_EXT] = { 0xde, 0xad, 0xbe, 0xef, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 };

	CAMetalDrawableGLClearErrors();
	CAMetalDrawableGLDeviceMatch match = CAMetalDrawableGLMatchDeviceUUID(otherDevice);
	GLenum afterProbe = glGetError();
	printf("device probe: match=%d, GL error left pending=0x%04x\n", (int)match, afterProbe);
	expect(afterProbe == GL_NO_ERROR, "the device probe leaves no GL error pending");
	expect(CAMetalDrawableGLHasDeviceUUID(otherDevice) == (match == CAMetalDrawableGLSameDevice),
		"the boolean answer is true only for the same device");

	// What the context does with the UUID queries decides which of the other two answers it gets: a context with
	// a device that refuses to give out its UUID (Mesa's Asahi driver) must be told apart from one whose devices
	// all give out a UUID that is not ours (llvmpipe). On a host with several GPUs it is the devices together that
	// decide, as the probe looks at all of them: one that refuses makes the answer "refused", whichever the
	// others report.
	GLint deviceCount = 0;
	glGetIntegerv(GL_NUM_DEVICE_UUIDS_EXT, &deviceCount);
	CAMetalDrawableGLClearErrors();
	int refusing = 0;
	const GLubyte* givenOut = NULL;
	GLubyte reported[16][GL_UUID_SIZE_EXT];
	for (GLint i = 0; i < deviceCount && i < 16; ++i) {
		glGetUnsignedBytei_vEXT(GL_DEVICE_UUID_EXT, i, reported[i]);
		if (glGetError() != GL_NO_ERROR) {
			++refusing;
		} else if (givenOut == NULL) {
			givenOut = reported[i];
		}
	}
	if (deviceCount > 0) {
		printf("the context lists %d device(s), %d refuse their UUID\n", deviceCount, refusing);
		expect(match == (refusing > 0 ? CAMetalDrawableGLDeviceUUIDRefused : CAMetalDrawableGLOtherDevice),
			"a context with a device that refuses its UUID is told apart from one that reports other devices");
		if (givenOut != NULL) {
			// A device that gives out its UUID is found even when another one refuses.
			expect(CAMetalDrawableGLMatchDeviceUUID(givenOut) == CAMetalDrawableGLSameDevice,
				"the UUID of a device that gives it out is the same device");
		}
	} else {
		expect(match == CAMetalDrawableGLSameDevice, "a context that lists no device is not told apart from the Metal device");
	}

	// The drawable allocates its texture right after the probe, in the same context.
	GLsizei width = 1280, height = 720;
	glDisable(0xffff); // an error of someone else's call, pending when the allocation starts
	GLuint texture = CAMetalDrawableGLCreateUploadTexture(width, height);
	expect(texture != 0, "the 1280x720 upload texture is allocated despite a pending error");
	if (texture != 0) {
		expect(glGetError() == GL_NO_ERROR, "allocating it raises no GL error");
		GLsizei pitch = width + 16;
		uint8_t* pixels = calloc((size_t)pitch * height, 4);
		pixels[0] = 1; pixels[1] = 2; pixels[2] = 3; pixels[3] = 4;
		glPixelStorei(GL_UNPACK_ROW_LENGTH, pitch);
		glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
		glTextureSubImage2D(texture, 0, 0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
		glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
		uint8_t first[4] = {};
		glGetTextureSubImage(texture, 0, 0, 0, 0, 1, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, sizeof(first), first);
		expect(glGetError() == GL_NO_ERROR && first[0] == 1 && first[1] == 2 && first[2] == 3 && first[3] == 4,
			"the texture takes an upload and returns its first texel");
		free(pixels);
		glDeleteTextures(1, &texture);
	}

	// An allocation that cannot work still reports failure, with nothing left behind.
	GLint maxSize = 0;
	glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maxSize);
	expect(CAMetalDrawableGLCreateUploadTexture(maxSize + 1, 1) == 0, "a texture beyond GL_MAX_TEXTURE_SIZE is refused");

	printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
	eglDestroyContext(display, context);
	eglTerminate(display);
	return failures ? 1 : 0;
}
