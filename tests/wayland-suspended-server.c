// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
// A minimal Wayland compositor for tests/appkit-window-occlusion-wayland.sh. It offers wl_compositor, wl_shm,
// one wl_output and xdg_wm_base version 6, shows nothing, and reports the xdg_toplevel suspended state the way a
// compositor does for a toplevel it stops repainting: it suspends each toplevel two seconds after the toplevel's
// first configure was acknowledged (and whenever the client asks to be minimized), and lifts the suspension three
// seconds later. Prints SUSPENDED and RESUMED lines. Usage: wayland-suspended-server <socket name>
// With "<socket name> <width> <height> maximized|maximized-stay|maximized-release|sequence|fullscreen|plain" it instead
// sends each toplevel one more configure of that size after the first one is acknowledged, with that state or none, and
// prints CONFIGURED. The maximized and sequence toplevels are then configured further, each step after the client
// acknowledged the last configure and committed a surface of that width: maximized, then 0x0 without states
// (UNMAXIMIZED); sequence: maximized, fullscreen, maximized, then 0x0 without states (sequence: or 500 ms after the
// acknowledgement, whichever comes first; maximized: 500 ms after the last commit, restarted by every commit).
// maximized-release: maximized-stay, but every shm buffer is released once it has been looked at, and the configure of
// the given size is sent 200 ms after the last initial shm buffer commit (restarted on each shm commit) instead of
// on the first acknowledgement, so that initial-show redraws settle before the configure arrives. It never suspends.
// Every commit of a shm buffer prints COMMIT <width> <height>, and a commit without a new shm buffer prints COMMIT-NOBUF.
// Build: cc wayland-suspended-server.c xdg-shell-server.c -lwayland-server (xdg-shell-server-protocol.h and
// xdg-shell-server.c come from wayland-scanner server-header and private-code on xdg-shell.xml)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-server.h>

#include "xdg-shell-server-protocol.h"

static struct wl_display *display;
static int forced_width, forced_height;
static uint32_t forced_state;
static const uint32_t *later_steps; // after the first forced configure; 0 is the unmaximize configure of 0x0
static int later_count, later_next, last_acked;
static uint32_t last_serial;
static struct toplevel *current;
static int release_buffers, configure_on_commit;

struct toplevel {
    struct wl_resource *surface, *toplevel;
    struct wl_event_source *timer;
    int phase; // 0 not yet shown, 1 waiting to suspend, 2 suspended, 3 resumed
};

static void send_state(struct toplevel *t, int suspended) {
    struct wl_array states;
    wl_array_init(&states);
    uint32_t *state = wl_array_add(&states, sizeof(uint32_t));
    uint32_t count = 0;
    if (suspended) {
        *state = XDG_TOPLEVEL_STATE_SUSPENDED;
        count = 1;
    }
    states.size = count * sizeof(uint32_t);
    xdg_toplevel_send_configure(t->toplevel, 0, 0, &states);
    xdg_surface_send_configure(t->surface, wl_display_next_serial(display));
    wl_array_release(&states);
}

static void send_forced_size(struct toplevel *t, int32_t width, int32_t height, uint32_t forced_state) {
    struct wl_array states;
    wl_array_init(&states);
    uint32_t *state = wl_array_add(&states, sizeof(uint32_t));
    uint32_t count = 0;
    if (forced_state != 0) {
        *state = forced_state;
        count = 1;
    }
    states.size = count * sizeof(uint32_t);
    xdg_toplevel_send_configure(t->toplevel, width, height, &states);
    last_serial = wl_display_next_serial(display);
    last_acked = 0;
    xdg_surface_send_configure(t->surface, last_serial);
    wl_array_release(&states);
    printf(width != 0 ? "CONFIGURED\n" : "UNMAXIMIZED\n");
    fflush(stdout);
}

static void send_forced_size(struct toplevel *t, int32_t width, int32_t height, uint32_t forced_state);
static void next_step(struct toplevel *t) {
    if (current == t && last_acked && later_next < later_count) {
        uint32_t step = later_steps[later_next++];
        send_forced_size(t, step ? forced_width : 0, step ? forced_height : 0, step);
    }
}

static int timer_fired(void *data) {
    struct toplevel *t = data;
    if (forced_width > 0) { // forced-size mode: send the delayed configure or advance the steps
        if (configure_on_commit && current == t) {
            configure_on_commit = 0;
            send_forced_size(t, forced_width, forced_height, forced_state);
        } else
            next_step(t);
        return 0;
    }
    if (t->phase == 1) {
        t->phase = 2;
        send_state(t, 1);
        printf("SUSPENDED\n");
        fflush(stdout);
        wl_event_source_timer_update(t->timer, 3000);
    } else if (t->phase == 2) {
        t->phase = 3;
        send_state(t, 0);
        printf("RESUMED\n");
        fflush(stdout);
    }
    return 0;
}

static void noop(struct wl_client *client, struct wl_resource *resource) {}
static void destroy_request(struct wl_client *client, struct wl_resource *resource) { wl_resource_destroy(resource); }

// wl_surface: every request is accepted and ignored.
static struct wl_resource *attached;
static void surface_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *b, int32_t x, int32_t y) {
    attached = b;
}
// Whether a pixel of the buffer is red (tests/appkit-window-configured-size-first-present.m paints a stale layout so).
static int has_red(struct wl_shm_buffer *buffer) {
    int red = 0;
    wl_shm_buffer_begin_access(buffer);
    for (int y = 0; y < wl_shm_buffer_get_height(buffer) && !red; y++) {
        const uint32_t *row = (const uint32_t *) ((const char *) wl_shm_buffer_get_data(buffer) +
                                                  y * wl_shm_buffer_get_stride(buffer));
        for (int x = 0; x < wl_shm_buffer_get_width(buffer) && !red; x++)
            red = ((row[x] >> 16) & 0xff) > 200 && ((row[x] >> 8) & 0xff) < 60 && (row[x] & 0xff) < 60;
    }
    wl_shm_buffer_end_access(buffer);
    return red;
}

static void surface_commit(struct wl_client *c, struct wl_resource *r) {
    struct wl_shm_buffer *buffer = attached ? wl_shm_buffer_get(attached) : NULL;
    if (buffer) {
        printf("COMMIT %d %d\n", wl_shm_buffer_get_width(buffer), wl_shm_buffer_get_height(buffer));
        if (has_red(buffer))
            printf("RED %d %d\n", wl_shm_buffer_get_width(buffer), wl_shm_buffer_get_height(buffer));
        fflush(stdout);
        if (release_buffers)
            wl_buffer_send_release(attached);
        if (current && configure_on_commit)
            wl_event_source_timer_update(current->timer, 200);
        if (current && last_acked && later_next < later_count && wl_shm_buffer_get_width(buffer) == forced_width) {
            if (later_count == 1) // maximized: step only after 500 ms without a commit, so the forced size stays up
                wl_event_source_timer_update(current->timer, 500);
            else {
                uint32_t step = later_steps[later_next++];
                send_forced_size(current, step ? forced_width : 0, step ? forced_height : 0, step);
            }
        }
    }
    else {
        printf("COMMIT-NOBUF\n"); // a commit without a new shm attach (for example the restore after an unmaximize)
        fflush(stdout);
    }
    attached = NULL;
}
static void surface_damage(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void surface_frame(struct wl_client *c, struct wl_resource *r, uint32_t callback) {
    struct wl_resource *cb = wl_resource_create(c, &wl_callback_interface, 1, callback);
    wl_callback_send_done(cb, 0);
    wl_resource_destroy(cb);
}
static void surface_region(struct wl_client *c, struct wl_resource *r, struct wl_resource *region) {}
static void surface_int(struct wl_client *c, struct wl_resource *r, int32_t value) {}
static const struct wl_surface_interface surface_impl = {
    .destroy = destroy_request, .attach = surface_attach, .damage = surface_damage, .frame = surface_frame,
    .set_opaque_region = surface_region, .set_input_region = surface_region, .commit = surface_commit,
    .set_buffer_transform = surface_int, .set_buffer_scale = surface_int, .damage_buffer = surface_damage,
};

static void region_rect(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
static const struct wl_region_interface region_impl = {destroy_request, region_rect, region_rect};

static void create_surface(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *s = wl_resource_create(c, &wl_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(s, &surface_impl, NULL, NULL);
}
static void create_region(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *s = wl_resource_create(c, &wl_region_interface, 1, id);
    wl_resource_set_implementation(s, &region_impl, NULL, NULL);
}
static const struct wl_compositor_interface compositor_impl = {create_surface, create_region};
static void bind_compositor(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wl_compositor_interface, version, id);
    wl_resource_set_implementation(r, &compositor_impl, NULL, NULL);
}

static void bind_output(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wl_output_interface, version, id);
    wl_resource_set_implementation(r, &(struct wl_output_interface){destroy_request}, NULL, NULL);
    wl_output_send_geometry(r, 0, 0, 500, 300, WL_OUTPUT_SUBPIXEL_UNKNOWN, "test", "output", WL_OUTPUT_TRANSFORM_NORMAL);
    wl_output_send_mode(r, WL_OUTPUT_MODE_CURRENT | WL_OUTPUT_MODE_PREFERRED, 1920, 1080, 60000);
    if (version >= 2) {
        wl_output_send_scale(r, 1);
        wl_output_send_done(r);
    }
}

static void toplevel_destroyed(struct wl_resource *r) {
    struct toplevel *t = wl_resource_get_user_data(r);
    if (t->timer)
        wl_event_source_remove(t->timer);
    if (current == t)
        current = NULL;
    free(t);
}
static void toplevel_set_minimized(struct wl_client *c, struct wl_resource *r) {
    struct toplevel *t = wl_resource_get_user_data(r);
    if (t->phase == 0)
        return;
    t->phase = 2;
    send_state(t, 1);
    printf("SUSPENDED\n");
    fflush(stdout);
    wl_event_source_timer_update(t->timer, 3000);
}
static void toplevel_parent(struct wl_client *c, struct wl_resource *r, struct wl_resource *p) {}
static void toplevel_string(struct wl_client *c, struct wl_resource *r, const char *s) {}
static void toplevel_menu(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial,
                          int32_t x, int32_t y) {}
static void toplevel_move(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial) {}
static void toplevel_resize(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial,
                            uint32_t edges) {}
static void toplevel_size(struct wl_client *c, struct wl_resource *r, int32_t w, int32_t h) {}
static void toplevel_fullscreen(struct wl_client *c, struct wl_resource *r, struct wl_resource *output) {}
static const struct xdg_toplevel_interface toplevel_impl = {
    .destroy = destroy_request, .set_parent = toplevel_parent, .set_title = toplevel_string,
    .set_app_id = toplevel_string, .show_window_menu = toplevel_menu, .move = toplevel_move,
    .resize = toplevel_resize, .set_max_size = toplevel_size, .set_min_size = toplevel_size,
    .set_maximized = noop, .unset_maximized = noop, .set_fullscreen = toplevel_fullscreen,
    .unset_fullscreen = noop, .set_minimized = toplevel_set_minimized,
};

static void xdg_surface_get_toplevel(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct toplevel *t = calloc(1, sizeof *t);
    t->surface = r;
    t->toplevel = wl_resource_create(c, &xdg_toplevel_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(t->toplevel, &toplevel_impl, t, toplevel_destroyed);
    t->timer = wl_event_loop_add_timer(wl_display_get_event_loop(display), timer_fired, t);
    wl_resource_set_user_data(r, t);
    current = t;
    send_state(t, 0);
}
static void xdg_surface_ack(struct wl_client *c, struct wl_resource *r, uint32_t serial) {
    struct toplevel *t = wl_resource_get_user_data(r);
    if (serial == last_serial)
        last_acked = 1;
    if (t != NULL && t->phase == 0) {
        t->phase = 1;
        if (release_buffers) {
            configure_on_commit = 1;
        } else if (forced_width > 0) {
            send_forced_size(t, forced_width, forced_height, forced_state);
        } else
            wl_event_source_timer_update(t->timer, 2000);
    } else if (t != NULL && later_count >= 1 && last_acked && later_next < later_count)
        wl_event_source_timer_update(t->timer, 500); // a step that leaves the size unchanged gets no commit; maximized restarts this on every commit
}
static void xdg_surface_geometry(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w,
                                 int32_t h) {}
static const struct xdg_surface_interface xdg_surface_impl = {
    .destroy = destroy_request, .get_toplevel = xdg_surface_get_toplevel, .get_popup = NULL,
    .set_window_geometry = xdg_surface_geometry, .ack_configure = xdg_surface_ack,
};

static void wm_get_xdg_surface(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *surface) {
    struct wl_resource *s = wl_resource_create(c, &xdg_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(s, &xdg_surface_impl, NULL, NULL);
}
static void wm_pong(struct wl_client *c, struct wl_resource *r, uint32_t serial) {}
static const struct xdg_wm_base_interface wm_impl = {
    .destroy = destroy_request, .create_positioner = NULL, .get_xdg_surface = wm_get_xdg_surface, .pong = wm_pong,
};
static void bind_wm(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &xdg_wm_base_interface, version, id);
    wl_resource_set_implementation(r, &wm_impl, NULL, NULL);
}

int main(int argc, char **argv) {
    if (argc != 2 && argc != 5) {
        fprintf(stderr, "usage: %s <socket name> [<width> <height> "
                        "maximized|maximized-stay|maximized-release|sequence|fullscreen|plain]\n", argv[0]);
        return 2;
    }
    if (argc == 5) {
        forced_width = atoi(argv[2]);
        forced_height = atoi(argv[3]);
        static const uint32_t unmaximize[] = {0}, sequence[] = {XDG_TOPLEVEL_STATE_FULLSCREEN,
                                                                 XDG_TOPLEVEL_STATE_MAXIMIZED, 0};
        release_buffers = !strcmp(argv[4], "maximized-release");
        forced_state = release_buffers || !strcmp(argv[4], "maximized") || !strcmp(argv[4], "maximized-stay") ||
                       !strcmp(argv[4], "sequence") ? XDG_TOPLEVEL_STATE_MAXIMIZED
                       : !strcmp(argv[4], "fullscreen") ? XDG_TOPLEVEL_STATE_FULLSCREEN : 0;
        if (!strcmp(argv[4], "maximized")) {
            later_steps = unmaximize;
            later_count = 1;
        } else if (!strcmp(argv[4], "sequence")) {
            later_steps = sequence;
            later_count = 3;
        }
    }
    display = wl_display_create();
    if (!display || wl_display_add_socket(display, argv[1]) != 0) {
        fprintf(stderr, "cannot create the socket %s (is XDG_RUNTIME_DIR set?)\n", argv[1]);
        return 2;
    }
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_compositor);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 6, NULL, bind_wm);
    printf("LISTENING\n");
    fflush(stdout);
    wl_display_run(display);
    return 0;
}
