// The OpenGL calls of a CAMetalDrawable's CPU upload path that only depend on the
// current OpenGL context. Included after the OpenGL headers, by CAMetalDrawable.mm,
// by tests/quartzcore-metal-drawable-gl-host.c, which runs them on a host context
// without Darling, and by tests/quartzcore-metal-drawable-gl-legacy-host.c, which
// runs them against fake GL calls of a legacy 2.1 context.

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

// The first of the `requiredCount` extensions in `required` that the `haveCount` names in `have` lack, or NULL when
// it has them all.
static inline const char* CAMetalDrawableGLFirstMissingExtension(const char* const* have, size_t haveCount, const char* const* required, size_t requiredCount) {
	for (size_t r = 0; r < requiredCount; ++r) {
		bool found = false;
		for (size_t h = 0; h < haveCount && !found; ++h) {
			found = have[h] && strcmp(have[h], required[r]) == 0;
		}
		if (!found) {
			return required[r];
		}
	}
	return NULL;
}

// The same for the space-separated extension string of glGetString(GL_EXTENSIONS). A name matches only as a whole
// token, so GL_EXT_memory_object is not found inside GL_EXT_memory_object_fd.
static inline const char* CAMetalDrawableGLFirstMissingExtensionInList(const char* list, const char* const* required, size_t requiredCount) {
	for (size_t r = 0; r < requiredCount; ++r) {
		size_t length = strlen(required[r]);
		bool found = false;
		for (const char* at = list; length > 0 && !found && (at = strstr(at, required[r])) != NULL; at += length) {
			found = (at == list || at[-1] == ' ') && (at[length] == ' ' || at[length] == '\0');
		}
		if (!found) {
			return required[r];
		}
	}
	return NULL;
}

// The first extension of `required` that the current context lacks, or NULL when it has them all. A context that
// lists no extensions at all (none is current) has nothing to say, sets `*queried` to false and returns NULL.
static inline const char* CAMetalDrawableGLMissingExtension(const char* const* required, size_t requiredCount, bool* queried) {
	if (queried) {
		*queried = false;
	}
	CAMetalDrawableGLClearErrors();

	GLint count = 0;
	glGetIntegerv(GL_NUM_EXTENSIONS, &count);
	if (glGetError() != GL_NO_ERROR || count <= 0) {
		CAMetalDrawableGLClearErrors();
		// A legacy 2.1 context has no GL_NUM_EXTENSIONS or glGetStringi (GL 3.0), only the old extension string.
		const char* list = (const char*)glGetString(GL_EXTENSIONS);
		CAMetalDrawableGLClearErrors();
		if (!list) {
			return NULL;
		}
		if (queried) {
			*queried = true;
		}
		return CAMetalDrawableGLFirstMissingExtensionInList(list, required, requiredCount);
	}
	const char** have = (const char**)malloc((size_t)count * sizeof(*have));
	if (!have) {
		return NULL;
	}
	for (GLint i = 0; i < count; ++i) {
		have[i] = (const char*)glGetStringi(GL_EXTENSIONS, (GLuint)i);
	}
	if (queried) {
		*queried = true;
	}
	const char* missing = CAMetalDrawableGLFirstMissingExtension(have, (size_t)count, required, requiredCount);
	free(have);
	CAMetalDrawableGLClearErrors();
	return missing;
}

// Makes the RGBA8 texture that a drawable's pixels are uploaded to. Returns
// 0, with no texture left behind, when the context cannot make it.
static inline GLuint CAMetalDrawableGLCreateUploadTexture(GLsizei width, GLsizei height) {
	GLuint texture = 0;
	glCreateTextures(GL_TEXTURE_2D, 1, &texture);
	if (texture == 0) {
		return 0;
	}
	glTextureParameteri(texture, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	glTextureParameteri(texture, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
	glTextureParameteri(texture, GL_TEXTURE_WRAP_S, GL_REPEAT);
	glTextureParameteri(texture, GL_TEXTURE_WRAP_T, GL_REPEAT);

	// Only what the allocation itself raises says that it failed.
	CAMetalDrawableGLClearErrors();
	glTextureStorage2D(texture, 1, GL_RGBA8, width, height);
	if (glGetError() != GL_NO_ERROR) {
		glDeleteTextures(1, &texture);
		return 0;
	}
	return texture;
}

#endif
