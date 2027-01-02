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

#import <Foundation/NSObject.h>
#include <stdint.h>
#include <wayland-util.h>

@class CGSConnectionWayland;
struct wl_proxy;

// Keeps the keyboard focus with the process while its focused window goes away: a compositor gives the focus of a window
// that goes to another client, which then becomes the active application, while on macOS closing a window does not
// activate another application. It is an invisible layer surface of one pixel that takes no pointer input. It has the
// keyboard "exclusive" while the window goes and "on demand" from then on, so a click, Alt-Tab or a new window of the
// process takes the focus from it as from any other surface.
@interface CGSWaylandFocusHolder : NSObject {
    CGSConnectionWayland *_connection; // not retained, it owns this object
    struct wl_proxy *_surface, *_layerSurface, *_buffer;
    BOOL _configured;
}

// Maps the surface with the keyboard exclusive, or returns nil when the compositor has no layer surfaces that can do so.
- (instancetype) initWithConnection: (CGSConnectionWayland *) connection;
- (struct wl_proxy *) surface;
// Once the window is gone: the focus may leave for whatever the user chooses.
- (void) letFocusGo;
- (void) handleEvent: (uint32_t) opcode arguments: (union wl_argument *) args;

@end
