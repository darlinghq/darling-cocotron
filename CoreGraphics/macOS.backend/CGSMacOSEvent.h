/* CoreGraphics macOS backend: decoding host events.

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

// Plain C. Turns a dh_event into what the backend posts into CoreGraphics, without posting it: plans/gui-backend-contract.md
// section 6. The numbers of CGEventType and CGEventFlags are those of CGEventTypes.h, which the Objective-C side asserts.

#ifndef CGSMACOSEVENT_H
#define CGSMACOSEVENT_H

#include <stdint.h>

#include "CGSMacOSGeom.h"

// CGEventType values of the mouse.
#define CGS_CGEVENT_LEFT_MOUSE_DOWN 1
#define CGS_CGEVENT_LEFT_MOUSE_UP 2
#define CGS_CGEVENT_RIGHT_MOUSE_DOWN 3
#define CGS_CGEVENT_RIGHT_MOUSE_UP 4
#define CGS_CGEVENT_MOUSE_MOVED 5
#define CGS_CGEVENT_LEFT_MOUSE_DRAGGED 6
#define CGS_CGEVENT_RIGHT_MOUSE_DRAGGED 7
#define CGS_CGEVENT_OTHER_MOUSE_DOWN 25
#define CGS_CGEVENT_OTHER_MOUSE_UP 26
#define CGS_CGEVENT_OTHER_MOUSE_DRAGGED 27
// CGEventType values of the keyboard and the scroll wheel.
#define CGS_CGEVENT_KEY_DOWN 10
#define CGS_CGEVENT_KEY_UP 11
#define CGS_CGEVENT_FLAGS_CHANGED 12
#define CGS_CGEVENT_SCROLL_WHEEL 22
// The largest raw macOS virtual key code a key event may carry; anything above is dropped.
#define CGS_KEY_CODE_MAX 127u
// The key code of the key event that carries a TEXT (no key has it): above every code the host sends.
#define CGS_KEY_CODE_TEXT 0xFFFFu
#define CGS_KEY_CAPS_LOCK 57u
// The bits of the modifier keys by side (NX_DEVICE*KEYMASK of IOLLEvent.h, which the Objective-C side asserts), and fn.
#define CGS_DEVICE_LCTL 0x00000001ull
#define CGS_DEVICE_LSHIFT 0x00000002ull
#define CGS_DEVICE_RSHIFT 0x00000004ull
#define CGS_DEVICE_LCMD 0x00000008ull
#define CGS_DEVICE_RCMD 0x00000010ull
#define CGS_DEVICE_LALT 0x00000020ull
#define CGS_DEVICE_RALT 0x00000040ull
#define CGS_DEVICE_RCTL 0x00002000ull
#define CGS_FLAG_SECONDARY_FN 0x00800000ull
// CGEventFlags bits.
#define CGS_FLAG_CAPS 0x00010000ull
#define CGS_FLAG_SHIFT 0x00020000ull
#define CGS_FLAG_CONTROL 0x00040000ull
#define CGS_FLAG_ALTERNATE 0x00080000ull
#define CGS_FLAG_COMMAND 0x00100000ull

// The characters of the last KEY_DOWN of a key, which its KEY_UP carries too (as on macOS).
typedef struct cgs_keymem {
    uint16_t chars[2], unmod[2];
    unsigned chars_len, unmod_len;
    int no_chars, valid;
} cgs_keymem;

// What the backend knows of one window, which decoding needs. Main thread only.
typedef struct cgs_evwin {
    cgs_rect frame; // Cocoa global points
    double main_max_y;
    uint32_t scale_pct;
    uint32_t max_w, max_h;
    uint32_t held;  // bit n: mouse button n is down
    double last_x, last_y; // CG global, the newest mouse event
    uint64_t last_flags;
    uint32_t keys_held[4]; // bit n of the array: the key with virtual code n is down
    cgs_keymem keymem[CGS_KEY_CODE_MAX + 1];
} cgs_evwin;

typedef enum {
    CGS_ACTION_NONE,         // dropped silently
    CGS_ACTION_LOG,          // dropped, and the first one of its kind is worth a log line (type is in log_type)
    CGS_ACTION_MOUSE,
    CGS_ACTION_KEY,          // a key event: cg_type KEY_DOWN, KEY_UP or FLAGS_CHANGED (a modifier key)
    CGS_ACTION_SCROLL,
    CGS_ACTION_CLOSE,        // kCGSToplevelEventCloseRequested
    CGS_ACTION_FOCUS,        // focused tells which
    CGS_ACTION_SCALE,        // the window's scale became scale_pct (it was old_scale_pct)
    CGS_ACTION_SIZE,         // the user made the window size_w x size_h pixels large
    CGS_ACTION_MOVE,         // the user moved the window: move_x, move_y
    CGS_ACTION_SCREENS,      // the connection queue: the displays changed
    CGS_ACTION_MENU,         // the connection queue: an item of the host's menu bar was chosen (menu_number, menu_serial)
    CGS_ACTION_QUIT          // the connection queue: the user wants the application to quit
} cgs_action_kind;

typedef struct cgs_action {
    cgs_action_kind kind;
    uint32_t log_type;       // the dh_event.type that was dropped
    int cg_type;             // CGS_CGEVENT_*
    int button;
    double x, y;             // CG global
    uint64_t flags;          // CGEventFlags
    int route_to_window;     // set the window fields: all but a move
    int click_state;
    uint64_t time_ns;
    int focused;
    uint32_t scale_pct, old_scale_pct;
    int clamped;             // a new size above the maximum: log it
    uint32_t size_w, size_h; // CGS_ACTION_SIZE, within the window's maximum
    int32_t move_x, move_y;  // CGS_ACTION_MOVE: the top left corner in points from the top left of the main display
    // CGS_ACTION_KEY: the key code, whether it is an autorepeat, and the characters of the event as UTF-16 (len 0: none
    // given, the event keeps the characters CoreGraphics derives from the key code: right for arrows and function keys).
    // unmod is the same for the characters without modifiers (len 0: derived). no_chars: the key could carry text and the host
    // gave none (a dead key, or its text comes as a TEXT), so the event has none (_CGEventKeyboardSetNoCharacters).
    // A key up has the characters of its key down (none remembered: derived). text_only: the event is a TEXT, posted
    // as a key down and a key up of CGS_KEY_CODE_TEXT with the characters.
    uint32_t key_code;
    int repeat, down, no_chars, text_only;
    // A modifier key event: the keys down after it (bit n: code n), which the state of CoreGraphics is synchronised with.
    int sync_keys;
    uint32_t held[4];
    uint16_t chars[2], unmod[2];
    unsigned chars_len, unmod_len;
    // CGS_ACTION_SCROLL: whole lines, signs as NSEvent deltaX and deltaY.
    int scroll_dx, scroll_dy;
    uint32_t menu_number, menu_serial;
} cgs_action;

uint64_t cgs_flags_from_mods(uint32_t mods);

// Decodes one event of a window queue, or of the connection queue when win is NULL, and keeps the held buttons and the
// scale of win up to date.
void cgs_event_decode(cgs_evwin *win, const dh_event *ev, cgs_action *out);

// 1 for keys that never produce text: modifiers, arrows, function and navigation keys.
int cgs_key_never_text(uint32_t code);
// Key-up (or flags changed) events for the keys still held, at most max, lowest code first, with no modifier flags; clears
// the held set.
unsigned cgs_event_release_keys(cgs_evwin *win, cgs_action *out, unsigned max);

// Mouse-up events for the buttons still held, lowest button first, at the last position; clears the held set. Returns
// how many were written (at most max).
unsigned cgs_event_release_held(cgs_evwin *win, cgs_action *out, unsigned max);

// 1 the first time a type is passed in the mask (bit n of the mask for type n), 0 afterwards.
int cgs_event_first_of_type(uint32_t *mask, uint32_t type);

#endif
