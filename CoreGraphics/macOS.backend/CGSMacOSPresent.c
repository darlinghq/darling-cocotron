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

#include "CGSMacOSPresent.h"

#include <stddef.h>

cgs_precheck_result cgs_present_precheck(const cgs_backing *now, uint32_t max_w, uint32_t max_h) {
    if (now->bytes == NULL)
        return CGS_PRECHECK_NO_BYTES;
    if (now->owner == NULL)
        return CGS_PRECHECK_NO_OWNER;
    if (now->row_bytes % 4 != 0 || now->row_bytes < 4u * now->w)
        return CGS_PRECHECK_ROW_BYTES;
    if (now->w == 0 || now->h == 0 || now->w > max_w || now->h > max_h)
        return CGS_PRECHECK_SIZE;
    if ((uint64_t) now->row_bytes * now->h > UINT32_MAX)
        return CGS_PRECHECK_TOO_BIG;
    if (!cgs_scale_pct_valid(now->scale_pct))
        return CGS_PRECHECK_SCALE;
    return CGS_PRECHECK_OK;
}

void cgs_present_plan_make(const cgs_backing *last, const cgs_backing *now, cgs_damage_kind kind, dh_rect damage,
                           cgs_present_plan *plan) {
    plan->call = 1;
    plan->n_rects = 0;
    int replaced = !last->presented || last->bytes != now->bytes || last->owner != now->owner || last->w != now->w ||
                   last->h != now->h || last->row_bytes != now->row_bytes || last->scale_pct != now->scale_pct;
    if (replaced || kind == CGS_DAMAGE_FULL)
        return;
    if (kind == CGS_DAMAGE_EMPTY) {
        plan->call = 0;
        return;
    }
    plan->n_rects = 1;
    plan->rect = damage;
}

void cgs_present_plan_list(const dh_rect *rects, uint32_t count, cgs_present_plan *plan) {
    plan->call = 1;
    plan->n_rects = (count == 0 || count > DH_MAX_RECTS || rects == NULL) ? 0 : count;
}

cgs_status_class cgs_status_classify(int32_t status) {
    switch (status) {
    case DH_OK:
        return CGS_STATUS_OK;
    case DH_E_TIMEOUT:
        return CGS_STATUS_TIMEOUT;
    case DH_E_LIMIT:
        return CGS_STATUS_LIMIT;
    case DH_E_HANDLE:
        return CGS_STATUS_HANDLE;
    case DH_E_DISCONNECTED:
    case DH_E_PROVIDER_GONE:
        return CGS_STATUS_LOST;
    case DH_E_INVAL:
    case DH_E_FAULT:
    case DH_E_TOO_BIG:
        return CGS_STATUS_BUG;
    default:
        return CGS_STATUS_OTHER;
    }
}

static const int delays_ms[CGS_RETRY_COUNT] = {50, 100, 200, 400, 800};

int cgs_retry_failed(cgs_retry *retry) {
    if (retry->armed)
        return CGS_RETRY_NONE;
    if (retry->done >= CGS_RETRY_COUNT) {
        retry->done = 0;
        return CGS_RETRY_EXHAUSTED;
    }
    retry->armed = 1;
    return delays_ms[retry->done++];
}

void cgs_retry_fired(cgs_retry *retry) {
    retry->armed = 0;
}

int cgs_retry_succeeded(cgs_retry *retry) {
    int was_armed = retry->armed;
    retry->armed = 0;
    retry->done = 0;
    return was_armed;
}

void cgs_retry_cancel(cgs_retry *retry) {
    retry->armed = 0;
    retry->done = 0;
}
