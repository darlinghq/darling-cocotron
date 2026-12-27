/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// A stand-in for libdarlinghost, for the host tests.

// Built as a dylib and loaded with dlopen() by cgs_host_api_load(), as the real library is. fake_* are the controls.

#include <pthread.h>
#include <string.h>

#include "darlinghost.h"

#define MAX_QUEUE 16
#define MAX_WIN 8

static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;

static int32_t connect_status;
static uint32_t connect_version, connect_flags;
static dh_event queue[MAX_WIN][MAX_QUEUE];
static int queued[MAX_WIN], next_handle = 1;
static int destroyed[MAX_WIN], blocked[MAX_WIN], entered[MAX_WIN], present_status[MAX_WIN];
static uint64_t tick, present_returned;
static int present_calls[MAX_WIN], last_n_rects[MAX_WIN], destroy_calls[MAX_WIN];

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

void fake_wait_entered(uint32_t win) {
    pthread_mutex_lock(&mu);
    while (!entered[win])
        pthread_cond_wait(&cv, &mu);
    pthread_mutex_unlock(&mu);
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

int32_t dh_disconnect(uint32_t conn) { return 0; }
int32_t dh_doorbell_port(uint32_t conn, uint32_t ch, uint32_t *port) { *port = 100 + ch; return 0; }
int32_t dh_screen_info(uint32_t conn, uint32_t index, dh_screen_info_t *out) { return DH_E_INVAL; }

int32_t dh_window_create(uint32_t conn, const dh_window_desc *d, uint32_t *win) {
    pthread_mutex_lock(&mu);
    *win = next_handle++;
    pthread_mutex_unlock(&mu);
    return 0;
}

int32_t dh_window_set(uint32_t conn, uint32_t win, uint32_t what, const dh_window_desc *d, const void *utf8,
                      uint32_t bytes) {
    return destroyed[win] ? DH_E_HANDLE : 0;
}

int32_t dh_window_destroy(uint32_t conn, uint32_t win) {
    pthread_mutex_lock(&mu);
    destroyed[win] = 1;
    destroy_calls[win]++;
    pthread_cond_broadcast(&cv);
    pthread_mutex_unlock(&mu);
    return 0;
}

#ifndef FAKE_NO_PRESENT
int32_t dh_present(uint32_t conn, uint32_t win, const dh_present_desc *pd, const void *pixels, uint32_t buf_bytes,
                   const dh_rect *rects, uint32_t n_rects) {
    pthread_mutex_lock(&mu);
    present_calls[win]++;
    last_n_rects[win] = (int) n_rects;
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
    int32_t status = DH_E_TIMEOUT;
    if (queued[win] > 0) {
        *ev = queue[win][0];
        memmove(&queue[win][0], &queue[win][1], sizeof(dh_event) * (size_t) --queued[win]);
        status = 0;
    }
    pthread_mutex_unlock(&mu);
    return status;
}
