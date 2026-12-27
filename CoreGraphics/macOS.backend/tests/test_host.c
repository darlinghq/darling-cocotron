/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the library loader, the connection and the event drain. The library is fake_dh.c, loaded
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
#define fake_push_event FAKE(void (*)(uint32_t, const dh_event *), "fake_push_event")

static void *retain_owner(void *o) { return o; }
static void release_owner(void *o) {}

static int count_events(const dh_event *e, void *context) {
    ++*(int *) context;
    return 0;
}

int main(void) {
    lib = dlopen(FAKE_LIBRARY, RTLD_NOW);
    CHECK(lib != NULL);
    if (lib == NULL)
        return 1;
    int32_t status;

    // The loader: a missing library and a library without one of the calls are "not available", a refusal of dh_connect
    // is its status.
    CHECK(cgs_host_connect("/nonexistent/libdarlinghost.dylib", retain_owner, release_owner, &status) == NULL &&
          status == CGS_HOST_NO_LIBRARY);
    CHECK(cgs_host_connect(FAKE_LIBRARY_NO_PRESENT, retain_owner, release_owner, &status) == NULL &&
          status == CGS_HOST_NO_LIBRARY);
    fake_reset();
    fake_set_connect_status(DH_E_VERSION);
    CHECK(cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status) == NULL && status == DH_E_VERSION);
    fake_set_connect_status(DH_OK);
    cgs_host *host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status);
    CHECK(host != NULL && status == DH_OK);
    CHECK(fake_connect_version() == DH_API_VERSION && fake_connect_flags() == 0); // flags 0: dh-run sets the mode
    CHECK(host->provider_mode == DH_MODE_OFFSCREEN);

    // A queue is drained until it is empty, which is DH_E_TIMEOUT.
    dh_event ev = {.type = DH_EV_MOUSE_DOWN};
    fake_push_event(0, &ev);
    fake_push_event(0, &ev);
    int n = 0;
    CHECK(cgs_host_drain(host, 0, count_events, &n) == DH_E_TIMEOUT && n == 2);
    CHECK(cgs_host_drain(host, 0, count_events, &n) == DH_E_TIMEOUT && n == 2);
    cgs_host_disconnect(host);

    // A loss is noted once; after it no call is made.
    host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status);
    CHECK(host != NULL && !cgs_host_lost(host) && !cgs_host_take_loss(host));
    CHECK(cgs_host_note(host, DH_E_TIMEOUT) == DH_E_TIMEOUT && !cgs_host_lost(host));
    CHECK(cgs_host_note(host, DH_E_PROVIDER_GONE) == DH_E_PROVIDER_GONE && cgs_host_lost(host));
    CHECK(cgs_host_take_loss(host) == 1 && cgs_host_take_loss(host) == 0);
    uint32_t port = 0;
    dh_screen_info_t info;
    CHECK(cgs_host_screen_info(host, 0, &info) == DH_E_DISCONNECTED && cgs_host_doorbell(host, 0, &port) == DH_E_DISCONNECTED);
    CHECK(cgs_host_drain(host, 0, count_events, &n) == DH_E_DISCONNECTED);
    cgs_host_disconnect(host);
    CHECK_DONE();
}
