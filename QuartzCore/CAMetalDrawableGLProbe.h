// The OpenGL calls of a CAMetalDrawable's CPU upload path that only depend on the
// current OpenGL context. Included after the OpenGL headers, by CAMetalDrawable.mm
// and by tests/quartzcore-metal-drawable-gl-host.c, which runs them on a host
// context without Darling.

#ifndef CA_METAL_DRAWABLE_GL_PROBE_H
#define CA_METAL_DRAWABLE_GL_PROBE_H

#include <stdbool.h>
#include <stdint.h>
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
