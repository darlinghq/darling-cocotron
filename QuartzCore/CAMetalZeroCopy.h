/*
 * Zero-copy display of CAMetalLayer drawables: the compositor's OpenGL context imports a drawable's image from Vulkan
 * as a DMA-BUF instead of reading it back through the CPU.
 *
 * Opt-in with the defaults key CAMetalLayerZeroCopy, a boolean that is off by default. The application's own value wins;
 * otherwise the user's org.darlinghq.QuartzCore domain decides, so it can be set for all applications, the way
 * CAMetalLayerForceOpenGL is (`defaults write org.darlinghq.QuartzCore CAMetalLayerZeroCopy -bool YES`). Read once per
 * process. It is used only when the GL implementation's EGL has
 * EGL_EXT_image_dma_buf_import(_modifiers), EGL_ANDROID_native_fence_sync, EGL_KHR_fence_sync and EGL_KHR_wait_sync,
 * the Metal device can export DMA-BUFs (Indium::PrivateDevice::supportsDMABufExport()), and a one-time pixel self-test of
 * an imported image passes. On any failure after that (an allocation, an import, a GL error, a sync file) it is turned off
 * for the rest of the process with one log line, and the CPU upload path (or the GL_EXT_memory_object path) takes over.
 *
 * Synchronisation is explicit: Vulkan -> GL through a sync file waited for on the GPU (eglWaitSyncKHR), GL -> Vulkan
 * through a native fence that the next submission that renders into the image waits on. Implicit DMA-BUF fences are not
 * relied on (Honeykrisp neither attaches nor waits for them).
 *
 * Defaults keys for tests only, read from the same two domains and only when CAMetalLayerZeroCopy is set (none is meant for
 * users): CAMetalLayerZeroCopyTestFail, a string (alloc, import, selftest, copy, framecopy or sync), forces that step to
 * fail; CAMetalLayerZeroCopyTestVerify makes the compositor sample each composited frame (see
 * CAMetalLayerCopyCompositedSamples) and is honoured with the path off too, as it only samples;
 * CAMetalLayerZeroCopyTestSkipWait, CAMetalLayerZeroCopyTestSkipSelfTest and CAMetalLayerZeroCopyTestFourccSwap break
 * the path on purpose so that the tests can show they notice. CAMetalLayerZeroCopyTestFailBetweenProbes turns the path off
 * once, between the two questions a new drawable asks about it, which is what another thread's failed frame can do.
 */

#ifndef CA_METAL_ZERO_COPY_H
#define CA_METAL_ZERO_COPY_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// What the path did so far, for tests and diagnostics. Exported by QuartzCore.
typedef struct CAMetalZeroCopyStatus {
	int requested;          // CAMetalLayerZeroCopy is on
	int active;             // requested, not failed, and a drawable image was imported
	int failed;             // turned off after a failure; reason says why
	int eglProbed;          // the EGL probe ran (the path was attempted at all)
	int selfTestRan;
	int selfTestPassed;
	char reason[192];       // why it failed or is unavailable; empty otherwise
	uint64_t images;        // drawable images imported as DMA-BUFs
	uint64_t framesZeroCopy;// frames composited from them
	uint64_t framesOther;   // frames composited through the CPU upload or memory object paths
	uint64_t modifier;      // DRM format modifier of the last imported image
	uint32_t fourcc;
	uint64_t imagesDestroyed; // of those, the ones that were released again
	uint64_t glDeletesDeferred; // GL objects of a drawable that were deleted later, in their own context (see CAMetalZeroCopyReleaseGLObjects)
} CAMetalZeroCopyStatus;

void CAMetalZeroCopyGetStatus(CAMetalZeroCopyStatus* status);

#ifdef __cplusplus
}
#endif

#if defined(__cplusplus) && DARLING_METAL_ENABLED

#include <OpenGL/gl.h>
#include <OpenGL/OpenGL.h>

#include <memory>
#include <string>
#include <vector>

#include <indium/dmabuf-export.private.hpp>
#include <indium/indium.private.hpp>

// Thrown to skip a frame whose zero-copy step failed. The failure was reported by CAMetalZeroCopyFail, which turned
// the path off; the layer then makes its drawables again for the CPU path.
struct CAMetalZeroCopyFallback {};

// Copy: the copy of the self-test reports a GL error; FrameCopy: the copy of a frame does
enum class CAMetalZeroCopyFailPoint { None, Alloc, Import, SelfTest, Copy, FrameCopy, Sync };

// Whether the CAMetalLayerZeroCopy default asks for the path (read once per process; see the top of this file).
bool CAMetalZeroCopyRequested();
// Requested and not turned off.
bool CAMetalZeroCopyUsable();
bool CAMetalZeroCopyFailed();
// Turns the path off for the rest of the process and logs `reason` once (later calls only keep the first reason).
void CAMetalZeroCopyFail(const std::string& reason);
CAMetalZeroCopyFailPoint CAMetalZeroCopyInjectedFailure();
bool CAMetalZeroCopyVerifyEnabled();
// Whether the boolean test default `key` is set (see above; for the test knobs of the other files).
bool CAMetalZeroCopyTestFlag(const char* key);
int CAMetalZeroCopySelfTestState(); // 0 not run, 1 passed, 2 failed
void CAMetalZeroCopySetSelfTestState(int state);
void CAMetalZeroCopyNoteProbe();
bool CAMetalZeroCopyTestSkipWait();
// Called by a new drawable after the path was found usable: with the test default CAMetalLayerZeroCopyTestFailBetweenProbes
// set, the first call fails the path (what a failed frame of another layer does on its own thread), and later calls do nothing.
void CAMetalZeroCopyTestFailBetweenProbes();
void CAMetalZeroCopyCountFrame(bool zeroCopy);

// The pieces of EGL that the path needs, loaded from the host's libEGL (macOS has no EGL, so QuartzCore cannot link it).
// Types are the EGL ones with their pointer types spelled out as void*.
struct CAMetalZeroCopyEGL {
	void* display = nullptr;
	void* (*createImage)(void* display, void* context, unsigned target, void* buffer, const int32_t* attributes) = nullptr;
	unsigned (*destroyImage)(void* display, void* image) = nullptr;
	void* (*createSync)(void* display, unsigned type, const int32_t* attributes) = nullptr;
	unsigned (*destroySync)(void* display, void* sync) = nullptr;
	int32_t (*waitSync)(void* display, void* sync, int32_t flags) = nullptr;
	int (*dupNativeFenceFD)(void* display, void* sync) = nullptr;
	int32_t (*getError)(void) = nullptr;
	void (*imageTargetTexture2D)(unsigned target, void* image) = nullptr;
	// the importer's modifiers for DRM_FORMAT_ABGR8888 that GL_TEXTURE_2D can sample
	std::vector<uint64_t> modifiers;
};

// Loads and checks EGL once (the GL context that displays the layers must be current). Null, with the path turned off and
// the reason logged, when the implementation lacks what the path needs.
const CAMetalZeroCopyEGL* CAMetalZeroCopyEGLProbe();

struct CAMetalZeroCopyGLImage {
	void* eglImage = nullptr;
	GLuint texture = 0;
};

// The GL objects of a drawable's image. They belong to the context that was current when it was made, and a GL object can only be
// deleted with its context current, while the last reference to a drawable goes on whichever thread lets go of it.
struct CAMetalGLObjects {
	GLuint texture = 0;
	GLuint memoryObject = 0;
	void* eglImage = nullptr;
	const CAMetalZeroCopyEGL* egl = nullptr;
};

// Deletes them now when `context` is current, and otherwise when CAMetalZeroCopyFlushDeferredGLObjects() is called with it
// current (the compositor does, every frame and when it makes drawables). A texture left undeleted keeps the DMA-BUF's
// descriptors of the drawable open: a resize leaked a few per drawable. The EGLImage needs no context and goes at once.
void CAMetalZeroCopyReleaseGLObjects(CGLContextObj context, const CAMetalGLObjects& objects);
void CAMetalZeroCopyFlushDeferredGLObjects(CGLContextObj current);
uint64_t CAMetalZeroCopyDeferredCount();

// Imports `image` into the current context as a GL_TEXTURE_2D. Leaves no GL error pending and restores the texture binding.
bool CAMetalZeroCopyImport(const CAMetalZeroCopyEGL& egl, const Indium::DMABufImage::Export& image, CAMetalZeroCopyGLImage& result, std::string& why);
void CAMetalZeroCopyDestroy(const CAMetalZeroCopyEGL& egl, CAMetalZeroCopyGLImage& image);

// Makes the current context's later commands wait, on the GPU, for the sync file `fd` (-1: already signalled). Takes the fd.
bool CAMetalZeroCopyWaitSyncFile(const CAMetalZeroCopyEGL& egl, int fd, std::string& why);
// A sync file that signals when the current context's commands so far are done (-1: already signalled). The caller owns it.
bool CAMetalZeroCopySyncFileAfterCommands(const CAMetalZeroCopyEGL& egl, int& fd, std::string& why);

// Runs the pixel self-test of the whole chain (import, channel order, sync files, the same GL copy that frames use) for an
// image of this format and modifier, once per (format, modifier) a drawable gets. The device's logical device may be created
// by it. Returns false with the reason. Remembers the results.
bool CAMetalZeroCopySelfTest(const std::shared_ptr<Indium::PrivateDevice>& device, const CAMetalZeroCopyEGL& egl, VkFormat format, uint64_t modifier, std::string& why);

// Around the copy of a frame's drawable into the layer texture: drain pending GL errors before it, and ask after it whether the
// copy raised one (true: it did, `why` says so).
void CAMetalZeroCopyClearGLErrors();
bool CAMetalZeroCopyCopyFailed(std::string& why);

void CAMetalZeroCopyNoteImage(uint64_t modifier, uint32_t fourcc);
void CAMetalZeroCopyNoteImageDestroyed();

// The usage of a drawable's shared image: it is blit into, and sampled by GL.
extern const VkImageUsageFlags CAMetalZeroCopyImageUsage;
#endif

#endif
