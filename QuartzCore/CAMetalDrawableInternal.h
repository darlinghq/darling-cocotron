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

#import <QuartzCore/CAMetalDrawable.h>
#import <Metal/MTLDrawableInternal.h>
#import <Metal/MTLTextureInternal.h>
#import <OpenGL/gl.h>
#import <OpenGL/OpenGL.h>

#if DARLING_METAL_ENABLED

#include <indium/indium.private.hpp>
#include <indium/dmabuf-export.private.hpp>
#include <indium-kit/layer.hpp>
#include "CAMetalZeroCopy.h"

#import <objc/runtime.h>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <utility>

#include "CAMetalPresentationScheduler.h"

@class CAMetalLayerInternal;

// Whether the current GL context can import Vulkan semaphores (GL_EXT_semaphore_fd).
// Without it, the compositor waits on the CPU for a drawable's rendering to finish.
bool CAMetalDrawableGLImportsSemaphores();

// Whether the current GL context runs on the same GPU as the Metal device.
bool CAMetalDrawableGLMatchesDevice(const std::shared_ptr<Indium::PrivateDevice>& device);

// Logs once if the current GL context runs on another GPU than the Metal device.
void CAMetalDrawableWarnIfDisplayedOnAnotherDevice(const std::shared_ptr<Indium::PrivateDevice>& device);

class CAMetalDrawableTexture: public Indium::PrivateTexture {
	CGSize _size;
	VkImage _image = VK_NULL_HANDLE;
	VkDeviceMemory _memory = VK_NULL_HANDLE;
	VkImageView _imageView = VK_NULL_HANDLE;
	GLuint _textureID = 0;
	// the context that was current when the images were made, which the GL objects belong to (retained)
	CGLContextObj _glContext = nullptr;
	GLuint _memoryObject = 0;
	Indium::PixelFormat _pixelFormat;
	VkImage _internalImage = VK_NULL_HANDLE;
	VkDeviceMemory _internalMemory = VK_NULL_HANDLE;
	bool _framebufferOnly = false;
	bool _exportsSemaphore = true;
	// the values are linear light (the colorspace of the layer says so), which the 8-bit internal image encodes
	bool _linearLight = false;
	// OpenGL runs on another GPU than the Metal device, so the image cannot be shared: the internal image is copied
	// into a host-visible buffer, whose pixels are uploaded to the GL texture when the drawable is composited
	bool _usesCPUUpload = false;
	// The internal image is a DMA-BUF that GL imports as an EGLImage, with explicit sync files both ways (CAMetalZeroCopy.h)
	bool _usesDMABuf = false;
	const CAMetalZeroCopyEGL* _egl = nullptr;
	std::unique_ptr<Indium::DMABufImage> _dmabuf;
	CAMetalZeroCopyGLImage _glImage;
	// the CPU upload's host-visible copy of the internal image, tightly packed RGBA8 rows
	VkBuffer _readbackBuffer = VK_NULL_HANDLE;
	VkDeviceMemory _readbackMemory = VK_NULL_HANDLE;
	void* _mappedReadback = nullptr;

	void destroyVulkanObjects();
	void destroyGLObjects();
	void createReadbackBuffer();
	void build();
	void buildOrUpload();

public:
	CAMetalDrawableTexture(CGSize size, Indium::PixelFormat pixelFormat, bool linearLight, bool framebufferOnly, bool exportsSemaphore, std::shared_ptr<Indium::PrivateDevice> privateDevice);
	virtual ~CAMetalDrawableTexture();

	GLuint glTexture() const;
	bool usesCPUUpload() const;
	bool usesDMABuf() const;
	const CAMetalZeroCopyEGL* egl() const { return _egl; }
	// Uploads the mapped image to `texture`, one of the drawable's size. Does nothing unless the drawable uses the CPU upload.
	void uploadToGL(GLuint texture);

	// Blocks until all GPU work submitted so far that uses this texture has completed.
	// Returns false if the wait failed or took longer than the timeout (nanoseconds).
	bool waitForRendering(uint64_t timeout = UINT64_MAX);

	virtual VkImageView imageView() override;
	virtual VkImage image() override;
	virtual VkImageLayout imageLayout() override;
	virtual Indium::TextureType textureType() const override;
	virtual Indium::PixelFormat pixelFormat() const override;
	virtual size_t width() const override;
	virtual size_t height() const override;
	virtual size_t depth() const override;
	virtual size_t mipmapLevelCount() const override;
	virtual size_t arrayLength() const override;
	virtual size_t sampleCount() const override;
	virtual bool framebufferOnly() const override;
	virtual Indium::TextureUsage usage() const override;
	virtual bool allowGPUOptimizedContents() const override;
	virtual bool shareable() const override;
	virtual Indium::TextureSwizzleChannels swizzle() const override;
	virtual void replaceRegion(Indium::Region region, size_t mipmapLevel, const void* bytes, size_t bytesPerRow) override;
	virtual void replaceRegion(Indium::Region region, size_t mipmapLevel, size_t slice, const void* bytes, size_t bytesPerRow, size_t bytesPerImage) override;
	virtual void getBytes(Indium::Region region, size_t mipmapLevel, void* bytes, size_t bytesPerRow) override;
	virtual void getBytes(Indium::Region region, size_t mipmapLevel, size_t slice, void* bytes, size_t bytesPerRow, size_t bytesPerImage) override;

	virtual void precommit(std::shared_ptr<Indium::PrivateCommandBuffer> cmdbuf) override;
	virtual bool needsExportablePresentationSemaphore() const override;
	virtual Indium::SemaphoreExportKind presentationSemaphoreExport() const override;
};

// What -[CAMetalDrawableInternal] needs of the object behind a drawable, whichever way the
// layer presents: through its own images that the compositor copies from (CAMetalDrawableActual),
// or straight to a window through a swapchain (CAMetalSwapchainDrawable).
class CAMetalDrawableBase: public Indium::Drawable, public std::enable_shared_from_this<CAMetalDrawableBase> {
public:

	virtual std::shared_ptr<Indium::Texture> indiumTexture() = 0;
	virtual NSUInteger drawableID() const = 0;
	virtual CFTimeInterval presentedTime() const = 0;
	virtual void presentNow() = 0;
	virtual void drop() = 0;

	explicit CAMetalDrawableBase(CAMetalLayerInternal* layer, uint64_t epoch);
	virtual ~CAMetalDrawableBase();
	void present() override;
	uint64_t requestPresentation(CAMetalPresentationScheduler::Timing timing, CFTimeInterval value, bool ready);
	CAMetalLayerInternal* presentationLayer() { return objc_loadWeak(&_layer); }
	uint64_t presentationEpoch() const { return _presentationEpoch; }
	uint64_t presentationToken() const { return _presentationToken; }
	void setPresentationToken(uint64_t token) { _presentationToken = token; }

	void setWantsToPresentCallback(std::function<void()> callback) { _wantsToPresentCallback = std::move(callback); }
	void setDidPresentCallback(std::function<void()> callback) { _didPresentCallback = std::move(callback); }

	// Marks the drawable as unused again (this has nothing to do with memory management).
	virtual void release() = 0;
	virtual void reset() = 0;

protected:
	void resetPresentationRequest();
	bool finishPresentation(CFTimeInterval time);
	void runDidPresentCallback();
	CAMetalLayerInternal* _layer = nil;

private:
	const uint64_t _presentationEpoch;
	std::atomic<uint64_t> _presentationToken { 0 };
	std::atomic<bool> _presentationRequested { false };
	std::atomic<bool> _presentationFinished { false };
	std::function<void()> _wantsToPresentCallback;
	std::function<void()> _didPresentCallback;
};

class CAMetalDrawableActual: public CAMetalDrawableBase {
private:
	std::shared_ptr<CAMetalDrawableTexture> _texture = nullptr;
	std::shared_ptr<Indium::BinarySemaphore> _semaphore = nullptr;
	GLuint _glSemaphore = 0;
	NSUInteger _drawableID = NSUIntegerMax;
	CFTimeInterval _presentedTime = 0;
	std::atomic<bool> _keepsSlot { false };
	CGLContextObj _glContext = nullptr;
	bool _glImportsSemaphores = false;

	bool waitForRenderingOnCPU();
	void synchronizeDMABuf();

public:
	CAMetalDrawableActual(CAMetalLayerInternal* layer, CGSize size, NSUInteger drawableID, Indium::PixelFormat pixelFormat, bool linearLight, std::shared_ptr<Indium::Device> device, CGLContextObj _glContext, bool glImportsSemaphores);
	virtual ~CAMetalDrawableActual();

	virtual void presentNow() override;
	virtual void drop() override;

	std::shared_ptr<CAMetalDrawableTexture> texture();
	virtual std::shared_ptr<Indium::Texture> indiumTexture() override;
	virtual NSUInteger drawableID() const override;
	virtual CFTimeInterval presentedTime() const override;


	void synchronizeRender();
	// After the compositor's GL commands that read the drawable were issued (see the definition).
	void handBack();

	void didPresent();
	void didDrop();
	// Between the two, the drawable is not recycled when it is released: the layer still needs its image.
	void keepSlot();
	void giveBackSlot();
	// this has nothing to do with memory management; this indicates that the drawable is no longer in use and can be recycled
	virtual void release() override;
	virtual void reset() override;
};

// A drawable of a layer that presents to its window through a Vulkan swapchain: the image
// belongs to the swapchain and presenting hands it to the presentation engine.
class CAMetalSwapchainDrawable: public CAMetalDrawableBase {
private:
	std::shared_ptr<IndiumKit::Drawable> _drawable;
	NSUInteger _drawableID;
	std::atomic<CFTimeInterval> _presentedTime { 0 };
	std::atomic<bool> _released { false };

public:
	CAMetalSwapchainDrawable(CAMetalLayerInternal* layer, uint64_t epoch, std::shared_ptr<IndiumKit::Drawable> drawable, NSUInteger drawableID);
	virtual ~CAMetalSwapchainDrawable();

	virtual void presentNow() override;
	virtual void drop() override;

	virtual std::shared_ptr<Indium::Texture> indiumTexture() override;
	virtual NSUInteger drawableID() const override;
	virtual CFTimeInterval presentedTime() const override;


	virtual void release() override;
	virtual void reset() override;
};
#endif

@interface CAMetalDrawableInternal : NSObject <CAMetalDrawable, MTLDrawableInternal>

#if DARLING_METAL_ENABLED
{
	NSUInteger _drawableID;
	CFTimeInterval _presentedTime;
	BOOL _presentationFinished;
	std::shared_ptr<CAMetalDrawableBase> _drawable;
	MTLTextureInternal* _texture;
	CAMetalLayer* _layer;
	NSMutableArray<MTLDrawablePresentedHandler>* _presentedHandlers;
}

- (instancetype)initWithLayer: (CAMetalLayer*)layer
                     drawable: (std::shared_ptr<CAMetalDrawableBase>)drawable;
#endif

@end
