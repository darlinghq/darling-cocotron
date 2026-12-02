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

#include <cstring>
#include <mutex>
#include <set>
#include <unistd.h>

namespace DynamicVK = Indium::DynamicVK;

//
// self-test
//

namespace {
	constexpr uint32_t selfTestWidth = 40;
	constexpr uint32_t selfTestHeight = 24;

	// RGBA bytes of pixel (x, y): different in every channel and every pixel, so a wrong channel order, a transposed
	// image, a wrong pitch or a wrongly detiled image shows. The alpha is never opaque, so that an importer that reads
	// the image as having no alpha channel (XBGR8888 for ABGR8888) shows too: it would give 0xff everywhere.
	uint32_t selfTestPixel(uint32_t x, uint32_t y) {
		const uint32_t r = (x * 5 + 1) & 0xff, g = (y * 9 + 2) & 0xff, b = ((x ^ y) * 7 + 3) & 0xff;
		const uint32_t a = 0x80 + (x * 3 + y * 11) % 0x7f;
		return r | (g << 8) | (b << 16) | (a << 24);
	}

	// Submits the upload of `pattern` into `image` and returns the sync file of its completion (-1: already done).
	bool uploadPattern(const std::shared_ptr<Indium::PrivateDevice>& device, VkImage image, const std::vector<uint32_t>& pattern, int& syncFd, std::string& why) {
		auto staging = std::static_pointer_cast<Indium::PrivateBuffer>(device->newBuffer(pattern.data(), pattern.size() * 4, Indium::ResourceOptions::StorageModeShared));
		if (!staging) {
			why = "cannot make the staging buffer";
			return false;
		}
		auto vkDevice = device->device();
		const uint32_t family = *device->graphicsQueueFamilyIndex();

		auto semaphore = device->getWrappedBinarySemaphore(Indium::SemaphoreExportKind::SyncFd);
		VkCommandBuffer commands = VK_NULL_HANDLE;
		VkFence fence = VK_NULL_HANDLE;
		bool ok = false;
		{
			std::lock_guard<std::mutex> poolLock(device->oneshotCommandPoolMutex());
			VkCommandBufferAllocateInfo allocate {};
			allocate.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
			allocate.commandPool = device->oneshotCommandPool();
			allocate.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
			allocate.commandBufferCount = 1;
			if (DynamicVK::vkAllocateCommandBuffers(vkDevice, &allocate, &commands) != VK_SUCCESS) {
				why = "cannot allocate a command buffer";
				return false;
			}
			VkCommandBufferBeginInfo begin {};
			begin.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
			begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
			DynamicVK::vkBeginCommandBuffer(commands, &begin);

			VkImageMemoryBarrier barrier {};
			barrier.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
			barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
			barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
			barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
			barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
			barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
			barrier.image = image;
			barrier.subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
			DynamicVK::vkCmdPipelineBarrier(commands, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nullptr, 0, nullptr, 1, &barrier);

			VkBufferImageCopy copy {};
			copy.bufferOffset = staging->bufferOffset();
			copy.imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 };
			copy.imageExtent = { selfTestWidth, selfTestHeight, 1 };
			DynamicVK::vkCmdCopyBufferToImage(commands, staging->buffer(), image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &copy);

			barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
			barrier.dstAccessMask = 0;
			barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
			barrier.newLayout = VK_IMAGE_LAYOUT_GENERAL;
			barrier.srcQueueFamilyIndex = family;
			barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_EXTERNAL;
			DynamicVK::vkCmdPipelineBarrier(commands, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, nullptr, 0, nullptr, 1, &barrier);
			DynamicVK::vkEndCommandBuffer(commands);
		}

		VkFenceCreateInfo fenceInfo {};
		fenceInfo.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
		DynamicVK::vkCreateFence(vkDevice, &fenceInfo, nullptr, &fence);
		VkSemaphoreSubmitInfo signalInfo {};
		signalInfo.sType = VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO;
		signalInfo.semaphore = semaphore->semaphore;
		signalInfo.stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
		VkCommandBufferSubmitInfo commandInfo {};
		commandInfo.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO;
		commandInfo.commandBuffer = commands;
		VkSubmitInfo2 submit {};
		submit.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO_2;
		submit.commandBufferInfoCount = 1;
		submit.pCommandBufferInfos = &commandInfo;
		submit.signalSemaphoreInfoCount = 1;
		submit.pSignalSemaphoreInfos = &signalInfo;
		VkResult status;
		{
			std::lock_guard<std::mutex> queueLock(device->graphicsQueueMutex());
			status = DynamicVK::vkQueueSubmit2(device->graphicsQueue(), 1, &submit, fence);
		}
		bool submitted = status == VK_SUCCESS;
		if (!submitted) {
			why = "vkQueueSubmit2 failed";
		} else if (!device->exportSemaphoreSyncFd(semaphore->semaphore, syncFd)) {
			why = "the upload's semaphore cannot be exported as a sync file";
		} else {
			// the staging buffer and the command buffer go once the GPU is done, which only a wait tells
			ok = DynamicVK::vkWaitForFences(vkDevice, 1, &fence, VK_TRUE, 5ull * 1000 * 1000 * 1000) == VK_SUCCESS;
			if (!ok) {
				why = "the upload did not complete in 5 seconds";
				if (syncFd >= 0) close(syncFd);
				syncFd = -1;
			}
		}
		if (submitted && !ok) {
			// The submission may still be running and uses the staging buffer, the command buffer and the semaphore: wait for
			// the queue before they are freed.
			std::lock_guard<std::mutex> queueLock(device->graphicsQueueMutex());
			DynamicVK::vkQueueWaitIdle(device->graphicsQueue());
		}
		DynamicVK::vkDestroyFence(vkDevice, fence, nullptr);
		std::lock_guard<std::mutex> poolLock(device->oneshotCommandPoolMutex());
		DynamicVK::vkFreeCommandBuffers(vkDevice, device->oneshotCommandPool(), 1, &commands);
		return ok;
	}
}

namespace {
	std::mutex testedMutex;
	std::set<std::pair<VkFormat, uint64_t>> tested;
}

bool CAMetalZeroCopySelfTest(const std::shared_ptr<Indium::PrivateDevice>& device, const CAMetalZeroCopyEGL& egl, VkFormat format, uint64_t modifier, std::string& why) {
	if (CAMetalZeroCopySelfTestState() == 2) {
		why = "the self-test failed before";
		return false;
	}
	if (CAMetalZeroCopyInjectedFailure() == CAMetalZeroCopyFailPoint::SelfTest) {
		CAMetalZeroCopySetSelfTestState(2);
		why = "self-test failure injected";
		return false;
	}
	static const bool skip = CAMetalZeroCopyRequested() && CAMetalZeroCopyTestFlag("CAMetalLayerZeroCopyTestSkipSelfTest");
	if (skip) {
		CAMetalZeroCopySetSelfTestState(1);
		return true;
	}
	// Drawables of every size and format get their modifier from the driver, which may pick differently (compressed or not,
	// by size): each (format, modifier) is tested once.
	std::lock_guard<std::mutex> lock(testedMutex);
	if (tested.count({ format, modifier })) {
		return true;
	}

	const auto fail = [&](std::string reason) {
		CAMetalZeroCopySetSelfTestState(2);
		why = "self-test: " + reason;
		return false;
	};

	Indium::DMABufImage::Descriptor descriptor;
	descriptor.format = format;
	descriptor.width = selfTestWidth;
	descriptor.height = selfTestHeight;
	descriptor.usage = CAMetalZeroCopyImageUsage;
	descriptor.modifiers = { modifier };
	std::string reason;
	auto image = Indium::DMABufImage::create(device, descriptor, &reason);
	if (!image) {
		return fail("cannot allocate an image with modifier " + std::to_string(modifier) + ": " + reason);
	}

	std::vector<uint32_t> pattern(selfTestWidth * selfTestHeight);
	for (uint32_t y = 0; y < selfTestHeight; ++y) {
		for (uint32_t x = 0; x < selfTestWidth; ++x) {
			pattern[y * selfTestWidth + x] = selfTestPixel(x, y);
		}
	}
	int syncFd = -1;
	if (!uploadPattern(device, image->image(), pattern, syncFd, reason)) {
		return fail(reason);
	}

	CAMetalZeroCopyGLImage imported;
	if (!CAMetalZeroCopyImport(egl, image->exported(), imported, reason)) {
		if (syncFd >= 0) close(syncFd);
		return fail("cannot import the image: " + reason);
	}
	// the same wait the frames use
	if (!CAMetalZeroCopyWaitSyncFile(egl, syncFd, reason)) {
		CAMetalZeroCopyDestroy(egl, imported);
		return fail(reason);
	}

	// and the same copy the frames use, into a texture like the layer's, which is what is read back
	CAMetalDrawableGLClearErrors();
	GLuint target = 0;
	glCreateTextures(GL_TEXTURE_2D, 1, &target);
	glTextureStorage2D(target, 1, GL_RGBA8, selfTestWidth, selfTestHeight);
	glCopyImageSubData(imported.texture, GL_TEXTURE_2D, 0, 0, 0, 0, target, GL_TEXTURE_2D, 0, 0, 0, 0, selfTestWidth, selfTestHeight, 1);
	const GLenum copyGLError = glGetError();
	const bool copyFailed = copyGLError != GL_NO_ERROR || CAMetalZeroCopyInjectedFailure() == CAMetalZeroCopyFailPoint::Copy;
	if (!copyFailed) {
		CAMetalDrawableGLClearErrors();
	}
	std::vector<uint32_t> read(pattern.size(), 0);
	if (!copyFailed) {
		glGetTextureImage(target, 0, GL_RGBA, GL_UNSIGNED_BYTE, static_cast<GLsizei>(read.size() * 4), read.data());
	}
	const GLenum error = copyFailed ? GL_NO_ERROR : glGetError();
	glDeleteTextures(1, &target);
	CAMetalZeroCopyDestroy(egl, imported);
	CAMetalDrawableGLClearErrors();
	if (copyFailed) {
		return fail(copyGLError != GL_NO_ERROR ? "the copy of the imported image raised GL error " + std::to_string(copyGLError) : std::string("copy failure injected"));
	}
	if (error != GL_NO_ERROR) {
		return fail("reading the copy raised GL error " + std::to_string(error));
	}
	for (uint32_t y = 0; y < selfTestHeight; ++y) {
		for (uint32_t x = 0; x < selfTestWidth; ++x) {
			if (read[y * selfTestWidth + x] != pattern[y * selfTestWidth + x]) {
				char text[128];
				snprintf(text, sizeof(text), "pixel (%u, %u) reads %08x, expected %08x (modifier %llx)", x, y, read[y * selfTestWidth + x], pattern[y * selfTestWidth + x], (unsigned long long)image->exported().modifier);
				return fail(text);
			}
		}
	}
	tested.insert({ format, modifier });
	CAMetalZeroCopySetSelfTestState(1);
	return true;
}

#else
#endif
