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
#include <mutex>

namespace DynamicVK = Indium::DynamicVK;

const VkImageUsageFlags CAMetalZeroCopyImageUsage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;

//
// state
//

namespace {
	std::atomic<bool> failed { false };
	std::mutex stateMutex;
	char failureReason[192];
	std::atomic<bool> eglProbed { false };
	std::atomic<int> selfTestState { 0 }; // 0 not run, 1 passed, 2 failed
	std::atomic<uint64_t> imageCount { 0 };
	std::atomic<uint64_t> imagesDestroyed { 0 };
	std::atomic<uint64_t> frames[2];
	std::atomic<uint64_t> lastModifier { 0 };
	std::atomic<uint32_t> lastFourcc { 0 };

	// 1, true, yes and on are on; unset, empty, 0, false, no and off are off; anything else is off, with one warning
	bool envIsSet(const char* name) {
		const char* value = getenv(name);
		if (!value || !*value) {
			return false;
		}
		static const char* const on[] = { "1", "true", "yes", "on" };
		static const char* const off[] = { "0", "false", "no", "off" };
		for (const char* word: on) {
			if (!strcasecmp(value, word)) return true;
		}
		for (const char* word: off) {
			if (!strcasecmp(value, word)) return false;
		}
		NSLog(@"CAMetalLayer: %s=%s is not 1, true, yes, on, 0, false, no or off; taken as off", name, value);
		return false;
	}
}

bool CAMetalZeroCopyEnvFlag(const char* name) {
	return envIsSet(name);
}

int CAMetalZeroCopySelfTestState() {
	return selfTestState.load();
}

void CAMetalZeroCopySetSelfTestState(int state) {
	selfTestState.store(state);
}

bool CAMetalZeroCopyRequested() {
	static const bool requested = envIsSet("DARLING_METAL_ZERO_COPY");
	return requested;
}

bool CAMetalZeroCopyFailed() {
	return failed.load();
}

bool CAMetalZeroCopyUsable() {
	return CAMetalZeroCopyRequested() && !failed.load();
}

void CAMetalZeroCopyFail(const std::string& reason) {
	bool first;
	{
		std::lock_guard<std::mutex> lock(stateMutex);
		first = !failed.exchange(true);
		if (first) {
			snprintf(failureReason, sizeof(failureReason), "%s", reason.c_str());
		}
	}
	if (first) {
		NSLog(@"CAMetalLayer: zero-copy DMA-BUF path disabled for this process: %s; using the CPU path", reason.c_str());
	}
}

CAMetalZeroCopyFailPoint CAMetalZeroCopyInjectedFailure() {
	// looked up only when the path was asked for
	static const CAMetalZeroCopyFailPoint point = !CAMetalZeroCopyRequested() ? CAMetalZeroCopyFailPoint::None : []() {
		const char* value = getenv("DARLING_METAL_ZERO_COPY_TEST_FAIL");
		if (!value || !*value) return CAMetalZeroCopyFailPoint::None;
		if (!strcmp(value, "alloc")) return CAMetalZeroCopyFailPoint::Alloc;
		if (!strcmp(value, "import")) return CAMetalZeroCopyFailPoint::Import;
		if (!strcmp(value, "selftest")) return CAMetalZeroCopyFailPoint::SelfTest;
		if (!strcmp(value, "sync")) return CAMetalZeroCopyFailPoint::Sync;
		if (!strcmp(value, "copy")) return CAMetalZeroCopyFailPoint::Copy;
		if (!strcmp(value, "framecopy")) return CAMetalZeroCopyFailPoint::FrameCopy;
		NSLog(@"CAMetalLayer: DARLING_METAL_ZERO_COPY_TEST_FAIL=%s is not alloc, import, selftest, copy, framecopy or sync; ignored", value);
		return CAMetalZeroCopyFailPoint::None;
	}();
	return point;
}

bool CAMetalZeroCopyVerifyEnabled() {
	static const bool enabled = envIsSet("DARLING_METAL_ZERO_COPY_TEST_VERIFY");
	return enabled;
}

bool CAMetalZeroCopyTestSkipWait() {
	static const bool skip = CAMetalZeroCopyRequested() && envIsSet("DARLING_METAL_ZERO_COPY_TEST_SKIP_WAIT");
	return skip;
}

void CAMetalZeroCopyCountFrame(bool zeroCopy) {
	frames[zeroCopy ? 0 : 1].fetch_add(1);
}

void CAMetalZeroCopyGetStatus(CAMetalZeroCopyStatus* status) {
	memset(status, 0, sizeof(*status));
	status->requested = CAMetalZeroCopyRequested();
	status->failed = failed.load();
	status->eglProbed = eglProbed.load();
	status->selfTestRan = selfTestState.load() != 0;
	status->selfTestPassed = selfTestState.load() == 1;
	status->images = imageCount.load();
	status->imagesDestroyed = imagesDestroyed.load();
	status->glDeletesDeferred = CAMetalZeroCopyDeferredCount();
	status->active = status->requested && !status->failed && status->images > 0;
	status->framesZeroCopy = frames[0].load();
	status->framesOther = frames[1].load();
	status->modifier = lastModifier.load();
	status->fourcc = lastFourcc.load();
	std::lock_guard<std::mutex> lock(stateMutex);
	snprintf(status->reason, sizeof(status->reason), "%s", failureReason);
}

void CAMetalZeroCopyNoteProbe() {
	eglProbed.store(true);
}

void CAMetalZeroCopyNoteImageDestroyed() {
	imagesDestroyed.fetch_add(1);
}

void CAMetalZeroCopyNoteImage(uint64_t modifier, uint32_t fourcc) {
	imageCount.fetch_add(1);
	lastModifier.store(modifier);
	lastFourcc.store(fourcc);
}

#else

#include <string.h>

void CAMetalZeroCopyGetStatus(CAMetalZeroCopyStatus* status) {
	memset(status, 0, sizeof(*status));
}

#endif
