/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A private compositor, only as much of one as a window of the AppKit Wayland backend needs (wl_compositor,
// wl_shm, one wl_output, xdg-shell, server-side decorations), optionally with KDE's plasma shell. It reports
// where a client asks a toplevel to be and what it leaves out of the task lists, when the toplevel's surface
// commits:
//   POSITION <title> <x> <y>   the last org_kde_plasma_surface.set_position before the commit
//   SKIP <title> <0|1>         the last set_skip_taskbar
//   SUBSURFACE <owner title> <x> <y> <w>x<h> <above|below>   a subsurface of that toplevel's surface got this place
//                              when the toplevel committed, with the size of the buffer it shows and its stacking
//                              next to the owner (above unless place_below named the owner)
//   PARENT <title> <parent title>   xdg_toplevel.set_parent (the parent's title is - for none)
//   PALETTE <title> <palette>  org_kde_kwin_server_decoration_palette.set_palette for the toplevel's surface, and with the
//                              palette - when the client releases the object
//   TOPLEVEL <title>           a toplevel's first commit with no plasma request pending (printed for every
//                              toplevel, so that a test can tell "no position sent" from "never shown")
// The output lies at (output-x, output-y) in the compositor's layout, which is where the client's display
// coordinates have to be shifted to. It renders nothing. Run it through wayland-window-placement.sh.
//   plasma-position-server <socket name> [no-plasma] [no-subcompositor] [output <x> <y>]
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-server.h>
#include "xdg-shell-server-protocol.h"
#include "xdg-decoration-unstable-v1-server-protocol.h"
#include "plasma-shell-server-protocol.h"
#include "server-decoration-palette-server-protocol.h"

static struct wl_display *display;
static int output_x, output_y;

struct toplevel;
struct subsurface;
struct surface {
    struct wl_resource *resource;
    struct wl_resource *pending_buffer;
    struct wl_resource *frame;
    struct toplevel *toplevel;
    int has_position, position_x, position_y;
    int has_skip, skip;
    int reported;
    int buffer_width, buffer_height;
    struct subsurface *subsurface; // this surface's role as a subsurface, if it has it
    struct surface *children[16];
    int child_count;
};

struct subsurface {
    struct surface *surface, *parent;
    int x, y, changed, below;
};

struct toplevel {
    struct wl_resource *resource;
    struct surface *surface;
    char *title;
};

static void noop() {}

// ---- wl_surface

// What the toplevel's surface asked for since the last report: printed when it commits, and when a plasma request
// arrives for a toplevel that is known already (a move does not commit the surface).
static void report(struct surface *surface) {
    struct toplevel *toplevel = surface->toplevel;
    if (toplevel == NULL)
        return;
    const char *title = toplevel->title ? toplevel->title : "";
    if (!surface->reported) {
        printf("TOPLEVEL %s\n", title);
        surface->reported = 1;
    }
    if (surface->has_position) {
        printf("POSITION %s %d %d\n", title, surface->position_x, surface->position_y);
        surface->has_position = 0;
    }
    if (surface->has_skip) {
        printf("SKIP %s %d\n", title, surface->skip);
        surface->has_skip = 0;
    }
    fflush(stdout);
}

static void surface_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *buffer, int32_t x,
                           int32_t y) {
    struct surface *surface = wl_resource_get_user_data(r);
    surface->pending_buffer = buffer;
}

static void surface_frame(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct surface *surface = wl_resource_get_user_data(r);
    surface->frame = wl_resource_create(c, &wl_callback_interface, 1, id);
}

static void report_subsurface(struct subsurface *sub) {
    struct toplevel *owner = sub->parent->toplevel;
    printf("SUBSURFACE %s %d %d %dx%d %s\n", owner && owner->title ? owner->title : "?", sub->x, sub->y,
           sub->surface->buffer_width, sub->surface->buffer_height, sub->below ? "below" : "above");
    fflush(stdout);
}

static void surface_commit(struct wl_client *c, struct wl_resource *r) {
    struct surface *surface = wl_resource_get_user_data(r);
    int size_changed = 0;
    if (surface->pending_buffer != NULL) {
        struct wl_shm_buffer *shm = wl_shm_buffer_get(surface->pending_buffer);
        if (shm != NULL) {
            size_changed = surface->buffer_width != wl_shm_buffer_get_width(shm) ||
                           surface->buffer_height != wl_shm_buffer_get_height(shm);
            surface->buffer_width = wl_shm_buffer_get_width(shm);
            surface->buffer_height = wl_shm_buffer_get_height(shm);
        }
        wl_buffer_send_release(surface->pending_buffer);
        surface->pending_buffer = NULL;
    }
    // A subsurface's place applies with its parent's commit, and its size with its own.
    for (int i = 0; i < surface->child_count; i++) {
        struct subsurface *sub = surface->children[i]->subsurface;
        if (sub == NULL || !sub->changed)
            continue;
        sub->changed = 0;
        report_subsurface(sub);
    }
    if (surface->subsurface != NULL && size_changed)
        report_subsurface(surface->subsurface);
    if (surface->frame != NULL) {
        wl_callback_send_done(surface->frame, 0);
        wl_resource_destroy(surface->frame);
        surface->frame = NULL;
    }
    report(surface);
}

static void surface_destroy_request(struct wl_client *c, struct wl_resource *r) {
    wl_resource_destroy(r);
}

static const struct wl_surface_interface surface_impl = {
    .destroy = surface_destroy_request,
    .attach = surface_attach,
    .damage = noop,
    .frame = surface_frame,
    .set_opaque_region = noop,
    .set_input_region = noop,
    .commit = surface_commit,
    .set_buffer_transform = noop,
    .set_buffer_scale = noop,
    .damage_buffer = noop,
    .offset = noop,
};

static void surface_gone(struct wl_resource *r) {
    struct surface *surface = wl_resource_get_user_data(r);
    if (surface->subsurface != NULL) {
        struct surface *parent = surface->subsurface->parent;
        for (int i = 0; i < parent->child_count; i++)
            if (parent->children[i] == surface)
                parent->children[i] = parent->children[--parent->child_count];
        surface->subsurface->surface = NULL; // the subsurface object frees itself
        surface->subsurface = NULL;
    }
    if (surface->toplevel != NULL)
        surface->toplevel->surface = NULL;
    free(surface);
}

static void compositor_create_surface(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct surface *surface = calloc(1, sizeof(*surface));
    surface->resource = wl_resource_create(c, &wl_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(surface->resource, &surface_impl, surface, surface_gone);
}

static void region_destroy(struct wl_client *c, struct wl_resource *r) {
    wl_resource_destroy(r);
}

static void region_rect(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}

static const struct wl_region_interface region_impl = {
    .destroy = region_destroy,
    .add = region_rect,
    .subtract = region_rect,
};

static void compositor_create_region(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct wl_resource *region = wl_resource_create(c, &wl_region_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(region, &region_impl, NULL, NULL);
}

static const struct wl_compositor_interface compositor_impl = {
    .create_surface = compositor_create_surface,
    .create_region = compositor_create_region,
};

static void bind_compositor(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wl_compositor_interface, version, id);
    wl_resource_set_implementation(r, &compositor_impl, NULL, NULL);
}

// ---- wl_output

static void bind_output(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wl_output_interface, version, id);
    wl_output_send_geometry(r, output_x, output_y, 508, 286, WL_OUTPUT_SUBPIXEL_UNKNOWN, "test", "placement",
                            WL_OUTPUT_TRANSFORM_NORMAL);
    wl_output_send_mode(r, WL_OUTPUT_MODE_CURRENT | WL_OUTPUT_MODE_PREFERRED, 1920, 1080, 60000);
    if (version >= 2) {
        wl_output_send_scale(r, 1);
        wl_output_send_done(r);
    }
}

// ---- xdg-shell

static void toplevel_set_title(struct wl_client *c, struct wl_resource *r, const char *title) {
    struct toplevel *toplevel = wl_resource_get_user_data(r);
    free(toplevel->title);
    toplevel->title = strdup(title);
}

static void toplevel_set_parent(struct wl_client *c, struct wl_resource *r, struct wl_resource *parent) {
    struct toplevel *toplevel = wl_resource_get_user_data(r);
    struct toplevel *other = parent != NULL ? wl_resource_get_user_data(parent) : NULL;
    printf("PARENT %s %s\n", toplevel->title ? toplevel->title : "?", other != NULL && other->title ? other->title : "-");
    fflush(stdout);
}

static void toplevel_destroy_request(struct wl_client *c, struct wl_resource *r) {
    wl_resource_destroy(r);
}

static const struct xdg_toplevel_interface toplevel_impl = {
    .destroy = toplevel_destroy_request,
    .set_parent = toplevel_set_parent,
    .set_title = toplevel_set_title,
    .set_app_id = noop,
    .show_window_menu = noop,
    .move = noop,
    .resize = noop,
    .set_max_size = noop,
    .set_min_size = noop,
    .set_maximized = noop,
    .unset_maximized = noop,
    .set_fullscreen = noop,
    .unset_fullscreen = noop,
    .set_minimized = noop,
};

static void toplevel_gone(struct wl_resource *r) {
    struct toplevel *toplevel = wl_resource_get_user_data(r);
    if (toplevel->surface != NULL)
        toplevel->surface->toplevel = NULL;
    free(toplevel->title);
    free(toplevel);
}

struct xdg_surface_data {
    struct surface *surface;
    struct wl_resource *resource;
};

static void xdg_surface_get_toplevel(struct wl_client *c, struct wl_resource *r, uint32_t id) {
    struct xdg_surface_data *xs = wl_resource_get_user_data(r);
    struct toplevel *toplevel = calloc(1, sizeof(*toplevel));
    toplevel->surface = xs->surface;
    xs->surface->toplevel = toplevel;
    toplevel->resource = wl_resource_create(c, &xdg_toplevel_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(toplevel->resource, &toplevel_impl, toplevel, toplevel_gone);
    struct wl_array states;
    wl_array_init(&states);
    xdg_toplevel_send_configure(toplevel->resource, 0, 0, &states);
    wl_array_release(&states);
    xdg_surface_send_configure(r, wl_display_next_serial(display));
}

static const struct xdg_surface_interface xdg_surface_impl = {
    .destroy = surface_destroy_request,
    .get_toplevel = xdg_surface_get_toplevel,
    .get_popup = noop,
    .set_window_geometry = noop,
    .ack_configure = noop,
};

static void xdg_surface_gone(struct wl_resource *r) {
    free(wl_resource_get_user_data(r));
}

static void wm_get_xdg_surface(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *surface) {
    struct xdg_surface_data *xs = calloc(1, sizeof(*xs));
    xs->surface = wl_resource_get_user_data(surface);
    xs->resource = wl_resource_create(c, &xdg_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(xs->resource, &xdg_surface_impl, xs, xdg_surface_gone);
}

static const struct xdg_wm_base_interface wm_impl = {
    .destroy = surface_destroy_request,
    .create_positioner = noop,
    .get_xdg_surface = wm_get_xdg_surface,
    .pong = noop,
};

static void bind_wm(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &xdg_wm_base_interface, version, id);
    wl_resource_set_implementation(r, &wm_impl, NULL, NULL);
}

// ---- xdg-decoration: the compositor draws the frames, as KWin does

static void decoration_set_mode(struct wl_client *c, struct wl_resource *r, uint32_t mode) {
    zxdg_toplevel_decoration_v1_send_configure(r, ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
}

static const struct zxdg_toplevel_decoration_v1_interface decoration_impl = {
    .destroy = surface_destroy_request,
    .set_mode = decoration_set_mode,
    .unset_mode = decoration_set_mode,
};

static void decoration_manager_get(struct wl_client *c, struct wl_resource *r, uint32_t id,
                                   struct wl_resource *toplevel) {
    struct wl_resource *d = wl_resource_create(c, &zxdg_toplevel_decoration_v1_interface, wl_resource_get_version(r),
                                               id);
    wl_resource_set_implementation(d, &decoration_impl, NULL, NULL);
    zxdg_toplevel_decoration_v1_send_configure(d, ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
}

static const struct zxdg_decoration_manager_v1_interface decoration_manager_impl = {
    .destroy = surface_destroy_request,
    .get_toplevel_decoration = decoration_manager_get,
};

static void bind_decoration_manager(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &zxdg_decoration_manager_v1_interface, version, id);
    wl_resource_set_implementation(r, &decoration_manager_impl, NULL, NULL);
}

// ---- KDE's decoration palette: one object for a surface, destroyed by its release request

static void report_palette(struct wl_resource *r, const char *palette) {
    struct surface *surface = wl_resource_get_user_data(r);
    printf("PALETTE %s %s\n", surface != NULL && surface->toplevel != NULL && surface->toplevel->title ?
           surface->toplevel->title : "?", palette);
    fflush(stdout);
}

static void palette_set(struct wl_client *c, struct wl_resource *r, const char *palette) {
    report_palette(r, palette);
}

static void palette_release(struct wl_client *c, struct wl_resource *r) {
    report_palette(r, "-");
    wl_resource_destroy(r);
}

static const struct org_kde_kwin_server_decoration_palette_interface palette_impl = {
    .set_palette = palette_set,
    .release = palette_release,
};

static void palette_manager_create(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *surface) {
    struct wl_resource *palette = wl_resource_create(c, &org_kde_kwin_server_decoration_palette_interface, 1, id);
    wl_resource_set_implementation(palette, &palette_impl, wl_resource_get_user_data(surface), NULL);
}

static const struct org_kde_kwin_server_decoration_palette_manager_interface palette_manager_impl = {
    .create = palette_manager_create,
};

static void bind_palette_manager(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &org_kde_kwin_server_decoration_palette_manager_interface, version, id);
    wl_resource_set_implementation(r, &palette_manager_impl, NULL, NULL);
}

// ---- wl_subcompositor

static void subsurface_set_position(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y) {
    struct subsurface *sub = wl_resource_get_user_data(r);
    if (sub == NULL)
        return;
    sub->x = x;
    sub->y = y;
    sub->changed = 1;
}

static void subsurface_place(struct wl_resource *r, struct wl_resource *sibling, int below) {
    struct subsurface *sub = wl_resource_get_user_data(r);
    struct surface *other = wl_resource_get_user_data(sibling);
    if (sub == NULL)
        return;
    // Only the stacking next to the owner is reported; a sibling is "above" for the test's purposes.
    sub->below = below && other == sub->parent;
    sub->changed = 1;
}

static void subsurface_place_above(struct wl_client *c, struct wl_resource *r, struct wl_resource *sibling) {
    subsurface_place(r, sibling, 0);
}

static void subsurface_place_below(struct wl_client *c, struct wl_resource *r, struct wl_resource *sibling) {
    subsurface_place(r, sibling, 1);
}

static const struct wl_subsurface_interface subsurface_impl = {
    .destroy = surface_destroy_request,
    .set_position = subsurface_set_position,
    .place_above = subsurface_place_above,
    .place_below = subsurface_place_below,
    .set_sync = noop,
    .set_desync = noop,
};

static void subsurface_gone(struct wl_resource *r) {
    struct subsurface *sub = wl_resource_get_user_data(r);
    if (sub == NULL)
        return;
    struct surface *surface = sub->surface;
    struct surface *parent = sub->parent;
    if (surface != NULL) {
        for (int i = 0; i < parent->child_count; i++)
            if (parent->children[i] == surface)
                parent->children[i] = parent->children[--parent->child_count];
        surface->subsurface = NULL;
    }
    free(sub);
}

static void subcompositor_get_subsurface(struct wl_client *c, struct wl_resource *r, uint32_t id,
                                         struct wl_resource *surface_resource, struct wl_resource *parent_resource) {
    struct surface *surface = wl_resource_get_user_data(surface_resource);
    struct surface *parent = wl_resource_get_user_data(parent_resource);
    if (surface->subsurface != NULL || surface->toplevel != NULL || parent->child_count >= 16) {
        wl_resource_post_error(r, WL_SUBCOMPOSITOR_ERROR_BAD_SURFACE, "the surface has a role already");
        return;
    }
    struct subsurface *sub = calloc(1, sizeof(*sub));
    sub->surface = surface;
    sub->parent = parent;
    surface->subsurface = sub;
    parent->children[parent->child_count++] = surface;
    struct wl_resource *res = wl_resource_create(c, &wl_subsurface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(res, &subsurface_impl, sub, subsurface_gone);
}

static const struct wl_subcompositor_interface subcompositor_impl = {
    .destroy = surface_destroy_request,
    .get_subsurface = subcompositor_get_subsurface,
};

static void bind_subcompositor(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wl_subcompositor_interface, version, id);
    wl_resource_set_implementation(r, &subcompositor_impl, NULL, NULL);
}

// ---- org_kde_plasma_shell

static void plasma_set_position(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y) {
    struct surface *surface = wl_resource_get_user_data(r);
    surface->has_position = 1;
    surface->position_x = x;
    surface->position_y = y;
    if (surface->reported)
        report(surface);
}

static void plasma_set_skip_taskbar(struct wl_client *c, struct wl_resource *r, uint32_t skip) {
    struct surface *surface = wl_resource_get_user_data(r);
    surface->has_skip = 1;
    surface->skip = skip != 0;
    if (surface->reported)
        report(surface);
}

static const struct org_kde_plasma_surface_interface plasma_surface_impl = {
    .destroy = surface_destroy_request,
    .set_output = noop,
    .set_position = plasma_set_position,
    .set_role = noop,
    .set_panel_behavior = noop,
    .set_skip_taskbar = plasma_set_skip_taskbar,
    .panel_auto_hide_hide = noop,
    .panel_auto_hide_show = noop,
    .set_panel_takes_focus = noop,
    .set_skip_switcher = noop,
    .open_under_cursor = noop,
};

static void plasma_get_surface(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *surface) {
    struct wl_resource *s = wl_resource_create(c, &org_kde_plasma_surface_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(s, &plasma_surface_impl, wl_resource_get_user_data(surface), NULL);
}

static const struct org_kde_plasma_shell_interface plasma_shell_impl = {
    .get_surface = plasma_get_surface,
};

static void bind_plasma_shell(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &org_kde_plasma_shell_interface, version, id);
    wl_resource_set_implementation(r, &plasma_shell_impl, NULL, NULL);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: plasma-position-server <socket> [no-plasma] [output <x> <y>]\n");
        return 2;
    }
    int with_plasma = 1, with_subcompositor = 1;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "no-plasma"))
            with_plasma = 0;
        else if (!strcmp(argv[i], "no-subcompositor"))
            with_subcompositor = 0;
        else if (!strcmp(argv[i], "output") && i + 2 < argc) {
            output_x = atoi(argv[++i]);
            output_y = atoi(argv[++i]);
        }
    }
    display = wl_display_create();
    if (wl_display_add_socket(display, argv[1]) != 0) {
        fprintf(stderr, "cannot create the socket\n");
        return 1;
    }
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_compositor);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 1, NULL, bind_wm);
    wl_global_create(display, &zxdg_decoration_manager_v1_interface, 1, NULL, bind_decoration_manager);
    wl_global_create(display, &org_kde_kwin_server_decoration_palette_manager_interface, 1, NULL, bind_palette_manager);
    if (with_subcompositor)
        wl_global_create(display, &wl_subcompositor_interface, 1, NULL, bind_subcompositor);
    if (with_plasma)
        wl_global_create(display, &org_kde_plasma_shell_interface, 8, NULL, bind_plasma_shell);
    printf("SERVER ready\n");
    fflush(stdout);
    wl_display_run(display);
    return 0;
}
