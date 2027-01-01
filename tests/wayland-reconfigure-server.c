// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Marco Rolappe
// A minimal Wayland compositor for tests/appkit-wayland-reconfigure-during-resize.sh. It offers wl_compositor, wl_shm, one
// wl_output and xdg_wm_base, and shows nothing. The client asks for a configure through the title of the toplevel:
// "configure <width> <height>" is answered with a configure of that size in the resizing state.
// For every buffer the client commits it prints "BUFFER <width> <height> BLANK" when the pixel at three quarters of the
// width and half of the height is zero (nothing was drawn there), "DRAWN" otherwise.
// Usage: wayland-reconfigure-server <socket name>
// Build: cc wayland-reconfigure-server.c xdg-shell-server.c -lwayland-server (xdg-shell-server-protocol.h and
// xdg-shell-server.c come from wayland-scanner server-header and private-code on xdg-shell.xml)
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-server.h>

#include "xdg-shell-server-protocol.h"

static struct wl_display *display;
static struct wl_resource *toplevel_surface, *toplevel;

static void configure(int width, int height, int resizing) {
    struct wl_array states;
    wl_array_init(&states);
    if (resizing)
        *(uint32_t *) wl_array_add(&states, sizeof(uint32_t)) = XDG_TOPLEVEL_STATE_RESIZING;
    xdg_toplevel_send_configure(toplevel, width, height, &states);
    xdg_surface_send_configure(toplevel_surface, wl_display_next_serial(display));
    wl_array_release(&states);
    wl_display_flush_clients(display);
}

static void noop(struct wl_client *client, struct wl_resource *resource) {}
static void destroy_request(struct wl_client *client, struct wl_resource *resource) { wl_resource_destroy(resource); }

static struct wl_resource *attached, *frame_callback;
static void surface_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *b, int32_t x, int32_t y) {
    attached = b;
}
static void surface_damage(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void surface_frame(struct wl_client *c, struct wl_resource *r, uint32_t callback) {
    frame_callback = wl_resource_create(c, &wl_callback_interface, 1, callback);
}
static void surface_region(struct wl_client *c, struct wl_resource *r, struct wl_resource *region) {}
static void surface_int(struct wl_client *c, struct wl_resource *r, int32_t value) {}
static void surface_commit(struct wl_client *c, struct wl_resource *r) {
    if (attached != NULL) {
        struct wl_shm_buffer *buffer = wl_shm_buffer_get(attached);
        if (buffer != NULL) {
            int width = wl_shm_buffer_get_width(buffer), height = wl_shm_buffer_get_height(buffer);
            wl_shm_buffer_begin_access(buffer);
            const uint8_t *data = wl_shm_buffer_get_data(buffer);
            uint32_t pixel;
            memcpy(&pixel, data + (size_t) (height / 2) * wl_shm_buffer_get_stride(buffer) + (size_t) (width * 3 / 4) * 4,
                   sizeof(pixel));
            wl_shm_buffer_end_access(buffer);
            // Only a change is printed: the client commits the same frame many times.
            static char last[64];
            char line[64];
            snprintf(line, sizeof(line), "BUFFER %d %d %s", width, height, pixel == 0 ? "BLANK" : "DRAWN");
            if (strcmp(line, last) != 0) {
                puts(line);
                fflush(stdout);
                strcpy(last, line);
            }
        }
        wl_buffer_send_release(attached);
        attached = NULL;
    }
    if (frame_callback != NULL) {
        wl_callback_send_done(frame_callback, 0);
        wl_resource_destroy(frame_callback);
        frame_callback = NULL;
    }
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
static void toplevel_app_id(struct wl_client *c, struct wl_resource *r, const char *s) {}
static void toplevel_title(struct wl_client *c, struct wl_resource *r, const char *title) {
    int width, height;
    if (sscanf(title, "configure %d %d", &width, &height) == 2 && toplevel != NULL) {
        printf("CONFIGURE %d %d\n", width, height);
        fflush(stdout);
        configure(width, height, 1);
    }
}
static void toplevel_menu(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial,
                          int32_t x, int32_t y) {}
static void toplevel_move(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial) {}
static void toplevel_resize(struct wl_client *c, struct wl_resource *r, struct wl_resource *seat, uint32_t serial,
                            uint32_t edges) {}
static void toplevel_size(struct wl_client *c, struct wl_resource *r, int32_t w, int32_t h) {}
static void toplevel_fullscreen(struct wl_client *c, struct wl_resource *r, struct wl_resource *output) {}
static const struct xdg_toplevel_interface toplevel_impl = {
    .destroy = destroy_request, .set_parent = toplevel_parent, .set_title = toplevel_title,
    .set_app_id = toplevel_app_id, .show_window_menu = toplevel_menu, .move = toplevel_move,
    .resize = toplevel_resize, .set_max_size = toplevel_size, .set_min_size = toplevel_size,
    .set_maximized = noop, .unset_maximized = noop, .set_fullscreen = toplevel_fullscreen,
    .unset_fullscreen = noop, .set_minimized = noop,
};

static void xdg_surface_get_toplevel(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    toplevel_surface = r;
    toplevel = wl_resource_create(c, &xdg_toplevel_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(toplevel, &toplevel_impl, NULL, NULL);
    configure(0, 0, 0);
}
static void xdg_surface_popup(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *parent,
                              struct wl_resource *positioner) {}
static void xdg_surface_geometry(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void xdg_surface_ack(struct wl_client *c, struct wl_resource *r, uint32_t serial) {}
static const struct xdg_surface_interface xdg_surface_impl = {
    destroy_request, xdg_surface_get_toplevel, xdg_surface_popup, xdg_surface_geometry, xdg_surface_ack,
};

static void wm_base_positioner(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    wl_resource_create(c, &xdg_positioner_interface, wl_resource_get_version(r), id);
}
static void wm_base_get_xdg_surface(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *surface) {
    struct wl_resource *s = wl_resource_create(c, &xdg_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(s, &xdg_surface_impl, NULL, NULL);
}
static void wm_base_pong(struct wl_client *c, struct wl_resource *r, uint32_t serial) {}
static const struct xdg_wm_base_interface wm_base_impl = {
    destroy_request, wm_base_positioner, wm_base_get_xdg_surface, wm_base_pong,
};
static void bind_wm_base(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &xdg_wm_base_interface, version, id);
    wl_resource_set_implementation(r, &wm_base_impl, NULL, NULL);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <socket name>\n", argv[0]);
        return 2;
    }
    display = wl_display_create();
    if (wl_display_add_socket(display, argv[1]) != 0) {
        perror("wl_display_add_socket");
        return 1;
    }
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_compositor);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 2, NULL, bind_wm_base);
    printf("LISTENING\n");
    fflush(stdout);
    wl_display_run(display);
    return 0;
}
