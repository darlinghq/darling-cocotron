/* CoreGraphics macOS backend: the library of the host provider and the locks around it.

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

// Plain C. libdarlinghost is loaded with dlopen() when the backend asks whether it is available, so a guest without it
// falls through to the next backend (plans/gui-backend-contract.md section 5).
//
// Locks (section 3, "Lock scope"): each window has one lock that covers its backing, its owner and its dh_present
// calls, and a short one for its retry state, which is never held across a dh_* call. The connection has no lock of
// its own here: its counters are atomic. dh_next_event, dh_window_set and dh_window_destroy are called with no lock
// held. Lock order: window lock, then state lock.

#ifndef CGSMACOSHOST_H
#define CGSMACOSHOST_H

#include <pthread.h>
#if defined(__clang__) || !defined(__OBJC__) /* the ppc ObjC slice gets atomics from its compat header */
#include <stdatomic.h>
#endif
#include <stdint.h>

#include "CGSMacOSPresent.h"

#define CGS_HOST_LIBRARY "/usr/lib/libdarlinghost.dylib"
#define CGS_HOST_NO_LIBRARY 1 // a status of cgs_host_connect(): the library is not there

typedef struct cgs_host_api {
    int32_t (*connect)(uint32_t, uint32_t, uint32_t *, uint32_t *, uint32_t *);
    int32_t (*disconnect)(uint32_t);
    int32_t (*doorbell_port)(uint32_t, uint32_t, uint32_t *);
    int32_t (*window_create)(uint32_t, const dh_window_desc *, uint32_t *);
    int32_t (*window_set)(uint32_t, uint32_t, uint32_t, const dh_window_desc *, const void *, uint32_t);
    int32_t (*window_destroy)(uint32_t, uint32_t);
    int32_t (*screen_info)(uint32_t, uint32_t, dh_screen_info_t *);
    int32_t (*present)(uint32_t, uint32_t, const dh_present_desc *, const void *, uint32_t, const dh_rect *, uint32_t);
    int32_t (*next_event)(uint32_t, uint32_t, dh_event *, uint32_t);
    // NULL in an older library: then the host has no menu bar for us.
    int32_t (*menu_set)(uint32_t, const dh_menu_item *, uint32_t, const void *, uint32_t, uint32_t *);
    int32_t (*quit_answer)(uint32_t, uint32_t);
} cgs_host_api;

// Fills the table from the library at path. 0, or -1 with the name of the first symbol that is missing (the library
// itself when it does not load).
int cgs_host_api_load(cgs_host_api *api, const char *path, const char **missing);

struct cgs_hwin;

typedef struct cgs_host {
    cgs_host_api api;
    uint32_t conn, provider_version, provider_mode;
    void *(*retain)(void *); // the backing owner
    void (*release)(void *);
    atomic_int lost, loss_pending;
} cgs_host;

// dh_connect(DH_API_VERSION, 0, ...). NULL with *status the DH_E_* status or CGS_HOST_NO_LIBRARY.
// *missing, when it is not NULL, is the library, or the first symbol of it that is missing, when the status is
// CGS_HOST_NO_LIBRARY.
cgs_host *cgs_host_connect(const char *path, void *(*retain)(void *), void (*release)(void *), int32_t *status,
                           const char **missing);
void cgs_host_disconnect(cgs_host *host);

int cgs_host_status_is_loss(int32_t status);
// Every status of a dh_* call goes through here: a loss sets lost, and the first one also sets loss_pending.
int32_t cgs_host_note(cgs_host *host, int32_t status);
int cgs_host_lost(cgs_host *host);
// 1 once after the first loss: the caller runs the connection-lost steps.
int cgs_host_take_loss(cgs_host *host);

// dh_menu_set and dh_quit_answer; DH_E_UNSUPPORTED when the library has none.
int32_t cgs_host_menu(cgs_host *host, const dh_menu_item *items, uint32_t count, const void *text, uint32_t text_len,
                      uint32_t *serial);
int32_t cgs_host_quit_answer(cgs_host *host, int asking);
int32_t cgs_host_screen_info(cgs_host *host, uint32_t index, dh_screen_info_t *out);
int32_t cgs_host_doorbell(cgs_host *host, uint32_t channel, uint32_t *port);

// Calls fn for every event of the queue (a window handle, 0 for the connection queue) until the queue is empty or fn
// returns nonzero. Returns DH_E_TIMEOUT for an empty queue, else the status that ended the drain. No lock is held.
typedef int (*cgs_event_fn)(const dh_event *event, void *context);
int32_t cgs_host_drain(cgs_host *host, uint32_t channel, cgs_event_fn fn, void *context);

typedef struct cgs_hwin {
    cgs_host *host;
    uint32_t handle, max_w, max_h;
    pthread_mutex_t lock;  // the backing, its owner and dh_present
    pthread_mutex_t state; // the retry; short, taken after lock and never across a dh_* call
    cgs_backing backing;   // what the host has, or last was given
    cgs_retry retry;
    atomic_int dead;       // destroyed by us
} cgs_hwin;

// dh_window_create. NULL with *status.
cgs_hwin *cgs_hwin_create(cgs_host *host, const dh_window_desc *desc, int32_t *status);
// dh_window_set; a window we destroyed answers DH_E_HANDLE without a call. d may be NULL for SHOW, HIDE and TITLE.
int32_t cgs_hwin_set(cgs_hwin *win, uint32_t what, const dh_window_desc *d, const void *utf8, uint32_t bytes);
// Marks the window dead, calls dh_window_destroy with no lock held, and drops the backing owner unless a present is
// in flight; whoever holds the window lock drops it when it leaves it. Never waits for a present.
void cgs_hwin_destroy(cgs_hwin *win);
// Drops what is left of the backing and frees the window. No call may be inside it.
void cgs_hwin_free(cgs_hwin *win);

typedef struct cgs_present_request {
    cgs_backing backing;
    cgs_rect damage;        // pixels from the top left; not finite for none known
    const dh_rect *rects;   // the list form when use_list
    uint32_t count;
    int use_list;
} cgs_present_request;

typedef struct cgs_present_outcome {
    int ok;                 // YES to the caller: presented, or nothing to present
    int called;             // dh_present was called
    int32_t status;
    cgs_status_class cls;
    cgs_precheck_result precheck;
    int gone_silently;      // the window was destroyed meanwhile: no retry, no close event
    int retry_ms;           // after a timeout: CGS_RETRY_*, or the delay of the timer to arm
    int cancel_timer;       // an armed retry timer is not needed any more
} cgs_present_outcome;

void cgs_hwin_present(cgs_hwin *win, const cgs_present_request *request, cgs_present_outcome *out);
// The retry: presents the backing the window holds as a full frame (ok with no call when it holds none).
void cgs_hwin_present_again(cgs_hwin *win, cgs_present_outcome *out);
// The retry timer fired, or the window needs none any more.
void cgs_hwin_retry_fired(cgs_hwin *win);
void cgs_hwin_retry_cancel(cgs_hwin *win);
// Drops the backing owner (-discardPresentedBacking); waits for a present in flight.
void cgs_hwin_discard(cgs_hwin *win);

#endif
