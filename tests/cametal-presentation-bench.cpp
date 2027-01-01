// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: GPL-3.0-or-later

#include "../QuartzCore/CAMetalPresentationScheduler.h"

#include <chrono>
#include <cstdio>

int main()
{
	using Clock = std::chrono::steady_clock;
	using Scheduler = CAMetalPresentationScheduler;
	constexpr uint64_t count = 100000;

	for (uint64_t capacity = 1; capacity <= 3; ++capacity) {
		Scheduler scheduler;
		unsigned timerUses = 0;
		uint64_t lastHandedOff = 0;
		auto presentNow = [&](uint64_t token) {
			lastHandedOff = token;
			scheduler.submitted(token);
		};
		auto complete = [&](uint64_t token) {
			scheduler.presented(token, static_cast<double>(token));
		};

		const auto start = Clock::now();
		for (uint64_t frame = 1; frame <= count; ++frame) {
			scheduler.enqueue({ frame, Scheduler::Timing::Immediate, 0 });
			if (scheduler.deadline(frame) != Scheduler::noDeadline()) {
				++timerUses;
			}
			presentNow(scheduler.takeImmediate(frame));
			if (lastHandedOff != frame) {
				return 1;
			}
			if (frame >= capacity) {
				complete(frame - capacity + 1);
			}
		}
		for (uint64_t frame = count - capacity + 2; frame <= count; ++frame) {
			complete(frame);
		}
		const auto elapsed = std::chrono::duration<double, std::nano>(Clock::now() - start);
		std::printf("%llu in flight, %.1f ns/present, timer uses = %u\n",
		            static_cast<unsigned long long>(capacity), elapsed.count() / count, timerUses);
		if (timerUses != 0) {
			return 1;
		}
	}
}
