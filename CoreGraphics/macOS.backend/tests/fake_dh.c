/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// A stand-in for libdarlinghost, for the host tests.

// Built as a dylib and loaded with dlopen() by cgs_host_api_load(), as the real library is. fake_* are the controls.

#include <pthread.h>
#include <string.h>
#include <time.h>

#include "CGSMacOSGeom.h"

#define MAX_QUEUE 16
// Handles are never reused (gui-t7a-window-channel.md, N6a), so the table has room for every window of a test.
#define MAX_WIN 30000
#define CONN 7

static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;

static int32_t connect_status;
static uint32_t connect_version, connect_flags;
static dh_event queue[MAX_WIN][MAX_QUEUE];
static int queued[MAX_WIN];
static int destroyed[MAX_WIN], blocked[MAX_WIN], entered[MAX_WIN], present_status[MAX_WIN];
static uint64_t tick, present_returned;
static int present_calls[MAX_WIN], last_n_rects[MAX_WIN], destroy_calls[MAX_WIN];
static dh_window_desc created[MAX_WIN], last_frame[MAX_WIN];
static int set_calls[MAX_WIN][5], arg_errors, create_calls;
static uint32_t last_stride[MAX_WIN], expect_scale;
static uint32_t next_handle = 1;
static int32_t destroy_status, screen_loss_at = -1;

// Every argument the real library would refuse, or that would show a mistake of the caller, is counted.
#define ARG(cond) do { if (!(cond)) arg_errors++; } while (0)

void fake_reset(void) {
    pthread_mutex_lock(&mu);
    connect_status = 0;
    memset(queued, 0, sizeof queued);
    memset(destroyed, 0, sizeof destroyed);
    memset(blocked, 0, sizeof blocked);
    memset(entered, 0, sizeof entered);
    memset(present_status, 0, sizeof present_status);
    memset(present_calls, 0, sizeof present_calls);
    memset(last_n_rects, 0, sizeof last_n_rects);
    memset(destroy_calls, 0, sizeof destroy_calls);
    memset(created, 0, sizeof created);
    memset(last_frame, 0, sizeof last_frame);
    memset(set_calls, 0, sizeof set_calls);
    memset(last_stride, 0, sizeof last_stride);
    arg_errors = create_calls = 0;
    expect_scale = 0;
    destroy_status = 0;
    screen_loss_at = -1;
    next_handle = 1;
    pthread_mutex_unlock(&mu);
}

uint64_t fake_tick(void) {
    pthread_mutex_lock(&mu);
    uint64_t t = ++tick;
    pthread_mutex_unlock(&mu);
    return t;
}
uint64_t fake_present_returned(void) { return present_returned; }
void fake_set_connect_status(int32_t status) { connect_status = status; }
uint32_t fake_connect_version(void) { return connect_version; }
uint32_t fake_connect_flags(void) { return connect_flags; }
void fake_set_present_status(uint32_t win, int status) { present_status[win] = status; }
int fake_present_calls(uint32_t win) { return present_calls[win]; }
int fake_last_n_rects(uint32_t win) { return last_n_rects[win]; }
int fake_destroy_calls(uint32_t win) { return destroy_calls[win]; }

int fake_arg_errors(void) { return arg_errors; }
int fake_create_calls(void) { return create_calls; }
void fake_window_desc(uint32_t win, dh_window_desc *d) { *d = created[win]; }
void fake_last_frame(uint32_t win, dh_window_desc *d) { *d = last_frame[win]; }
int fake_set_calls(uint32_t win, uint32_t what) { return set_calls[win][what]; }
uint32_t fake_last_stride(uint32_t win) { return last_stride[win]; }
// The scale_pct every dh_present must carry (0: any).
void fake_expect_scale(uint32_t scale_pct) { expect_scale = scale_pct; }
void fake_set_destroy_status(int32_t status) { destroy_status = status; }
// dh_screen_info answers DH_E_PROVIDER_GONE for this index and a screen for every one before it (-1: never).
void fake_set_screen_loss_at(int32_t index) { screen_loss_at = index; }

void fake_push_event(uint32_t ch, const dh_event *ev) {
    pthread_mutex_lock(&mu);
    queue[ch][queued[ch]++] = *ev;
    pthread_mutex_unlock(&mu);
}

// dh_present on this window waits in the call until fake_unblock().
void fake_block_present(uint32_t win) {
    pthread_mutex_lock(&mu);
    blocked[win] = 1;
    entered[win] = 0;
    pthread_mutex_unlock(&mu);
}

// 1 when dh_present was entered on the window, 0 after two seconds.
int fake_wait_entered(uint32_t win) {
    struct timespec limit;
    clock_gettime(CLOCK_REALTIME, &limit);
    limit.tv_sec += 2;
    pthread_mutex_lock(&mu);
    while (!entered[win] && pthread_cond_timedwait(&cv, &mu, &limit) == 0)
        ;
    int in = entered[win];
    pthread_mutex_unlock(&mu);
    return in;
}

void fake_unblock(uint32_t win) {
    pthread_mutex_lock(&mu);
    blocked[win] = 0;
    pthread_cond_broadcast(&cv);
    pthread_mutex_unlock(&mu);
}

int32_t dh_connect(uint32_t api_version, uint32_t flags, uint32_t *conn, uint32_t *provider_version,
                   uint32_t *provider_mode) {
    connect_version = api_version;
    connect_flags = flags;
    *conn = 7;
    *provider_version = DH_API_VERSION;
    *provider_mode = DH_MODE_OFFSCREEN;
    return connect_status;
}

int32_t dh_disconnect(uint32_t conn) {
    ARG(conn == CONN);
    return 0;
}

int32_t dh_doorbell_port(uint32_t conn, uint32_t ch, uint32_t *port) {
    ARG(conn == CONN);
    *port = 100 + ch;
    return 0;
}

int32_t dh_screen_info(uint32_t conn, uint32_t index, dh_screen_info_t *out) {
    ARG(conn == CONN);
    if (screen_loss_at < 0)
        return DH_E_INVAL;
    if ((int32_t) index == screen_loss_at)
        return DH_E_PROVIDER_GONE;
    memset(out, 0, sizeof *out);
    out->w = 1440;
    out->h = 900;
    out->scale_pct = 200;
    return 0;
}

int32_t dh_window_create(uint32_t conn, const dh_window_desc *d, uint32_t *win) {
    pthread_mutex_lock(&mu);
    ARG(d->w >= 1 && d->h >= 1 && d->max_w >= d->w && d->max_h >= d->h && d->max_w <= DH_WINDOW_MAX_DIM &&
        d->max_h <= DH_WINDOW_MAX_DIM);
    ARG(d->x == 0 && d->y == 0 && d->scale_pct >= 50 && d->scale_pct <= 400);
    ARG(conn == CONN);
    ARG(d->style == DH_STYLE_BORDERLESS && d->alpha == DH_ALPHA_OPAQUE_X &&
        (d->pixel_order == DH_PIX_BGRA_LE || d->pixel_order == DH_PIX_ARGB_BE));
    ARG(next_handle < MAX_WIN);
    uint32_t h = next_handle < MAX_WIN ? next_handle++ : MAX_WIN - 1;
    *win = h;
    created[*win] = *d;
    create_calls++;
    pthread_mutex_unlock(&mu);
    return 0;
}

int32_t dh_window_set(uint32_t conn, uint32_t win, uint32_t what, const dh_window_desc *d, const void *utf8,
                      uint32_t bytes) {
    pthread_mutex_lock(&mu);
    ARG(conn == CONN && win >= 1 && win < next_handle);
    ARG(what >= DH_WSET_TITLE && what <= DH_WSET_HIDE);
    if (what == DH_WSET_FRAME) {
        // Global points, top left: far outside every display is a mistake of the caller.
        ARG(d != NULL && d->x > -(1 << 20) && d->x < (1 << 20) && d->y > -(1 << 20) && d->y < (1 << 20));
        ARG(d != NULL && d->w >= 1 && d->h >= 1 && d->scale_pct >= 50 && d->scale_pct <= 400);
        ARG(d != NULL && d->w <= created[win].max_w && d->h <= created[win].max_h);
        if (d != NULL)
            last_frame[win] = *d;
    }
    ARG(what != DH_WSET_TITLE || (utf8 != NULL && bytes <= 512));
    set_calls[win][what]++;
    int32_t status = destroyed[win] ? DH_E_HANDLE : 0;
    pthread_mutex_unlock(&mu);
    return status;
}

int32_t dh_window_destroy(uint32_t conn, uint32_t win) {
    pthread_mutex_lock(&mu);
    ARG(conn == CONN && win >= 1 && win < next_handle);
    destroyed[win] = 1;
    destroy_calls[win]++;
    pthread_cond_broadcast(&cv);
    pthread_mutex_unlock(&mu);
    return destroy_status;
}

#ifndef FAKE_NO_PRESENT
int32_t dh_present(uint32_t conn, uint32_t win, const dh_present_desc *pd, const void *pixels, uint32_t buf_bytes,
                   const dh_rect *rects, uint32_t n_rects) {
    pthread_mutex_lock(&mu);
    present_calls[win]++;
    last_n_rects[win] = (int) n_rects;
    last_stride[win] = pd->stride_px;
    ARG(pd->w >= 1 && pd->h >= 1 && pd->w <= created[win].max_w && pd->h <= created[win].max_h);
    // The rule of the spec: the last row needs only its width, so the buffer may be shorter than stride * h * 4.
    ARG(conn == CONN && win >= 1 && win < next_handle);
    ARG(pd->stride_px >= pd->w && pd->h >= 1 && ((uint64_t) (pd->h - 1) * pd->stride_px + pd->w) * 4 <= buf_bytes &&
        pd->flags == 0);
    ARG(expect_scale == 0 ? pd->scale_pct >= 50 && pd->scale_pct <= 400 : pd->scale_pct == expect_scale);
    ARG(n_rects <= DH_MAX_RECTS && (n_rects == 0) == (rects == NULL) && pixels != NULL);
    for (uint32_t i = 0; rects != NULL && i < n_rects; i++)
        ARG(rects[i].x >= 0 && rects[i].y >= 0 && rects[i].w > 0 && rects[i].h > 0 &&
            (uint32_t) (rects[i].x + rects[i].w) <= pd->w && (uint32_t) (rects[i].y + rects[i].h) <= pd->h);
    entered[win] = 1;
    pthread_cond_broadcast(&cv);
    while (blocked[win])
        pthread_cond_wait(&cv, &mu);
    int32_t status = destroyed[win] ? DH_E_HANDLE : present_status[win];
    present_returned = ++tick;
    pthread_mutex_unlock(&mu);
    return status;
}
#endif

int32_t dh_next_event(uint32_t conn, uint32_t win, dh_event *ev, uint32_t timeout_us) {
    pthread_mutex_lock(&mu);
    int32_t status = destroyed[win] ? DH_E_HANDLE : DH_E_TIMEOUT;
    ARG(conn == CONN);
    if (!destroyed[win] && queued[win] > 0) {
        *ev = queue[win][0];
        memmove(&queue[win][0], &queue[win][1], sizeof(dh_event) * (size_t) --queued[win]);
        status = 0;
    }
    pthread_mutex_unlock(&mu);
    return status;
}
