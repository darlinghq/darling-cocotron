// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Developers
// A minimal Wayland compositor for tests/appkit-wayland-release-after-done.sh. It offers wl_compositor, wl_shm, linux-dmabuf
// (version 4, with feedback), one wl_output and xdg_wm_base, shows nothing, and answers a window's buffers the way sway does:
//  - it sends the frame callbacks of a commit 20 ms after the commit, and releases the buffer that commit replaced 8 ms after
//    that, so the client holds both of its buffers when it is told the frame is done;
//  - like every compositor it registers a wl_surface.frame request with the next commit: a request that no commit follows is
//    never answered.
// With the argument "syncobj" it also offers wp_linux_drm_syncobj_manager_v1 on a real DRM render node: the release point of
// a buffer committed with one is signalled on the timeline at the moment the release event would have been sent, and no
// wl_buffer.release is sent for it (the protocol leaves the event undefined). "syncobj-sway" sends the event too, 3 ms after
// the signal, as wlroots does. "syncobj-never" accepts the points and signals none (a compositor that never releases).
// The commits of a syncobj surface are checked against the protocol (points set if and only if a buffer is attached, acquire
// before release on one timeline, a dma-buf buffer) and an acquire point that is not signalled when its commit arrives is
// counted.
// With "covered" it sends no frame callback, as for a surface that nothing shows, and releases replaced buffers all the same.
// With "reject-dmabuf" the compositor refuses every dma-buf import the way Hyprland does: params.create answers failed, and
// params.create_immed creates the wl_buffer, sends failed and destroys the wl_buffer, so a client that attaches it anyway is
// disconnected ("invalid arguments"). It prints "REJECTED <imports refused> <format pairs it advertises>" at the end.
// It prints "BUFFER <width> <height> <dmabuf|shm> <time in ms>" for every buffer a client commits and, when the client is gone,
// "END <dmabuf buffers>" and, with syncobj, "SYNCOBJ <commits with points> <release points signalled> <acquire points
// unsignalled>". Usage: wayland-release-after-done-server <socket name> [covered|syncobj|syncobj-sway|syncobj-never|reject-dmabuf]
// Build: cc wayland-release-after-done-server.c xdg-shell-server.c linux-dmabuf-v1-server.c linux-drm-syncobj-v1-server.c
// -lwayland-server (the headers and sources come from wayland-scanner server-header and private-code on xdg-shell.xml,
// linux-dmabuf-v1.xml and linux-drm-syncobj-v1.xml)
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-server.h>

#if __has_include(<drm/drm.h>)
#include <drm/drm.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <sys/ioctl.h>
#define HAVE_DRM 1
#endif

#include "linux-dmabuf-v1-server-protocol.h"
#include "linux-drm-syncobj-v1-server-protocol.h"
#include "xdg-shell-server-protocol.h"

static struct wl_display *display;
static struct wl_resource *toplevel_surface, *toplevel;
static struct wl_event_source *done_timer, *release_timer, *late_timer;
static int dmabuf_buffers;
static int reject_dmabuf, rejected;

struct buffer {
    int width, height;
    int dmabuf;
    // The release point of the commit that attached the buffer, when the commit had one.
    int has_release;
    uint32_t release_handle;
    uint64_t release_point;
};

// 0: no explicit sync, 1: syncobj offered and release points signalled, 2: offered and never signalled, 3: like 1, and the
// release event follows the signal.
static int sync_mode;
static int covered;
static int drm_fd = -1;
static int sync_commits, sync_signals, sync_acquire_unsignalled;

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
// The surface the state above belongs to: the one that last attached, requested a frame or committed.
static struct wl_resource *current_surface;

// The state of a wp_linux_drm_syncobj_surface_v1: the points set since the last commit.
struct timeline {
    uint32_t handle;
};
static struct wl_resource *sync_surface, *sync_surface_owner;
static struct timeline *acquire_timeline, *release_timeline;
static uint64_t acquire_point, release_point;

#ifdef HAVE_DRM
static int timeline_signal(uint32_t handle, uint64_t point) {
    uint32_t handles[1] = {handle};
    uint64_t points[1] = {point};
    struct drm_syncobj_timeline_array array = {
        .handles = (uintptr_t) handles, .points = (uintptr_t) points, .count_handles = 1,
    };
    return ioctl(drm_fd, DRM_IOCTL_SYNCOBJ_TIMELINE_SIGNAL, &array);
}
static int timeline_signalled(uint32_t handle, uint64_t point) {
    uint32_t handles[1] = {handle};
    uint64_t points[1] = {point};
    struct drm_syncobj_timeline_wait wait = {
        .handles = (uintptr_t) handles, .points = (uintptr_t) points, .count_handles = 1,
    };
    return ioctl(drm_fd, DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT, &wait) == 0;
}
#endif

static struct wl_resource *late_release;
static void forget_buffer(struct wl_resource *r) {
    if (held == r) held = NULL;
    if (replaced == r) replaced = NULL;
    if (to_release == r) to_release = NULL;
    if (late_release == r) late_release = NULL;
    if (attached == r) attached = NULL;
}
// A client may destroy an shm buffer the compositor still holds; libwayland owns its resource, so a listener clears the pointers.
static void shm_buffer_gone(struct wl_listener *listener, void *data) {
    forget_buffer(data);
    wl_list_remove(&listener->link);
    free(listener);
}
static void surface_attach(struct wl_client *c, struct wl_resource *r, struct wl_resource *b, int32_t x, int32_t y) {
    current_surface = r;
    attached = b;
    if (b != NULL && wl_shm_buffer_get(b) != NULL && wl_resource_get_destroy_listener(b, shm_buffer_gone) == NULL) {
        struct wl_listener *listener = calloc(1, sizeof(*listener));
        listener->notify = shm_buffer_gone;
        wl_resource_add_destroy_listener(b, listener);
    }
}
static void surface_damage(struct wl_client *c, struct wl_resource *r, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void surface_frame(struct wl_client *c, struct wl_resource *r, uint32_t callback) {
    current_surface = r;
    struct wl_resource *cb = wl_resource_create(c, &wl_callback_interface, 1, callback);
    if (requested_count < MAX_CALLBACKS)
        requested[requested_count++] = cb;
}
static void surface_region(struct wl_client *c, struct wl_resource *r, struct wl_resource *region) {}
static void surface_int(struct wl_client *c, struct wl_resource *r, int32_t value) {}

static int send_done(void *data) {
    // "covered": no frame callback is ever answered, the buffers are released all the same
    for (int i = 0; i < committed_count && !covered; i++) {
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
// wlroots sends wl_buffer.release for a buffer that also has a release point, a moment after it signals the point. A window
// may attach the buffer again as soon as it sees the point, so the event arrives for a use of the buffer that is over.
static int send_late_release(void *data) {
    if (late_release != NULL) {
        wl_buffer_send_release(late_release);
        late_release = NULL;
        wl_display_flush_clients(display);
    }
    return 0;
}
static int send_release(void *data) {
    if (to_release != NULL) {
        struct buffer *buffer = wl_shm_buffer_get(to_release) == NULL ? wl_resource_get_user_data(to_release) : NULL;
        if (buffer != NULL && buffer->has_release) {
            // Explicit sync: no wl_buffer.release, the release point is signalled instead.
            buffer->has_release = 0;
#ifdef HAVE_DRM
            if ((sync_mode == 1 || sync_mode == 3) &&
                timeline_signal(buffer->release_handle, buffer->release_point) == 0) {
                sync_signals++;
                if (sync_mode == 3) {
                    send_late_release(NULL);
                    late_release = to_release;
                    wl_event_source_timer_update(late_timer, 3);
                }
            }
#endif
        } else {
            wl_buffer_send_release(to_release);
        }
        to_release = NULL;
        wl_display_flush_clients(display);
    }
    return 0;
}

// The checks of the syncobj protocol for a commit of the surface that has a syncobj surface, and the record of the release
// point on the buffer.
static int check_sync_commit(struct buffer *buffer) {
    if (sync_surface == NULL)
        return 1;
    int have_acquire = acquire_timeline != NULL, have_release = release_timeline != NULL;
    struct wl_resource *r = sync_surface;
    if (attached == NULL) {
        if (have_acquire || have_release) {
            wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_SURFACE_V1_ERROR_NO_BUFFER, "points without a buffer");
            return 0;
        }
        return 1;
    }
    if (buffer == NULL) {
        wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_SURFACE_V1_ERROR_UNSUPPORTED_BUFFER, "not a dma-buf buffer");
        return 0;
    }
    if (!have_acquire) {
        wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_SURFACE_V1_ERROR_NO_ACQUIRE_POINT, "no acquire point");
        return 0;
    }
    if (!have_release) {
        wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_SURFACE_V1_ERROR_NO_RELEASE_POINT, "no release point");
        return 0;
    }
    if (acquire_timeline == release_timeline && acquire_point >= release_point) {
        wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_SURFACE_V1_ERROR_CONFLICTING_POINTS, "acquire >= release");
        return 0;
    }
#ifdef HAVE_DRM
    // A compositor waits for the acquire point (wlroots does, and shows nothing until it is signalled; point 0 is never
    // signalled on a timeline that was not used).
    if (!timeline_signalled(acquire_timeline->handle, acquire_point)) {
        sync_acquire_unsignalled++;
        printf("ACQUIRE_UNSIGNALLED %llu\n", (unsigned long long) acquire_point);
        fflush(stdout);
    }
#endif
    buffer->has_release = 1;
    buffer->release_handle = release_timeline->handle;
    buffer->release_point = release_point;
    sync_commits++;
    acquire_timeline = release_timeline = NULL;
    return 1;
}

static void surface_commit(struct wl_client *c, struct wl_resource *r) {
    current_surface = r;
    if (r == sync_surface_owner) {
        struct buffer *dmabuf_buffer = NULL;
        if (attached != NULL && wl_shm_buffer_get(attached) == NULL)
            dmabuf_buffer = wl_resource_get_user_data(attached);
        if (!check_sync_commit(dmabuf_buffer))
            return;
    }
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
        struct timespec now;
        clock_gettime(CLOCK_REALTIME, &now);
        printf("BUFFER %d %d %s %lld\n", width, height, dmabuf ? "dmabuf" : "shm",
               (long long) now.tv_sec * 1000 + now.tv_nsec / 1000000);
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
static void surface_destroy(struct wl_client *c, struct wl_resource *r) {
    if (sync_surface_owner == r)
        sync_surface = sync_surface_owner = NULL;
    // A window's surface is destroyed after the next window has started: only the state of this surface goes with it.
    if (current_surface == r) {
        current_surface = NULL;
        attached = held = replaced = to_release = NULL;
        requested_count = committed_count = 0;
        acquire_timeline = release_timeline = NULL;
    }
    wl_resource_destroy(r);
}
static const struct wl_surface_interface surface_impl = {
    .destroy = surface_destroy, .attach = surface_attach, .damage = surface_damage, .frame = surface_frame,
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
    forget_buffer(r);
    free(buffer);
}
static void params_add(struct wl_client *c, struct wl_resource *r, int fd, uint32_t plane, uint32_t offset,
                       uint32_t stride, uint32_t hi, uint32_t lo) {
    if (fd >= 0)
        close(fd);
}
static struct wl_resource *new_dmabuf_buffer(struct wl_client *c, uint32_t id, int32_t width, int32_t height) {
    struct buffer *buffer = calloc(1, sizeof(*buffer));
    buffer->width = width;
    buffer->height = height;
    buffer->dmabuf = 1;
    struct wl_resource *b = wl_resource_create(c, &wl_buffer_interface, 1, id);
    wl_resource_set_implementation(b, &buffer_impl, buffer, buffer_gone);
    return b;
}
static void params_create_immed(struct wl_client *c, struct wl_resource *r, uint32_t id, int32_t width, int32_t height,
                                uint32_t format, uint32_t flags) {
    struct wl_resource *b = new_dmabuf_buffer(c, id, width, height);
    if (reject_dmabuf) {
        // Like Hyprland: the failed event, and the wl_buffer is gone, so a client that attaches it is disconnected.
        rejected++;
        zwp_linux_buffer_params_v1_send_failed(r);
        wl_resource_destroy(b);
        return;
    }
    dmabuf_buffers++;
}
static void params_create(struct wl_client *c, struct wl_resource *r, int32_t width, int32_t height, uint32_t format,
                          uint32_t flags) {
    if (reject_dmabuf) {
        rejected++;
        zwp_linux_buffer_params_v1_send_failed(r);
        return;
    }
    dmabuf_buffers++;
    zwp_linux_buffer_params_v1_send_created(r, new_dmabuf_buffer(c, 0, width, height));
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

// ---- wp_linux_drm_syncobj_manager_v1: the timelines are real DRM syncobjs of a render node.

static void timeline_gone(struct wl_resource *r) {
    struct timeline *timeline = wl_resource_get_user_data(r);
#ifdef HAVE_DRM
    struct drm_syncobj_destroy destroy = {.handle = timeline->handle};
    ioctl(drm_fd, DRM_IOCTL_SYNCOBJ_DESTROY, &destroy);
#endif
    if (acquire_timeline == timeline) acquire_timeline = NULL;
    if (release_timeline == timeline) release_timeline = NULL;
    free(timeline);
}
static const struct wp_linux_drm_syncobj_timeline_v1_interface timeline_impl = {.destroy = destroy_request};

static void sync_surface_gone(struct wl_resource *r) {
    if (sync_surface == r)
        sync_surface = sync_surface_owner = NULL;
    acquire_timeline = release_timeline = NULL;
}
static void sync_set_acquire(struct wl_client *c, struct wl_resource *r, struct wl_resource *timeline, uint32_t hi,
                             uint32_t lo) {
    acquire_timeline = wl_resource_get_user_data(timeline);
    acquire_point = ((uint64_t) hi << 32) | lo;
}
static void sync_set_release(struct wl_client *c, struct wl_resource *r, struct wl_resource *timeline, uint32_t hi,
                             uint32_t lo) {
    release_timeline = wl_resource_get_user_data(timeline);
    release_point = ((uint64_t) hi << 32) | lo;
}
static const struct wp_linux_drm_syncobj_surface_v1_interface sync_surface_impl = {
    .destroy = destroy_request, .set_acquire_point = sync_set_acquire, .set_release_point = sync_set_release,
};

static void manager_get_surface(struct wl_client *c, struct wl_resource *r, uint32_t id, struct wl_resource *surface) {
    if (sync_surface != NULL && sync_surface_owner == surface) {
        wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_MANAGER_V1_ERROR_SURFACE_EXISTS, "the surface has a syncobj surface");
        return;
    }
    sync_surface_owner = surface;
    sync_surface = wl_resource_create(c, &wp_linux_drm_syncobj_surface_v1_interface, wl_resource_get_version(r), id);
    wl_resource_set_implementation(sync_surface, &sync_surface_impl, NULL, sync_surface_gone);
}
static void manager_import_timeline(struct wl_client *c, struct wl_resource *r, uint32_t id, int32_t fd) {
#ifdef HAVE_DRM
    struct drm_syncobj_handle import = {.fd = fd};
    int failed = ioctl(drm_fd, DRM_IOCTL_SYNCOBJ_FD_TO_HANDLE, &import) != 0;
    close(fd);
    if (failed) {
        wl_resource_post_error(r, WP_LINUX_DRM_SYNCOBJ_MANAGER_V1_ERROR_INVALID_TIMELINE, "not a syncobj: %s", strerror(errno));
        return;
    }
    struct timeline *timeline = calloc(1, sizeof(*timeline));
    timeline->handle = import.handle;
    struct wl_resource *t = wl_resource_create(c, &wp_linux_drm_syncobj_timeline_v1_interface, 1, id);
    wl_resource_set_implementation(t, &timeline_impl, timeline, timeline_gone);
#else
    close(fd);
#endif
}
static const struct wp_linux_drm_syncobj_manager_v1_interface manager_impl = {
    .destroy = destroy_request, .get_surface = manager_get_surface, .import_timeline = manager_import_timeline,
};
static void bind_syncobj(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wp_linux_drm_syncobj_manager_v1_interface, version, id);
    wl_resource_set_implementation(r, &manager_impl, NULL, NULL);
}

static struct wl_listener client_destroyed;
static void client_gone(struct wl_listener *listener, void *data) {
    printf("END %d\n", dmabuf_buffers);
    if (reject_dmabuf)
        printf("REJECTED %d %d\n", rejected, (int) (sizeof(format_table) / sizeof(format_table[0])));
    if (sync_mode)
        printf("SYNCOBJ %d %d %d\n", sync_commits, sync_signals, sync_acquire_unsignalled);
    fflush(stdout);
    wl_display_terminate(display);
}
static void client_created(struct wl_listener *listener, void *data) {
    client_destroyed.notify = client_gone;
    wl_client_add_destroy_listener(data, &client_destroyed);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <socket name> [covered|syncobj|syncobj-sway|syncobj-never|reject-dmabuf]\n", argv[0]);
        return 2;
    }
    if (argc > 2 && strcmp(argv[2], "covered") == 0)
        covered = 1;
    else if (argc > 2 && strcmp(argv[2], "reject-dmabuf") == 0)
        reject_dmabuf = 1;
    else if (argc > 2) {
        if (strcmp(argv[2], "syncobj") == 0)
            sync_mode = 1;
        else if (strcmp(argv[2], "syncobj-never") == 0)
            sync_mode = 2;
        else if (strcmp(argv[2], "syncobj-sway") == 0)
            sync_mode = 3;
        else {
            fprintf(stderr, "unknown mode %s\n", argv[2]);
            return 2;
        }
#ifdef HAVE_DRM
        for (int n = 128; n < 192 && drm_fd < 0; n++) {
            char path[64];
            snprintf(path, sizeof(path), "/dev/dri/renderD%d", n);
            drm_fd = open(path, O_RDWR | O_CLOEXEC);
        }
#endif
        if (drm_fd < 0) {
            printf("NOSYNCOBJ no DRM render node (or no <drm/drm.h>)\n");
            fflush(stdout);
            sync_mode = 0;
        }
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
    late_timer = wl_event_loop_add_timer(loop, send_late_release, NULL);
    wl_display_init_shm(display);
    wl_global_create(display, &wl_compositor_interface, 4, NULL, bind_compositor);
    wl_global_create(display, &wl_output_interface, 2, NULL, bind_output);
    wl_global_create(display, &xdg_wm_base_interface, 6, NULL, bind_wm);
    wl_global_create(display, &zwp_linux_dmabuf_v1_interface, 4, NULL, bind_dmabuf);
    if (sync_mode)
        wl_global_create(display, &wp_linux_drm_syncobj_manager_v1_interface, 1, NULL, bind_syncobj);
    printf("LISTENING\n");
    fflush(stdout);
    wl_display_run(display);
    return 0;
}
