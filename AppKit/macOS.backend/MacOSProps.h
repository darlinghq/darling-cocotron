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
// without shadow, at the normal level, and they take the mouse. A borderless menu-like window above the normal level is a
// pop-up of the host: above the other windows, never with the keyboard focus, with a shadow, translucent if it asks for it.
// Unsupported properties are logged once and left out via mab_props_ignored; mab_props_problem/mab_level_is_ignored remain
// as the contract-check predicates tested by test_props.c.

#ifndef MACOSPROPS_H
#define MACOSPROPS_H

#include <stdint.h>

// The bits of NSWindowStyleMask that ask for a frame the host draws: Titled, Closable, Miniaturizable, Resizable.
// MacOSWindow.m asserts that they are the values of NSWindow.h.
#define MAB_STYLE_FRAME_BITS 0x0Fu
#define MAB_STYLE_TITLED 0x01u
// NSAppKitPrivateWindow (NSWindow-Private.h): the style of AppKit's own helper windows, which the program does not find among its
// windows (the menu bar strip, the image of a drag, the poof of a removed item). MacOSWindow.m asserts the value.
#define MAB_STYLE_PRIVATE 0x8000000u

// The window properties that are sent before the platform window exists, and so are read when it is made.
typedef struct mab_props {
    long level;
    uint64_t style_mask;
    int opaque;
    double alpha;
    int has_shadow;
    int ignores_mouse;
    int menu_like; // a menu, a pop-up list, a tool tip or a pop-over of AppKit (MacOSWindow.m decides it by class)
} mab_props;

typedef enum {
    MAB_PROP_OK,
    MAB_PROP_LEVEL,
    MAB_PROP_STYLE,
    MAB_PROP_ALPHA,
    MAB_PROP_SHADOW,
    MAB_PROP_IGNORES_MOUSE
} mab_prop_problem;

// Whether a style mask is one the host can show: titled (the host draws the title bar) or borderless, whatever else is set (AppKit's private window bit among it).
int mab_style_ok(uint64_t style_mask);
// Whether a window of this level and style is shown as a pop-up. Only what is a menu or a menu-like helper (menu_like) is: a
// borderless window above the normal level that is anything else (a splash screen, the window of a game that fills the screen)
// is an ordinary borderless window, because the host shows a pop-up only while the program also shows an ordinary window and
// has the keyboard.
int mab_is_popup(long level, uint64_t style_mask, int menu_like);
// Whether the level of a window is left out: the host has no levels for the window with a title bar it draws, so an alert
// or a panel above the others (NSModalPanelWindowLevel, NSFloatingWindowLevel) is shown as an ordinary titled window, and a
// borderless window above the normal level that is no pop-up is shown as an ordinary borderless one.
int mab_level_is_ignored(long level, uint64_t style_mask, int menu_like);
// Whether a window that is not opaque is made opaque towards the host: every one that is not a pop-up. The host keeps transparency
// only for pop-ups, so a rounded or see-through splash screen is shown, with its see-through pixels as the backing has them: the
// backing is zeroed, and the window clears its background with the Copy operation, so they are 0,0,0,0, which the host takes as
// opaque (alpha forced to 255) and shows as BLACK, a partly transparent pixel as its colour over black (the backing is
// premultiplied). The host's own layer is never seen through.
int mab_opaque_is_ignored(int opaque, int popup);
// Whether a window is one of AppKit's own menu-like helpers, which are the pop-ups of the host: one of the classes of the menus
// (class_match, decided by MacOSWindow.m) or a borderless window of the private style. Only those.
int mab_is_menu_like(uint64_t style_mask, int class_match);
// The style the host makes the window with: the frame bits (Closable, Miniaturizable, Resizable) without a title bar are left
// out, as the host draws no frame that is not a title bar.
uint64_t mab_effective_style(uint64_t style_mask);
// What the host cannot honour of a window and leaves out (the window is shown all the same, one log line each, nothing raises).
enum {
    MAB_IGNORED_LEVEL = 1u << 0,
    MAB_IGNORED_STYLE = 1u << 1,
    MAB_IGNORED_OPAQUE = 1u << 2,
    MAB_IGNORED_ALPHA = 1u << 3,
    MAB_IGNORED_SHADOW = 1u << 4,
    MAB_IGNORED_MOUSE = 1u << 5
};
unsigned mab_props_ignored(const mab_props *props);
// The same for a change made later: the level a window is given (a pop-up stays above the others, any other stays at the normal
// level), and the opacity a window that is not translucent is given (it stays opaque).
int mab_level_set_ignored(int popup, long value);
int mab_opaque_set_ignored(int opaque, int translucent);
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

// What the menu bar does when its run loop is about to sleep (MacOSMenuBar.m). The table is looked at anew only when nothing is
// being done with the old one: not in the wake that the menu's own timer made, not while it is built (the program's validation
// can run the run loop), not while a choice is read and not acted on (a program that fills its menu anew would take the chosen
// item out of it before its action is sent), and only with a menu, in a program that has started to take events.
typedef enum {
    MAB_MENU_UPDATE_NONE,
    MAB_MENU_UPDATE_BUILD, // now
    MAB_MENU_UPDATE_WAIT   // until the gap since the last look has passed: wait_out seconds
} mab_menu_update;
typedef struct mab_menu_update_state {
    int own_wake, building;
    unsigned choices;
    int has_menu, running;
    double last, now, gap;
} mab_menu_update_state;
mab_menu_update mab_menu_bar_update(const mab_menu_update_state *state, double *wait_out);

// The index in the items of the newest table of the item the host names by number (from 1), or -1 when there is none: the
// number is of the table the host had, and the table can be shorter now (a menu that got smaller, a refused table that left the old
// one).
long mab_menu_choice_index(uint32_t number, uint32_t count);

// Quit. The host's Quit is asked of the program and answered at once (the program may take as long as it likes to ask the user),
// and a later No is sent when the termination is not going on any more.
typedef struct mab_quit {
    int asked; // the host was told that the program is asking
} mab_quit;
// A Quit request: the host is told the program is asking, and the program is asked to terminate unless it is doing so already.
// Returns whether to ask (terminate:).
int mab_quit_request(mab_quit *quit, int terminating);
// Run when the run loop sleeps: returns 1 when the host is to be told No (the asking ended without a termination).
int mab_quit_ended(mab_quit *quit, int terminating);

// What the window that carries the main menu does (MacOSMenuWindow.m), each time the run loop sleeps.
typedef enum {
    MAB_MENU_WINDOW_NONE,
    MAB_MENU_WINDOW_HIDE,  // not wanted any more and shown: order it out, and stop the timer
    MAB_MENU_WINDOW_REFIT, // shown, and its titles no longer fit its width: fit it again (it is not ordered in again)
    MAB_MENU_WINDOW_ARM    // wanted, not shown, no timer: show it after the delay
} mab_menu_window_step;
mab_menu_window_step mab_menu_window_update(int wanted, int visible, int timer_armed, int width_changed);
// Whether showing it orders it in: only a window that is not shown, or the keyboard goes back to the program at each change.
int mab_menu_window_orders_in(int visible);

#endif
