/* CoreGraphics Wayland backend: the toplevels of other clients.

 Copyright (C) 2026 Lubos Dolezel

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import "CGSWaylandForeignToplevels.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSValue.h>

@implementation CGSWaylandForeignToplevels

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection {
    if ((self = [super init]) != nil) {
        _connection = connection;
        _activated = [[NSMutableDictionary alloc] init];
        _pending = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void) dealloc {
    [_activated release];
    [_pending release];
    [super dealloc];
}

- (void) setManager: (struct wl_proxy *) manager {
    _manager = manager;
}

static void destroyHandle(struct wl_proxy *handle) {
    union wl_argument args[1] = {{.o = NULL}};
    WaylandMarshal(handle, WP_FOREIGN_TOPLEVEL_HANDLE_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, args);
}

- (void) stop {
    _manager = NULL;
    [_activated removeAllObjects];
    [_pending removeAllObjects];
}

- (BOOL) listsActivatedToplevel {
    return [_activated count] > 0;
}

- (void) handleEvent: (uint32_t) opcode
                kind: (CGSWaylandObjectKind) kind
               proxy: (struct wl_proxy *) proxy
           arguments: (union wl_argument *) args {
    NSValue *key = [NSValue valueWithPointer: proxy];

    if (kind == CGSWaylandObjectForeignToplevelManager) {
        if (opcode == WP_FOREIGN_TOPLEVEL_MANAGER_EV_TOPLEVEL) {
            [_connection attachDispatcherTo: (struct wl_proxy *) args[0].o
                                       kind: CGSWaylandObjectForeignToplevelHandle
                                     object: self];
        } else if (opcode == WP_FOREIGN_TOPLEVEL_MANAGER_EV_FINISHED) {
            _manager = NULL;
        }
        return;
    }
    if (opcode == WP_FOREIGN_TOPLEVEL_HANDLE_EV_STATE) {
        // The state is an array of uint32 values; the flag is only in force once the done event follows.
        struct wl_array *states = args[0].a;
        BOOL activated = NO;
        for (size_t i = 0; i + sizeof(uint32_t) <= states->size; i += sizeof(uint32_t)) {
            if (WaylandArrayWord(states, i / sizeof(uint32_t)) == WP_FOREIGN_TOPLEVEL_STATE_ACTIVATED)
                activated = YES;
        }
        [_pending setObject: [NSNumber numberWithBool: activated] forKey: key];
    } else if (opcode == WP_FOREIGN_TOPLEVEL_HANDLE_EV_DONE) {
        NSNumber *state = [_pending objectForKey: key];
        BOOL becameActivated = NO;
        if (state != nil) {
            if ([state boolValue]) {
                becameActivated = [_activated objectForKey: key] == nil;
                [_activated setObject: [NSNumber numberWithBool: YES] forKey: key];
            } else {
                [_activated removeObjectForKey: key];
            }
            [_pending removeObjectForKey: key];
        }
        if (becameActivated)
            [_connection foreignToplevelActivated];
    } else if (opcode == WP_FOREIGN_TOPLEVEL_HANDLE_EV_CLOSED) {
        [_activated removeObjectForKey: key];
        [_pending removeObjectForKey: key];
        destroyHandle(proxy);
    }
}

@end
