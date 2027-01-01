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

#include "CGSMacOSHost.h"

#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

int cgs_host_api_load(cgs_host_api *api, const char *path, const char **missing) {
    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (lib == NULL) {
        *missing = path;
        return -1;
    }
    static const struct {
        const char *name;
        size_t offset;
    } symbols[] = {
        {"dh_connect", offsetof(cgs_host_api, connect)},
        {"dh_disconnect", offsetof(cgs_host_api, disconnect)},
        {"dh_doorbell_port", offsetof(cgs_host_api, doorbell_port)},
        {"dh_window_create", offsetof(cgs_host_api, window_create)},
        {"dh_window_set", offsetof(cgs_host_api, window_set)},
        {"dh_window_destroy", offsetof(cgs_host_api, window_destroy)},
        {"dh_screen_info", offsetof(cgs_host_api, screen_info)},
        {"dh_present", offsetof(cgs_host_api, present)},
        {"dh_next_event", offsetof(cgs_host_api, next_event)},
    };
    for (size_t i = 0; i < sizeof symbols / sizeof symbols[0]; i++) {
        void *symbol = dlsym(lib, symbols[i].name);
        if (symbol == NULL) {
            *missing = symbols[i].name;
            return -1;
        }
        memcpy((char *) api + symbols[i].offset, &symbol, sizeof symbol);
    }
    void *menu = dlsym(lib, "dh_menu_set"), *answer = dlsym(lib, "dh_quit_answer");
    if (menu != NULL && answer != NULL) {
        memcpy(&api->menu_set, &menu, sizeof menu);
        memcpy(&api->quit_answer, &answer, sizeof answer);
    }
    return 0;
}

cgs_host *cgs_host_connect(const char *path, void *(*retain)(void *), void (*release)(void *), int32_t *status,
                           const char **missing) {
    cgs_host *host = calloc(1, sizeof *host);
    const char *name = path;
    if (host == NULL || cgs_host_api_load(&host->api, path, &name) != 0) {
        free(host);
        *status = CGS_HOST_NO_LIBRARY;
        if (missing != NULL)
            *missing = name;
        return NULL;
    }
    host->retain = retain;
    host->release = release;
    *status = host->api.connect(DH_API_VERSION, 0, &host->conn, &host->provider_version, &host->provider_mode);
    if (*status != DH_OK) {
        free(host);
        return NULL;
    }
    return host;
}

void cgs_host_disconnect(cgs_host *host) {
    if (!cgs_host_lost(host))
        host->api.disconnect(host->conn);
    free(host);
}

int cgs_host_status_is_loss(int32_t status) {
    return status == DH_E_DISCONNECTED || status == DH_E_PROVIDER_GONE;
}

int32_t cgs_host_note(cgs_host *host, int32_t status) {
    if (cgs_host_status_is_loss(status) && !atomic_exchange(&host->lost, 1))
        atomic_store(&host->loss_pending, 1);
    return status;
}

int cgs_host_lost(cgs_host *host) {
    return atomic_load(&host->lost);
}

int cgs_host_take_loss(cgs_host *host) {
    return atomic_exchange(&host->loss_pending, 0);
}

int32_t cgs_host_screen_info(cgs_host *host, uint32_t index, dh_screen_info_t *out) {
    return cgs_host_lost(host) ? DH_E_DISCONNECTED : cgs_host_note(host, host->api.screen_info(host->conn, index, out));
}

int32_t cgs_host_doorbell(cgs_host *host, uint32_t channel, uint32_t *port) {
    return cgs_host_lost(host) ? DH_E_DISCONNECTED
                               : cgs_host_note(host, host->api.doorbell_port(host->conn, channel, port));
}

int32_t cgs_host_drain(cgs_host *host, uint32_t channel, cgs_event_fn fn, void *context) {
    for (;;) {
        dh_event event;
        if (cgs_host_lost(host))
            return DH_E_DISCONNECTED;
        int32_t status = cgs_host_note(host, host->api.next_event(host->conn, channel, &event, 0));
        if (status != DH_OK || fn(&event, context))
            return status;
    }
}

cgs_hwin *cgs_hwin_create(cgs_host *host, const dh_window_desc *desc, int32_t *status) {
    if (cgs_host_lost(host)) {
        *status = DH_E_DISCONNECTED;
        return NULL;
    }
    uint32_t handle = 0;
    *status = cgs_host_note(host, host->api.window_create(host->conn, desc, &handle));
    if (*status != DH_OK)
        return NULL;
    cgs_hwin *win = calloc(1, sizeof *win);
    if (win == NULL) {
        host->api.window_destroy(host->conn, handle);
        *status = DH_E_LIMIT;
        return NULL;
    }
    win->host = host;
    win->handle = handle;
    win->max_w = desc->max_w;
    win->max_h = desc->max_h;
    pthread_mutex_init(&win->lock, NULL);
    pthread_mutex_init(&win->state, NULL);
    return win;
}

int32_t cgs_host_menu(cgs_host *host, const dh_menu_item *items, uint32_t count, const void *text, uint32_t text_len,
                      uint32_t *serial) {
    if (host->api.menu_set == NULL)
        return DH_E_UNSUPPORTED;
    if (cgs_host_lost(host))
        return DH_E_DISCONNECTED;
    return cgs_host_note(host, host->api.menu_set(host->conn, items, count, text, text_len, serial));
}

int32_t cgs_host_quit_answer(cgs_host *host, int asking) {
    if (host->api.quit_answer == NULL)
        return DH_E_UNSUPPORTED;
    if (cgs_host_lost(host))
        return DH_E_DISCONNECTED;
    return cgs_host_note(host, host->api.quit_answer(host->conn, asking != 0));
}

int32_t cgs_hwin_set(cgs_hwin *win, uint32_t what, const dh_window_desc *d, const void *utf8, uint32_t bytes) {
    cgs_host *host = win->host;
    if (atomic_load(&win->dead))
        return DH_E_HANDLE;
    if (cgs_host_lost(host))
        return DH_E_DISCONNECTED;
    return cgs_host_note(host, host->api.window_set(host->conn, win->handle, what, d, utf8, bytes));
}

static void drop_backing(cgs_hwin *win) {
    void *owner = win->backing.owner;
    memset(&win->backing, 0, sizeof win->backing);
    if (owner != NULL)
        win->host->release(owner);
}

// A window that was destroyed keeps no backing. Whoever leaves the lock of a window looks here, and so does the
// destroy: when the lock is taken by the other one, that one is the last to leave it and drops the owner.
static void settle(cgs_hwin *win) {
    if (atomic_load(&win->dead) && pthread_mutex_trylock(&win->lock) == 0) {
        drop_backing(win);
        pthread_mutex_unlock(&win->lock);
    }
}

void cgs_hwin_destroy(cgs_hwin *win) {
    cgs_host *host = win->host;
    if (atomic_exchange(&win->dead, 1))
        return;
    if (!cgs_host_lost(host))
        cgs_host_note(host, host->api.window_destroy(host->conn, win->handle));
    settle(win);
}

void cgs_hwin_free(cgs_hwin *win) {
    drop_backing(win);
    pthread_mutex_destroy(&win->lock);
    pthread_mutex_destroy(&win->state);
    free(win);
}

void cgs_hwin_discard(cgs_hwin *win) {
    pthread_mutex_lock(&win->lock);
    drop_backing(win);
    pthread_mutex_unlock(&win->lock);
}

// The retry state has a lock of its own: a hide must not wait for a present that is inside dh_present.
void cgs_hwin_retry_fired(cgs_hwin *win) {
    pthread_mutex_lock(&win->state);
    cgs_retry_fired(&win->retry);
    pthread_mutex_unlock(&win->state);
}

void cgs_hwin_retry_cancel(cgs_hwin *win) {
    pthread_mutex_lock(&win->state);
    cgs_retry_cancel(&win->retry);
    pthread_mutex_unlock(&win->state);
}

static int retry_failed(cgs_hwin *win) {
    pthread_mutex_lock(&win->state);
    int ms = cgs_retry_failed(&win->retry);
    pthread_mutex_unlock(&win->state);
    return ms;
}

// 1 when a retry timer is armed and is not needed any more.
static int retry_succeeded(cgs_hwin *win) {
    pthread_mutex_lock(&win->state);
    int armed = cgs_retry_succeeded(&win->retry);
    pthread_mutex_unlock(&win->state);
    return armed;
}

static int retry_drop(cgs_hwin *win) {
    pthread_mutex_lock(&win->state);
    int armed = win->retry.armed;
    cgs_retry_cancel(&win->retry);
    pthread_mutex_unlock(&win->state);
    return armed;
}

// The caller holds win->lock. request->backing.owner is retained by the caller once for this call.
static void present_locked(cgs_hwin *win, const cgs_present_request *request, cgs_present_outcome *out, void **old_owner) {
    cgs_host *host = win->host;
    const cgs_backing *now = &request->backing;
    cgs_present_plan plan;
    dh_rect clip = {0, 0, 0, 0};

    if (request->use_list) {
        cgs_present_plan_list(request->rects, request->count, &plan);
    } else {
        cgs_damage_kind kind = cgs_damage_clip(request->damage, now->w, now->h, &clip);
        cgs_present_plan_make(&win->backing, now, kind, clip, &plan);
        plan.rect = clip;
    }
    const dh_rect *rects = plan.n_rects == 0 ? NULL : request->use_list ? request->rects : &plan.rect;
    *old_owner = win->backing.owner;
    win->backing = *now;
    if (!plan.call) {
        win->backing.presented = 1;
        out->ok = 1;
        out->cancel_timer = retry_succeeded(win);
        return;
    }

    dh_present_desc pd = {now->w, now->h, now->row_bytes / 4, now->scale_pct, 0};
    uint32_t bytes = now->row_bytes * now->h;
    out->called = 1;
    out->status = cgs_host_note(host, host->api.present(host->conn, win->handle, &pd, now->bytes, bytes, rects, plan.n_rects));
    if (out->status == DH_E_LIMIT && plan.n_rects > 0)
        out->status = cgs_host_note(host, host->api.present(host->conn, win->handle, &pd, now->bytes, bytes, NULL, 0));
    out->cls = cgs_status_classify(out->status);
    win->backing.presented = out->cls == CGS_STATUS_OK;
    out->ok = win->backing.presented;
    if (out->cls == CGS_STATUS_TIMEOUT) {
        out->retry_ms = retry_failed(win);
    } else if (out->cls == CGS_STATUS_OK) {
        out->cancel_timer = retry_succeeded(win);
    } else {
        out->cancel_timer = retry_drop(win);
    }
}

// request NULL: the backing the window holds, as a full frame.
static void present_finish(cgs_hwin *win, const cgs_present_request *request, cgs_present_outcome *out) {
    cgs_host *host = win->host;
    cgs_present_request stored;
    void *old_owner = NULL;

    memset(out, 0, sizeof *out);
    pthread_mutex_lock(&win->lock);
    if (request == NULL) {
        memset(&stored, 0, sizeof stored);
        stored.backing = win->backing;
        stored.use_list = 1; // count 0
        request = &stored;
        if (stored.backing.bytes == NULL) {
            out->ok = 1;
            pthread_mutex_unlock(&win->lock);
            return;
        }
    }
    if (atomic_load(&win->dead)) {
        out->gone_silently = 1;
    } else if (cgs_host_lost(host)) {
        out->cls = CGS_STATUS_LOST;
    } else if ((out->precheck = cgs_present_precheck(&request->backing, win->max_w, win->max_h)) == CGS_PRECHECK_OK) {
        host->retain(request->backing.owner);
        present_locked(win, request, out, &old_owner);
    }
    pthread_mutex_unlock(&win->lock);
    if (old_owner != NULL)
        host->release(old_owner);
    if (atomic_load(&win->dead)) {
        // Destroyed while the call was waiting: nothing is retried or reported, and the owner goes only now, after the
        // call has returned.
        if (out->cls == CGS_STATUS_HANDLE)
            out->gone_silently = 1;
        out->retry_ms = CGS_RETRY_NONE;
    }
    settle(win);
}

void cgs_hwin_present(cgs_hwin *win, const cgs_present_request *request, cgs_present_outcome *out) {
    present_finish(win, request, out);
}

void cgs_hwin_present_again(cgs_hwin *win, cgs_present_outcome *out) {
    present_finish(win, NULL, out);
}
