/*
 Copyright (C) 2027 Lubos Dolezel

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
 documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
 rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
 persons to whom the Software is furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
 Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
 WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
 COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
 OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
*/

#import "CGSWaylandFocusHolder.h"
#import "CGSConnectionWayland.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"

#include <unistd.h>

@implementation CGSWaylandFocusHolder

- (struct wl_proxy *) create: (struct wl_proxy *) factory
                      opcode: (uint32_t) opcode
                   interface: (const struct wl_interface *) interface
                   arguments: (union wl_argument *) args
{
    return [_connection createObject: factory
                              opcode: opcode
                           interface: interface
                           arguments: args
                                kind: CGSWaylandObjectNone
                              object: nil];
}

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection {
    if ((self = [super init]) == nil)
        return nil;
    _connection = connection;

    // "On demand" is of version 4; before it a surface with the keyboard keeps it.
    struct wl_event_queue *queue = NULL;
    if (connection->_layerShell == NULL || connection->_shm == NULL ||
        WL.wl_proxy_get_version(connection->_layerShell) < 4 ||
        (queue = WL.wl_display_create_queue(connection->_wlDisplay)) == NULL) {
        [self release];
        return nil;
    }

    union wl_argument surfaceArgs[1] = {{.o = NULL}};
    _surface = [self create: connection->_compositor
                     opcode: WP_COMPOSITOR_CREATE_SURFACE
                  interface: &wl_surface_interface
                  arguments: surfaceArgs];
    union wl_argument layerArgs[5] = {{.o = NULL}, {.o = (struct wl_object *) _surface}, {.o = NULL},
                                      {.u = WP_LAYER_TOP}, {.s = "focus"}};
    if (_surface != NULL)
        _layerSurface = [_connection createObject: connection->_layerShell
                                           opcode: WP_LAYER_SHELL_GET_LAYER_SURFACE
                                        interface: &zwlr_layer_surface_v1_interface
                                        arguments: layerArgs
                                             kind: CGSWaylandObjectFocusHolder
                                           object: self];
    if (_layerSurface != NULL) {
        // The configure event comes to a queue of its own: nothing else is handled in the middle of ordering a window.
        WL.wl_proxy_set_queue(_layerSurface, queue);

        union wl_argument size[2] = {{.u = 1}, {.u = 1}};
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_SIZE, NULL, 0, size);
        union wl_argument mode[1] = {{.u = WP_LAYER_KEYBOARD_EXCLUSIVE}};
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY, NULL, 0, mode);
        union wl_argument none[1] = {{.o = NULL}};
        struct wl_proxy *region = [self create: connection->_compositor
                                        opcode: WP_COMPOSITOR_CREATE_REGION
                                     interface: &wl_region_interface
                                     arguments: none];
        if (region != NULL) {
            union wl_argument input[1] = {{.o = (struct wl_object *) region}};
            WaylandMarshal(_surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, input);
            WaylandMarshal(region, WP_REGION_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                           (union wl_argument[1]) {{.o = NULL}});
        }
        WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, NULL);
        [connection roundtripOnQueue: queue];
        WL.wl_proxy_set_queue(_layerSurface, NULL);
    }
    WL.wl_event_queue_destroy(queue);

    if (!_configured || ![self attachPixel]) {
        [self release];
        return nil;
    }
    return self;
}

// A surface is mapped, and can have the keyboard, only with contents: one transparent pixel.
- (BOOL) attachPixel {
    const uint32_t pixel = 0;
    int fd = WaylandCreateAnonymousFile(sizeof(pixel));
    if (fd < 0)
        return NO;
    if (write(fd, &pixel, sizeof(pixel)) != (ssize_t) sizeof(pixel)) {
        close(fd);
        return NO;
    }
    union wl_argument poolArgs[3] = {{.o = NULL}, {.h = fd}, {.i = (int32_t) sizeof(pixel)}};
    struct wl_proxy *pool = [self create: _connection->_shm
                                  opcode: WP_SHM_CREATE_POOL
                               interface: &wl_shm_pool_interface
                               arguments: poolArgs];
    close(fd);
    if (pool == NULL)
        return NO;
    union wl_argument bufferArgs[6] = {{.o = NULL}, {.i = 0}, {.i = 1}, {.i = 1}, {.i = (int32_t) sizeof(pixel)},
                                       {.u = WP_SHM_FORMAT_ARGB8888}};
    _buffer = [self create: pool
                    opcode: WP_SHM_POOL_CREATE_BUFFER
                 interface: &wl_buffer_interface
                 arguments: bufferArgs];
    WaylandMarshal(pool, WP_SHM_POOL_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, (union wl_argument[1]) {{.o = NULL}});
    if (_buffer == NULL)
        return NO;
    union wl_argument attach[3] = {{.o = (struct wl_object *) _buffer}, {.i = 0}, {.i = 0}};
    WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, NULL);
    return YES;
}

- (void) dealloc {
    if (_layerSurface != NULL)
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_surface != NULL)
        WaylandMarshal(_surface, WP_SURFACE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_buffer != NULL)
        WaylandMarshal(_buffer, WP_BUFFER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
    [super dealloc];
}

- (struct wl_proxy *) surface {
    return _surface;
}

- (void) letFocusGo {
    union wl_argument mode[1] = {{.u = WP_LAYER_KEYBOARD_ON_DEMAND}};
    WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY, NULL, 0, mode);
    WaylandMarshal(_surface, WP_SURFACE_COMMIT, NULL, 0, NULL);
    [_connection flush];
}

- (void) handleEvent: (uint32_t) opcode arguments: (union wl_argument *) args {
    // A "closed" event needs nothing: the surface loses the keyboard, and is destroyed then.
    if (opcode == WP_LAYER_SURFACE_EV_CONFIGURE) {
        union wl_argument ack[1] = {{.u = args[0].u}};
        WaylandMarshal(_layerSurface, WP_LAYER_SURFACE_ACK_CONFIGURE, NULL, 0, ack);
        _configured = YES;
    }
}

@end
