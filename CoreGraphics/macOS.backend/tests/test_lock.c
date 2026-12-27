/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of a present through a host window: full frame, damage, a provider that answers LIMIT, the timeout and
// its retry, a lost connection, and the reference the window holds on the backing owner. The library is fake_dh.c.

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
#define fake_set_present_status FAKE(void (*)(uint32_t, int), "fake_set_present_status")
#define fake_present_calls FAKE(int (*)(uint32_t), "fake_present_calls")
#define fake_last_n_rects FAKE(int (*)(uint32_t), "fake_last_n_rects")
#define fake_push_event FAKE(void (*)(uint32_t, const dh_event *), "fake_push_event")

typedef struct owner {
    atomic_int refs;
} owner;

static void *retain_owner(void *o) {
    atomic_fetch_add(&((owner *) o)->refs, 1);
    return o;
}

static void release_owner(void *o) {
    atomic_fetch_sub(&((owner *) o)->refs, 1);
}

static char pixels[4 * 16 * 16];

static cgs_present_request request(owner *o, int use_list) {
    cgs_present_request r;
    memset(&r, 0, sizeof r);
    r.backing = (cgs_backing){pixels, o, 16, 16, 64, 100, 0};
    r.damage = (cgs_rect){2, 2, 4, 4};
    r.use_list = use_list;
    return r;
}

static cgs_hwin *make_window(cgs_host *host) {
    dh_window_desc d = {0, 0, 16, 16, 64, 64, DH_STYLE_BORDERLESS, 100, DH_PIX_BGRA_LE, DH_ALPHA_OPAQUE_X};
    int32_t status;
    cgs_hwin *w = cgs_hwin_create(host, &d, &status);
    CHECK(w != NULL && status == DH_OK);
    return w;
}

int main(void) {
    lib = dlopen(FAKE_LIBRARY, RTLD_NOW);
    CHECK(lib != NULL);
    if (lib == NULL)
        return 1;
    int32_t status;

    fake_reset();
    cgs_host *host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status);
    CHECK(host != NULL);
    cgs_hwin *a = make_window(host), *b = make_window(host);
    CHECK(a->handle == 1 && b->handle == 2);

    // First present is a full frame, then the damage goes as one rectangle, and empty damage makes no call.
    owner o1 = {0}, o2 = {0};
    cgs_present_outcome out;
    cgs_present_request r = request(&o1, 0);
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && out.called && fake_present_calls(1) == 1 && fake_last_n_rects(1) == 0 && o1.refs == 1);
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && fake_present_calls(1) == 2 && fake_last_n_rects(1) == 1 && o1.refs == 1);
    r.damage = (cgs_rect){0, 0, 0, 0};
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && !out.called && fake_present_calls(1) == 2);
    r.backing.bytes = pixels + 4; // replaced: owner o2 takes over, o1 is released
    r.backing.owner = &o2;
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && fake_present_calls(1) == 3 && fake_last_n_rects(1) == 0 && o1.refs == 0 && o2.refs == 1);

    // A request that cannot be sent is refused with no call and no retain.
    r.backing.row_bytes = 63;
    cgs_hwin_present(a, &r, &out);
    CHECK(!out.ok && !out.called && out.precheck == CGS_PRECHECK_ROW_BYTES && fake_present_calls(1) == 3 && o2.refs == 1);
    r.backing.row_bytes = 64;

    // A provider that answers LIMIT gets one more present, with no rectangles.
    dh_rect rects[3] = {{0, 0, 1, 1}, {2, 2, 1, 1}, {4, 4, 1, 1}};
    fake_set_present_status(1, DH_E_LIMIT);
    r.use_list = 1;
    r.rects = rects;
    r.count = 3;
    cgs_hwin_present(a, &r, &out);
    CHECK(!out.ok && fake_present_calls(1) == 5 && fake_last_n_rects(1) == 0);

    // A timeout asks for the timer, the next one while it is armed does not, the retry presents the held backing in full.
    fake_set_present_status(1, DH_E_TIMEOUT);
    cgs_hwin_present(a, &r, &out);
    CHECK(!out.ok && out.cls == CGS_STATUS_TIMEOUT && out.retry_ms == 50 && o2.refs == 1);
    cgs_hwin_present(a, &r, &out);
    CHECK(out.retry_ms == CGS_RETRY_NONE);
    cgs_hwin_retry_fired(a);
    cgs_hwin_present_again(a, &out);
    CHECK(!out.ok && out.retry_ms == 100 && fake_last_n_rects(1) == 0 && o2.refs == 1);
    fake_set_present_status(1, DH_OK);
    cgs_hwin_present_again(a, &out);
    CHECK(out.ok && out.cancel_timer == 1 && o2.refs == 1);
    cgs_hwin_discard(a);
    CHECK(o2.refs == 0);
    cgs_hwin_present_again(a, &out); // nothing held: nothing to do
    CHECK(out.ok && !out.called);

    // A lost connection is noted once, and no further call is made.
    int calls = fake_present_calls(2);
    fake_set_present_status(2, DH_E_PROVIDER_GONE);
    owner o4 = {0};
    r = request(&o4, 0);
    cgs_hwin_present(b, &r, &out);
    CHECK(!out.ok && out.cls == CGS_STATUS_LOST && cgs_host_lost(host) && fake_present_calls(2) == calls + 1);
    CHECK(cgs_host_take_loss(host) == 1 && cgs_host_take_loss(host) == 0);
    cgs_hwin_present(b, &r, &out);
    CHECK(!out.ok && out.cls == CGS_STATUS_LOST && fake_present_calls(2) == calls + 1);
    CHECK(cgs_hwin_set(b, DH_WSET_SHOW, NULL, NULL, 0) == DH_E_DISCONNECTED);
    cgs_hwin_destroy(b);
    CHECK(o4.refs == 0);
    cgs_hwin_free(b);
    cgs_host_disconnect(host);
    CHECK_DONE();
}
