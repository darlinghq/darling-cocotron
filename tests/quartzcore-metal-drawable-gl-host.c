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
// when asked for its UUID, so the probes must not leave that error pending for
// whichever call checks glGetError() next.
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

	// CPU-upload pixel-store sequence matching CAMetalDrawableTexture::uploadToGL raises no GL error on the current context.
	{
		GLuint tex = 0;
		glCreateTextures(GL_TEXTURE_2D, 1, &tex);
		glTextureStorage2D(tex, 1, GL_RGBA8, 16, 16);
		expect(tex != 0, "small upload texture created for error-free upload check");
		if (tex != 0) {
			static const GLenum unpackState[] = {
				GL_UNPACK_ROW_LENGTH, GL_UNPACK_ALIGNMENT, GL_UNPACK_SKIP_PIXELS, GL_UNPACK_SKIP_ROWS,
			};
			const GLint unpackValues[] = { 16, 1, 0, 0 };
			GLint previousState[4] = {};
			GLint previousBuffer = 0;
			uint8_t pixels[16 * 16 * 4] = {};

			CAMetalDrawableGLClearErrors();
			glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &previousBuffer);
			glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
			for (size_t i = 0; i < 4; ++i) {
				glGetIntegerv(unpackState[i], &previousState[i]);
				glPixelStorei(unpackState[i], unpackValues[i]);
			}
			glTextureSubImage2D(tex, 0, 0, 0, 16, 16, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
			for (size_t i = 0; i < 4; ++i) {
				glPixelStorei(unpackState[i], previousState[i]);
			}
			glBindBuffer(GL_PIXEL_UNPACK_BUFFER, previousBuffer);
			expect(glGetError() == GL_NO_ERROR, "CPU-upload sequence raises no GL error");
			glDeleteTextures(1, &tex);
		}
	}

	eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
	printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	eglDestroyContext(display, context);
	eglTerminate(display);
	return failures ? 1 : 0;
}
