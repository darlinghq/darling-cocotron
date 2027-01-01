// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Developers
// A minimal Wayland compositor for tests/appkit-wayland-stale-configure.sh. It offers wl_compositor, wl_shm, one wl_output and
// xdg_wm_base, shows nothing, and acts as a compositor with limits on the width of a window does:
//  - it holds back the frame callback of a buffer 92 pixels wide until 100 ms after the client has set the size limits next,
//    so that the client cannot commit its next size before then;
//  - when the client sets the size limits of the toplevel (as it does whenever the window is resized) while the last buffer it
//    committed is 92 pixels wide (a window 80 points wide with the client-side frame, 12 points wider than the window) it
//    configures the toplevel 126 wide, a window 114 wide: the answer to that older state, before it has seen anything of the
//    new size;
//  - when it receives a buffer 462 pixels wide (a window 450 wide) it answers it at once with a configure for a window 320x250,
//    before it sends the frame callback of the buffer: the size is not one it shows;
//  - when the client sets the size limits while its last buffer is 342 pixels wide (a window 330 wide) it configures the
//    toplevel at that size. The client is free to commit then, so it receives the configure after it has committed its next
//    size, which the compositor had not seen.
// It prints "BUFFER <width> <height>" for every buffer the client commits. Usage: wayland-stale-configure-server <socket name>
// Build: cc wayland-stale-configure-server.c xdg-shell-server.c -lwayland-server (xdg-shell-server-protocol.h and
// xdg-shell-server.c come from wayland-scanner server-header and private-code on xdg-shell.xml)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-server.h>

#include "xdg-shell-server-protocol.h"

static struct wl_display *display;
static struct wl_resource *toplevel_surface, *toplevel;
static int last_width, last_height;
static struct wl_event_source *release_timer;
static int held_back;

static void configure(int width, int height) {
    struct wl_array states;
    wl_array_init(&states);
    xdg_toplevel_send_configure(toplevel, width, height, &states);
    xdg_surface_send_configure(toplevel_surface, wl_display_next_serial(display));
    wl_array_release(&states);
    wl_display_flush_clients(display);
}

static void noop(struct wl_client *client, struct wl_resource *resource) {}
static void destroy_request(struct wl_client *client, struct wl_resource *resource) { wl_resource_destroy(resource); }

static struct wl_resource *attached;
static void surface_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *b, int32_t x, int32_t y) {
    attached = b;
}
static void surface_damage(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
// The frame callbacks are answered when the commit they came with has been handled.
#define MAX_CALLBACKS 8
static struct wl_resource *callbacks[MAX_CALLBACKS];
static int callback_count;
static void surface_frame(struct wl_client *c, struct wl_resource *r, uint32_t callback) {
    struct wl_resource *cb = wl_resource_create(c, &wl_callback_interface, 1, callback);
    if (callback_count < MAX_CALLBACKS)
        callbacks[callback_count++] = cb;
}
static void surface_region(struct wl_client *c, struct wl_resource *r, struct wl_resource *region) {}
static void surface_int(struct wl_client *c, struct wl_resource *r, int32_t value) {}
static void send_callbacks(void) {
    for (int i = 0; i < callback_count; i++) {
        wl_callback_send_done(callbacks[i], 0);
        wl_resource_destroy(callbacks[i]);
    }
    callback_count = 0;
    held_back = 0;
    wl_display_flush_clients(display);
}
static int release_callbacks(void *data) {
    send_callbacks();
    return 0;
}
static void surface_commit(struct wl_client *c, struct wl_resource *r) {
    if (attached != NULL) {
        struct wl_shm_buffer *buffer = wl_shm_buffer_get(attached);
        if (buffer != NULL) {
            int width = wl_shm_buffer_get_width(buffer), height = wl_shm_buffer_get_height(buffer);
            last_width = width;
            last_height = height;
            printf("BUFFER %d %d\n", width, height);
            fflush(stdout);
            if (width == 462 && toplevel != NULL)
                configure(332, 290);
        }
        wl_buffer_send_release(attached);
        attached = NULL;
    }
    if (last_width == 92)
        held_back = 1; // until the client sets its next size limits
    else
        send_callbacks();
}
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

static void toplevel_parent(struct wl_client *c, struct wl_resource *r, struct wl_resource *p) {}
static void toplevel_string(struct wl_client *c, struct wl_resource *r, const char *s) {}
static void toplevel_menu(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial,
                          int32_t x, int32_t y) {}
static void toplevel_move(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial) {}
static void toplevel_resize(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial,
                            uint32_t edges) {}
static void toplevel_size(struct wl_client *c, struct wl_resource *r, int32_t w, int32_t h) {
    if (toplevel != NULL && last_width == 92 && held_back) {
        configure(126, last_height);
        wl_event_source_timer_update(release_timer, 100);
    } else if (toplevel != NULL && last_width == 342) {
        configure(last_width, last_height);
        printf("STALE %d %d\n", last_width, last_height);
        fflush(stdout);
    }
}
static void toplevel_fullscreen(struct wl_client *c, struct wl_resource *r, struct wl_resource *output) {}
static const struct xdg_toplevel_interface toplevel_impl = {
    .destroy = destroy_request, .set_parent = toplevel_parent, .set_title = toplevel_string,
    .set_app_id = toplevel_string, .show_window_menu = toplevel_menu, .move = toplevel_move,
    .resize = toplevel_resize, .set_max_size = toplevel_size, .set_min_size = toplevel_size,
    .set_maximized = noop, .unset_maximized = noop, .set_fullscreen = toplevel_fullscreen,
    .unset_fullscreen = noop, .set_minimized = noop,
};

static void xdg_surface_get_toplevel(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    toplevel_surface = r;
    toplevel = wl_resource_create(c, &xdg_toplevel_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(toplevel, &toplevel_impl, NULL, NULL);
    configure(0, 0);
}
static void xdg_surface_ack(struct wl_client *c, struct wl_resource *r, uint32_t serial) {}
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
static void wm_create_positioner(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    wl_resource_create(c, &xdg_positioner_interface, wl_resource_get_version(r), id);
}
static const struct xdg_wm_base_interface wm_impl = {
    .destroy = destroy_request, .create_positioner = wm_create_positioner, .get_xdg_surface = wm_get_xdg_surface,
    .pong = wm_pong,
};
static void bind_wm(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &xdg_wm_base_interface, version, id);
    wl_resource_set_implementation(r, &wm_impl, NULL, NULL);
}

static struct wl_listener client_destroyed;
static void client_gone(struct wl_listener *listener, void *data) {
    printf("END\n");
    fflush(stdout);
    wl_display_terminate(display);
}
static void client_created(struct wl_listener *listener, void *data) {
    client_destroyed.notify = client_gone;
    wl_client_add_destroy_listener(data, &client_destroyed);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <socket name>\n", argv[0]);
        return 2;
    }
    display = wl_display_create();
    if (!display || wl_display_add_socket(display, argv[1]) != 0) {
        fprintf(stderr, "cannot create the socket %s (is XDG_RUNTIME_DIR set?)\n", argv[1]);
        return 2;
    }
    struct wl_listener created = {.notify = client_created};
    wl_display_add_client_created_listener(display, &created);
    struct wl_event_loop *loop = wl_display_get_event_loop(display);
    release_timer = wl_event_loop_add_timer(loop, release_callbacks, NULL);
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_compositor);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 6, NULL, bind_wm);
    printf("LISTENING\n");
    fflush(stdout);
    wl_display_run(display);
    return 0;
}
