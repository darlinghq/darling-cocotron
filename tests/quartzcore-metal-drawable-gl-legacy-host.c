// Host test of CAMetalDrawableGLMissingExtension (QuartzCore/CAMetalDrawableGLProbe.h) against a fake host. A legacy
// 2.1 CGL context names no GL_EXT_memory_object in its extension string, whatever the host has, so the probe asks the
// OpenGL framework about the host; this test fakes that answer. It needs no GL library.
//
//   cc tests/quartzcore-metal-drawable-gl-legacy-host.c -o /tmp/metal-drawable-gl-legacy-host
//   /tmp/metal-drawable-gl-legacy-host
//
// Exit status 0 when every check passes, 1 when one fails.
#define GL_GLEXT_PROTOTYPES 1
#include <GL/gl.h>
#include <GL/glext.h>
#include <stdio.h>
#include <string.h>

static const char* fakeHost; // the host's extensions, NULL when no context is current

GLenum glGetError(void) {
	return GL_NO_ERROR;
}

int _CGLHostHasExtension(const char* name) {
	if (!fakeHost) {
		return -1;
	}
	const size_t length = strlen(name);
	for (const char* at = fakeHost; (at = strstr(at, name)) != NULL; at += length) {
		if ((at == fakeHost || at[-1] == ' ') && (at[length] == ' ' || at[length] == '\0')) {
			return 1;
		}
	}
	return 0;
}

#include "../QuartzCore/CAMetalDrawableGLProbe.h"

static int failures = 0;

static void expect(bool condition, const char* what) {
	printf("  %-4s %s\n", condition ? "ok" : "FAIL", what);
	if (!condition) {
		++failures;
	}
}

static void check(const char* label, const char* extensions, bool wantQueried, const char* wantMissing) {
	fakeHost = extensions;
	bool queried = !wantQueried; // a call that never sets it fails the check
	const char* missing = CAMetalDrawableGLMissingExtension(
		CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT, &queried);
	bool sameMissing = wantMissing ? (missing != NULL && strcmp(missing, wantMissing) == 0) : missing == NULL;
	expect(queried == wantQueried && sameMissing, label);
}

int main(void) {
	check("both memory-object extensions", "GL_ARB_foo GL_EXT_memory_object GL_EXT_memory_object_fd", true, NULL);
	check("only GL_EXT_memory_object_fd lacks GL_EXT_memory_object", "GL_ARB_foo GL_EXT_memory_object_fd", true, "GL_EXT_memory_object");
	check("no context has nothing to say", NULL, false, NULL);
	printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
