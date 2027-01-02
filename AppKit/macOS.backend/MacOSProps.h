/* AppKit macOS backend: which window properties the host can honour.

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

// Plain C. plans/gui-backend-contract.md section 9 ("CGWindow -setLevel:, ..."): the host windows are borderless, opaque,
// without shadow, at the normal level, and they take the mouse. A borderless window above the normal level (a menu) is a
// pop-up of the host: above the other windows, never with the keyboard focus, with a shadow, translucent if it asks for it.

#ifndef MACOSPROPS_H
#define MACOSPROPS_H

#include <stdint.h>

// The bits of NSWindowStyleMask that ask for a frame the host draws: Titled, Closable, Miniaturizable, Resizable.
// MacOSWindow.m asserts that they are the values of NSWindow.h.
#define MAB_STYLE_FRAME_BITS 0x0Fu
#define MAB_STYLE_TITLED 0x01u

// The window properties that are sent before the platform window exists, and so are read when it is made.
typedef struct mab_props {
    long level;
    uint64_t style_mask;
    int opaque;
    double alpha;
    int has_shadow;
    int ignores_mouse;
} mab_props;

typedef enum {
    MAB_PROP_OK,
    MAB_PROP_LEVEL,
    MAB_PROP_STYLE,
    MAB_PROP_OPAQUE,
    MAB_PROP_ALPHA,
    MAB_PROP_SHADOW,
    MAB_PROP_IGNORES_MOUSE
} mab_prop_problem;

// Whether a style mask is one the host can show: titled (the host draws the title bar) or borderless, whatever else is set (AppKit's private window bit among it).
int mab_style_ok(uint64_t style_mask);
// Whether a window of this level and style is shown as a pop-up.
int mab_is_popup(long level, uint64_t style_mask);
// Whether the level of a window is left out: the host has no levels for the window with a title bar it draws, so an alert
// or a panel above the others (NSModalPanelWindowLevel, NSFloatingWindowLevel) is shown as an ordinary titled window.
int mab_level_is_ignored(long level, uint64_t style_mask);
// The first property, in the order of the enum, that the host cannot honour; MAB_PROP_OK when there is none.
mab_prop_problem mab_props_problem(const mab_props *props);

// What decides whether the main menu needs a window of its own (MacOSMenuWindow.h).
typedef struct mab_menu_state {
    long items;      // of the main menu
    int regular;     // an application with a menu, not an agent or a tool
    int running;     // it has started to take events
    int hidden;      // the user hid it
    int strip_shown; // a visible window carries the menu
} mab_menu_state;

int mab_wants_menu_window(const mab_menu_state *state);
// Its width: the titles, but wide enough for a title bar and no wider than the screen (what is cut off is in the strip's overflow menu).
double mab_menu_window_width(double titles, double screen);

#endif
