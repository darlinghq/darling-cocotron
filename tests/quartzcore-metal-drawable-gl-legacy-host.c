// Host test of the legacy-context branch of CAMetalDrawableGLMissingExtension (QuartzCore/CAMetalDrawableGLProbe.h).
// Darling's legacy 2.1 CGL context answers GL_NUM_EXTENSIONS with GL_INVALID_ENUM and has no glGetStringi, which
// Mesa's contexts never do, so this test fakes the few GL calls the probe makes. It needs no GL library.
//
//   cc tests/quartzcore-metal-drawable-gl-legacy-host.c -o /tmp/metal-drawable-gl-legacy-host
//   /tmp/metal-drawable-gl-legacy-host
//
// Exit status 0 when every check passes, 1 when one fails.
#define GL_GLEXT_PROTOTYPES 1
#include <GL/gl.h>
#include <GL/glext.h>
#include <stdio.h>
#include <stdlib.h>

static const char* fakeExtensions; // what glGetString(GL_EXTENSIONS) returns, NULL when no context is current
static GLenum fakeError;
static int fakeStringiCalls;

GLenum glGetError(void) {
	GLenum error = fakeError;
	fakeError = GL_NO_ERROR;
	return error;
}

void glGetIntegerv(GLenum name, GLint* value) {
	(void)value;
	if (name == GL_NUM_EXTENSIONS) {
		fakeError = GL_INVALID_ENUM;
	}
}

const GLubyte* glGetString(GLenum name) {
	return name == GL_EXTENSIONS ? (const GLubyte*)fakeExtensions : NULL;
}

const GLubyte* glGetStringi(GLenum name, GLuint index) {
	(void)name;
	(void)index;
	++fakeStringiCalls;
	return NULL;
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
	fakeExtensions = extensions;
	fakeError = GL_NO_ERROR;
	bool queried = !wantQueried; // a call that never sets it fails the check
	const char* missing = CAMetalDrawableGLMissingExtension(
		CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT, &queried);
	bool sameMissing = wantMissing ? (missing != NULL && strcmp(missing, wantMissing) == 0) : missing == NULL;
	expect(queried == wantQueried && sameMissing && fakeError == GL_NO_ERROR && fakeStringiCalls == 0, label);
}

int main(void) {
	check("legacy: both memory-object extensions", "GL_ARB_foo GL_EXT_memory_object GL_EXT_memory_object_fd", true, NULL);
	check("legacy: only GL_EXT_memory_object_fd lacks GL_EXT_memory_object", "GL_ARB_foo GL_EXT_memory_object_fd", true, "GL_EXT_memory_object");
	check("legacy: no extension string (no context) has nothing to say", NULL, false, NULL);
	printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
