/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the lock scope of plans/gui-backend-contract.md section 3: a dh_present that
// waits on one window delays neither the events of another window nor a destroy, and a window destroyed during a present
// keeps its backing owner alive until the call has returned. The library is fake_dh.c, loaded with dlopen() as the real
// one is.

#include <dlfcn.h>
#include <pthread.h>
#include <string.h>
#include <unistd.h>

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
#define fake_block_present FAKE(void (*)(uint32_t), "fake_block_present")
#define fake_wait_entered FAKE(void (*)(uint32_t), "fake_wait_entered")
#define fake_unblock FAKE(void (*)(uint32_t), "fake_unblock")
#define fake_tick FAKE(uint64_t (*)(void), "fake_tick")
#define fake_present_returned FAKE(uint64_t (*)(void), "fake_present_returned")

typedef struct owner {
    atomic_int refs;
    uint64_t released_at; // fake_tick() of the last release
} owner;

static void *retain_owner(void *o) {
    atomic_fetch_add(&((owner *) o)->refs, 1);
    return o;
}

static void release_owner(void *o) {
    ((owner *) o)->released_at = fake_tick();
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

static int count_events(const dh_event *e, void *context) {
    ++*(int *) context;
    return 0;
}

typedef struct present_job {
    cgs_hwin *win;
    owner *o;
    cgs_present_outcome out;
    atomic_int done;
} present_job;

static void *present_thread(void *arg) {
    present_job *job = arg;
    cgs_present_request r = request(job->o, 0);
    cgs_hwin_present(job->win, &r, &job->out);
    atomic_store(&job->done, 1);
    return NULL;
}

int main(void) {
    alarm(10); // a lock that is held across a blocked call hangs here, not forever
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
    owner o1 = {0, 0}, o2 = {0, 0};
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

    // Lock scope 1: a present waits in dh_present on window a. The events of window b and of the connection queue are
    // drained, and b is changed, while it waits.
    owner o3 = {0, 0};
    fake_block_present(1);
    present_job job = {a, &o3, {0}, 0};
    pthread_t t;
    pthread_create(&t, NULL, present_thread, &job);
    fake_wait_entered(1);
    dh_event ev = {.type = DH_EV_MOUSE_DOWN};
    fake_push_event(2, &ev);
    fake_push_event(2, &ev);
    fake_push_event(0, &(dh_event){.type = DH_EV_SCREEN_CHANGED});
    int n_b = 0, n_conn = 0;
    CHECK(cgs_host_drain(host, 2, count_events, &n_b) == DH_E_TIMEOUT && n_b == 2);
    CHECK(cgs_host_drain(host, 0, count_events, &n_conn) == DH_E_TIMEOUT && n_conn == 1);
    CHECK(cgs_hwin_set(b, DH_WSET_SHOW, NULL, NULL, 0) == DH_OK);
    CHECK(!atomic_load(&job.done)); // still inside dh_present
    fake_unblock(1);
    pthread_join(t, NULL);
    CHECK(job.out.ok && job.out.called && o3.refs == 1);

    // Lock scope 2: window a is destroyed while a present waits. The destroy does not wait for it, the present answers
    // "gone" with no retry, and the owner is released only after dh_present has returned.
    fake_block_present(1);
    atomic_store(&job.done, 0);
    job.o = &o1;
    pthread_create(&t, NULL, present_thread, &job);
    fake_wait_entered(1);
    cgs_hwin_destroy(a); // would hang here if it waited for the window lock
    CHECK(!atomic_load(&job.done) && o1.refs == 1 && o3.refs == 1);
    CHECK(cgs_hwin_set(a, DH_WSET_TITLE, NULL, "x", 1) == DH_E_HANDLE);
    fake_unblock(1);
    pthread_join(t, NULL);
    CHECK(job.out.gone_silently && !job.out.ok && job.out.retry_ms == CGS_RETRY_NONE);
    CHECK(o1.refs == 0 && o3.refs == 0);
    CHECK(o1.released_at > fake_present_returned() && o3.released_at > fake_present_returned());
    cgs_hwin_present(a, &r, &out); // a destroyed window presents nothing
    CHECK(out.gone_silently && !out.called);
    cgs_hwin_free(a);

    // A lost connection is noted once, and no further call is made.
    int calls = fake_present_calls(2);
    fake_set_present_status(2, DH_E_PROVIDER_GONE);
    owner o4 = {0, 0};
    r = request(&o4, 0);
    cgs_hwin_present(b, &r, &out);
    CHECK(!out.ok && out.cls == CGS_STATUS_LOST && cgs_host_lost(host) && fake_present_calls(2) == calls + 1);
    CHECK(cgs_host_take_loss(host) == 1 && cgs_host_take_loss(host) == 0);
    cgs_hwin_present(b, &r, &out);
    CHECK(!out.ok && out.cls == CGS_STATUS_LOST && fake_present_calls(2) == calls + 1);
    CHECK(cgs_hwin_set(b, DH_WSET_SHOW, NULL, NULL, 0) == DH_E_DISCONNECTED);
    CHECK(cgs_host_drain(host, 2, count_events, &n_b) == DH_E_DISCONNECTED);
    cgs_hwin_destroy(b);
    CHECK(o4.refs == 0);
    cgs_hwin_free(b);
    cgs_host_disconnect(host);
    CHECK_DONE();
}
