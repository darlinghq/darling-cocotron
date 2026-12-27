/* CoreGraphics macOS backend: what a present sends, how its statuses are told apart, and the bounded retry.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

// Plain C. plans/gui-backend-contract.md section 7.

#ifndef CGSMACOSPRESENT_H
#define CGSMACOSPRESENT_H

#include <stdint.h>

#include "CGSMacOSGeom.h"

// The pixels a window last gave the host, or is about to.
typedef struct cgs_backing {
    const void *bytes;
    void *owner;
    uint32_t w, h, row_bytes, scale_pct;
    int presented; // the host has this backing's pixels
} cgs_backing;

typedef enum {
    CGS_PRECHECK_OK,
    CGS_PRECHECK_NO_BYTES,
    CGS_PRECHECK_NO_OWNER,
    CGS_PRECHECK_ROW_BYTES, // not a multiple of 4, or below 4 * width
    CGS_PRECHECK_SIZE,      // empty, or above the window's maximum
    CGS_PRECHECK_TOO_BIG,   // row_bytes * height above UINT32_MAX
    CGS_PRECHECK_SCALE
} cgs_precheck_result;

cgs_precheck_result cgs_present_precheck(const cgs_backing *now, uint32_t max_w, uint32_t max_h);

typedef struct cgs_present_plan {
    int call; // 0: nothing changed, make no call and answer YES
    uint32_t n_rects;
    dh_rect rect; // the rectangle when n_rects is 1
} cgs_present_plan;

// Full frame when the backing is new or replaced (pointer, size, stride, scale or owner differ), or the damage has no
// meaning; otherwise the damage as one rectangle, or no call when it is empty.
void cgs_present_plan_make(const cgs_backing *last, const cgs_backing *now, cgs_damage_kind kind, dh_rect damage,
                           cgs_present_plan *plan);
// The list form: 0 rectangles is a full frame, more than DH_MAX_RECTS is checked before the call and is a full frame.
void cgs_present_plan_list(const dh_rect *rects, uint32_t count, cgs_present_plan *plan);

typedef enum {
    CGS_STATUS_OK,
    CGS_STATUS_TIMEOUT,  // the provider held the region lock: retry later
    CGS_STATUS_LIMIT,    // present again as a full frame
    CGS_STATUS_HANDLE,   // the window is gone
    CGS_STATUS_LOST,     // the connection is gone: DH_E_DISCONNECTED, DH_E_PROVIDER_GONE
    CGS_STATUS_BUG,      // DH_E_INVAL, DH_E_FAULT, DH_E_TOO_BIG: the backend is wrong; log once
    CGS_STATUS_OTHER
} cgs_status_class;

cgs_status_class cgs_status_classify(int32_t status);

// One retry timer per window, five retries after 50, 100, 200, 400 and 800 ms.
#define CGS_RETRY_COUNT 5
#define CGS_RETRY_NONE 0       // a timer is armed already, or this is not a timeout
#define CGS_RETRY_EXHAUSTED (-1) // the fifth retry failed: log, ping, and wait for the next flush

typedef struct cgs_retry {
    int armed;
    int done; // retries made in this series
} cgs_retry;

// A present timed out: the delay in milliseconds to arm the timer with, CGS_RETRY_NONE or CGS_RETRY_EXHAUSTED.
int cgs_retry_failed(cgs_retry *retry);
void cgs_retry_fired(cgs_retry *retry);
// A present worked. Returns 1 when a timer is armed and has to be cancelled.
int cgs_retry_succeeded(cgs_retry *retry);
void cgs_retry_cancel(cgs_retry *retry);

#endif
