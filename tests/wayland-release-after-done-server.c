// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Developers
// A minimal Wayland compositor for tests/appkit-wayland-release-after-done.sh. It offers wl_compositor, wl_shm, linux-dmabuf
// (version 4, with feedback), one wl_output and xdg_wm_base, shows nothing, and answers a window's buffers the way sway does:
//  - it sends the frame callbacks of a commit 20 ms after the commit, and releases the buffer that commit replaced 8 ms after
//    that, so the client holds both of its buffers when it is told the frame is done;
//  - like every compositor it registers a wl_surface.frame request with the next commit: a request that no commit follows is
//    never answered.
// It prints "BUFFER <width> <height> <dmabuf|shm>" for every buffer a client commits and "END <dmabuf buffers>" when the client
// is gone. Usage: wayland-release-after-done-server <socket name>
// Build: cc wayland-release-after-done-server.c xdg-shell-server.c linux-dmabuf-v1-server.c -lwayland-server (the headers and
// sources come from wayland-scanner server-header and private-code on xdg-shell.xml and linux-dmabuf-v1.xml)
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-server.h>

#include "linux-dmabuf-v1-server-protocol.h"
#include "xdg-shell-server-protocol.h"

static struct wl_display *display;
static struct wl_resource *toplevel_surface, *toplevel;
static struct wl_event_source *done_timer, *release_timer;
static int dmabuf_buffers;

struct buffer {
    int width, height;
    int dmabuf;
};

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

#define MAX_CALLBACKS 8
// The frame requests made since the last commit, and the callbacks of the last commit.
static struct wl_resource *requested[MAX_CALLBACKS], *committed[MAX_CALLBACKS];
static int requested_count, committed_count;
static struct wl_resource *attached, *held, *replaced, *to_release;

static void surface_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *b, int32_t x, int32_t y) {
    attached = b;
}
static void surface_damage(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void surface_frame(struct wl_client *c, struct wl_resource *r, uint32_t callback) {
    struct wl_resource *cb = wl_resource_create(c, &wl_callback_interface, 1, callback);
    if (requested_count < MAX_CALLBACKS)
        requested[requested_count++] = cb;
}
static void surface_region(struct wl_client *c, struct wl_resource *r, struct wl_resource *region) {}
static void surface_int(struct wl_client *c, struct wl_resource *r, int32_t value) {}

static int send_done(void *data) {
    for (int i = 0; i < committed_count; i++) {
        wl_callback_send_done(committed[i], 0);
        wl_resource_destroy(committed[i]);
    }
    committed_count = 0;
    wl_display_flush_clients(display);
    // The buffer a commit replaced is released after the frame callback of that commit, not before.
    to_release = replaced;
    replaced = NULL;
    wl_event_source_timer_update(release_timer, 8);
    return 0;
}
static int send_release(void *data) {
    if (to_release != NULL) {
        wl_buffer_send_release(to_release);
        to_release = NULL;
        wl_display_flush_clients(display);
    }
    return 0;
}

static void surface_commit(struct wl_client *c, struct wl_resource *r) {
    if (attached != NULL) {
        int width, height, dmabuf = 0;
        struct wl_shm_buffer *shm = wl_shm_buffer_get(attached);
        if (shm != NULL) {
            width = wl_shm_buffer_get_width(shm);
            height = wl_shm_buffer_get_height(shm);
        } else {
            struct buffer *buffer = wl_resource_get_user_data(attached);
            width = buffer->width;
            height = buffer->height;
            dmabuf = 1;
        }
        printf("BUFFER %d %d %s\n", width, height, dmabuf ? "dmabuf" : "shm");
        fflush(stdout);
        if (held != NULL && held != attached)
            replaced = held;
        held = attached;
        attached = NULL;
    }
    memcpy(committed, requested, sizeof(requested));
    committed_count = requested_count;
    requested_count = 0;
    wl_event_source_timer_update(done_timer, 20);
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
static void toplevel_size(struct wl_client *c, struct wl_resource *r, int32_t w, int32_t h) {}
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

// ---- zwp_linux_dmabuf_v1: buffers are accepted without being imported; nothing is ever read from them.

static const struct wl_buffer_interface buffer_impl = {.destroy = destroy_request};
static void buffer_gone(struct wl_resource *r) {
    struct buffer *buffer = wl_resource_get_user_data(r);
    if (held == r) held = NULL;
    if (replaced == r) replaced = NULL;
    if (to_release == r) to_release = NULL;
    if (attached == r) attached = NULL;
    free(buffer);
}
static void params_add(struct wl_client *c, struct wl_resource *r, int fd, uint32_t plane, uint32_t offset,
                       uint32_t stride, uint32_t hi, uint32_t lo) {
    if (fd >= 0)
        close(fd);
}
static void params_create_immed(struct wl_client *c, struct wl_resource *r, uint32_t id, int32_t width, int32_t height,
                                uint32_t format, uint32_t flags) {
    struct buffer *buffer = calloc(1, sizeof(*buffer));
    buffer->width = width;
    buffer->height = height;
    buffer->dmabuf = 1;
    dmabuf_buffers++;
    struct wl_resource *b = wl_resource_create(c, &wl_buffer_interface, 1, id);
    wl_resource_set_implementation(b, &buffer_impl, buffer, buffer_gone);
}
static void params_create(struct wl_client *c, struct wl_resource *r, int32_t width, int32_t height, uint32_t format,
                          uint32_t flags) {
    zwp_linux_buffer_params_v1_send_failed(r);
}
static const struct zwp_linux_buffer_params_v1_interface params_impl = {
    .destroy = destroy_request, .add = params_add, .create = params_create, .create_immed = params_create_immed,
};
static void dmabuf_create_params(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *params = wl_resource_create(c, &zwp_linux_buffer_params_v1_interface, 4, id);
    wl_resource_set_implementation(params, &params_impl, NULL, NULL);
}
static const struct zwp_linux_dmabuf_feedback_v1_interface feedback_impl = {.destroy = destroy_request};
// One entry: DRM_FORMAT_ARGB8888 and DRM_FORMAT_XRGB8888, linear (a native-endian fourcc, four bytes of padding, a modifier).
static const uint8_t format_table[][16] = {{'A', 'R', '2', '4'}, {'X', 'R', '2', '4'}};
static void send_feedback(struct wl_resource *feedback) {
    int fd = memfd_create("dmabuf-feedback", MFD_CLOEXEC);
    if (fd >= 0 && write(fd, format_table, sizeof(format_table)) == (ssize_t) sizeof(format_table)) {
        zwp_linux_dmabuf_feedback_v1_send_format_table(feedback, fd, sizeof(format_table));
        struct wl_array indices;
        wl_array_init(&indices);
        for (uint16_t i = 0; i < 2; i++)
            memcpy(wl_array_add(&indices, sizeof(i)), &i, sizeof(i));
        zwp_linux_dmabuf_feedback_v1_send_tranche_formats(feedback, &indices);
        wl_array_release(&indices);
        zwp_linux_dmabuf_feedback_v1_send_tranche_done(feedback);
    }
    if (fd >= 0)
        close(fd);
    zwp_linux_dmabuf_feedback_v1_send_done(feedback);
}
static void dmabuf_get_feedback(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *feedback = wl_resource_create(c, &zwp_linux_dmabuf_feedback_v1_interface, 1, id);
    wl_resource_set_implementation(feedback, &feedback_impl, NULL, NULL);
    send_feedback(feedback);
}
static void dmabuf_get_surface_feedback(struct wl_client *c, struct wl_resource *r, uint32_t id,
                                        struct wl_resource *surface) {
    dmabuf_get_feedback(c, r, id);
}
static const struct zwp_linux_dmabuf_v1_interface dmabuf_impl = {
    .destroy = destroy_request, .create_params = dmabuf_create_params, .get_default_feedback = dmabuf_get_feedback,
    .get_surface_feedback = dmabuf_get_surface_feedback,
};
static void bind_dmabuf(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &zwp_linux_dmabuf_v1_interface, version, id);
    wl_resource_set_implementation(r, &dmabuf_impl, NULL, NULL);
}

static struct wl_listener client_destroyed;
static void client_gone(struct wl_listener *listener, void *data) {
    printf("END %d\n", dmabuf_buffers);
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
    done_timer = wl_event_loop_add_timer(loop, send_done, NULL);
    release_timer = wl_event_loop_add_timer(loop, send_release, NULL);
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_compositor);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 6, NULL, bind_wm);
    wl_global_create(display, &zwp_linux_dmabuf_v1_interface, 4, NULL, bind_dmabuf);
    printf("LISTENING\n");
    fflush(stdout);
    wl_display_run(display);
    return 0;
}
