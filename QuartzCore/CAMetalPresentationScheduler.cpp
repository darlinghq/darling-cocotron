// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: GPL-3.0-or-later

#include "CAMetalPresentationScheduler.h"

#include <algorithm>
#include <cmath>

void CAMetalPresentationScheduler::enqueue(Request request)
{
	if (!std::isfinite(request.value)) {
		request.value = 0;
	}
	request.usesTimer = request.timing != Timing::Immediate || _submittingTimed ||
		(!_pending.empty() && _pending.back().usesTimer);
	request.deferred = request.usesTimer ||
		(!_pending.empty() && (_pending.back().deferred || !_pending.back().ready));
	_pending.push_back(request);
}

bool CAMetalPresentationScheduler::isSynchronous(uint64_t token) const
{
	auto found = std::find_if(_pending.begin(), _pending.end(), [token](const Request& request) {
		return request.token == token;
	});
	return found != _pending.end() && found->ready && !found->deferred;
}

uint64_t CAMetalPresentationScheduler::takeImmediate(uint64_t token)
{
	if (_submitting || _pending.empty() || _pending.front().token != token ||
	    !_pending.front().ready || _pending.front().deferred) {
		return 0;
	}
	return takeFront();
}

uint64_t CAMetalPresentationScheduler::takeUnblockedImmediate()
{
	if (_submitting || _pending.empty() || !_pending.front().ready ||
	    !_pending.front().deferred || _pending.front().usesTimer) {
		return 0;
	}
	return takeFront();
}

double CAMetalPresentationScheduler::deadline(double now) const
{
	if (_submitting || _pending.empty() || !_pending.front().ready || !_pending.front().usesTimer) {
		return noDeadline();
	}

	const Request& request = _pending.front();
	switch (request.timing) {
		case Timing::Immediate:
			return now;
		case Timing::AtTime:
			return std::max(now, request.value);
		case Timing::AfterMinimumDuration:
			if (std::any_of(_inFlight.begin(), _inFlight.end(), [this](uint64_t token) { return token > _lastShownToken; })) {
				return noDeadline();
			}
			// The requested duration is the display time of the previous drawable.
			return _lastShownToken ? std::max(now, _lastShownTime + request.value) : now;
	}
	return noDeadline();
}

uint64_t CAMetalPresentationScheduler::takeDue(double now)
{
	return deadline(now) <= now ? takeFront() : 0;
}

uint64_t CAMetalPresentationScheduler::takeFront()
{
	_submitting = _pending.front().token;
	_submittingTimed = _pending.front().usesTimer;
	_inFlight.push_back(_submitting);
	_pending.erase(_pending.begin());
	return _submitting;
}

void CAMetalPresentationScheduler::makeReady(uint64_t token)
{
	for (auto& request : _pending) {
		if (request.token == token) {
			request.ready = true;
			return;
		}
	}
}

bool CAMetalPresentationScheduler::cancel(uint64_t token)
{
	auto found = std::find_if(_pending.begin(), _pending.end(), [token](const Request& request) {
		return request.token == token;
	});
	if (found == _pending.end()) {
		return false;
	}
	_pending.erase(found);
	return true;
}

void CAMetalPresentationScheduler::submitted(uint64_t token)
{
	if (_submitting == token) {
		_submitting = 0;
		_submittingTimed = false;
	}
}

void CAMetalPresentationScheduler::presented(uint64_t token, double time)
{
	auto found = std::find(_inFlight.begin(), _inFlight.end(), token);
	if (found == _inFlight.end()) {
		return;
	}
	_inFlight.erase(found);
	if (token > _lastShownToken && time > 0 && std::isfinite(time)) {
		_lastShownToken = token;
		_lastShownTime = time;
	}
}

std::vector<uint64_t> CAMetalPresentationScheduler::cancelPending()
{
	std::vector<uint64_t> tokens;
	tokens.reserve(_pending.size());
	for (const Request& request : _pending) {
		tokens.push_back(request.token);
	}
	_pending.clear();
	_inFlight.clear();
	_lastShownToken = 0;
	_lastShownTime = 0;
	return tokens;
}
