/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Darling developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#define GL_GLEXT_PROTOTYPES 1

#import <Foundation/Foundation.h>

#import "CAMetalZeroCopy.h"

#if DARLING_METAL_ENABLED

#include <OpenGL/gl.h>
#include <OpenGL/glext.h>

#include "CAMetalDrawableGLProbe.h"

#include <atomic>
#include <cstring>
#include <dlfcn.h>
#include <elfcalls.h>
#include <mutex>
#include <unistd.h>

namespace DynamicVK = Indium::DynamicVK;

// The EGL enums and entry points that macOS' headers lack.
namespace {
	constexpr unsigned kEGLExtensions = 0x3055;
	constexpr unsigned kEGLLinuxDMABuf = 0x3270;
	constexpr int32_t kEGLNone = 0x3038;
	constexpr int32_t kEGLWidth = 0x3057;
	constexpr int32_t kEGLHeight = 0x3056;
	constexpr int32_t kEGLFourcc = 0x3271;
	constexpr int32_t kEGLPlane0FD = 0x3272;
	constexpr int32_t kEGLPlane0Offset = 0x3273;
	constexpr int32_t kEGLPlane0Pitch = 0x3274;
	constexpr int32_t kEGLPlane0ModifierLo = 0x3443;
	constexpr int32_t kEGLPlane0ModifierHi = 0x3444;
	constexpr unsigned kEGLSyncNativeFence = 0x3144;
	constexpr int32_t kEGLSyncNativeFenceFD = 0x3145;
	constexpr int32_t kEGLSuccess = 0x3000;

	typedef void* (*PFN_eglGetCurrentDisplay)(void);
	typedef void* (*PFN_eglGetProcAddress)(const char*);
	typedef const char* (*PFN_eglQueryString)(void*, int32_t);
	typedef unsigned (*PFN_eglQueryDmaBufModifiers)(void* display, int32_t format, int32_t maxModifiers, uint64_t* modifiers, unsigned* externalOnly, int32_t* count);
}

//
// EGL
//

static bool hasExtension(const char* list, const char* name) {
	if (!list) return false;
	size_t length = strlen(name);
	for (const char* p = list; (p = strstr(p, name)); p += length) {
		if ((p == list || p[-1] == ' ') && (p[length] == ' ' || p[length] == 0)) return true;
	}
	return false;
}

static const CAMetalZeroCopyEGL* probeEGL(std::string& why) {
	// The same wrapper OpenGL.framework loads its EGL from, privately: the framework exports no EGL symbols.
	void* library = dlopen("/usr/lib/native/libEGL.dylib", RTLD_NOW | RTLD_LOCAL);
	if (!library) {
		why = "the host's libEGL cannot be loaded";
		return nullptr;
	}
	auto getCurrentDisplay = reinterpret_cast<PFN_eglGetCurrentDisplay>(dlsym(library, "eglGetCurrentDisplay"));
	auto getProcAddress = reinterpret_cast<PFN_eglGetProcAddress>(dlsym(library, "eglGetProcAddress"));
	auto queryString = reinterpret_cast<PFN_eglQueryString>(dlsym(library, "eglQueryString"));
	auto getError = reinterpret_cast<int32_t (*)(void)>(dlsym(library, "eglGetError"));
	if (!getCurrentDisplay || !getProcAddress || !queryString || !getError) {
		why = "libEGL lacks eglGetCurrentDisplay, eglGetProcAddress, eglQueryString or eglGetError";
		return nullptr;
	}

	void* display = getCurrentDisplay();
	if (!display) {
		why = "no EGL display is current in the layer's GL context";
		return nullptr;
	}

	const char* extensions = queryString(display, kEGLExtensions);
	static const char* const required[] = {
		"EGL_KHR_image_base", "EGL_EXT_image_dma_buf_import", "EGL_EXT_image_dma_buf_import_modifiers",
		"EGL_ANDROID_native_fence_sync", "EGL_KHR_fence_sync", "EGL_KHR_wait_sync",
	};
	for (const char* name: required) {
		if (!hasExtension(extensions, name)) {
			why = std::string("EGL lacks ") + name;
			return nullptr;
		}
	}

	auto egl = new CAMetalZeroCopyEGL;
	egl->display = display;
	egl->getError = getError;
	egl->createImage = reinterpret_cast<decltype(egl->createImage)>(getProcAddress("eglCreateImageKHR"));
	egl->destroyImage = reinterpret_cast<decltype(egl->destroyImage)>(getProcAddress("eglDestroyImageKHR"));
	egl->createSync = reinterpret_cast<decltype(egl->createSync)>(getProcAddress("eglCreateSyncKHR"));
	egl->destroySync = reinterpret_cast<decltype(egl->destroySync)>(getProcAddress("eglDestroySyncKHR"));
	egl->waitSync = reinterpret_cast<decltype(egl->waitSync)>(getProcAddress("eglWaitSyncKHR"));
	egl->dupNativeFenceFD = reinterpret_cast<decltype(egl->dupNativeFenceFD)>(getProcAddress("eglDupNativeFenceFDANDROID"));
	egl->imageTargetTexture2D = reinterpret_cast<decltype(egl->imageTargetTexture2D)>(getProcAddress("glEGLImageTargetTexture2DOES"));
	auto queryModifiers = reinterpret_cast<PFN_eglQueryDmaBufModifiers>(getProcAddress("eglQueryDmaBufModifiersEXT"));
	if (!egl->createImage || !egl->destroyImage || !egl->createSync || !egl->destroySync || !egl->waitSync || !egl->dupNativeFenceFD || !egl->imageTargetTexture2D || !queryModifiers) {
		delete egl;
		why = "EGL advertises the extensions but has no entry points for them (or glEGLImageTargetTexture2DOES)";
		return nullptr;
	}
	// eglGetProcAddress() returns the host's plain addresses, which arm64e has to sign before calling them.
#define SIGN(entry) entry = reinterpret_cast<decltype(entry)>(ELFCALLS_SIGN(entry))
	SIGN(egl->createImage);
	SIGN(egl->destroyImage);
	SIGN(egl->createSync);
	SIGN(egl->destroySync);
	SIGN(egl->waitSync);
	SIGN(egl->dupNativeFenceFD);
	SIGN(egl->imageTargetTexture2D);
	SIGN(queryModifiers);
#undef SIGN

	// what GL can sample as a GL_TEXTURE_2D, for the drawable's R8G8B8A8 image (DRM_FORMAT_ABGR8888)
	const int32_t fourcc = static_cast<int32_t>(Indium::DMABufImage::fourccForFormat(VK_FORMAT_R8G8B8A8_UNORM));
	int32_t count = 0;
	if (!queryModifiers(display, fourcc, 0, nullptr, nullptr, &count) || count <= 0) {
		delete egl;
		why = "EGL imports no DRM format modifier for ABGR8888";
		return nullptr;
	}
	std::vector<uint64_t> modifiers(count);
	std::vector<unsigned> externalOnly(count);
	if (!queryModifiers(display, fourcc, count, modifiers.data(), externalOnly.data(), &count)) {
		delete egl;
		why = "eglQueryDmaBufModifiersEXT failed";
		return nullptr;
	}
	for (int32_t i = 0; i < count; ++i) {
		if (!externalOnly[i]) {
			egl->modifiers.push_back(modifiers[i]);
		}
	}
	if (egl->modifiers.empty()) {
		delete egl;
		why = "every modifier EGL imports for ABGR8888 is external-only";
		return nullptr;
	}
	return egl;
}

void CAMetalZeroCopyClearGLErrors() {
	CAMetalDrawableGLClearErrors();
}

bool CAMetalZeroCopyCopyFailed(std::string& why) {
	const GLenum error = glGetError();
	if (error != GL_NO_ERROR) {
		why = "the copy of a drawable into the layer's texture raised GL error " + std::to_string(error);
		return true;
	}
	if (CAMetalZeroCopyInjectedFailure() == CAMetalZeroCopyFailPoint::FrameCopy) {
		why = "frame copy failure injected";
		return true;
	}
	return false;
}

const CAMetalZeroCopyEGL* CAMetalZeroCopyEGLProbe() {
	static std::mutex mutex;
	static const CAMetalZeroCopyEGL* probed = nullptr;
	static bool done = false;
	std::lock_guard<std::mutex> lock(mutex);
	if (!done) {
		done = true;
		std::string why;
		CAMetalDrawableGLClearErrors();
		probed = probeEGL(why);
		CAMetalZeroCopyNoteProbe();
		if (!probed) {
			CAMetalZeroCopyFail(why);
		}
	}
	return CAMetalZeroCopyFailed() ? nullptr : probed;
}

bool CAMetalZeroCopyImport(const CAMetalZeroCopyEGL& egl, const Indium::DMABufImage::Export& image, CAMetalZeroCopyGLImage& result, std::string& why) {
	if (CAMetalZeroCopyInjectedFailure() == CAMetalZeroCopyFailPoint::Import) {
		why = "import failure injected";
		return false;
	}

	static const bool swapFourcc = CAMetalZeroCopyRequested() && CAMetalZeroCopyTestFlag("CAMetalLayerZeroCopyTestFourccSwap");
	// the test knob imports the image as ARGB8888 instead of ABGR8888, which swaps red and blue
	const int32_t fourcc = swapFourcc ? static_cast<int32_t>(Indium::DMABufImage::fourccForFormat(VK_FORMAT_B8G8R8A8_UNORM)) : static_cast<int32_t>(image.fourcc);
	const int32_t attributes[] = {
		kEGLWidth, static_cast<int32_t>(image.width),
		kEGLHeight, static_cast<int32_t>(image.height),
		kEGLFourcc, fourcc,
		kEGLPlane0FD, image.fd,
		kEGLPlane0Offset, static_cast<int32_t>(image.offset),
		kEGLPlane0Pitch, static_cast<int32_t>(image.pitch),
		kEGLPlane0ModifierLo, static_cast<int32_t>(image.modifier & 0xffffffffu),
		kEGLPlane0ModifierHi, static_cast<int32_t>(image.modifier >> 32),
		kEGLNone,
	};

	egl.getError();
	void* eglImage = egl.createImage(egl.display, nullptr, kEGLLinuxDMABuf, nullptr, attributes);
	if (!eglImage) {
		why = "eglCreateImageKHR failed with EGL error " + std::to_string(egl.getError());
		return false;
	}

	GLint previous = 0;
	glGetIntegerv(GL_TEXTURE_BINDING_2D, &previous);
	CAMetalDrawableGLClearErrors();
	GLuint texture = 0;
	glGenTextures(1, &texture);
	glBindTexture(GL_TEXTURE_2D, texture);
	egl.imageTargetTexture2D(GL_TEXTURE_2D, eglImage);
	const GLenum error = glGetError();
	if (error == GL_NO_ERROR) {
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
	}
	glBindTexture(GL_TEXTURE_2D, previous);
	if (error != GL_NO_ERROR || glGetError() != GL_NO_ERROR) {
		glDeleteTextures(1, &texture);
		egl.destroyImage(egl.display, eglImage);
		CAMetalDrawableGLClearErrors();
		why = "glEGLImageTargetTexture2DOES raised GL error " + std::to_string(error);
		return false;
	}

	result.eglImage = eglImage;
	result.texture = texture;
	return true;
}

namespace {
	std::mutex deferredMutex;
	std::vector<std::pair<CGLContextObj, CAMetalGLObjects>> deferred;
	std::atomic<uint64_t> deferredCount { 0 };

	void deleteNow(const CAMetalGLObjects& objects) {
		if (objects.texture != 0) {
			glDeleteTextures(1, &objects.texture);
		}
		if (objects.memoryObject != 0) {
			glDeleteMemoryObjectsEXT(1, &objects.memoryObject);
		}
	}
}

uint64_t CAMetalZeroCopyDeferredCount() {
	return deferredCount.load();
}

void CAMetalZeroCopyReleaseGLObjects(CGLContextObj context, const CAMetalGLObjects& objects) {
	if (objects.eglImage && objects.egl) {
		objects.egl->destroyImage(objects.egl->display, objects.eglImage);
	}
	CAMetalGLObjects rest = objects;
	rest.eglImage = nullptr;
	if (rest.texture == 0 && rest.memoryObject == 0) {
		return;
	}
	if (context == nullptr || CGLGetCurrentContext() == context) {
		deleteNow(rest);
		return;
	}
	CGLRetainContext(context);
	std::lock_guard<std::mutex> lock(deferredMutex);
	deferred.emplace_back(context, rest);
	deferredCount.fetch_add(1);
}

void CAMetalZeroCopyFlushDeferredGLObjects(CGLContextObj current) {
	if (current == nullptr) {
		return;
	}
	std::vector<CAMetalGLObjects> mine;
	{
		std::lock_guard<std::mutex> lock(deferredMutex);
		for (auto it = deferred.begin(); it != deferred.end();) {
			if (it->first == current) {
				mine.push_back(it->second);
				it = deferred.erase(it);
				CGLReleaseContext(current);
			} else {
				++it;
			}
		}
	}
	for (const auto& objects: mine) {
		deleteNow(objects);
	}
}

void CAMetalZeroCopyDestroy(const CAMetalZeroCopyEGL& egl, CAMetalZeroCopyGLImage& image) {
	if (image.texture != 0) {
		glDeleteTextures(1, &image.texture);
	}
	if (image.eglImage) {
		egl.destroyImage(egl.display, image.eglImage);
	}
	image = {};
}

bool CAMetalZeroCopyWaitSyncFile(const CAMetalZeroCopyEGL& egl, int fd, std::string& why) {
	if (fd < 0) {
		return true;
	}
	const int32_t attributes[] = { kEGLSyncNativeFenceFD, fd, kEGLNone };
	egl.getError();
	void* sync = egl.createSync(egl.display, kEGLSyncNativeFence, attributes);
	if (!sync) {
		close(fd);
		why = "eglCreateSyncKHR of a sync file failed with EGL error " + std::to_string(egl.getError());
		return false;
	}
	// the sync object owns the fd now
	const int32_t status = egl.waitSync(egl.display, sync, 0);
	egl.destroySync(egl.display, sync);
	if (status != 1) {
		why = "eglWaitSyncKHR failed with EGL error " + std::to_string(egl.getError());
		return false;
	}
	return true;
}

bool CAMetalZeroCopySyncFileAfterCommands(const CAMetalZeroCopyEGL& egl, int& fd, std::string& why) {
	fd = -1;
	egl.getError();
	void* sync = egl.createSync(egl.display, kEGLSyncNativeFence, nullptr);
	if (!sync) {
		why = "eglCreateSyncKHR of a native fence failed with EGL error " + std::to_string(egl.getError());
		return false;
	}
	// the fence's file descriptor only exists once the commands that precede it have been sent to the GPU
	glFlush();
	fd = egl.dupNativeFenceFD(egl.display, sync);
	const int32_t error = egl.getError();
	egl.destroySync(egl.display, sync);
	if (error != kEGLSuccess) {
		if (fd >= 0) close(fd);
		fd = -1;
		why = "eglDupNativeFenceFDANDROID failed with EGL error " + std::to_string(error);
		return false;
	}
	return true;
}

#else
#endif
