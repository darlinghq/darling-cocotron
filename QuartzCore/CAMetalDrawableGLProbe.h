// The OpenGL calls of a CAMetalDrawable's CPU upload path that only depend on the
// current OpenGL context. Included after the OpenGL headers, by CAMetalDrawable.mm,
// by tests/quartzcore-metal-drawable-gl-host.c, which runs them on a host context
// without Darling, and by tests/quartzcore-metal-drawable-gl-legacy-host.c, which
// runs the extension check against a fake host.

#ifndef CA_METAL_DRAWABLE_GL_PROBE_H
#define CA_METAL_DRAWABLE_GL_PROBE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// An error that an earlier call left pending says nothing about the next call,
// so a caller that checks glGetError() for its own call starts from here.
static inline void CAMetalDrawableGLClearErrors(void) {
	for (int i = 0; i < 16 && glGetError() != GL_NO_ERROR; ++i) {
	}
}

typedef enum {
	// The context reports a device with that UUID, or no devices at all (nothing to tell it from).
	CAMetalDrawableGLSameDevice,
	// The context reports devices, and none has that UUID.
	CAMetalDrawableGLOtherDevice,
	// The context lists a device but raises an error when asked for its UUID (Mesa's Asahi driver
	// raises GL_INVALID_OPERATION), so it cannot be told from the Metal device.
	CAMetalDrawableGLDeviceUUIDRefused,
} CAMetalDrawableGLDeviceMatch;

// Compares the devices the current context reports with the UUID metalUUID. No GL error is left
// pending, whichever call checks glGetError() next must not inherit one.
static inline CAMetalDrawableGLDeviceMatch CAMetalDrawableGLMatchDeviceUUID(const uint8_t* metalUUID) {
	CAMetalDrawableGLClearErrors();

	GLint count = 0;
	glGetIntegerv(GL_NUM_DEVICE_UUIDS_EXT, &count);
	if (glGetError() != GL_NO_ERROR || count <= 0) {
		return CAMetalDrawableGLSameDevice;
	}

	// A device that refuses its UUID does not stop the search: a later one may match.
	bool refused = false;
	for (GLint i = 0; i < count; ++i) {
		GLubyte glUUID[GL_UUID_SIZE_EXT] = {};
		glGetUnsignedBytei_vEXT(GL_DEVICE_UUID_EXT, i, glUUID);
		if (glGetError() != GL_NO_ERROR) {
			refused = true;
		} else if (memcmp(glUUID, metalUUID, GL_UUID_SIZE_EXT) == 0) {
			CAMetalDrawableGLClearErrors();
			return CAMetalDrawableGLSameDevice;
		}
	}

	CAMetalDrawableGLClearErrors();
	return refused ? CAMetalDrawableGLDeviceUUIDRefused : CAMetalDrawableGLOtherDevice;
}

// Whether the context may display the Metal device's images through a texture imported from them:
// only when it is known to be on that device. A device it refuses to identify does not qualify.
static inline bool CAMetalDrawableGLHasDeviceUUID(const uint8_t* metalUUID) {
	return CAMetalDrawableGLMatchDeviceUUID(metalUUID) == CAMetalDrawableGLSameDevice;
}

// What importing the memory of a Vulkan image as a texture needs of the context (glCreateMemoryObjectsEXT,
// glMemoryObjectParameterivEXT, glImportMemoryFdEXT, glTextureStorageMem2DEXT): EXT_memory_object, and
// EXT_memory_object_fd for the file descriptor handle type.
static const char* const CAMetalDrawableGLMemoryObjectExtensions[] = { "GL_EXT_memory_object", "GL_EXT_memory_object_fd" };
#define CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT 2

// What the host's OpenGL under the current context has (private, of our OpenGL framework): 1 or 0, and -1 when no
// context is current. Sharing objects with Vulkan asks this, not the context's extension strings, which are those of
// its profile as on macOS and name none of the sharing extensions.
#ifdef __cplusplus
extern "C"
#endif
int _CGLHostHasExtension(const char* name);

// The first extension of `required` that the host lacks, or NULL when it has them all. With no current context there
// is nothing to ask: sets `*queried` to false and returns NULL.
static inline const char* CAMetalDrawableGLMissingExtension(const char* const* required, size_t requiredCount, bool* queried) {
	if (queried) {
		*queried = false;
	}
	for (size_t i = 0; i < requiredCount; ++i) {
		int has = _CGLHostHasExtension(required[i]);
		if (has < 0) {
			return NULL;
		}
		if (queried) {
			*queried = true;
		}
		if (!has) {
			return required[i];
		}
	}
	return NULL;
}

#endif
