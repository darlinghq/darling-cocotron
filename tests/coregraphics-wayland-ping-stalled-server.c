// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Developers
#include <wayland-server.h>
#include <wayland-server-protocol.h>
#include "xdg-shell-server.h"
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define MAX_WM_BASES 8
static const uint32_t kPingSerial = 0x12345678u;
static struct wl_display *display;
static const char *sync_dir;
static struct wl_resource *wm_bases[MAX_WM_BASES], *toplevel_xs, *toplevel_res;
static int wm_base_count, sent_ping, unblocked, wm_bases_at_stall, pong_while_stalled, ack_during_stall, ack_after_unblock, popup_ack;
static unsigned wm_pong_mask, expected_pong_mask;
static struct wl_event_source *tick_timer, *post_pong_timer, *timeout_timer;

static int has_file(const char *name) {
    char path[512];
    snprintf(path, sizeof(path), "%s/%s", sync_dir, name);
    return access(path, F_OK) == 0;
}
static void touch_file(const char *name) {
    char path[512];
    snprintf(path, sizeof(path), "%s/%s", sync_dir, name);
    int fd = open(path, O_CREAT | O_WRONLY, 0600);
    if (fd >= 0) close(fd);
}
static void destroy_res(struct wl_client *c, struct wl_resource *r) { (void) c; wl_resource_destroy(r); }
static void noop_res(struct wl_client *c, struct wl_resource *r) { (void) c; (void) r; }
static void noop_obj(struct wl_client *c, struct wl_resource *r, struct wl_resource *o) { (void) c; (void) r; (void) o; }
static void noop_str(struct wl_client *c, struct wl_resource *r, const char *s) { (void) c; (void) r; (void) s; }
static void noop_u32(struct wl_client *c, struct wl_resource *r, uint32_t u) { (void) c; (void) r; (void) u; }
static void noop_i32(struct wl_client *c, struct wl_resource *r, int32_t v) { (void) c; (void) r; (void) v; }
static void noop_2i(struct wl_client *c, struct wl_resource *r, int32_t a, int32_t b) { (void) c; (void) r; (void) a; (void) b; }
static void noop_4i(struct wl_client *c, struct wl_resource *r, int32_t a, int32_t b, int32_t w, int32_t h) { (void) c; (void) r; (void) a; (void) b; (void) w; (void) h; }
static void tl_menu(struct wl_client *c, struct wl_resource *r, struct wl_resource *s, uint32_t ser, int32_t x, int32_t y) { (void) c; (void) r; (void) s; (void) ser; (void) x; (void) y; }
static void tl_move(struct wl_client *c, struct wl_resource *r, struct wl_resource *s, uint32_t ser) { (void) c; (void) r; (void) s; (void) ser; }
static void tl_resize(struct wl_client *c, struct wl_resource *r, struct wl_resource *s, uint32_t ser, uint32_t e) { (void) c; (void) r; (void) s; (void) ser; (void) e; }
static void popup_reposition(struct wl_client *c, struct wl_resource *r, struct wl_resource *pos, uint32_t tok) { (void) c; (void) r; (void) pos; (void) tok; }
static void surf_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *b, int32_t x, int32_t y) { (void) c; (void) r; (void) b; (void) x; (void) y; }

static const struct xdg_toplevel_interface toplevel_impl = {
    .destroy = destroy_res, .set_parent = noop_obj, .set_title = noop_str, .set_app_id = noop_str,
    .show_window_menu = tl_menu, .move = tl_move, .resize = tl_resize, .set_max_size = noop_2i,
    .set_min_size = noop_2i, .set_maximized = noop_res, .unset_maximized = noop_res,
    .set_fullscreen = noop_obj, .unset_fullscreen = noop_res, .set_minimized = noop_res,
};
static const struct xdg_positioner_interface positioner_impl = {
    .destroy = destroy_res, .set_size = noop_2i, .set_anchor_rect = noop_4i, .set_anchor = noop_u32,
    .set_gravity = noop_u32, .set_constraint_adjustment = noop_u32, .set_offset = noop_2i,
    .set_reactive = noop_res, .set_parent_size = noop_2i, .set_parent_configure = noop_u32,
};
static const struct xdg_popup_interface popup_impl = { .destroy = destroy_res, .grab = tl_move, .reposition = popup_reposition };

static void xs_get_toplevel(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    toplevel_xs = r;
    toplevel_res = wl_resource_create(c, &xdg_toplevel_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(toplevel_res, &toplevel_impl, NULL, NULL);
    struct wl_array states;
    wl_array_init(&states);
    xdg_toplevel_send_configure(toplevel_res, 320, 240, &states);
    wl_array_release(&states);
    xdg_surface_send_configure(r, 101);
}
static void xs_get_popup(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *parent, struct wl_resource *pos) {
    (void) parent; (void) pos;
    struct wl_resource *p = wl_resource_create(c, &xdg_popup_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(p, &popup_impl, NULL, NULL);
    wl_resource_post_event(p, XDG_POPUP_CONFIGURE, 10, 20, 120, 80);
    xdg_surface_send_configure(r, 303);
}
static void xs_ack(struct wl_client *c, struct wl_resource *r, uint32_t serial) {
    (void) c; (void) r;
    if (serial == 101) touch_file("configured");
    else if (serial == 202) { if (!unblocked) ack_during_stall = 1; else ack_after_unblock = 1; }
    else if (serial == 303) { popup_ack = 1; touch_file("popup_acked"); }
}
static const struct xdg_surface_interface xdg_surface_impl = {
    .destroy = destroy_res, .get_toplevel = xs_get_toplevel, .get_popup = xs_get_popup, .set_window_geometry = noop_4i, .ack_configure = xs_ack,
};
static void wm_pos(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *p = wl_resource_create(c, &xdg_positioner_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(p, &positioner_impl, NULL, NULL);
}
static void wm_surf(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *s) {
    (void) s;
    struct wl_resource *xs = wl_resource_create(c, &xdg_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(xs, &xdg_surface_impl, NULL, NULL);
}
static void wm_pong(struct wl_client *c, struct wl_resource *r, uint32_t serial) {
    (void) c;
    if (serial != kPingSerial || unblocked) return;
    for (int i = 0; i < wm_base_count; i++) if (wm_bases[i] == r) wm_pong_mask |= (1u << i);
    if (expected_pong_mask != 0 && (wm_pong_mask & expected_pong_mask) == expected_pong_mask && !pong_while_stalled) {
        pong_while_stalled = 1;
        wl_event_source_timer_update(post_pong_timer, 100);
    }
}
static void wm_destroyed(struct wl_resource *r) {
    for (int i = 0; i < wm_base_count; i++) if (wm_bases[i] == r) wm_bases[i] = NULL;
}
static const struct xdg_wm_base_interface wm_impl = { .destroy = destroy_res, .create_positioner = wm_pos, .get_xdg_surface = wm_surf, .pong = wm_pong };
static void bind_wm(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    (void) data;
    struct wl_resource *r = wl_resource_create(c, &xdg_wm_base_interface, version, id);
    wl_resource_set_implementation(r, &wm_impl, NULL, wm_destroyed);
    if (wm_base_count < MAX_WM_BASES) wm_bases[wm_base_count++] = r;
}
static void surf_frame(struct wl_client *c, struct wl_resource *r, uint32_t cb) {
    (void) r;
    struct wl_resource *res = wl_resource_create(c, &wl_callback_interface, 1, cb);
    wl_callback_send_done(res, 0);
    wl_resource_destroy(res);
}
static const struct wl_surface_interface surface_impl = {
    .destroy = destroy_res, .attach = surf_attach, .damage = noop_4i, .frame = surf_frame,
    .set_opaque_region = noop_obj, .set_input_region = noop_obj, .commit = noop_res,
    .set_buffer_transform = noop_i32, .set_buffer_scale = noop_i32, .damage_buffer = noop_4i,
};
static const struct wl_region_interface region_impl = { .destroy = destroy_res, .add = noop_4i, .subtract = noop_4i };
static void comp_surf(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *s = wl_resource_create(c, &wl_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(s, &surface_impl, NULL, NULL);
}
static void comp_reg(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *reg = wl_resource_create(c, &wl_region_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(reg, &region_impl, NULL, NULL);
}
static const struct wl_compositor_interface compositor_impl = { .create_surface = comp_surf, .create_region = comp_reg };
static void bind_comp(struct wl_client *c, void *d, uint32_t v, uint32_t id) {
    (void) d;
    struct wl_resource *r = wl_resource_create(c, &wl_compositor_interface, v, id);
    wl_resource_set_implementation(r, &compositor_impl, NULL, NULL);
}
static const struct wl_output_interface output_impl = { .release = destroy_res };
static void bind_output(struct wl_client *c, void *d, uint32_t v, uint32_t id) {
    (void) d;
    struct wl_resource *r = wl_resource_create(c, &wl_output_interface, v, id);
    wl_resource_set_implementation(r, &output_impl, NULL, NULL);
    wl_output_send_geometry(r, 0, 0, 100, 100, WL_OUTPUT_SUBPIXEL_UNKNOWN, "test", "out", WL_OUTPUT_TRANSFORM_NORMAL);
    wl_output_send_mode(r, WL_OUTPUT_MODE_CURRENT, 1280, 800, 60000);
    if (v >= 2) { wl_output_send_scale(r, 1); wl_output_send_done(r); }
}

static int on_post_pong(void *data) { (void) data; unblocked = 1; touch_file("unblock"); return 0; }
static int on_timeout(void *data) { (void) data; wl_display_terminate(display); return 0; }
static int on_tick(void *data) {
    (void) data;
    if (!sent_ping && toplevel_res != NULL && has_file("stalled")) {
        sent_ping = 1;
        struct wl_array states;
        wl_array_init(&states);
        uint32_t *act = wl_array_add(&states, sizeof(*act));
        *act = XDG_TOPLEVEL_STATE_ACTIVATED;
        xdg_toplevel_send_configure(toplevel_res, 480, 360, &states);
        wl_array_release(&states);
        xdg_surface_send_configure(toplevel_xs, 202);
        for (int i = 0; i < wm_base_count; i++) {
            if (wm_bases[i] != NULL) {
                wm_bases_at_stall++;
                expected_pong_mask |= (1u << i);
                xdg_wm_base_send_ping(wm_bases[i], kPingSerial);
            }
        }
        wl_display_flush_clients(display);
    }
    if (has_file("done")) { wl_display_terminate(display); return 0; }
    wl_event_source_timer_update(tick_timer, 20);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    sync_dir = argv[1];
    display = wl_display_create();
    if (!display) return 2;
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_comp);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 6, NULL, bind_wm);
    const char *socket = wl_display_add_socket_auto(display);
    if (!socket) return 2;
    struct wl_event_loop *loop = wl_display_get_event_loop(display);
    tick_timer = wl_event_loop_add_timer(loop, on_tick, NULL);
    post_pong_timer = wl_event_loop_add_timer(loop, on_post_pong, NULL);
    timeout_timer = wl_event_loop_add_timer(loop, on_timeout, NULL);
    wl_event_source_timer_update(tick_timer, 20);
    wl_event_source_timer_update(timeout_timer, 10000);
    printf("READY %s\n", socket);
    fflush(stdout);
    wl_display_run(display);
    printf("SUMMARY wm_bases=%d pong_while_stalled=%d ack_during_stall=%d ack_after_unblock=%d popup_ack=%d\n",
           wm_bases_at_stall, pong_while_stalled, ack_during_stall, ack_after_unblock, popup_ack);
    fflush(stdout);
    int ok = wm_bases_at_stall == 1 && pong_while_stalled && !ack_during_stall && ack_after_unblock && popup_ack;
    wl_display_destroy_clients(display);
    wl_display_destroy(display);
    return ok ? 0 : 1;
}
