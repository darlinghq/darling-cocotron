// Host test of the limiter for the messages CAMetalLayer repeats on every frame (QuartzCore/CAMetalLogLimiter.h).
// A lost GPU device made every frame log "skipping a frame", at the display rate, for as long as the
// application ran. No display, no window, no Darling.
//
//   cc tests/quartzcore-metal-log-limiter-host.c -o /tmp/metal-log-limiter-host && /tmp/metal-log-limiter-host
//
// Exit status 0 when every check passes, 1 when one fails.
#include <stdio.h>

#include "../QuartzCore/CAMetalLogLimiter.h"

static int failures = 0;

static void expect(bool condition, const char* what) {
	printf("  %-4s %s\n", condition ? "ok" : "FAIL", what);
	if (!condition) {
		++failures;
	}
}

int main(void) {
	CAMetalLogLimiter limiter = {};
	uint64_t heldBack = 99;

	// The first report always goes through, with nothing held back before it.
	expect(CAMetalLogLimiterAllow(&limiter, 100.0, 10.0, &heldBack) && heldBack == 0, "the first report is logged");

	// The ones that follow within the interval are left out, and counted.
	bool anyLogged = false;
	for (int frame = 1; frame <= 120; ++frame) {
		anyLogged |= CAMetalLogLimiterAllow(&limiter, 100.0 + frame * 0.05, 10.0, &heldBack);
	}
	expect(!anyLogged, "120 reports within 6 seconds are not logged");
	expect(!CAMetalLogLimiterAllow(&limiter, 109.999, 10.0, &heldBack), "a report just before the interval is over is not logged");

	// One report per interval goes through, and says how many it stands for.
	expect(CAMetalLogLimiterAllow(&limiter, 110.0, 10.0, &heldBack), "a report an interval after the logged one is logged");
	expect(heldBack == 121, "it reports the 121 that were held back");

	// The interval counts from the report that was logged, not from the one held back.
	expect(!CAMetalLogLimiterAllow(&limiter, 119.0, 10.0, &heldBack), "9 seconds after the last logged report: held back");
	expect(CAMetalLogLimiterAllow(&limiter, 121.0, 10.0, &heldBack) && heldBack == 1, "11 seconds after it: logged, with the 1 held back");

	// A long quiet spell does not carry a count over.
	expect(CAMetalLogLimiterAllow(&limiter, 5000.0, 10.0, &heldBack) && heldBack == 0, "after a long gap: logged, nothing held back");

	// A clock that steps back holds reports back instead of logging each one.
	expect(!CAMetalLogLimiterAllow(&limiter, 4000.0, 10.0, &heldBack), "a clock that stepped back does not log");

	printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
