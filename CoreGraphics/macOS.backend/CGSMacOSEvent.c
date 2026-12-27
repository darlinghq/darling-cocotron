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

void cgs_event_decode(cgs_evwin *win, const dh_event *ev, cgs_action *out) {
    memset(out, 0, sizeof *out);
    out->kind = CGS_ACTION_NONE;
    if (win == NULL) {
        out->kind = ev->type == DH_EV_SCREEN_CHANGED ? CGS_ACTION_SCREENS : CGS_ACTION_NONE;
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
        out->kind = CGS_ACTION_LOG; // a size change alone: a G3 window cannot be resized by the host
        out->log_type = ev->type;
        if (!cgs_scale_pct_valid(scale) || scale == win->scale_pct)
            break;
        out->kind = CGS_ACTION_SCALE;
        out->old_scale_pct = win->scale_pct;
        out->scale_pct = scale;
        out->clamped = ev->x > (int32_t) win->max_w || ev->y > (int32_t) win->max_h;
        win->scale_pct = scale;
        break;
    }
    case DH_EV_SCROLL:
    case DH_EV_KEY_DOWN:
    case DH_EV_KEY_UP:
    case DH_EV_TEXT:
    case DH_EV_APP_ACTIVATE:
    case DH_EV_SCREEN_CHANGED:
        out->kind = CGS_ACTION_LOG;
        out->log_type = ev->type;
        break;
    default:
        break; // PRESENT_DONE is never requested
    }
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
