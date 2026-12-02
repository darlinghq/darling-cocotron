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

	// A boolean default: the application's own value wins, otherwise the org.darlinghq.QuartzCore domain decides; off when
	// neither sets it.
	bool defaultsFlag(const char* name) {
		CFStringRef key = CFStringCreateWithCString(kCFAllocatorDefault, name, kCFStringEncodingUTF8);
		Boolean valid = false;
		Boolean flag = CFPreferencesGetAppBooleanValue(key, kCFPreferencesCurrentApplication, &valid);
		if (!valid) {
			flag = CFPreferencesGetAppBooleanValue(key, CFSTR("org.darlinghq.QuartzCore"), &valid);
		}
		CFRelease(key);
		return valid && flag;
	}

	// A string default, looked up the same way; empty when unset or not a string.
	std::string defaultsString(const char* name) {
		CFStringRef key = CFStringCreateWithCString(kCFAllocatorDefault, name, kCFStringEncodingUTF8);
		CFPropertyListRef value = CFPreferencesCopyAppValue(key, kCFPreferencesCurrentApplication);
		if (!value) {
			value = CFPreferencesCopyAppValue(key, CFSTR("org.darlinghq.QuartzCore"));
		}
		CFRelease(key);
		std::string result;
		if (value) {
			char buffer[64];
			if (CFGetTypeID(value) == CFStringGetTypeID() && CFStringGetCString((CFStringRef)value, buffer, sizeof(buffer), kCFStringEncodingUTF8)) {
				result = buffer;
			}
			CFRelease(value);
		}
		return result;
	}
}

bool CAMetalZeroCopyTestFlag(const char* key) {
	return defaultsFlag(key);
}

int CAMetalZeroCopySelfTestState() {
	return selfTestState.load();
}

void CAMetalZeroCopySetSelfTestState(int state) {
	selfTestState.store(state);
}

bool CAMetalZeroCopyRequested() {
	static const bool requested = defaultsFlag("CAMetalLayerZeroCopy");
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
		const std::string value = defaultsString("CAMetalLayerZeroCopyTestFail");
		if (value.empty()) return CAMetalZeroCopyFailPoint::None;
		if (value == "alloc") return CAMetalZeroCopyFailPoint::Alloc;
		if (value == "import") return CAMetalZeroCopyFailPoint::Import;
		if (value == "selftest") return CAMetalZeroCopyFailPoint::SelfTest;
		if (value == "sync") return CAMetalZeroCopyFailPoint::Sync;
		if (value == "copy") return CAMetalZeroCopyFailPoint::Copy;
		if (value == "framecopy") return CAMetalZeroCopyFailPoint::FrameCopy;
		NSLog(@"CAMetalLayer: CAMetalLayerZeroCopyTestFail=%s is not alloc, import, selftest, copy, framecopy or sync; ignored", value.c_str());
		return CAMetalZeroCopyFailPoint::None;
	}();
	return point;
}

bool CAMetalZeroCopyVerifyEnabled() {
	static const bool enabled = defaultsFlag("CAMetalLayerZeroCopyTestVerify");
	return enabled;
}

bool CAMetalZeroCopyTestSkipWait() {
	static const bool skip = CAMetalZeroCopyRequested() && defaultsFlag("CAMetalLayerZeroCopyTestSkipWait");
	return skip;
}

void CAMetalZeroCopyTestFailBetweenProbes() {
	static const bool inject = CAMetalZeroCopyRequested() && defaultsFlag("CAMetalLayerZeroCopyTestFailBetweenProbes");
	static std::atomic<bool> done { false };
	if (inject && !done.exchange(true)) {
		CAMetalZeroCopyFail("failure injected between the two probes of a drawable");
	}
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
