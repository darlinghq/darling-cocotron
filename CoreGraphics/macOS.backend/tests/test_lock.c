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
#include <sched.h>
#include <string.h>
#include <time.h>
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
#define fake_wait_entered FAKE(int (*)(uint32_t), "fake_wait_entered")
#define fake_unblock FAKE(void (*)(uint32_t), "fake_unblock")
#define fake_tick FAKE(uint64_t (*)(void), "fake_tick")
#define fake_present_returned FAKE(uint64_t (*)(void), "fake_present_returned")
#define fake_arg_errors FAKE(int (*)(void), "fake_arg_errors")
#define fake_expect_scale FAKE(void (*)(uint32_t), "fake_expect_scale")
#define fake_last_stride FAKE(uint32_t (*)(uint32_t), "fake_last_stride")
#define fake_destroy_calls FAKE(int (*)(uint32_t), "fake_destroy_calls")

// The scale of the windows and of the backings in these tests: not 100, which a fixed value would hide.
#define SCALE 200

// Runs fn(arg) on a thread and waits for it for at most ms. 0 when it did not finish (the thread is left alone: a lock
// held across a blocked call is a failure of the test, which is reported, not a hang of it).
typedef struct bounded {
    void (*fn)(void *);
    void *arg;
    atomic_int done;
} bounded;

static void *bounded_main(void *p) {
    bounded *b = p;
    b->fn(b->arg);
    atomic_store(&b->done, 1);
    return NULL;
}

static int run_bounded(void (*fn)(void *), void *arg, int ms) {
    bounded *b = calloc(1, sizeof *b);
    pthread_t t;
    b->fn = fn;
    b->arg = arg;
    if (pthread_create(&t, NULL, bounded_main, b) != 0)
        return 0;
    pthread_detach(t);
    for (int i = 0; i < ms && !atomic_load(&b->done); i++)
        usleep(1000);
    return atomic_load(&b->done);
}

typedef struct owner {
    atomic_int refs;
    atomic_int retains, releases;
    _Atomic uint64_t released_at; // fake_tick() of the last release
    cgs_hwin *destroy_on_release; // destroyed from inside the release, which is where a destroy can come in unlocked
} owner;

static atomic_int null_owner; // a retain or release of NULL: a race the host lost

static void *retain_owner(void *o) {
    if (o == NULL) {
        atomic_fetch_add(&null_owner, 1);
        return o;
    }
    atomic_fetch_add(&((owner *) o)->refs, 1);
    atomic_fetch_add(&((owner *) o)->retains, 1);
    return o;
}

static void release_owner(void *o) {
    if (o == NULL) {
        atomic_fetch_add(&null_owner, 1);
        return;
    }
    ((owner *) o)->released_at = fake_tick();
    atomic_fetch_add(&((owner *) o)->releases, 1);
    atomic_fetch_sub(&((owner *) o)->refs, 1);
    if (((owner *) o)->destroy_on_release != NULL)
        cgs_hwin_destroy(((owner *) o)->destroy_on_release);
}

static char pixels[4 * 64 * 64];

static cgs_present_request request(owner *o, int use_list) {
    cgs_present_request r;
    memset(&r, 0, sizeof r);
    r.backing = (cgs_backing){pixels, o, 16, 16, 64, SCALE, 0};
    r.damage = (cgs_rect){2, 2, 4, 4};
    r.use_list = use_list;
    return r;
}

static cgs_hwin *make_window(cgs_host *host) {
    dh_window_desc d = {0, 0, 16, 16, 64, 64, DH_STYLE_BORDERLESS, SCALE, DH_PIX_BGRA_LE, DH_ALPHA_OPAQUE_X};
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

typedef struct other_work {
    cgs_host *host;
    cgs_hwin *a, *b; // a is the window with the present in flight
    int n_b, n_conn;
    int32_t drain_b, drain_conn, set_status;
} other_work;
#define DH_E_BUSY_NOT_RUN (-999)

static void other_work_fn(void *p) {
    other_work *w = p;
    w->drain_b = cgs_host_drain(w->host, w->b->handle, count_events, &w->n_b);
    w->drain_conn = cgs_host_drain(w->host, 0, count_events, &w->n_conn);
    w->set_status = cgs_hwin_set(w->b, DH_WSET_SHOW, NULL, NULL, 0);
    cgs_hwin_retry_cancel(w->a); // a hide of the window that is being presented
    cgs_hwin_retry_fired(w->a);
}

static void destroy_fn(void *p) { cgs_hwin_destroy(p); }

// The race of a destroy and a present, repeated: whatever the order, every owner that was retained is released once,
// and nothing is left after the window is freed.
typedef struct race {
    cgs_hwin *win;
    owner *o;
    atomic_int go;
} race;

static void *race_discard(void *p) {
    race *r = p;
    while (!atomic_load(&r->go))
        ;
    for (int i = 0; i < 3; i++)
        cgs_hwin_discard(r->win);
    return NULL;
}

static void *race_present(void *p) {
    race *r = p;
    cgs_present_request req = request(r->o, 0);
    cgs_present_outcome out;
    while (!atomic_load(&r->go))
        ;
    for (int i = 0; i < 3; i++)
        cgs_hwin_present(r->win, &req, &out);
    return NULL;
}

int main(void) {
    check_watchdog(40);
    lib = dlopen(FAKE_LIBRARY, RTLD_NOW);
    CHECK(lib != NULL);
    if (lib == NULL)
        return 1;
    int32_t status;

    fake_reset();
    fake_expect_scale(SCALE);
    cgs_host *host = cgs_host_connect(FAKE_LIBRARY, retain_owner, release_owner, &status, NULL);
    CHECK(host != NULL && host->api.present != NULL && host->api.next_event != NULL);
    if (host == NULL || host->api.present == NULL || host->api.next_event == NULL) {
        fflush(stderr);
        _exit(1);
    }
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

    // A backing as wide as the window's maximum (64), not only as wide as the window was made (16): the maximum is
    // the one the host was told. 65 is refused.
    r = request(&o2, 0);
    r.backing.w = 40;
    r.backing.row_bytes = 160;
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && out.called && out.precheck == CGS_PRECHECK_OK && fake_last_stride(1) == 40);
    r.backing.w = 64;
    r.backing.h = 64;
    r.backing.row_bytes = 256;
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && out.called && fake_last_stride(1) == 64);
    r.backing.w = 65;
    r.backing.row_bytes = 260;
    cgs_hwin_present(a, &r, &out);
    CHECK(!out.ok && !out.called && out.precheck == CGS_PRECHECK_SIZE);
    cgs_hwin_discard(a);

    // A present that failed leaves the backing as not presented: the same frame with empty damage goes out again, in
    // full. And a hide that cancels the retry starts the next series at 50 ms again.
    r = request(&o2, 0);
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok);
    fake_set_present_status(1, DH_E_TIMEOUT);
    r.damage = (cgs_rect){0, 0, 4, 4};
    cgs_hwin_present(a, &r, &out);
    CHECK(!out.ok && out.retry_ms == 50);
    cgs_hwin_retry_cancel(a);
    fake_set_present_status(1, DH_OK);
    r.damage = (cgs_rect){0, 0, 0, 0};
    int before_calls = fake_present_calls(1);
    cgs_hwin_present(a, &r, &out);
    CHECK(out.ok && out.called && fake_present_calls(1) == before_calls + 1 && fake_last_n_rects(1) == 0);
    fake_set_present_status(1, DH_E_TIMEOUT);
    r.damage = (cgs_rect){0, 0, 4, 4};
    cgs_hwin_present(a, &r, &out);
    CHECK(out.retry_ms == 50);
    cgs_hwin_retry_cancel(a);
    cgs_hwin_present(a, &r, &out);
    CHECK(out.retry_ms == 50); // the series was cancelled: a new one, not the next step of the old
    fake_set_present_status(1, DH_OK);
    cgs_hwin_retry_cancel(a);
    cgs_hwin_discard(a);

    // Lock scope 1: a present waits in dh_present on window a. The events of window b and of the connection queue are
    // drained, b is changed, and the retry of a is cancelled (a hide), while it waits.
    owner o3 = {0};
    fake_block_present(1);
    present_job job = {a, &o3, {0}, 0};
    pthread_t t;
    pthread_create(&t, NULL, present_thread, &job);
    CHECK(fake_wait_entered(1));
    dh_event ev = {.type = DH_EV_MOUSE_DOWN};
    fake_push_event(2, &ev);
    fake_push_event(2, &ev);
    fake_push_event(0, &(dh_event){.type = DH_EV_SCREEN_CHANGED});
    other_work work = {host, a, b, 0, 0, DH_E_BUSY_NOT_RUN, DH_E_BUSY_NOT_RUN, DH_E_BUSY_NOT_RUN};
    CHECK(run_bounded(other_work_fn, &work, 1000));
    CHECK(work.drain_b == DH_E_TIMEOUT && work.n_b == 2 && work.drain_conn == DH_E_TIMEOUT && work.n_conn == 1);
    CHECK(work.set_status == DH_OK);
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
    CHECK(fake_wait_entered(1));
    CHECK(run_bounded(destroy_fn, a, 1000)); // would not finish if it waited for the window lock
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

    // Lock scope 3: the window is destroyed after its present returned and before the present looked at it, which
    // happens inside the release of the old backing. The present timed out; a destroyed window arms no retry.
    cgs_hwin *c = make_window(host);
    owner o5 = {0}, o6 = {0};
    r = request(&o5, 0);
    cgs_hwin_present(c, &r, &out);
    CHECK(out.ok);
    o5.destroy_on_release = c;
    fake_set_present_status(c->handle, DH_E_TIMEOUT);
    r = request(&o6, 0);
    r.damage = (cgs_rect){0, 0, 4, 4};
    cgs_hwin_present(c, &r, &out);
    CHECK(!out.gone_silently && !out.ok && out.cls == CGS_STATUS_TIMEOUT && out.retry_ms == CGS_RETRY_NONE);
    CHECK(o5.refs == 0 && o6.refs == 0);
    cgs_hwin_free(c);

    // A retry that is armed is not needed any more after any answer but a timeout: not after a failure either.
    c = make_window(host);
    owner o7 = {0};
    r = request(&o7, 0);
    fake_set_present_status(c->handle, DH_E_TIMEOUT);
    cgs_hwin_present(c, &r, &out);
    CHECK(out.retry_ms == 50 && !out.cancel_timer);
    fake_set_present_status(c->handle, DH_E_FAULT);
    cgs_hwin_present(c, &r, &out);
    CHECK(out.cls == CGS_STATUS_BUG && out.cancel_timer == 1);
    fake_set_present_status(c->handle, DH_E_TIMEOUT);
    cgs_hwin_present(c, &r, &out);
    CHECK(out.retry_ms == 50); // a new series: the failure cleared the old one
    fake_set_present_status(c->handle, DH_E_HANDLE);
    cgs_hwin_present(c, &r, &out);
    CHECK(out.cls == CGS_STATUS_HANDLE && out.cancel_timer == 1);
    cgs_hwin_destroy(c);
    cgs_hwin_free(c);

    // The race, 20000 times, with the destroy at every moment of a few presents.
    int leaked = 0, unbalanced = 0;
    for (int i = 0; i < 20000; i++) {
        owner o = {0};
        cgs_hwin *w = make_window(host);
        race rc = {w, &o, 0};
        pthread_t rt, dt;
        pthread_create(&rt, NULL, race_present, &rc);
        pthread_create(&dt, NULL, race_discard, &rc);
        atomic_store(&rc.go, 1);
        for (volatile int spin = 0; spin < i % 300; spin++)
            ;
        cgs_hwin_destroy(w);
        pthread_join(rt, NULL);
        pthread_join(dt, NULL);
        leaked += o.refs != 0;
        unbalanced += o.retains != o.releases;
        cgs_hwin_free(w);
        unbalanced += o.retains != o.releases || o.refs != 0;
    }
    CHECK(leaked == 0 && unbalanced == 0 && null_owner == 0);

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
    int n_b = 0;
    CHECK(cgs_host_drain(host, 2, count_events, &n_b) == DH_E_DISCONNECTED);
    cgs_hwin_destroy(b);
    CHECK(o4.refs == 0);
    cgs_hwin_free(b);
    cgs_host_disconnect(host);
    CHECK(fake_arg_errors() == 0);
    fflush(stderr);
    // A thread that a failed check left inside a call is not waited for.
    _exit(check_failures != 0);
}
