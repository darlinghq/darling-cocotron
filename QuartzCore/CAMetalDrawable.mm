/*
 * This file is part of Darling.
 *
 * Copyright (C) 2022 Darling developers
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

#import "CAMetalDrawableInternal.h"
#import "CAMetalLayerInternal.h"
#import <QuartzCore/CAMetalLayer.h>
#import <Metal/MTLDeviceInternal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

#include <OpenGL/gl.h>
#include <OpenGL/glext.h>
#include <indium/indium.private.hpp>

#include "CAMetalDrawableGLProbe.h"
#include "CAMetalZeroCopy.h"

#include <atomic>
#include <cstring>

namespace DynamicVK = Indium::DynamicVK;

// Logs the errors that the OpenGL call `after` left pending. A call that fails on every frame would fill the log, so
// only the first few are reported.
static void reportGLErrors(const char* after) {
	static std::atomic<unsigned> reported { 0 };
	GLenum err;

	// Once the budget is spent the calls stop: each glGetError can synchronise with the driver thread, and this runs every frame.
	if (reported.load(std::memory_order_relaxed) >= 8) {
		return;
	}
	for (int i = 0; i < 16 && (err = glGetError()) != GL_NO_ERROR; ++i) {
		unsigned count = reported.fetch_add(1, std::memory_order_relaxed);
		if (count < 8) {
			NSLog(@"CAMetalLayer: OpenGL error 0x%04x after %s%s", err, after, count == 7 ? " (further OpenGL errors are not logged)" : "");
		}
	}
};

//
// helper classes
//

// used to store a weak reference to an objc object within a C++ object (so it can be passed around in C++ code)
template<typename T>
class ObjcppWeakWrapper {
private:
	// needs to be mutable so we can use it in the copy constructor and the copy assignment operator.
	// plus, it's also modified externally, so it can never be truly const.
	mutable id _ref = nil;

public:
	ObjcppWeakWrapper() {};

	ObjcppWeakWrapper(T ref) {
		objc_storeWeak(&_ref, ref);
	};

	ObjcppWeakWrapper(const ObjcppWeakWrapper& other) {
		@autoreleasepool {
			objc_storeWeak(&_ref, objc_loadWeak(&other._ref));
		}
	};

	ObjcppWeakWrapper(ObjcppWeakWrapper&& other) {
		@autoreleasepool {
			objc_storeWeak(&_ref, objc_loadWeak(&other._ref));
			objc_storeWeak(&other._ref, nil);
		}
	};

	~ObjcppWeakWrapper() {
		objc_storeWeak(&_ref, nil);
	};

	ObjcppWeakWrapper& operator=(const ObjcppWeakWrapper& other) {
		@autoreleasepool {
			objc_storeWeak(&_ref, objc_loadWeak(&other._ref));
		}
		return *this;
	};

	ObjcppWeakWrapper& operator=(ObjcppWeakWrapper&& other) {
		@autoreleasepool {
			objc_storeWeak(&_ref, objc_loadWeak(&other._ref));
			objc_storeWeak(&other._ref, nil);
		}
		return *this;
	};

	operator T() const {
		return get();
	};

	T get() const {
		return objc_loadWeak(&_ref);
	};
};

//
// ideally, we would use a Vulkan surface + swapchain here to render directly to the screen.
// however, CALayers can also be rendered offscreen (e.g. with a CARenderer) and our current implementation of rendering
// in most places is to render to an OpenGL buffer (per window) and display that.
// plus, we don't have an easy way to get a surface here; we would need access to an X11 window/subwindow,
// which we don't have direct access to here (our delegate might). therefore, we follow suit
// with the existing CALayer implementation and just render to an image/texture.
//
// additionally, to avoid refactoring/reworking the existing CARenderer and CALayerContext code,
// we render to a Vulkan image with exportable memory that we can import into an OpenGL texture,
// along with a semaphore to synchronize the Vulkan rendering with OpenGL.
//

//
// texture
//

// Some drivers (e.g. AMD's) don't share Vulkan images with OpenGL correctly
// when they use optimal tiling (https://gitlab.freedesktop.org/mesa/mesa/-/issues/7657),
// so the image shared with OpenGL is linear wherever OpenGL can use one. Not
// every OpenGL implementation can: some reject GL_LINEAR_TILING_EXT as a
// texture's tiling, and the import into that texture then fails. Find out once
// with a scratch texture, in the current context, and use optimal tiling on
// both sides when linear is rejected.
static bool glAcceptsLinearTiling() {
	static std::atomic<int> accepts { -1 };

	int known = accepts.load(std::memory_order_relaxed);
	if (known >= 0) {
		return known != 0;
	}

	// clear errors left by earlier calls (bounded, in case nothing is current)
	for (int i = 0; i < 16 && glGetError() != GL_NO_ERROR; ++i) {
	}

	GLuint texture = 0;
	glCreateTextures(GL_TEXTURE_2D, 1, &texture);
	if (texture == 0) {
		// no usable context to ask; keep the default without remembering it
		return true;
	}
	glTextureParameteri(texture, GL_TEXTURE_TILING_EXT, GL_LINEAR_TILING_EXT);
	bool linear = glGetError() == GL_NO_ERROR;
	glDeleteTextures(1, &texture);

	accepts.store(linear ? 1 : 0, std::memory_order_relaxed);
	return linear;
};

// OpenGL refused the memory of a drawable's Vulkan image (or the device would not export it). The drawable is made again
// for the CPU upload, and so is every later one: a texture without its storage samples as black and no later call says so.
struct CAMetalDrawableImportFailure {
	std::string what;
};

static std::atomic<bool> memoryImportFailed { false };

// Whether the OpenGL call before this one raised an error. Unlike reportGLErrors() it always asks.
static void requireImportStep(const char* after) {
	GLenum err = glGetError();
	if (err == GL_NO_ERROR) {
		return;
	}
	for (int i = 0; i < 16 && glGetError() != GL_NO_ERROR; ++i) {
	}
	char what[96];
	snprintf(what, sizeof(what), "OpenGL error 0x%04x after %s", err, after);
	throw CAMetalDrawableImportFailure { what };
};

// The memory type Indium would use for a resource of the given storage mode, so
// the drawable's images are placed like the textures Metal creates itself:
// GPU-only images in device memory, and images the CPU may access in host
// visible, coherent memory.
static size_t findImageMemory(const VkMemoryRequirements& reqs, std::shared_ptr<Indium::PrivateDevice> device, Indium::StorageMode storageMode) {
	auto index = device->memoryTypeIndex(reqs.memoryTypeBits, storageMode);
	return index ? *index : SIZE_MAX;
};

// The drawable's image is exported from Vulkan and imported into OpenGL, which
// only works when both run on the same GPU. Say so once, when a frame is about
// to be composited through OpenGL (a layer that presents through a swapchain
// never is), if the context that displays the layer reports no device matching the Metal device, or reports
// one but will not give out its UUID. Checked in the current context; a GL implementation that cannot report
// its devices is not reported.
bool CAMetalDrawableGLMatchesDevice(const std::shared_ptr<Indium::PrivateDevice>& device) {
	if (!device) {
		return true;
	}

	return CAMetalDrawableGLHasDeviceUUID(device->deviceUUID().data());
};

void CAMetalDrawableWarnIfDisplayedOnAnotherDevice(const std::shared_ptr<Indium::PrivateDevice>& device) {
	static std::atomic<bool> checked { false };

	if (checked.exchange(true)) {
		return;
	}

	if (!device) {
		return;
	}

	switch (CAMetalDrawableGLMatchDeviceUUID(device->deviceUUID().data())) {
		case CAMetalDrawableGLSameDevice:
			break;
		case CAMetalDrawableGLOtherDevice:
			NSLog(@"CAMetalLayer: OpenGL runs on a different GPU than the Metal device \"%s\"; "
				"using CPU readback fallback.", device->name().c_str());
			break;
		case CAMetalDrawableGLDeviceUUIDRefused:
			NSLog(@"CAMetalLayer: OpenGL does not give out its device's UUID, so it cannot be matched to the Metal "
				"device \"%s\"; using CPU readback fallback.", device->name().c_str());
			break;
	}
};

// Whether the context can import the memory of a Vulkan image, which the drawable's default path (not the DMA-BUF one,
// not the CPU upload) does without checking. A context that cannot makes the drawable use the CPU upload instead, and
// the first time that is the reason, say so. Answered once per process, as the extensions of a context do not change;
// a context that is not current has nothing to say and counts as able.
static bool glImportsMemoryObjects(const std::shared_ptr<Indium::PrivateDevice>& device) {
	static std::atomic<int> known { -1 };

	int cached = known.load(std::memory_order_relaxed);
	if (cached >= 0) {
		return cached != 0;
	}

	bool queried = false;
	const char* missing = CAMetalDrawableGLMissingExtension(CAMetalDrawableGLMemoryObjectExtensions, CA_METAL_DRAWABLE_GL_MEMORY_OBJECT_EXTENSION_COUNT, &queried);
	if (missing) {
		if (known.exchange(0) < 0) {
			NSLog(@"CAMetalLayer: OpenGL lacks %s, which importing the memory of the Metal device \"%s\" needs; "
				"using CPU readback fallback.", missing, device ? device->name().c_str() : "");
		}
		return false;
	}
	if (queried) {
		known.store(1, std::memory_order_relaxed);
	}
	return true;
};

bool CAMetalDrawableGLImportsSemaphores() {
	return _CGLHostHasExtension("GL_EXT_semaphore_fd") > 0;
};

// Whether the drawable's image is to be shared with GL as a DMA-BUF (see CAMetalZeroCopy.h). Says why not, once, when
// the path was asked for and cannot be used. Called with the layer's GL context current.
static bool wantsDMABuf(const std::shared_ptr<Indium::PrivateDevice>& device) {
	if (!CAMetalZeroCopyUsable() || !device) {
		return false;
	}
	if (!device->supportsDMABufExport()) {
		CAMetalZeroCopyFail("the Metal device \"" + device->name() + "\" cannot export DMA-BUFs");
		return false;
	}
	// The GL device's UUID is not compared with the Metal device's: software renderers report different ones for the same
	// "device", and GL implementations such as Asahi's refuse to say. The self-test shows whether the image can be shared.
	const bool usable = CAMetalZeroCopyEGLProbe() != nullptr;
	if (usable) {
		CAMetalZeroCopyTestFailBetweenProbes();
	}
	return usable;
};

CAMetalDrawableTexture::CAMetalDrawableTexture(CGSize size, Indium::PixelFormat pixelFormat, bool linearLight, bool framebufferOnly, bool exportsSemaphore, std::shared_ptr<Indium::PrivateDevice> privateDevice):
	Indium::PrivateTexture(privateDevice),
	_size(size),
	_pixelFormat(pixelFormat),
	_framebufferOnly(framebufferOnly),
	_exportsSemaphore(exportsSemaphore),
	_linearLight(linearLight)
{
	_glContext = CGLGetCurrentContext();
	if (_glContext) {
		CGLRetainContext(_glContext);
	} else {
		// a drawable of a layer in no window is never composited, and the CPU upload is the path that makes no GL objects
		_usesCPUUpload = true;
		build();
		return;
	}
	// The probe answers null once any layer turned the path off, which can happen between wantsDMABuf() and here (the
	// compositor fails a frame on another thread): then this drawable is made for the CPU path like every later one.
	// A non-null table stays valid for the process (it is never freed), so a drawable that gets one just before another
	// thread turns the path off is still built; the layer replaces it, or its frame is skipped, once the path is off.
	const CAMetalZeroCopyEGL* egl = wantsDMABuf(privateDevice) ? CAMetalZeroCopyEGLProbe() : nullptr;
	if (egl) {
		_usesDMABuf = true;
		_egl = egl;
		std::string why;
		try {
			build();
			return;
		} catch (const std::exception& e) {
			why = e.what();
			destroyGLObjects();
			destroyVulkanObjects();
			_usesDMABuf = false;
			_egl = nullptr;
		}
		// Whatever the zero-copy path could not do, the drawable is made for the CPU path, and so is every later one.
		// A failure that has nothing to do with zero-copy (the device cannot hold the pixel format) happens again
		// below and is thrown from there, without blaming the zero-copy path.
		_usesCPUUpload = memoryImportFailed || !CAMetalDrawableGLMatchesDevice(privateDevice) || !glImportsMemoryObjects(privateDevice);
		buildOrUpload();
		CAMetalZeroCopyFail(why);
		return;
	}
	_usesCPUUpload = memoryImportFailed || !CAMetalDrawableGLMatchesDevice(privateDevice) || !glImportsMemoryObjects(privateDevice);
	buildOrUpload();
};

// build(), and for the CPU upload instead when OpenGL turns out not to take the image's memory. The layer's GL context
// is current.
void CAMetalDrawableTexture::buildOrUpload() {
	try {
		build();
	} catch (const CAMetalDrawableImportFailure& failure) {
		destroyGLObjects();
		destroyVulkanObjects();
		_usesCPUUpload = true;
		if (!memoryImportFailed.exchange(true)) {
			NSLog(@"CAMetalLayer: OpenGL cannot import the memory of the Metal device \"%s\" (%s); "
				"using CPU readback fallback.", _device->name().c_str(), failure.what.c_str());
		}
		build();
	}
};

// The host-visible buffer that the CPU upload reads: the internal image copied tightly packed.
void CAMetalDrawableTexture::createReadbackBuffer() {
	VkBufferCreateInfo info {};
	info.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
	info.size = static_cast<VkDeviceSize>(_size.width) * static_cast<VkDeviceSize>(_size.height) * 4;
	info.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT;
	info.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
	if (DynamicVK::vkCreateBuffer(_device->device(), &info, nullptr, &_readbackBuffer) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("Failed to create a drawable's readback buffer");
	}

	VkMemoryRequirements reqs {};
	DynamicVK::vkGetBufferMemoryRequirements(_device->device(), _readbackBuffer, &reqs);
	// Shared memory is host-visible and coherent
	size_t targetIndex = findImageMemory(reqs, _device, Indium::StorageMode::Shared);
	if (targetIndex == SIZE_MAX) {
		destroyVulkanObjects();
		throw std::runtime_error("No suitable memory region found for a drawable's readback buffer");
	}

	VkMemoryAllocateInfo allocInfo {};
	allocInfo.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
	allocInfo.allocationSize = reqs.size;
	allocInfo.memoryTypeIndex = targetIndex;
	if (DynamicVK::vkAllocateMemory(_device->device(), &allocInfo, nullptr, &_readbackMemory) != VK_SUCCESS
		|| DynamicVK::vkBindBufferMemory(_device->device(), _readbackBuffer, _readbackMemory, 0) != VK_SUCCESS
		|| DynamicVK::vkMapMemory(_device->device(), _readbackMemory, 0, VK_WHOLE_SIZE, 0, &_mappedReadback) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("Failed to allocate the memory of a drawable's readback buffer");
	}
};

void CAMetalDrawableTexture::build() {
	//
	// create the images
	//

	// create the public Vulkan image
	VkImageCreateInfo imgInfo {};

	imgInfo.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
	imgInfo.imageType = VK_IMAGE_TYPE_2D;
	// an extended-range pixel format has no Vulkan format; the image holds the values the shader sees (see Indium's
	// extended-range.private.hpp), and the copy into the internal image below shows them as an 8-bit surface does
	imgInfo.format = _device->textureVkFormat(_pixelFormat);
	if (imgInfo.format == VK_FORMAT_UNDEFINED) {
		throw std::runtime_error("The device cannot hold a drawable of this pixel format");
	}
	imgInfo.extent.width = _size.width;
	imgInfo.extent.height = _size.height;
	imgInfo.extent.depth = 1;
	imgInfo.mipLevels = 1;
	imgInfo.arrayLayers = 1;
	imgInfo.samples = VK_SAMPLE_COUNT_1_BIT;
	imgInfo.tiling = VK_IMAGE_TILING_OPTIMAL;
	imgInfo.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_STORAGE_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
	imgInfo.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
	imgInfo.queueFamilyIndexCount = 0;
	imgInfo.pQueueFamilyIndices = nullptr;
	imgInfo.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;

	if (DynamicVK::vkCreateImage(_device->device(), &imgInfo, nullptr, &_image) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("vkCreateImage failed for a drawable");
	}

	// now create the internal image (with exportable memory, or in device memory for the CPU readback's copy)
	imgInfo.format = VK_FORMAT_R8G8B8A8_UNORM;
	if ((Indium::pixelFormatIsExtendedRange(_pixelFormat) && Indium::ExtendedRange::isSRGB(_pixelFormat)) || _linearLight) {
		// The values of the sRGB variants of the extended-range formats are linear, and so are those of a layer whose
		// colorspace is a linear one; the copy into the image applies the sRGB curve to them (and clamps them to 0 to 1)
		// when it is an sRGB image. OpenGL still reads the encoded bytes as RGBA8. Such an image cannot be a storage image.
		imgInfo.format = VK_FORMAT_R8G8B8A8_SRGB;
		imgInfo.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
	}

	const bool linearTiling = !_usesCPUUpload && !_usesDMABuf && glAcceptsLinearTiling();
	imgInfo.tiling = linearTiling ? VK_IMAGE_TILING_LINEAR : VK_IMAGE_TILING_OPTIMAL;

	VkExternalMemoryImageCreateInfo extMemInfo {};

	if (_usesDMABuf) {
		// the image comes from Indium's exportable allocation instead (below); its usage is what the blit and GL need
		imgInfo.usage = CAMetalZeroCopyImageUsage;
	} else if (_usesCPUUpload) {
		// blitted into, then copied to the readback buffer: not every driver can blit into a linearly tiled image
		imgInfo.usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
		imgInfo.pNext = nullptr;
	} else {
		extMemInfo.sType = VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO;
		extMemInfo.handleTypes = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;
		imgInfo.pNext = &extMemInfo;
	}

	if (_usesDMABuf) {
		if (CAMetalZeroCopyInjectedFailure() == CAMetalZeroCopyFailPoint::Alloc) {
			destroyVulkanObjects();
			throw std::runtime_error("allocation failure injected");
		}
		Indium::DMABufImage::Descriptor descriptor;
		descriptor.format = imgInfo.format;
		descriptor.width = imgInfo.extent.width;
		descriptor.height = imgInfo.extent.height;
		descriptor.usage = imgInfo.usage;
		descriptor.modifiers = _egl->modifiers;
		std::string why;
		_dmabuf = Indium::DMABufImage::create(_device, descriptor, &why);
		if (!_dmabuf) {
			destroyVulkanObjects();
			throw std::runtime_error("cannot allocate an exportable " + std::to_string(imgInfo.extent.width) + "x" + std::to_string(imgInfo.extent.height) + " drawable image: " + why);
		}
		_internalImage = _dmabuf->image();
		_internalMemory = _dmabuf->memory();
	} else if (DynamicVK::vkCreateImage(_device->device(), &imgInfo, nullptr, &_internalImage) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("vkCreateImage failed for a drawable");
	}

	//
	// allocate some memory for the images
	//

	VkMemoryRequirements reqs {};

	// first, the public image

	DynamicVK::vkGetImageMemoryRequirements(_device->device(), _image, &reqs);

	// Without framebufferOnly, the texture may be used like any other Metal
	// texture, so its memory is CPU-accessible where the device allows it.
	size_t targetIndex = findImageMemory(reqs, _device, _framebufferOnly ? Indium::StorageMode::Private : Indium::StorageMode::Shared);

	// The image is optimally tiled and its memory is never mapped: the CPU
	// neither writes nor reads a drawable's texture. Some drivers (NVIDIA)
	// offer host-visible memory to linearly tiled images only, so there the
	// image goes to device memory, as Indium's own optimally tiled Shared
	// textures do.
	if (targetIndex == SIZE_MAX && !_framebufferOnly) {
		targetIndex = findImageMemory(reqs, _device, Indium::StorageMode::Private);
	}

	if (targetIndex == SIZE_MAX) {
		destroyVulkanObjects();
		throw std::runtime_error("No suitable memory region found for image");
	}

	VkMemoryAllocateInfo allocInfo {};

	allocInfo.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
	allocInfo.allocationSize = reqs.size;
	allocInfo.memoryTypeIndex = targetIndex;

	if (DynamicVK::vkAllocateMemory(_device->device(), &allocInfo, nullptr, &_memory) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("Failed to allocate the memory of a drawable's image");
	}

	DynamicVK::vkBindImageMemory(_device->device(), _image, _memory, 0);

	// now, the internal image (a DMA-BUF image already has its memory)

	if (!_usesDMABuf) {
	DynamicVK::vkGetImageMemoryRequirements(_device->device(), _internalImage, &reqs);

	// Only the GPU touches the internal image.
	targetIndex = findImageMemory(reqs, _device, Indium::StorageMode::Private);

	if (targetIndex == SIZE_MAX) {
		destroyVulkanObjects();
		throw std::runtime_error("No suitable memory region found for internal image");
	}

	VkExportMemoryAllocateInfo exportAllocInfo {};
	VkMemoryDedicatedAllocateInfo dedicatedInfo {};

	allocInfo.allocationSize = reqs.size;
	allocInfo.memoryTypeIndex = targetIndex;

	if (_usesCPUUpload) {
		allocInfo.pNext = nullptr;
	} else {
		exportAllocInfo.sType = VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO;
		exportAllocInfo.handleTypes = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;

		allocInfo.pNext = &exportAllocInfo;

		dedicatedInfo.sType = VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO;
		dedicatedInfo.image = _internalImage;

		exportAllocInfo.pNext = &dedicatedInfo;
	}

	if (DynamicVK::vkAllocateMemory(_device->device(), &allocInfo, nullptr, &_internalMemory) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("Failed to allocate the memory of a drawable's internal image");
	}

	DynamicVK::vkBindImageMemory(_device->device(), _internalImage, _internalMemory, 0);

	if (_usesCPUUpload) {
		createReadbackBuffer();
	}
	}

	//
	// transition the images into the general layout
	//

	VkCommandBufferAllocateInfo cmdBufAllocInfo {};
	cmdBufAllocInfo.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
	cmdBufAllocInfo.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
	cmdBufAllocInfo.commandPool = _device->oneshotCommandPool();
	cmdBufAllocInfo.commandBufferCount = 1;

	// The device's one-shot pool and its queue are shared with other threads, which Vulkan leaves to us to serialize.
	std::unique_lock poolLock(_device->oneshotCommandPoolMutex());

	VkCommandBuffer cmdBuf;
	if (DynamicVK::vkAllocateCommandBuffers(_device->device(), &cmdBufAllocInfo, &cmdBuf) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("vkAllocateCommandBuffers failed for a drawable");
	}

	VkCommandBufferBeginInfo cmdBufBeginInfo {};
	cmdBufBeginInfo.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
	cmdBufBeginInfo.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;

	DynamicVK::vkBeginCommandBuffer(cmdBuf, &cmdBufBeginInfo);

	VkImageMemoryBarrier barriers[2];

	barriers[0] = {};
	barriers[0].sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
	barriers[0].srcAccessMask = VK_ACCESS_NONE;
	barriers[0].dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	barriers[0].oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
	barriers[0].newLayout = VK_IMAGE_LAYOUT_GENERAL;
	barriers[0].srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barriers[0].dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barriers[0].image = _image;
	barriers[0].subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	barriers[0].subresourceRange.baseMipLevel = 0;
	barriers[0].subresourceRange.levelCount = 1;
	barriers[0].subresourceRange.baseArrayLayer = 0;
	barriers[0].subresourceRange.layerCount = 1;

	barriers[1] = barriers[0];
	barriers[1].image = _internalImage;
	if (_usesDMABuf) {
		// The GL side owns the image between frames, which the first frame's acquire in precommit() matches.
		barriers[1].srcQueueFamilyIndex = *_device->graphicsQueueFamilyIndex();
		barriers[1].dstQueueFamilyIndex = VK_QUEUE_FAMILY_EXTERNAL;
	}

	DynamicVK::vkCmdPipelineBarrier(cmdBuf, VK_PIPELINE_STAGE_NONE, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, nullptr, 0, nullptr, sizeof(barriers) / sizeof(*barriers), barriers);

	DynamicVK::vkEndCommandBuffer(cmdBuf);

	VkFenceCreateInfo fenceCreateInfo {};
	fenceCreateInfo.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;

	VkFence theFence = VK_NULL_HANDLE;

	if (DynamicVK::vkCreateFence(_device->device(), &fenceCreateInfo, nullptr, &theFence) != VK_SUCCESS) {
		DynamicVK::vkFreeCommandBuffers(_device->device(), _device->oneshotCommandPool(), 1, &cmdBuf);
		destroyVulkanObjects();
		throw std::runtime_error("vkCreateFence failed for a drawable");
	}

	VkSubmitInfo submitInfo {};
	submitInfo.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
	submitInfo.commandBufferCount = 1;
	submitInfo.pCommandBuffers = &cmdBuf;

	VkResult result;
	{
		std::lock_guard queueLock(_device->graphicsQueueMutex());
		result = DynamicVK::vkQueueSubmit(_device->graphicsQueue(), 1, &submitInfo, theFence);
	}
	// No time limit: a busy GPU is not a failure, and a lost one ends the wait with an error.
	if (result == VK_SUCCESS) {
		result = DynamicVK::vkWaitForFences(_device->device(), 1, &theFence, VK_TRUE, UINT64_MAX);
	}

	DynamicVK::vkDestroyFence(_device->device(), theFence, nullptr);

	DynamicVK::vkFreeCommandBuffers(_device->device(), _device->oneshotCommandPool(), 1, &cmdBuf);
	poolLock.unlock();

	if (result != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("cannot prepare a drawable's images: VkResult " + std::to_string(result));
	}

	//
	// create an image view for the public image
	//

	VkImageViewCreateInfo imgViewInfo {};
	imgViewInfo.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
	imgViewInfo.image = _image;
	imgViewInfo.viewType = VK_IMAGE_VIEW_TYPE_2D;
	imgViewInfo.format = _device->textureVkFormat(_pixelFormat);
	imgViewInfo.components.r = VK_COMPONENT_SWIZZLE_R;
	imgViewInfo.components.g = VK_COMPONENT_SWIZZLE_G;
	imgViewInfo.components.b = VK_COMPONENT_SWIZZLE_B;
	imgViewInfo.components.a = VK_COMPONENT_SWIZZLE_A;
	imgViewInfo.subresourceRange = barriers[0].subresourceRange;

	if (DynamicVK::vkCreateImageView(_device->device(), &imgViewInfo, nullptr, &_imageView) != VK_SUCCESS) {
		destroyVulkanObjects();
		throw std::runtime_error("vkCreateImageView failed for a drawable");
	}

	if (_usesCPUUpload) {
		// the pixels are uploaded into the layer's texture (uploadToGL), so the drawable owns no GL texture
	} else if (_usesDMABuf) {
		//
		// import the DMA-BUF into an OpenGL texture, after checking (once per format and modifier) that the whole chain gives the right pixels
		//

		std::string why;
		if (!CAMetalZeroCopySelfTest(_device, *_egl, imgInfo.format, _dmabuf->exported().modifier, why)) {
			destroyVulkanObjects();
			throw std::runtime_error(why);
		}
		CAMetalZeroCopyGLImage imported;
		if (!CAMetalZeroCopyImport(*_egl, _dmabuf->exported(), imported, why)) {
			destroyVulkanObjects();
			throw std::runtime_error("cannot import a drawable image: " + why);
		}
		_glImage = imported;
		_textureID = imported.texture;
		CAMetalZeroCopyNoteImage(_dmabuf->exported().modifier, _dmabuf->exported().fourcc);
	} else {
		//
		// import the internal image into an OpenGL texture
		//

		// get an FD for the memory
		VkMemoryGetFdInfoKHR getFDInfo {};

		getFDInfo.sType = VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR;
		getFDInfo.memory = _internalMemory;
		getFDInfo.handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;

		int fd = -1;

		if (DynamicVK::vkGetMemoryFdKHR(_device->device(), &getFDInfo, &fd) != VK_SUCCESS) {
			throw CAMetalDrawableImportFailure { "vkGetMemoryFdKHR failed" };
		}

		// an error that an earlier call left pending is not this import's
		CAMetalDrawableGLClearErrors();

		// import the memory into OpenGL
		glCreateMemoryObjectsEXT(1, &_memoryObject);
		reportGLErrors("glCreateMemoryObjectsEXT");

		// The memory is a dedicated allocation (VkMemoryDedicatedAllocateInfo
		// above), and EXT_external_objects requires the memory object to say so
		// before the import. Some drivers ignore this, others reject the import.
		GLint dedicated = GL_TRUE;
		glMemoryObjectParameterivEXT(_memoryObject, GL_DEDICATED_MEMORY_OBJECT_EXT, &dedicated);
		reportGLErrors("glMemoryObjectParameterivEXT");

		// a successful import transfers ownership of the FD to OpenGL. After a failed one it is not said who owns it, so
		// it is not closed here: one descriptor per process is better than closing one that was opened again meanwhile.
		CAMetalDrawableGLClearErrors();
		glImportMemoryFdEXT(_memoryObject, reqs.size, GL_HANDLE_TYPE_OPAQUE_FD_EXT, fd);
		fd = -1;
		requireImportStep("glImportMemoryFdEXT");

		GLint prevTex = 0;
		glGetIntegerv(GL_TEXTURE_BINDING_2D, &prevTex);

		glCreateTextures(GL_TEXTURE_2D, 1, &_textureID);
		reportGLErrors("glCreateTextures");
		glTextureParameteri(_textureID, GL_TEXTURE_TILING_EXT, linearTiling ? GL_LINEAR_TILING_EXT : GL_OPTIMAL_TILING_EXT);
		glTextureParameteri(_textureID, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
		glTextureParameteri(_textureID, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
		glTextureParameteri(_textureID, GL_TEXTURE_WRAP_S, GL_REPEAT);
		glTextureParameteri(_textureID, GL_TEXTURE_WRAP_T, GL_REPEAT);
		reportGLErrors("glTextureParameteri (tiling, filter, wrap)");

		CAMetalDrawableGLClearErrors();
		glTextureStorageMem2DEXT(_textureID, 1, GL_RGBA8, _size.width, _size.height, _memoryObject, 0);
		glBindTexture(GL_TEXTURE_2D, prevTex);
		requireImportStep("glTextureStorageMem2DEXT");
	}
};

void CAMetalDrawableTexture::destroyGLObjects() {
	if (_egl && (_glImage.texture != 0 || _glImage.eglImage)) {
		CAMetalZeroCopyDestroy(*_egl, _glImage);
		_textureID = 0;
		CAMetalZeroCopyNoteImageDestroyed();
	}
	// what a failed import of the image's memory made
	if (_textureID != 0) {
		glDeleteTextures(1, &_textureID);
		_textureID = 0;
	}
	if (_memoryObject != 0) {
		glDeleteMemoryObjectsEXT(1, &_memoryObject);
		_memoryObject = 0;
	}
};

CAMetalDrawableTexture::~CAMetalDrawableTexture() {
	// The last reference goes on any thread, mostly one without the GL context the objects belong to.
	CAMetalGLObjects objects;
	objects.texture = _textureID;
	objects.memoryObject = _memoryObject;
	objects.eglImage = _glImage.eglImage;
	objects.egl = _egl;
	if (_glImage.eglImage) {
		CAMetalZeroCopyNoteImageDestroyed();
	}
	_textureID = 0;
	_memoryObject = 0;
	_glImage = {};
	CAMetalZeroCopyReleaseGLObjects(_glContext, objects);
	if (_glContext) {
		CGLReleaseContext(_glContext);
	}

	destroyVulkanObjects();
};

// Destroys the Vulkan objects made so far. A handle not made yet is null,
// which the destroy and free functions ignore. The constructor calls it
// before it throws, since the destructor does not run then.
void CAMetalDrawableTexture::destroyVulkanObjects() {
	DynamicVK::vkDestroyImageView(_device->device(), _imageView, nullptr);
	DynamicVK::vkDestroyImage(_device->device(), _image, nullptr);
	DynamicVK::vkFreeMemory(_device->device(), _memory, nullptr);
	if (_dmabuf) {
		// owns the internal image and its memory
		_dmabuf.reset();
	} else {
		DynamicVK::vkDestroyImage(_device->device(), _internalImage, nullptr);
		DynamicVK::vkFreeMemory(_device->device(), _internalMemory, nullptr);
	}
	DynamicVK::vkDestroyBuffer(_device->device(), _readbackBuffer, nullptr);
	// freeing the memory unmaps it
	DynamicVK::vkFreeMemory(_device->device(), _readbackMemory, nullptr);
	_readbackBuffer = VK_NULL_HANDLE;
	_readbackMemory = VK_NULL_HANDLE;
	_mappedReadback = nullptr;
	_imageView = VK_NULL_HANDLE;
	_image = VK_NULL_HANDLE;
	_memory = VK_NULL_HANDLE;
	_internalImage = VK_NULL_HANDLE;
	_internalMemory = VK_NULL_HANDLE;
};

GLuint CAMetalDrawableTexture::glTexture() const {
	return _textureID;
};

bool CAMetalDrawableTexture::usesCPUUpload() const {
	return _usesCPUUpload;
};

void CAMetalDrawableTexture::uploadToGL(GLuint texture) {
	if (!_usesCPUUpload || !_mappedReadback || texture == 0) {
		return;
	}

	// The upload reads client memory, so no pixel unpack buffer may be bound; the state of whoever uses the context is put back afterwards.
	static const GLenum unpackState[] = { GL_UNPACK_ROW_LENGTH, GL_UNPACK_ALIGNMENT, GL_UNPACK_SKIP_PIXELS, GL_UNPACK_SKIP_ROWS };
	const GLint unpackValues[] = { 0, 1, 0, 0 };
	GLint previousState[sizeof(unpackState) / sizeof(*unpackState)];
	GLint previousBuffer = 0;
	CAMetalDrawableGLClearErrors();
	glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &previousBuffer);
	glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
	for (size_t i = 0; i < sizeof(unpackState) / sizeof(*unpackState); ++i) {
		glGetIntegerv(unpackState[i], &previousState[i]);
		glPixelStorei(unpackState[i], unpackValues[i]);
	}
	glTextureSubImage2D(texture, 0, 0, 0,
		static_cast<GLsizei>(_size.width), static_cast<GLsizei>(_size.height),
		GL_RGBA, GL_UNSIGNED_BYTE,
		_mappedReadback);
	for (size_t i = 0; i < sizeof(unpackState) / sizeof(*unpackState); ++i) {
		glPixelStorei(unpackState[i], previousState[i]);
	}
	glBindBuffer(GL_PIXEL_UNPACK_BUFFER, previousBuffer);
	reportGLErrors("glTextureSubImage2D (CPU upload)");
};

VkImageView CAMetalDrawableTexture::imageView() {
	return _imageView;
};

VkImage CAMetalDrawableTexture::image() {
	return _image;
};

VkImageLayout CAMetalDrawableTexture::imageLayout() {
	return VK_IMAGE_LAYOUT_GENERAL;
};

Indium::TextureType CAMetalDrawableTexture::textureType() const {
	return Indium::TextureType::e2D;
};

Indium::PixelFormat CAMetalDrawableTexture::pixelFormat() const {
	return _pixelFormat;
};

size_t CAMetalDrawableTexture::width() const {
	return _size.width;
};

size_t CAMetalDrawableTexture::height() const {
	return _size.height;
};

size_t CAMetalDrawableTexture::depth() const {
	return 1;
};

size_t CAMetalDrawableTexture::mipmapLevelCount() const {
	return 1;
};

size_t CAMetalDrawableTexture::arrayLength() const {
	return 1;
};

size_t CAMetalDrawableTexture::sampleCount() const {
	return 1;
};

bool CAMetalDrawableTexture::framebufferOnly() const {
	// TODO: determine this according to the layer
	return false;
};

Indium::TextureUsage CAMetalDrawableTexture::usage() const {
	// the image is always a color attachment; unless it is framebufferOnly it can also be sampled and written by shaders
	auto usage = Indium::TextureUsage::RenderTarget;
	if (!_framebufferOnly) {
		usage = usage | Indium::TextureUsage::ShaderRead | Indium::TextureUsage::ShaderWrite;
	}
	return usage;
};

bool CAMetalDrawableTexture::allowGPUOptimizedContents() const {
	return true;
};

bool CAMetalDrawableTexture::shareable() const {
	return false;
};

Indium::TextureSwizzleChannels CAMetalDrawableTexture::swizzle() const {
	return {};
};

void CAMetalDrawableTexture::replaceRegion(Indium::Region region, size_t mipmapLevel, const void* bytes, size_t bytesPerRow) {
	// TODO
	abort();
};

void CAMetalDrawableTexture::replaceRegion(Indium::Region region, size_t mipmapLevel, size_t slice, const void* bytes, size_t bytesPerRow, size_t bytesPerImage) {
	// TODO
	abort();
};

// Reading a drawable's texture back is not a thing an app can ask Metal for: the
// drawable's texture is the layer's colour attachment, and -[MTLTexture getBytes:]
// on it would hand back whatever the compositor has not consumed yet. Indium
// declares these pure virtual, so a drawable texture has to answer; refuse
// explicitly rather than return whatever happens to be in the image. Indium's own
// failures travel as std::runtime_error, which -[MTLTexture getBytes:] turns into
// an NSException, so throwing here surfaces as a normal Cocoa error to the caller.
void CAMetalDrawableTexture::getBytes(Indium::Region region, size_t mipmapLevel, void* bytes, size_t bytesPerRow) {
	throw std::runtime_error("Cannot read back a CAMetalDrawable's texture; "
	                         "read back a texture you created instead");
}

void CAMetalDrawableTexture::getBytes(Indium::Region region, size_t mipmapLevel, size_t slice, void* bytes, size_t bytesPerRow, size_t bytesPerImage) {
	throw std::runtime_error("Cannot read back a CAMetalDrawable's texture; "
	                         "read back a texture you created instead");
}

void CAMetalDrawableTexture::precommit(std::shared_ptr<Indium::PrivateCommandBuffer> cmdbuf) {
	// TODO: check if we need a barrier for the internal image as well; we probably do.
	//       we might even need a separate semaphore for it.

	VkImageMemoryBarrier barriers[2];

	barriers[0] = {};
	barriers[0].sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
	barriers[0].srcAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	barriers[0].dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
	barriers[0].oldLayout = VK_IMAGE_LAYOUT_GENERAL;
	barriers[0].newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
	barriers[0].srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barriers[0].dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barriers[0].image = _image;
	barriers[0].subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	barriers[0].subresourceRange.baseMipLevel = 0;
	barriers[0].subresourceRange.levelCount = 1;
	barriers[0].subresourceRange.baseArrayLayer = 0;
	barriers[0].subresourceRange.layerCount = 1;

	barriers[1] = barriers[0];
	barriers[1].dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
	barriers[1].newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
	barriers[1].image = _internalImage;
	if (_usesDMABuf) {
		// take the DMA-BUF image back from GL (whose reads the submission waited for, see CAMetalDrawableActual::handBack())
		barriers[1].srcQueueFamilyIndex = VK_QUEUE_FAMILY_EXTERNAL;
		barriers[1].dstQueueFamilyIndex = *_device->graphicsQueueFamilyIndex();
	}

	DynamicVK::vkCmdPipelineBarrier(cmdbuf->commandBuffer(), VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nullptr, 0, nullptr, sizeof(barriers) / sizeof(*barriers), barriers);

	VkImageBlit region {};

	region.srcOffsets[0] = { 0, 0, 0 };
	region.srcOffsets[1] = { static_cast<int32_t>(width()), static_cast<int32_t>(height()), 1 };
	region.srcSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	region.srcSubresource.mipLevel = 0;
	region.srcSubresource.baseArrayLayer = 0;
	region.srcSubresource.layerCount = 1;

	region.dstOffsets[0] = region.srcOffsets[0];
	region.dstOffsets[1] = region.srcOffsets[1];
	region.dstSubresource = region.srcSubresource;

	DynamicVK::vkCmdBlitImage(cmdbuf->commandBuffer(), _image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, _internalImage, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region, VK_FILTER_LINEAR);

	barriers[0].srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
	barriers[0].dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	barriers[0].oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
	barriers[0].newLayout = VK_IMAGE_LAYOUT_GENERAL;

	barriers[1].srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
	barriers[1].dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
	barriers[1].oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
	barriers[1].newLayout = VK_IMAGE_LAYOUT_GENERAL;
	if (_usesDMABuf) {
		// release it to GL, which waits for the sync file of this submission before it reads
		barriers[1].srcQueueFamilyIndex = *_device->graphicsQueueFamilyIndex();
		barriers[1].dstQueueFamilyIndex = VK_QUEUE_FAMILY_EXTERNAL;
	}

	DynamicVK::vkCmdPipelineBarrier(cmdbuf->commandBuffer(), VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nullptr, 0, nullptr, sizeof(barriers) / sizeof(*barriers), barriers);

	if (_usesCPUUpload) {
		// the internal image is in the general layout now
		VkBufferImageCopy copy {};
		copy.imageSubresource = region.dstSubresource;
		copy.imageExtent = { static_cast<uint32_t>(width()), static_cast<uint32_t>(height()), 1 };
		VkMemoryBarrier imageBarrier {};
		imageBarrier.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER;
		imageBarrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
		imageBarrier.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
		DynamicVK::vkCmdPipelineBarrier(cmdbuf->commandBuffer(), VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 1, &imageBarrier, 0, nullptr, 0, nullptr);
		DynamicVK::vkCmdCopyImageToBuffer(cmdbuf->commandBuffer(), _internalImage, VK_IMAGE_LAYOUT_GENERAL, _readbackBuffer, 1, &copy);

		// The CPU reads the mapped buffer once the rendering has completed: make the copy's writes available to the host.
		VkMemoryBarrier hostBarrier {};
		hostBarrier.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER;
		hostBarrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
		hostBarrier.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
		DynamicVK::vkCmdPipelineBarrier(cmdbuf->commandBuffer(), VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &hostBarrier, 0, nullptr, 0, nullptr);
	}
};

bool CAMetalDrawableTexture::needsExportablePresentationSemaphore() const {
	// only a semaphore that OpenGL imports has to be exportable
	return _exportsSemaphore && !_usesCPUUpload && !_usesDMABuf;
};

Indium::SemaphoreExportKind CAMetalDrawableTexture::presentationSemaphoreExport() const {
	// EGL waits for a sync file, which any GL that imports DMA-BUFs does, so GL_EXT_semaphore_fd is not needed
	if (_usesDMABuf) {
		return Indium::SemaphoreExportKind::SyncFd;
	}
	return needsExportablePresentationSemaphore() ? Indium::SemaphoreExportKind::OpaqueFd : Indium::SemaphoreExportKind::None;
};

bool CAMetalDrawableTexture::usesDMABuf() const {
	return _usesDMABuf;
};

bool CAMetalDrawableTexture::waitForRendering(uint64_t timeout) {
	// Every submission that uses the texture signals the next value of its timeline
	// semaphore, so the current value marks the end of all work submitted so far.
	VkSemaphore semaphore;
	uint64_t value;
	{
		std::unique_lock lock(_syncMutex);
		semaphore = _syncSemaphore->semaphore;
		value = _syncSemaphore->count;
	}

	VkSemaphoreWaitInfo info {};
	info.sType = VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO;
	info.semaphoreCount = 1;
	info.pSemaphores = &semaphore;
	info.pValues = &value;

	return DynamicVK::vkWaitSemaphores(_device->device(), &info, timeout) == VK_SUCCESS;
};

//
// drawable
//

CAMetalDrawableBase::CAMetalDrawableBase(CAMetalLayerInternal* layer, uint64_t epoch):
	_presentationEpoch(epoch)
{
	objc_storeWeak(&_layer, layer);
}

CAMetalDrawableBase::~CAMetalDrawableBase()
{
	objc_storeWeak(&_layer, nil);
}

void CAMetalDrawableBase::present()
{
	requestPresentation(CAMetalPresentationScheduler::Timing::Immediate, 0, true);
}

uint64_t CAMetalDrawableBase::requestPresentation(CAMetalPresentationScheduler::Timing timing, CFTimeInterval value, bool ready)
{
	if (_presentationRequested.exchange(true)) {
		return 0;
	}
	if (auto callback = std::move(_wantsToPresentCallback)) {
		callback();
	}
	@autoreleasepool {
		CAMetalLayerInternal* layer = objc_loadWeak(&_layer);
		const uint64_t token = [layer scheduleDrawable: shared_from_this() timing: timing value: value ready: ready];
		if (token == 0) {
			drop();
		}
		return token;
	}
}

bool CAMetalDrawableBase::finishPresentation(CFTimeInterval time)
{
	if (_presentationFinished.exchange(true)) {
		return false;
	}
	@autoreleasepool {
		CAMetalLayerInternal* layer = objc_loadWeak(&_layer);
		[layer presentationFinished: presentationToken() time: time];
	}
	return true;
}

void CAMetalDrawableBase::resetPresentationRequest()
{
	_wantsToPresentCallback = nullptr;
	_didPresentCallback = nullptr;
	_presentationToken = 0;
	_presentationFinished = false;
	_presentationRequested = false;
}

class CAMetalCommandPresentation final : public Indium::Drawable {
public:
	CAMetalCommandPresentation(CAMetalLayerInternal* layer, uint64_t token): _layer(layer), _token(token) {}

	~CAMetalCommandPresentation() override {
		if (!_submitted) {
			@autoreleasepool {
				[_layer.get() cancelPresentation: _token];
			}
		}
	}

	void present() override {
		_submitted = true;
		@autoreleasepool {
			[_layer.get() presentationReady: _token];
		}
	}

private:
	ObjcppWeakWrapper<CAMetalLayerInternal*> _layer;
	const uint64_t _token;
	bool _submitted = false;
};

CAMetalDrawableActual::CAMetalDrawableActual(CAMetalLayerInternal* layer, CGSize size, NSUInteger drawableID, Indium::PixelFormat pixelFormat, bool linearLight, std::shared_ptr<Indium::Device> device, CGLContextObj glContext, bool glImportsSemaphores):
	CAMetalDrawableBase(layer, [layer presentationEpoch]),
	_drawableID(drawableID),
	_glContext(CGLRetainContext(glContext)),
	_glImportsSemaphores(glImportsSemaphores)
{
	_texture = std::make_shared<CAMetalDrawableTexture>(size, pixelFormat, linearLight, layer.framebufferOnly, glImportsSemaphores, std::dynamic_pointer_cast<Indium::PrivateDevice>(device));
};

CAMetalDrawableActual::~CAMetalDrawableActual() {
	reset();
	// The GL semaphore belongs to _glContext. Delete it only where that context
	// is current, since in any other context the name means another object.
	if (_glSemaphore != 0 && CGLGetCurrentContext() == _glContext) {
		glDeleteSemaphoresEXT(1, &_glSemaphore);
	}
	_glSemaphore = 0;
	CGLReleaseContext(_glContext);
};

void CAMetalDrawableActual::presentNow() {
	@autoreleasepool {
		CAMetalLayerInternal* layer = objc_loadWeak(&_layer);

		if (!layer) {
			// The layer is gone, so there is nowhere to show this frame.
			didDrop();
			return;
		}

		// Take the semaphore that signals the end of the drawable's rendering
		// before queuing it: once queued, the compositor may wait on it.
		//
		// The semaphore is imported into OpenGL by synchronizeRender(), on the
		// thread that composites the layer and with its GL context current.
		// This method runs on whichever thread presents (often a command buffer
		// completion thread), where that context cannot be made current while
		// the compositor holds it.
		_semaphore = _texture->synchronizePresentation();

		[layer queuePresent: this];
	}
}

std::shared_ptr<CAMetalDrawableTexture> CAMetalDrawableActual::texture() {
	return _texture;
};

std::shared_ptr<Indium::Texture> CAMetalDrawableActual::indiumTexture() {
	return _texture;
};

NSUInteger CAMetalDrawableActual::drawableID() const {
	return _drawableID;
};

CFTimeInterval CAMetalDrawableActual::presentedTime() const {
	return _presentedTime;
};

void CAMetalDrawableActual::didPresent() {
	const CFTimeInterval time = CACurrentMediaTime();
	if (finishPresentation(time)) {
		_presentedTime = time;
		runDidPresentCallback();
	}
};

void CAMetalDrawableActual::didDrop() {
	if (finishPresentation(0)) {
		_presentedTime = 0;
		runDidPresentCallback();
	}
};

void CAMetalDrawableActual::drop() {
	didDrop();
};

// The callback gives the drawable's slot back to the layer, and from then on another thread may take the slot
// and install its own callback. It therefore runs from a local copy: running it in place would let that
// callback overwrite the function object that is still executing (the code after the slot is given back would
// then work on the other drawable), and clearing the member afterwards would drop the new callback.
void CAMetalDrawableBase::runDidPresentCallback() {
	std::function<void()> callback = std::move(_didPresentCallback);
	_didPresentCallback = nullptr;

	if (callback) {
		callback();
	}
};

void CAMetalDrawableActual::keepSlot() {
	_keepsSlot = true;
};

void CAMetalDrawableActual::giveBackSlot() {
	_keepsSlot = false;
	release();
};

void CAMetalDrawableActual::release() {
	if (_keepsSlot) {
		return;
	}
	@autoreleasepool {
		CAMetalLayerInternal* layer = objc_loadWeak(&_layer);
		[layer releaseDrawable: this];
	}
};

void CAMetalDrawableActual::reset() {
	resetPresentationRequest();
	// The GL semaphore of the last present is left alone: this runs on the
	// thread that asked for the drawable, where the compositor's GL context
	// is not current. synchronizeRender() replaces it on the next present.
	_semaphore = nullptr;
	_presentedTime = 0;
};

// Called by the compositor with the layer's GL context current.
void CAMetalDrawableActual::synchronizeRender() {
	// the compositor's context is current: delete what released drawables left in it
	CAMetalZeroCopyFlushDeferredGLObjects(_glContext);

	// The previous present's semaphore was imported in this context, and its
	// wait was queued before this one, so it can go now.
	if (_glSemaphore != 0) {
		glDeleteSemaphoresEXT(1, &_glSemaphore);
		_glSemaphore = 0;
	}

	if (_texture->usesCPUUpload()) {
		if (!waitForRenderingOnCPU()) {
			throw std::runtime_error("The device was lost while a drawable was rendering");
		}
		CAMetalZeroCopyCountFrame(false);
		return;
	}

	if (_texture->usesDMABuf()) {
		synchronizeDMABuf();
		return;
	}
	CAMetalZeroCopyCountFrame(false);

	if (!_semaphore) {
		// nothing was rendered into the drawable, so there is nothing to wait for
		return;
	}

	if (!_glImportsSemaphores) {
		// a lost device is not reported on the shared path: the frame is composited as it always was
		waitForRenderingOnCPU();
		return;
	}

	int fd = -1;
	VkSemaphoreGetFdInfoKHR info {};

	info.sType = VK_STRUCTURE_TYPE_SEMAPHORE_GET_FD_INFO_KHR;
	info.semaphore = _semaphore->semaphore;
	info.handleType = VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_OPAQUE_FD_BIT;

	if (DynamicVK::vkGetSemaphoreFdKHR(_semaphore->device->device(), &info, &fd) != VK_SUCCESS) {
		// a lost device is not reported on the shared path: the frame is composited as it always was
		waitForRenderingOnCPU();
		return;
	}

	CAMetalDrawableGLClearErrors();
	glGenSemaphoresEXT(1, &_glSemaphore);
	reportGLErrors("glGenSemaphoresEXT");
	glImportSemaphoreFdEXT(_glSemaphore, GL_HANDLE_TYPE_OPAQUE_FD_EXT, fd); // this consumes the FD
	fd = -1;
	reportGLErrors("glImportSemaphoreFdEXT");

	GLuint tex = _texture->glTexture();
	GLenum layout = GL_LAYOUT_GENERAL_EXT;
	glWaitSemaphoreEXT(_glSemaphore, 0, NULL, 1, &tex, &layout);
	reportGLErrors("glWaitSemaphoreEXT");
};

// The zero-copy path (see CAMetalZeroCopy.h): the sync file of the submission that rendered into the image is waited for
// on the GPU, in the compositor's GL context, before the compositor reads the image. Any failure turns the path off for
// the process (CAMetalZeroCopyFail logs it) and skips this frame; the layer then makes its drawables again for the CPU path.
void CAMetalDrawableActual::synchronizeDMABuf() {
	const auto fallback = [](const std::string& why) {
		CAMetalZeroCopyFail(why);
		throw CAMetalZeroCopyFallback();
	};

	// Once the path was turned off, this drawable's image only exists for the GL side that is gone: do not read it.
	if (CAMetalZeroCopyFailed()) {
		throw CAMetalZeroCopyFallback();
	}

	if (_semaphore && CAMetalZeroCopyTestSkipWait()) {
		// for tests: the compositor reads without waiting for the rendering, which the tests must notice. The semaphore
		// is not even exported (exporting waits for the submission on some drivers) and is kept until the process ends.
		static std::vector<std::shared_ptr<Indium::BinarySemaphore>> abandoned;
		abandoned.push_back(std::move(_semaphore));
		_semaphore = nullptr;
	}

	if (_semaphore) {
		// the signal is pending (finishSubmission() ran before the drawable was presented)
		int fd = -1;
		if (CAMetalZeroCopyInjectedFailure() == CAMetalZeroCopyFailPoint::Sync) {
			fallback("sync file failure injected");
		}
		if (!_semaphore->device->exportSemaphoreSyncFd(_semaphore->semaphore, fd)) {
			fallback("the rendering's semaphore cannot be exported as a sync file");
		}
		// exporting moved the signal into the sync file; the semaphore is unsignalled and unwaited again
		_semaphore = nullptr;

		std::string why;
		if (!CAMetalZeroCopyWaitSyncFile(*_texture->egl(), fd, why)) {
			fallback(why);
		}
	}
	CAMetalZeroCopyCountFrame(true);
};

// Called by the compositor once the GL commands that read the drawable's image were issued: the next submission that
// renders into the drawable waits for them, on the GPU, through a sync file of the commands' completion.
void CAMetalDrawableActual::handBack() {
	if (!_texture->usesDMABuf()) {
		return;
	}
	const auto fallback = [](const std::string& why) {
		CAMetalZeroCopyFail(why);
		throw CAMetalZeroCopyFallback();
	};
	if (CAMetalZeroCopyFailed()) {
		throw CAMetalZeroCopyFallback();
	}

	std::string why;
	int fd = -1;
	if (!CAMetalZeroCopySyncFileAfterCommands(*_texture->egl(), fd, why)) {
		fallback(why);
	}
	auto privateDevice = std::dynamic_pointer_cast<Indium::PrivateDevice>(_texture->device());
	auto semaphore = privateDevice->getWrappedBinarySemaphore();
	if (!privateDevice->importSemaphoreSyncFd(semaphore->semaphore, fd)) {
		if (fd >= 0) close(fd);
		fallback("the compositor's sync file cannot be imported into a semaphore");
	}
	_texture->setExtraWaitSemaphore(semaphore);
};

// Used when OpenGL cannot wait on the semaphore: the compositor waits until the
// GPU has finished the drawable's rendering, then composites it.
bool CAMetalDrawableActual::waitForRenderingOnCPU() {
	if (!_texture->waitForRendering()) {
		// The device is lost; the semaphore may still have a pending signal,
		// so keep it alive until the drawable is reused.
		return false;
	}

	// The submission that signals the semaphore has completed, so nothing uses
	// it any more and it can be destroyed unwaited.
	_semaphore = nullptr;
	return true;
};

//
// swapchain drawable
//

CAMetalSwapchainDrawable::CAMetalSwapchainDrawable(CAMetalLayerInternal* layer, uint64_t epoch, std::shared_ptr<IndiumKit::Drawable> drawable, NSUInteger drawableID):
	CAMetalDrawableBase(layer, epoch),
	_drawable(std::move(drawable)),
	_drawableID(drawableID)
{
};

CAMetalSwapchainDrawable::~CAMetalSwapchainDrawable() = default;

void CAMetalSwapchainDrawable::presentNow() {
	_drawable->setPresentCallback([this, keepAlive = shared_from_this()](bool presented) {
		const CFTimeInterval time = presented ? CACurrentMediaTime() : 0;
		if (finishPresentation(time)) {
			_presentedTime = time;
			runDidPresentCallback();
		}
	});
	_drawable->present();
	// WSI owns an accepted image until acquisition, independently of display feedback.
	release();
};

void CAMetalSwapchainDrawable::drop() {
	if (finishPresentation(0)) {
		_presentedTime = 0;
		runDidPresentCallback();
	}
};

std::shared_ptr<Indium::Texture> CAMetalSwapchainDrawable::indiumTexture() {
	return _drawable->texture();
};

NSUInteger CAMetalSwapchainDrawable::drawableID() const {
	return _drawableID;
};

CFTimeInterval CAMetalSwapchainDrawable::presentedTime() const {
	return _presentedTime;
};

void CAMetalSwapchainDrawable::release() {
	if (_released.exchange(true)) {
		return;
	}

	@autoreleasepool {
		CAMetalLayerInternal* layer = objc_loadWeak(&_layer);
		[layer releaseSwapchainDrawable];
	}
};

void CAMetalSwapchainDrawable::reset() {
	resetPresentationRequest();
	_presentedTime = 0;
};

static void glDebugCallback(GLenum source, GLenum type, GLuint id, GLenum severity, GLsizei length, const GLchar* message, const void* context) {
	fprintf(stderr, "GL CALLBACK: %s type = 0x%x, severity = 0x%x, message = %s\n", (type == GL_DEBUG_TYPE_ERROR ? "** GL ERROR **" : ""), type, severity, message);
};

// MTLTextureInternal is a private class of Darling's Metal. Naming it in code makes
// QuartzCore import its class symbol, and a Metal served from elsewhere (the macOS
// dyld shared cache) does not export it, so QuartzCore would fail to bind at load.
// Look it up when a drawable is made instead.
static Class darlingTextureClass(void) {
	static Class textureClass = Nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		textureClass = objc_getClass("MTLTextureInternal");
	});
	return textureClass;
}

@interface CAMetalDrawableInternal (PresentationDrawable)
- (std::shared_ptr<CAMetalDrawableBase>)presentationDrawable;
@end

@implementation CAMetalDrawableInternal

@synthesize drawableID = _drawableID;
@synthesize texture = _texture;

#if 0
+ (void)initialize
{
	glEnable(GL_DEBUG_OUTPUT);
	glEnable(GL_DEBUG_OUTPUT_SYNCHRONOUS);
	glDebugMessageCallback(glDebugCallback, NULL);
}
#endif

- (instancetype)initWithLayer: (CAMetalLayer*)layer
                     drawable: (std::shared_ptr<CAMetalDrawableBase>)drawable
{
	self = [super init];
	if (self != nil) {
		_layer = [layer retain];
		_drawableID = drawable->drawableID();
		_presentedHandlers = [NSMutableArray new];
		_drawable = drawable;

		Class textureClass = darlingTextureClass();
		if (textureClass == Nil || ![textureClass instancesRespondToSelector: @selector(initWithTexture:device:resourceOptions:)]) {
			// QuartzCore is paired with a Metal that is not Darling's. -dealloc recycles the drawable.
			[self release];
			[NSException raise: NSInternalInconsistencyException format: @"CAMetalDrawable needs Darling's Metal, which provides MTLTextureInternal"];
		}

		_texture = [(MTLTextureInternal*)[textureClass alloc] initWithTexture: drawable->indiumTexture() device: layer.device resourceOptions: MTLResourceStorageModeShared];

		_drawable->reset();

		_drawable->setWantsToPresentCallback([weakSelf = ObjcppWeakWrapper(self)]() {
			@autoreleasepool {
				CAMetalDrawableInternal* me = weakSelf.get();

				if (!me) {
					return;
				}

				// ensure we stick around to see final presentation so we can notify _presentedHandlers
				// even if the user drops all their references to the drawable object
				//
				// once the wantsToPresentCallback is invoked (the one we're in right now),
				// it's guaranteed that the didPresentCallback will invoked (either for presentation
				// or for dropping), so we can be sure we're not leaking ourselves here.
				[me retain];
				me->_drawable->setDidPresentCallback([=]() {
					@autoreleasepool {
						// autorelease ourselves
						[me autorelease];

						NSArray* handlers;
						std::shared_ptr<CAMetalDrawableBase> drawable;
						@synchronized(me) {
							drawable = std::move(me->_drawable);
							me->_presentedTime = drawable->presentedTime();
							me->_presentationFinished = YES;
							handlers = [[me->_presentedHandlers copy] autorelease];
							[me->_presentedHandlers removeAllObjects];
						}
						// A handler may ask for the next drawable from this same pool.
						drawable->release();
						@try {
							for (MTLDrawablePresentedHandler handler in handlers) {
								handler(me);
							}
						} @finally {
							@synchronized(me) {
								[me->_texture autorelease];
								me->_texture = nil;
							}
						}
					}
				});
			}
		});
	}
	return self;
}

- (void)dealloc
{
	// explicitly release the drawable, in case it hasn't been released already.
	// this occurs when the drawable is requested (via nextDrawable from CAMetalLayer) but never presented.
	if (_drawable) {
		_drawable->release();
	}

	[_texture release];
	[_presentedHandlers release];
	[_layer release];

	[super dealloc];
}

- (CAMetalLayer*)layer
{
	return _layer;
}

- (CFTimeInterval)presentedTime
{
	@synchronized(self) {
		return _presentedTime;
	}
}

- (void)present
{
	if (auto drawable = self.drawable) {
		drawable->present();
	}
}

- (void)presentAfterMinimumDuration: (CFTimeInterval)duration
{
	if (auto drawable = [self presentationDrawable]) {
		drawable->requestPresentation(CAMetalPresentationScheduler::Timing::AfterMinimumDuration, duration, true);
	}
}

- (void)presentAtTime: (CFTimeInterval)presentationTime
{
	if (auto drawable = [self presentationDrawable]) {
		drawable->requestPresentation(CAMetalPresentationScheduler::Timing::AtTime, presentationTime, true);
	}
}

- (std::shared_ptr<Indium::Drawable>)_darlingPresentationWithTiming: (MTLDrawablePresentationTiming)timing
                                                             value: (CFTimeInterval)value
{
	auto drawable = [self presentationDrawable];
	if (!drawable) {
		return nullptr;
	}
	using Timing = CAMetalPresentationScheduler::Timing;
	Timing request = Timing::Immediate;
	switch (timing) {
		case MTLDrawablePresentationTiming::Immediate: break;
		case MTLDrawablePresentationTiming::AtTime: request = Timing::AtTime; break;
		case MTLDrawablePresentationTiming::AfterMinimumDuration: request = Timing::AfterMinimumDuration; break;
	}
	const uint64_t token = drawable->requestPresentation(request, value, false);
	return token ? std::make_shared<CAMetalCommandPresentation>(drawable->presentationLayer(), token) : nullptr;
}

- (std::shared_ptr<Indium::Drawable>)_darlingPresentationWithTime: (CFTimeInterval)time
                                                 minimumDuration: (CFTimeInterval)duration
{
	const auto timing = time != 0 ? MTLDrawablePresentationTiming::AtTime :
		duration != 0 ? MTLDrawablePresentationTiming::AfterMinimumDuration : MTLDrawablePresentationTiming::Immediate;
	return [self _darlingPresentationWithTiming: timing value: time != 0 ? time : duration];
}

- (void)addPresentedHandler: (MTLDrawablePresentedHandler)block
{
	@synchronized(self) {
		if (!_presentationFinished) {
			[_presentedHandlers addObject: [[block copy] autorelease]];
		}
	}
}

- (std::shared_ptr<CAMetalDrawableBase>)presentationDrawable
{
	@synchronized(self) {
		return _drawable;
	}
}

- (std::shared_ptr<Indium::Drawable>)drawable
{
	return [self presentationDrawable];
}

@end

#else

@implementation CAMetalDrawableInternal

@dynamic texture;
@dynamic layer;
@dynamic drawableID;
@dynamic presentedTime;

MTL_UNSUPPORTED_CLASS

@end

#endif
