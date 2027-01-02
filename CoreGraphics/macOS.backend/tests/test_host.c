/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the library loader, the connection, the windows and the event drain. The library is fake_dh.c, loaded
// with dlopen() as the real one is.

#include <dlfcn.h>
#include <string.h>

#include "CGSMacOSHost.h"
#include "check.h"

static void *lib;
#define FAKE(type, name) ((type) dlsym(lib, name))
#define fake_reset FAKE(void (*)(void), "fake_reset")
#define fake_set_connect_status FAKE(void (*)(int32_t), "fake_set_connect_status")
#define fake_connect_version FAKE(uint32_t (*)(void), "fake_connect_version")
#define fake_connect_flags FAKE(uint32_t (*)(void), "fake_connect_flags")
#define fake_destroy_calls FAKE(int (*)(uint32_t), "fake_destroy_calls")
#define fake_push_event FAKE(void (*)(uint32_t, const dh_event *), "fake_push_event")
#define fake_arg_errors FAKE(int (*)(void), "fake_arg_errors")
#define fake_window_desc FAKE(void (*)(uint32_t, dh_window_desc *), "fake_window_desc")
#define fake_set_destroy_status FAKE(void (*)(int32_t), "fake_set_destroy_status")
#define fake_set_screen_loss_at FAKE(void (*)(int32_t), "fake_set_screen_loss_at")

static void *retain_owner(void *o) { return o; }
static void release_owner(void *o) {}

static int count_events(const dh_event *e, void *context) {
    ++*(int *) context;
    return 0;
}

static cgs_hwin *make_window(cgs_host *host) {
    dh_window_desc d = {0, 0, 16, 16, 64, 64, DH_STYLE_BORDERLESS, 100, DH_PIX_BGRA_LE, DH_ALPHA_OPAQUE_X};
    int32_t status;
    cgs_hwin *w = cgs_hwin_create(host, &d, &status);
    CHECK(w != NULL && status == DH_OK);
    return w;
}

int main(void) {
    check_watchdog(40);
    lib = dlopen(FAKE_LIBRARY, RTLD_NOW);
    CHECK(lib != NULL);
    if (lib == NULL)
        return 1;
    int32_t status;
    const char *missing = NULL;

    // The loader: a missing library and a library without one of the calls are "not available", a refusal of dh_connect
    // is its status.
    CHECK(cgs_host_connect("/nonexistent/libdarlinghost.dylib", retain_owner, release_owner, &status, &missing) == NULL &&
          status == CGS_HOST_NO_LIBRARY && strcmp(missing, "/nonexistent/libdarlinghost.dylib") == 0);
    CHECK(cgs_host_connect(FAKE_LIBRARY_NO_PRESENT, retain_owner, release_owner, &status, &missing) == NULL &&
          status == CGS_HOST_NO_LIBRARY && strcmp(missing, "dh_present") == 0);
    fake_reset();
    fake_set_connect_status(DH_E_VERSION);
    CHECK(cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL) == NULL && status == DH_E_VERSION);
    fake_set_connect_status(DH_OK);
    cgs_host *host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL);
    CHECK(host != NULL && status == DH_OK);
    CHECK(fake_connect_version() == DH_API_VERSION && fake_connect_flags() == 0); // flags 0: dh-run sets the mode
    CHECK(host->provider_mode == DH_MODE_OFFSCREEN);

    // Windows, a title with no descriptor, and the doorbell.
    cgs_hwin *a = make_window(host), *b = make_window(host);
    CHECK(a->handle == 1 && b->handle == 2);
    CHECK(cgs_hwin_set(a, DH_WSET_TITLE, NULL, "title", 5) == DH_OK);
    uint32_t port = 0;
    CHECK(cgs_host_doorbell(host, b->handle, &port) == DH_OK && port == 102);

    // A destroyed window answers DH_E_HANDLE with no call, and is destroyed once.
    cgs_hwin_destroy(a);
    CHECK(cgs_hwin_set(a, DH_WSET_TITLE, NULL, "x", 1) == DH_E_HANDLE && fake_destroy_calls(1) == 1);
    cgs_hwin_destroy(a);
    CHECK(fake_destroy_calls(1) == 1);
    cgs_hwin_free(a);

    // A queue is drained until it is empty, which is DH_E_TIMEOUT.
    dh_event ev = {.type = DH_EV_MOUSE_DOWN};
    fake_push_event(2, &ev);
    fake_push_event(2, &ev);
    int n = 0;
    CHECK(cgs_host_drain(host, 2, count_events, &n) == DH_E_TIMEOUT && n == 2);
    CHECK(cgs_host_drain(host, 2, count_events, &n) == DH_E_TIMEOUT && n == 2);
    cgs_hwin_destroy(b);
    cgs_hwin_free(b);
    cgs_host_disconnect(host);

    // A loss is noted once; after it no call is made.
    host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL);
    CHECK(host != NULL && !cgs_host_lost(host) && !cgs_host_take_loss(host));
    cgs_hwin *w = make_window(host);
    CHECK(cgs_host_note(host, DH_E_TIMEOUT) == DH_E_TIMEOUT && !cgs_host_lost(host));
    CHECK(cgs_host_note(host, DH_E_PROVIDER_GONE) == DH_E_PROVIDER_GONE && cgs_host_lost(host));
    CHECK(cgs_host_take_loss(host) == 1 && cgs_host_take_loss(host) == 0);
    dh_screen_info_t info;
    CHECK(cgs_host_screen_info(host, 0, &info) == DH_E_DISCONNECTED && cgs_host_doorbell(host, 0, &port) == DH_E_DISCONNECTED);
    CHECK(cgs_host_drain(host, 0, count_events, &n) == DH_E_DISCONNECTED);
    CHECK(cgs_hwin_set(w, DH_WSET_SHOW, NULL, NULL, 0) == DH_E_DISCONNECTED);
    dh_window_desc d = {0};
    CHECK(cgs_hwin_create(host, &d, &status) == NULL && status == DH_E_DISCONNECTED);
    uint32_t lost_handle = w->handle;
    cgs_hwin_destroy(w);
    CHECK(fake_destroy_calls(lost_handle) == 0); // the provider is gone: no call
    cgs_hwin_free(w);
    cgs_host_disconnect(host);

    // A loss that only a destroy or the second screen sees is pending all the same.
    host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL);
    w = make_window(host);
    fake_set_destroy_status(DH_E_PROVIDER_GONE);
    cgs_hwin_destroy(w);
    CHECK(cgs_host_lost(host) && cgs_host_take_loss(host) == 1);
    cgs_hwin_free(w);
    cgs_host_disconnect(host);
    fake_set_destroy_status(DH_OK);
    host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL);
    fake_set_screen_loss_at(1);
    CHECK(cgs_host_screen_info(host, 0, &info) == DH_OK && !cgs_host_lost(host));
    CHECK(cgs_host_screen_info(host, 1, &info) == DH_E_PROVIDER_GONE && cgs_host_take_loss(host) == 1);
    cgs_host_disconnect(host);

    // What a window is made with is what the host gets, with the maximum of the descriptor (not its size).
    fake_reset();
    host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL);
    w = make_window(host);
    dh_window_desc got;
    fake_window_desc(w->handle, &got);
    CHECK(got.w == 16 && got.max_w == 64 && got.max_h == 64 && w->max_w == 64 && w->max_h == 64);
    cgs_hwin_destroy(w);
    cgs_hwin_free(w);
    cgs_host_disconnect(host);
    CHECK(fake_arg_errors() == 0);
    CHECK_DONE();
}
