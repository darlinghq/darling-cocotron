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

	// Pure table-driven tests of CAMetalDrawableGLFirstMissingExtension across fake driver extension lists. The
	// lists are short stubs chosen to match each driver family's memory-object support (llvmpipe and the Mesa
	// Gallium drivers expose EXT_memory_object and EXT_memory_object_fd, Asahi GL and freedreno do not); none is a
	// capture of a real driver. The live context check below runs against the real extension list.
	{
		const char* const asahi[] = { "GL_ARB_direct_state_access", "GL_EXT_texture_sRGB" };
		const char* const llvmpipe[] = { "GL_EXT_memory_object", "GL_EXT_memory_object_fd", "GL_EXT_semaphore_fd" };
		const char* const freedreno[] = { "GL_ARB_direct_state_access", "GL_EXT_texture_sRGB" };
		const char* const freedrenoPartial[] = { "GL_EXT_memory_object", "GL_ARB_direct_state_access" };
		const char* const radeonsi[] = { "GL_EXT_memory_object", "GL_EXT_memory_object_fd" };
		const char* const iris[] = { "GL_EXT_memory_object", "GL_EXT_memory_object_fd" };
		const char* const nouveau[] = { "GL_ARB_direct_state_access" };
		const char* const withNull[] = { NULL, "GL_EXT_memory_object", NULL, "GL_EXT_memory_object_fd" };

		const struct {
			const char* label;
			const char* const* have;
			size_t haveCount;
			const char* expectedMissing;
		} cases[] = {
			{ "asahi (stub): lacks GL_EXT_memory_object", asahi, 2, "GL_EXT_memory_object" },
			{ "llvmpipe (stub): has both memory-object extensions", llvmpipe, 3, NULL },
			{ "freedreno (stub): lacks GL_EXT_memory_object", freedreno, 2, "GL_EXT_memory_object" },
			{ "freedreno partial (synthetic): lacks GL_EXT_memory_object_fd", freedrenoPartial, 2, "GL_EXT_memory_object_fd" },
			{ "radeonsi (stub): has both memory-object extensions", radeonsi, 2, NULL },
			{ "iris (stub): has both memory-object extensions", iris, 2, NULL },
			{ "nouveau (stub): lacks GL_EXT_memory_object", nouveau, 1, "GL_EXT_memory_object" },
			{ "empty extension list: lacks GL_EXT_memory_object", NULL, 0, "GL_EXT_memory_object" },
			{ "NULL entries skipped safely", withNull, 4, NULL },
		};
		for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
			const char* got = CAMetalDrawableGLFirstMissingExtension(
				cases[i].have, cases[i].haveCount,
				CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT);
			bool ok = (cases[i].expectedMissing == NULL)
				? (got == NULL)
				: (got != NULL && strcmp(got, cases[i].expectedMissing) == 0);
			expect(ok, cases[i].label);
		}
		expect(CAMetalDrawableGLFirstMissingExtension(NULL, 0, NULL, 0) == NULL,
			"zero required extensions never reports a missing extension");
	}

	// The same for the space-separated string of a legacy context, which has no glGetStringi.
	{
		const char* const* req = CAMetalDrawableGLMemoryObjectExtensions;
		const size_t n = CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT;
		const struct {
			const char* label;
			const char* list;
			const char* expectedMissing;
		} cases[] = {
			{ "list: both present", "GL_ARB_foo GL_EXT_memory_object GL_EXT_memory_object_fd GL_ARB_bar", NULL },
			{ "list: the _fd one missing", "GL_ARB_foo GL_EXT_memory_object GL_ARB_bar", "GL_EXT_memory_object_fd" },
			{ "list: the plain one missing", "GL_ARB_foo GL_EXT_memory_object_fd", "GL_EXT_memory_object" },
			{ "list: substring trap, _fd alone lacks GL_EXT_memory_object", "GL_EXT_memory_object_fd", "GL_EXT_memory_object" },
			{ "list: prefix of a longer name is no match", "GL_EXT_memory_object_fdx GL_EXT_memory_objects", "GL_EXT_memory_object" },
			{ "list: names at the start and end", "GL_EXT_memory_object GL_ARB_foo GL_EXT_memory_object_fd", NULL },
			{ "list: leading, trailing and repeated spaces", "  GL_EXT_memory_object   GL_EXT_memory_object_fd  ", NULL },
			{ "list: empty string", "", "GL_EXT_memory_object" },
			{ "list: a longer name does not hide a later exact one", "GL_EXT_memory_object_fd GL_EXT_memory_object", NULL },
		};
		for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
			const char* got = CAMetalDrawableGLFirstMissingExtensionInList(cases[i].list, req, n);
			expect(cases[i].expectedMissing == NULL ? got == NULL : (got != NULL && strcmp(got, cases[i].expectedMissing) == 0), cases[i].label);
		}
	}

	// Real host context extension check (Asahi GL or llvmpipe): agrees with direct glGetStringi scan and leaves no error.
	{
		bool queried = false;
		glDisable(0xffff); // pending error must be cleared before probing
		const char* missing = CAMetalDrawableGLMissingExtension(
			CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT, &queried);
		expect(glGetError() == GL_NO_ERROR, "CAMetalDrawableGLMissingExtension leaves no GL error pending");
		expect(queried, "current GL context reports non-zero extension count");

		GLint extCount = 0;
		glGetIntegerv(GL_NUM_EXTENSIONS, &extCount);
		bool hasMemObj = false, hasMemObjFd = false;
		for (GLint i = 0; i < extCount; ++i) {
			const char* name = (const char*)glGetStringi(GL_EXTENSIONS, (GLuint)i);
			if (name && strcmp(name, "GL_EXT_memory_object") == 0) hasMemObj = true;
			if (name && strcmp(name, "GL_EXT_memory_object_fd") == 0) hasMemObjFd = true;
		}
		const char* expected = !hasMemObj ? "GL_EXT_memory_object" : (!hasMemObjFd ? "GL_EXT_memory_object_fd" : NULL);
		bool matches = (expected == NULL) ? (missing == NULL) : (missing != NULL && strcmp(missing, expected) == 0);
		printf("memory-object extensions: GL_EXT_memory_object=%d GL_EXT_memory_object_fd=%d missing=%s\n",
			(int)hasMemObj, (int)hasMemObjFd, missing ? missing : "(none)");
		expect(matches, "CAMetalDrawableGLMissingExtension matches direct GL_EXTENSIONS scan");

		const char* list = (const char*)glGetString(GL_EXTENSIONS);
		glGetError();
		if (list) {
			const char* fromList = CAMetalDrawableGLFirstMissingExtensionInList(
				list, CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT);
			expect(fromList == NULL ? expected == NULL : (expected != NULL && strcmp(fromList, expected) == 0),
				"the glGetString(GL_EXTENSIONS) scan agrees with the glGetStringi scan");
		} else {
			printf("  skip glGetString(GL_EXTENSIONS) is NULL in this context\n");
		}
	}

	// CPU-upload pixel-store sequence matching CAMetalDrawableTexture::uploadToGL raises no GL error on the current context.
	{
		GLuint tex = CAMetalDrawableGLCreateUploadTexture(16, 16);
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
	// No current context: must not report a missing extension or set queried=true.
	{
		bool queried = true;
		const char* missing = CAMetalDrawableGLMissingExtension(
			CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT, &queried);
		expect(missing == NULL && !queried, "no current context reports queried=false and missing=NULL");
	}
	printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	eglDestroyContext(display, context);
	eglTerminate(display);
	return failures ? 1 : 0;
}
