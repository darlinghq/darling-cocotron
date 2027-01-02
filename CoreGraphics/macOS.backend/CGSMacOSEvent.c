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

#include "CGSMacOSEvent.h"

#include <string.h>

uint64_t cgs_flags_from_mods(uint32_t mods) {
    uint64_t flags = 0;
    if (mods & DH_MOD_SHIFT)
        flags |= CGS_FLAG_SHIFT;
    if (mods & DH_MOD_CTRL)
        flags |= CGS_FLAG_CONTROL;
    if (mods & DH_MOD_ALT)
        flags |= CGS_FLAG_ALTERNATE;
    if (mods & DH_MOD_CMD)
        flags |= CGS_FLAG_COMMAND;
    if (mods & DH_MOD_CAPS)
        flags |= CGS_FLAG_CAPS;
    return flags;
}

// Button 0 is the left one, 1 the right one, the others are "other".
static int mouse_type(uint32_t host_type, uint32_t button) {
    static const int left[] = {0, CGS_CGEVENT_MOUSE_MOVED, CGS_CGEVENT_LEFT_MOUSE_DOWN, CGS_CGEVENT_LEFT_MOUSE_UP,
                               CGS_CGEVENT_LEFT_MOUSE_DRAGGED};
    static const int right[] = {0, CGS_CGEVENT_MOUSE_MOVED, CGS_CGEVENT_RIGHT_MOUSE_DOWN, CGS_CGEVENT_RIGHT_MOUSE_UP,
                                CGS_CGEVENT_RIGHT_MOUSE_DRAGGED};
    static const int other[] = {0, CGS_CGEVENT_MOUSE_MOVED, CGS_CGEVENT_OTHER_MOUSE_DOWN, CGS_CGEVENT_OTHER_MOUSE_UP,
                                CGS_CGEVENT_OTHER_MOUSE_DRAGGED};
    return button == 0 ? left[host_type] : button == 1 ? right[host_type] : other[host_type];
}

static void fill_mouse(uint32_t host_type, uint32_t button, double x, double y, uint64_t flags,
                       uint64_t time_ns, cgs_action *out) {
    out->kind = CGS_ACTION_MOUSE;
    out->cg_type = mouse_type(host_type, button);
    out->button = host_type == DH_EV_MOUSE_MOVE ? 0 : (int) button;
    out->x = x;
    out->y = y;
    out->flags = flags;
    out->route_to_window = host_type != DH_EV_MOUSE_MOVE;
    out->click_state = 1;
    out->time_ns = time_ns;
}

int cgs_key_never_text(uint32_t code) {
    // Modifiers and fn (54-63), F1-F20, help, home, page up and down, end, forward delete, the arrows and keypad Clear (71).
    static const uint8_t codes[] = {54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
                                    103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 71, 114, 115, 116, 117, 119, 121, 123,
                                    124, 125, 126};
    for (unsigned i = 0; i < sizeof codes; i++)
        if (codes[i] == code)
            return 1;
    return 0;
}

static int is_modifier_key(uint32_t code) {
    return code >= 54 && code <= 63;
}

static int scalar_valid(uint32_t c) {
    return c != 0 && c <= 0x10FFFF && !(c >= 0xD800 && c <= 0xDFFF);
}

static unsigned utf16_of(uint32_t c, uint16_t *out) {
    if (c < 0x10000) {
        out[0] = (uint16_t) c;
        return 1;
    }
    c -= 0x10000;
    out[0] = (uint16_t) (0xD800 + (c >> 10));
    out[1] = (uint16_t) (0xDC00 + (c & 0x3FF));
    return 2;
}

// One character of a key event: x or y of a KEY_DOWN, code of a TEXT. 0 and anything that is not a scalar mean none.
static unsigned fill_chars(uint32_t scalar, uint16_t *out) {
    return scalar_valid(scalar) ? utf16_of(scalar, out) : 0;
}

static void fill_key(uint32_t code, int down, uint32_t mods, int repeat, uint64_t time_ns, cgs_action *out) {
    out->kind = CGS_ACTION_KEY;
    out->cg_type = is_modifier_key(code) ? CGS_CGEVENT_FLAGS_CHANGED : down ? CGS_CGEVENT_KEY_DOWN : CGS_CGEVENT_KEY_UP;
    out->key_code = code;
    out->flags = cgs_flags_from_mods(mods);
    out->repeat = repeat;
    out->time_ns = time_ns;
    out->down = down;
}

static int is_held(const cgs_evwin *win, uint32_t code) {
    return (win->keys_held[code >> 5] >> (code & 31)) & 1;
}

// The flags of the modifier keys that are down, which CGEvent gives a key event: the bit of each side (left Shift is
// 0x20002), and fn, which has a key code but no bit in mods. In the state after the event that is being decoded.
static uint64_t held_flags(const cgs_evwin *win) {
    static const struct {
        uint32_t code;
        uint64_t flag;
    } sides[] = {{59, CGS_DEVICE_LCTL}, {56, CGS_DEVICE_LSHIFT}, {60, CGS_DEVICE_RSHIFT}, {55, CGS_DEVICE_LCMD},
                 {54, CGS_DEVICE_RCMD}, {58, CGS_DEVICE_LALT}, {61, CGS_DEVICE_RALT}, {62, CGS_DEVICE_RCTL},
                 {63, CGS_FLAG_SECONDARY_FN}};
    uint64_t flags = 0;
    for (unsigned i = 0; i < sizeof sides / sizeof sides[0]; i++)
        if (is_held(win, sides[i].code))
            flags |= sides[i].flag;
    return flags;
}

static void key_held(cgs_evwin *win, uint32_t code, int down) {
    if (down)
        win->keys_held[code >> 5] |= 1u << (code & 31);
    else
        win->keys_held[code >> 5] &= ~(1u << (code & 31));
}

static void remember_chars(cgs_evwin *win, uint32_t code, const cgs_action *a) {
    cgs_keymem *m = &win->keymem[code];
    memcpy(m->chars, a->chars, sizeof m->chars);
    memcpy(m->unmod, a->unmod, sizeof m->unmod);
    m->chars_len = a->chars_len;
    m->unmod_len = a->unmod_len;
    m->no_chars = a->no_chars;
    m->valid = 1;
}

// The key up gets what its key down had; a key that went down before the window was seen gets none (derived).
static void recall_chars(cgs_evwin *win, uint32_t code, cgs_action *a) {
    cgs_keymem *m = &win->keymem[code];
    if (!m->valid)
        return;
    memcpy(a->chars, m->chars, sizeof a->chars);
    memcpy(a->unmod, m->unmod, sizeof a->unmod);
    a->chars_len = m->chars_len;
    a->unmod_len = m->unmod_len;
    a->no_chars = m->no_chars;
    m->valid = 0;
}

void cgs_event_decode(cgs_evwin *win, const dh_event *ev, cgs_action *out) {
    memset(out, 0, sizeof *out);
    out->kind = CGS_ACTION_NONE;
    if (win == NULL) {
        out->kind = ev->type == DH_EV_SCREEN_CHANGED ? CGS_ACTION_SCREENS
                    : ev->type == DH_EV_MENU         ? CGS_ACTION_MENU
                    : ev->type == DH_EV_QUIT         ? CGS_ACTION_QUIT
                                                     : CGS_ACTION_NONE;
        if (ev->type == DH_EV_MENU) {
            out->menu_number = ev->code;
            out->menu_serial = (uint32_t) ev->x;
        }
        if (ev->type == DH_EV_APP_ACTIVATE) {
            out->kind = CGS_ACTION_LOG;
            out->log_type = ev->type;
        }
        return;
    }
    switch (ev->type) {
    case DH_EV_MOUSE_MOVE:
    case DH_EV_MOUSE_DOWN:
    case DH_EV_MOUSE_UP:
    case DH_EV_MOUSE_DRAG: {
        double x, y;
        cgs_host_to_global(ev->x, ev->y, win->scale_pct, win->frame, win->main_max_y, &x, &y);
        win->last_x = x;
        win->last_y = y;
        if (ev->type == DH_EV_MOUSE_DOWN && ev->code < 32)
            win->held |= 1u << ev->code;
        else if (ev->type == DH_EV_MOUSE_UP && ev->code < 32)
            win->held &= ~(1u << ev->code);
        win->last_flags = cgs_flags_from_mods(ev->mods);
        fill_mouse(ev->type, ev->code, x, y, win->last_flags, dh_u64(ev->time_lo, ev->time_hi), out);
        break;
    }
    case DH_EV_FOCUS:
        out->kind = CGS_ACTION_FOCUS;
        out->focused = ev->code != 0;
        break;
    case DH_EV_CLOSE_REQUEST:
        out->kind = CGS_ACTION_CLOSE;
        break;
    case DH_EV_RESIZE: {
        // x, y: the new size in pixels; code: the new scale_pct.
        uint32_t scale = ev->code;
        out->kind = CGS_ACTION_LOG;
        out->log_type = ev->type;
        if (!cgs_scale_pct_valid(scale) || ev->x < 1 || ev->y < 1)
            break;
        if (scale == win->scale_pct) { // a size change alone: the user resized the window
            out->kind = CGS_ACTION_SIZE;
            out->size_w = (uint32_t) ev->x < win->max_w ? (uint32_t) ev->x : win->max_w;
            out->size_h = (uint32_t) ev->y < win->max_h ? (uint32_t) ev->y : win->max_h;
            break;
        }
        out->kind = CGS_ACTION_SCALE;
        out->old_scale_pct = win->scale_pct;
        out->scale_pct = scale;
        out->clamped = ev->x > (int32_t) win->max_w || ev->y > (int32_t) win->max_h;
        win->scale_pct = scale;
        break;
    }
    case DH_EV_MOVE:
        out->kind = CGS_ACTION_MOVE;
        out->move_x = ev->x;
        out->move_y = ev->y;
        break;
    case DH_EV_SCROLL: {
        int dx = DH_SCROLL_DX(ev->code), dy = DH_SCROLL_DY(ev->code);
        if (dx == 0 && dy == 0)
            break; // the host never sends it
        double x, y;
        cgs_host_to_global(ev->x, ev->y, win->scale_pct, win->frame, win->main_max_y, &x, &y);
        win->last_x = x;
        win->last_y = y;
        win->last_flags = cgs_flags_from_mods(ev->mods);
        out->kind = CGS_ACTION_SCROLL;
        out->cg_type = CGS_CGEVENT_SCROLL_WHEEL;
        out->x = x;
        out->y = y;
        out->flags = win->last_flags;
        out->scroll_dx = dx;
        out->scroll_dy = dy;
        out->time_ns = dh_u64(ev->time_lo, ev->time_hi);
        break;
    }
    case DH_EV_KEY_DOWN:
    case DH_EV_KEY_UP: {
        int down = ev->type == DH_EV_KEY_DOWN;
        if (ev->code > CGS_KEY_CODE_MAX) {
            out->kind = CGS_ACTION_LOG;
            out->log_type = ev->type;
            break;
        }
        // A key up belongs to a key down that was sent; one that was not is dropped, so that nothing stays down.
        if (!down && !is_held(win, ev->code))
            break;
        key_held(win, ev->code, down);
        fill_key(ev->code, down, ev->mods, down && (ev->flags & DH_EVF_REPEAT) != 0, dh_u64(ev->time_lo, ev->time_hi), out);
        out->flags |= held_flags(win);
        if (is_modifier_key(ev->code)) {
            // CGEventSource reads a modifier key as down while its flag is set, and the other side may still hold the flag.
            out->sync_keys = 1;
            memcpy(out->held, win->keys_held, sizeof out->held);
        }
        if (down) {
            // x: the character, y: the one without modifiers. A key that could carry text and has no x is a dead key or
            // one whose TEXT follows: its event is to have no characters, which _CGEventKeyboardSetNoCharacters says.
            out->chars_len = fill_chars((uint32_t) ev->x, out->chars);
            out->unmod_len = fill_chars((uint32_t) ev->y, out->unmod);
            // Control with Space or '@' makes U+0000, which x cannot say (0 is none): the text says that a client makes it
            // from mods and y.
            if (out->chars_len == 0 && (ev->mods & DH_MOD_CTRL) && (ev->y == ' ' || ev->y == '@')) {
                out->chars[0] = 0;
                out->chars_len = 1;
            }
            // A character of control (below U+0020 or U+007F) is not what the key makes without modifiers; a host that
            // gives one is not following the text, so it counts as none rather than as a character of the key.
            if (ev->x == 0 && ev->y != 0 && (ev->y < 0x20 || ev->y == 0x7F))
                out->unmod_len = 0;
            out->no_chars = out->chars_len == 0 && !cgs_key_never_text(ev->code);
            remember_chars(win, ev->code, out);
        } else {
            recall_chars(win, ev->code, out);
        }
        break;
    }
    case DH_EV_TEXT:
        // Text that is not one key and one character (an input method, a dead key's result, several characters): it has
        // no key, so it is a key event with the code CGS_KEY_CODE_TEXT that carries it, down and up (see the action).
        out->chars_len = fill_chars(ev->code, out->chars);
        if (out->chars_len == 0)
            break;
        // With Command or Control held the text would be tried as a shortcut or dropped: it is inserted text, so neither.
        fill_key(CGS_KEY_CODE_TEXT, 1, ev->mods & ~(DH_MOD_CMD | DH_MOD_CTRL), (ev->flags & DH_EVF_REPEAT) != 0,
                 dh_u64(ev->time_lo, ev->time_hi), out);
        out->chars_len = fill_chars(ev->code, out->chars);
        out->text_only = 1;
        break;
    case DH_EV_APP_ACTIVATE:
    case DH_EV_SCREEN_CHANGED:
        out->kind = CGS_ACTION_LOG;
        out->log_type = ev->type;
        break;
    default:
        break; // PRESENT_DONE is never requested
    }
}

unsigned cgs_event_release_keys(cgs_evwin *win, cgs_action *out, unsigned max) {
    unsigned n = 0;
    for (uint32_t code = 0; code <= CGS_KEY_CODE_MAX && n < max; code++) {
        if (!(win->keys_held[code >> 5] & (1u << (code & 31))))
            continue;
        // Caps Lock (57) is a state, not a key that is held: a window that saw it on says nothing of it when it goes,
        // as a release would turn it off for the program. Its bit is only cleared below.
        if (code == CGS_KEY_CAPS_LOCK)
            continue;
        memset(&out[n], 0, sizeof out[n]);
        fill_key(code, 0, 0, 0, 0, &out[n]);
        recall_chars(win, code, &out[n]);
        n++;
    }
    memset(win->keys_held, 0, sizeof win->keys_held);
    return n;
}

unsigned cgs_event_release_held(cgs_evwin *win, cgs_action *out, unsigned max) {
    unsigned n = 0;
    for (uint32_t button = 0; button < 32 && n < max; button++) {
        if (!(win->held & (1u << button)))
            continue;
        memset(&out[n], 0, sizeof out[n]);
        fill_mouse(DH_EV_MOUSE_UP, button, win->last_x, win->last_y, win->last_flags, 0, &out[n]);
        n++;
    }
    win->held = 0;
    return n;
}

int cgs_event_first_of_type(uint32_t *mask, uint32_t type) {
    uint32_t bit = 1u << (type & 31);
    int first = !(*mask & bit);
    *mask |= bit;
    return first;
}
