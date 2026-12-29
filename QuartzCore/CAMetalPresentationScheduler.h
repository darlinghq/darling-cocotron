// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <cstddef>
#include <cstdint>
#include <limits>
#include <vector>

class CAMetalPresentationScheduler {
public:
	enum class Timing {
		Immediate,
		AtTime,
		AfterMinimumDuration,
	};

	struct Request {
		uint64_t token;
		Timing timing;
		double value;
		bool ready = true;
		bool deferred = false;
		bool usesTimer = false;
	};

	void enqueue(Request request);
	bool isSynchronous(uint64_t token) const;
	uint64_t takeImmediate(uint64_t token);
	uint64_t takeUnblockedImmediate();
	double deadline(double now) const;
	uint64_t takeDue(double now);
	void makeReady(uint64_t token);
	bool cancel(uint64_t token);
	void submitted(uint64_t token);
	void presented(uint64_t token, double time);
	std::vector<uint64_t> cancelPending();
	std::size_t pendingCount() const { return _pending.size(); }

	static constexpr double noDeadline() { return std::numeric_limits<double>::infinity(); }

private:
	uint64_t takeFront();

	std::vector<Request> _pending;
	std::vector<uint64_t> _inFlight;
	// Serialize handoff to the backend without serializing display feedback.
	uint64_t _submitting = 0;
	bool _submittingTimed = false;
	uint64_t _lastShownToken = 0;
	double _lastShownTime = 0;
};
