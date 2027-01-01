// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: GPL-3.0-or-later

#include "../QuartzCore/CAMetalPresentationScheduler.h"

#include <cstdio>
#include <vector>

static unsigned failures;

static void check(bool condition, const char* message)
{
	std::printf("%s %s\n", condition ? "PASS" : "FAIL", message);
	failures += !condition;
}

int main()
{
	using Queue = CAMetalPresentationScheduler;

	{
		Queue queue;
		queue.enqueue({ 1, Queue::Timing::AtTime, 9.0 });
		check(queue.deadline(10.0) == 10.0 && queue.takeDue(10.0) == 1, "a past target is due now");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Queue::Timing::AtTime, 12.0 });
		check(queue.deadline(10.0) == 12.0 && queue.takeDue(11.0) == 0 && queue.takeDue(12.0) == 1,
		      "a future target is never released early");
	}
	using Timing = Queue::Timing;
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AfterMinimumDuration, 2.5 });
		check(queue.takeDue(4.0) == 1, "no predecessor means a duration request is due now");
		queue.submitted(1);
		queue.enqueue({ 2, Timing::Immediate, 0.0 });
		check(queue.takeImmediate(2) == 2, "a duration request does not hold back the following immediate frame");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AtTime, 3.0 });
		queue.enqueue({ 2, Timing::AfterMinimumDuration, 2.0 });
		queue.enqueue({ 3, Timing::AtTime, 4.0 });
		check(queue.takeDue(3.0) == 1, "mixed timings keep their first call");
		queue.submitted(1);
		check(queue.takeDue(20.0) == 0, "a duration request waits for the predecessor to appear");
		queue.presented(1, 3.25);
		check(queue.deadline(3.25) == 5.25 && queue.takeDue(5.24) == 0 && queue.takeDue(5.25) == 2,
		      "the duration applies to the predecessor's display time");
		queue.submitted(2);
		queue.presented(2, 5.5);
		check(queue.takeDue(5.5) == 3, "the next absolute target inherits no duration");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AtTime, 1 });
		check(queue.takeDue(1) == 1, "the first drawable is handed off");
		queue.submitted(1);
		queue.presented(1, 1);
		queue.enqueue({ 2, Timing::AtTime, 2 });
		check(queue.takeDue(2) == 2, "the second drawable is handed off");
		queue.submitted(2);
		queue.presented(2, 0);
		queue.enqueue({ 3, Timing::AfterMinimumDuration, 4 });
		check(queue.deadline(2) == 5 && queue.takeDue(4.99) == 0 && queue.takeDue(5) == 3,
		      "a dropped predecessor leaves the last displayed drawable's time in effect");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::Immediate, 0 });
		check(queue.takeImmediate(1) == 1 && queue.deadline(3) == Queue::noDeadline(),
		      "the first immediate present is taken on the calling thread");
		queue.enqueue({ 2, Timing::Immediate, 0 });
		check(queue.isSynchronous(2) && queue.takeImmediate(2) == 0, "backend handoffs cannot overtake each other");
		queue.submitted(1);
		check(queue.takeImmediate(2) == 2 && queue.deadline(3) == Queue::noDeadline(),
		      "two immediate frames are in flight with no timer");
		queue.submitted(2);
		queue.enqueue({ 3, Timing::AfterMinimumDuration, 4 });
		check(queue.takeDue(10) == 0, "a timed request follows two frames in flight");
		queue.presented(2, 0);
		check(queue.takeDue(10) == 0, "out-of-order feedback for a drop does not skip the earlier frame");
		queue.presented(1, 8);
		check(queue.takeDue(11.9) == 0 && queue.takeDue(12) == 3,
		      "the older in-flight drawable counts if the newer one was dropped");
	}
	{
		Queue queue;
		for (uint64_t token = 1; token <= 2; ++token) {
			queue.enqueue({ token, Timing::Immediate, 0 });
			check(queue.takeImmediate(token) == token, "immediate frame is handed off");
			queue.submitted(token);
		}
		queue.presented(2, 6);
		queue.enqueue({ 3, Timing::AfterMinimumDuration, 2 });
		check(queue.deadline(7) == 8, "feedback from the later shown frame is enough");
		queue.presented(1, 7);
		check(queue.takeDue(8) == 3, "late feedback does not replace the newer predecessor");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AtTime, 5 });
		queue.enqueue({ 2, Timing::Immediate, 0 });
		check(!queue.isSynchronous(2) && queue.takeImmediate(2) == 0 && queue.takeDue(4) == 0,
		      "an immediate present stays behind a waiting timed present");
		check(queue.takeDue(5) == 1 && queue.takeDue(5) == 0, "the timer cannot overtake the timed handoff");
		queue.submitted(1);
		check(queue.takeDue(5) == 2, "the queued immediate present follows the timed handoff");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AtTime, 2.0, false });
		queue.enqueue({ 2, Timing::Immediate, 0.0, false });
		queue.makeReady(2);
		check(queue.takeDue(3.0) == 0, "a later command buffer cannot overtake the first reservation");
		queue.makeReady(1);
		check(queue.takeDue(3.0) == 1, "the first reservation becomes due when submitted");
		queue.submitted(1);
		queue.presented(1, 3.25);
		check(queue.takeDue(3.25) == 2, "the next submitted reservation follows");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::Immediate, 0, false });
		queue.enqueue({ 2, Timing::Immediate, 0 });
		check(!queue.isSynchronous(2) && queue.takeUnblockedImmediate() == 0,
		      "an unready immediate reservation blocks the next immediate");
		queue.makeReady(1);
		check(queue.takeImmediate(1) == 1, "an immediate reservation hands off on its submission thread");
		queue.submitted(1);
		check(queue.deadline(3) == Queue::noDeadline() && queue.takeUnblockedImmediate() == 2,
		      "an immediate reservation and its successor need no timer");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AtTime, 100.0, false });
		queue.enqueue({ 2, Timing::AfterMinimumDuration, 10.0 });
		queue.enqueue({ 3, Timing::Immediate, 0.0 });
		queue.enqueue({ 4, Timing::Immediate, 0.0 });
		check(queue.cancel(2) && queue.cancel(4) && !queue.cancel(4) && queue.takeDue(1.0) == 0,
		      "cancel middle and tail without unblocking the first reservation");
		check(queue.cancel(1) && queue.takeDue(1.0) == 3 && !queue.cancel(3),
		      "cancel head unblocks the next request and a handed-off request cannot be canceled");
	}
	{
		Queue queue;
		queue.enqueue({ 1, Timing::AtTime, 1 });
		check(queue.takeDue(1) == 1, "display history is established");
		queue.submitted(1);
		queue.presented(1, 1);
		queue.enqueue({ 2, Timing::AtTime, 2 });
		check(queue.takeDue(2) == 2, "a second old-generation frame is handed off");
		queue.enqueue({ 3, Timing::AtTime, 100 });
		queue.enqueue({ 4, Timing::Immediate, 0 });
		check(queue.cancelPending() == std::vector<uint64_t>({ 3, 4 }) && queue.pendingCount() == 0,
		      "cancelPending returns every waiting frame in call order");
		queue.enqueue({ 5, Timing::AfterMinimumDuration, 200 });
		check(queue.takeDue(3) == 0, "reset does not overtake a backend handoff");
		queue.submitted(2);
		queue.presented(2, 2.5);
		check(queue.takeDue(3) == 5, "reset clears both display history and late feedback");
	}
	{
		Queue queue;
		bool ordered = true;
		for (uint64_t i = 1; i <= 1000; ++i) {
			queue.enqueue({ i, Timing::Immediate, 0.0 });
			ordered = ordered && queue.takeImmediate(i) == i;
			queue.submitted(i);
			queue.presented(i, static_cast<double>(i));
		}
		check(ordered && queue.pendingCount() == 0, "one thousand frames preserve call order");
	}

	return failures ? 1 : 0;
}
