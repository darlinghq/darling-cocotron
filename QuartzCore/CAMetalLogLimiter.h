// Keeps a message that repeats on every frame from filling the log: the first report goes through,
// then one per interval, with the number of reports held back in between. Included by CAMetalLayer.mm
// and by tests/quartzcore-metal-log-limiter-host.c, which runs it on the host without Darling.

#ifndef CA_METAL_LOG_LIMITER_H
#define CA_METAL_LOG_LIMITER_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
	bool reported;
	double lastReport;
	uint64_t heldBack;
} CAMetalLogLimiter;

// Whether this report is to be logged, at time now (seconds, from a monotonic clock). When it is, *heldBack
// is the number of reports that were left out since the one logged before it.
static inline bool CAMetalLogLimiterAllow(CAMetalLogLimiter* limiter, double now, double interval, uint64_t* heldBack) {
	if (limiter->reported && now - limiter->lastReport < interval) {
		++limiter->heldBack;
		return false;
	}
	*heldBack = limiter->heldBack;
	limiter->heldBack = 0;
	limiter->reported = true;
	limiter->lastReport = now;
	return true;
}

#endif
