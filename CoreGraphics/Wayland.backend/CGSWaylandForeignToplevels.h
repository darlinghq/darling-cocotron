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

// Where the compositor offers wlr-foreign-toplevel-management, the process learns which toplevel has the focus even
// when it is not one of its own. An application that has no window at all (its last one was closed) still is the
// front process, since xdg-shell and wl_keyboard cannot tell it that the user went to another client: it has no
// surface that could receive a leave. A toplevel of another client becoming the activated one is that news.

#ifndef CGSWAYLANDFOREIGNTOPLEVELS_H
#define CGSWAYLANDFOREIGNTOPLEVELS_H

#import "CGSConnectionWayland.h"
#import <Foundation/NSDictionary.h>
#import <Foundation/NSObject.h>

@interface CGSWaylandForeignToplevels : NSObject {
    CGSConnectionWayland *_connection; // not retained: the connection owns this object
    struct wl_proxy *_manager;
    // handle -> @YES while the last complete state (the one a done event closed) has the activated flag
    NSMutableDictionary *_activated;
    // handle -> whether the state event since the last done has the activated flag
    NSMutableDictionary *_pending;
}

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection;
// The compositor's manager global arrived (or is gone: NULL).
- (void) setManager: (struct wl_proxy *) manager;
// An event of the manager or of one of the handles it made.
- (void) handleEvent: (uint32_t) opcode
                kind: (CGSWaylandObjectKind) kind
               proxy: (struct wl_proxy *) proxy
           arguments: (union wl_argument *) args;
- (void) stop;
// Whether the compositor lists any toplevel, of any client, as activated.
- (BOOL) listsActivatedToplevel;

@end

#endif
