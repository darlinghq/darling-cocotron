// Copyright (C) 2026 Darling contributors
//
// A panel of the desktop, for tests: a layer surface along one edge of the first output that reserves its thickness.
// Runs until it is killed.
//
//   wayland-desktop-panel top|bottom|left|right THICKNESS
//
// Built by appkit-screen-visible-frame-panels.py against the header that wayland-scanner makes of
// CoreGraphics/WaylandSupport/protocols/wlr-layer-shell-unstable-v1.xml.
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#define namespace name_space // an argument name in the generated header, for C++
#include "layer-shell.h"

static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct zwlr_layer_shell_v1 *shell;
static struct wl_output *output;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
    if (strcmp(interface, "wl_compositor") == 0)
        compositor = wl_registry_bind(registry, name, &wl_compositor_interface, 4);
    else if (strcmp(interface, "wl_shm") == 0)
        shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
    else if (strcmp(interface, "zwlr_layer_shell_v1") == 0)
        shell = wl_registry_bind(registry, name, &zwlr_layer_shell_v1_interface, 1);
    else if (strcmp(interface, "wl_output") == 0 && output == NULL)
        output = wl_registry_bind(registry, name, &wl_output_interface, 1);
}

static void globalRemove(void *data, struct wl_registry *registry, uint32_t name) {
}

static const struct wl_registry_listener registryListener = {global, globalRemove};

static void configure(void *data, struct zwlr_layer_surface_v1 *layer, uint32_t serial, uint32_t width, uint32_t height) {
    struct wl_surface *surface = data;
    int size = width * height * 4, fd = memfd_create("panel", 0);

    zwlr_layer_surface_v1_ack_configure(layer, serial);
    if (ftruncate(fd, size) != 0)
        exit(1);
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    wl_surface_attach(surface, wl_shm_pool_create_buffer(pool, 0, width, height, width * 4, WL_SHM_FORMAT_XRGB8888), 0, 0);
    wl_surface_damage(surface, 0, 0, width, height);
    wl_surface_commit(surface);
    wl_shm_pool_destroy(pool);
    close(fd);
}

static void closed(void *data, struct zwlr_layer_surface_v1 *layer) {
    exit(0);
}

static const struct zwlr_layer_surface_v1_listener layerListener = {configure, closed};

int main(int argc, char **argv) {
    static const char *const edges[] = {"top", "bottom", "left", "right"};
    int edge = 0, thickness = argc > 2 ? atoi(argv[2]) : 0;
    struct wl_display *display = wl_display_connect(NULL);

    while (edge < 4 && (argc < 2 || strcmp(argv[1], edges[edge]) != 0))
        edge++;
    if (edge == 4 || thickness <= 0 || display == NULL)
        return 2;
    wl_registry_add_listener(wl_display_get_registry(display), &registryListener, NULL);
    wl_display_roundtrip(display);
    if (compositor == NULL || shm == NULL || shell == NULL || output == NULL)
        return 2;

    // The edge and the two next to it; the size along the edge is the compositor's.
    int opposite = edge ^ 1, along = edge < 2;
    struct wl_surface *surface = wl_compositor_create_surface(compositor);
    struct zwlr_layer_surface_v1 *layer = zwlr_layer_shell_v1_get_layer_surface(shell, surface, output,
                                                                             ZWLR_LAYER_SHELL_V1_LAYER_TOP, "panel");
    zwlr_layer_surface_v1_add_listener(layer, &layerListener, surface);
    zwlr_layer_surface_v1_set_anchor(layer, 15 & ~(1 << opposite));
    zwlr_layer_surface_v1_set_size(layer, along ? 0 : thickness, along ? thickness : 0);
    zwlr_layer_surface_v1_set_exclusive_zone(layer, thickness);
    wl_surface_commit(surface);
    while (wl_display_dispatch(display) >= 0)
        ;
    return 0;
}
