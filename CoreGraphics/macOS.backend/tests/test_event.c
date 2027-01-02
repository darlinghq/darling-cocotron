/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the event decoding. Positions are those of plans/gui-backend-contract.md section 2 (a click at pixel
// (80, 304) of the 256 x 192 point window at scale 2 is the CG global point (140, 560)); CGEventType and CGEventFlags
// values are those of CGEventTypes.h.

#include <string.h>

#include "CGSMacOSEvent.h"
#include "check.h"

static cgs_evwin window(void) {
    cgs_evwin w;
    memset(&w, 0, sizeof w);
    w.frame = (cgs_rect){100, 300, 256, 192};
    w.main_max_y = 900;
    w.scale_pct = 200;
    w.max_w = 1024;
    w.max_h = 768;
    return w;
}

static dh_event event(uint32_t type, int32_t x, int32_t y, uint32_t code) {
    dh_event e;
    memset(&e, 0, sizeof e);
    e.type = type;
    e.x = x;
    e.y = y;
    e.code = code;
    return e;
}

int main(void) {
    cgs_evwin w = window();
    cgs_action a;

    dh_event down = event(DH_EV_MOUSE_DOWN, 80, 304, 0);
    down.mods = DH_MOD_SHIFT | DH_MOD_CMD;
    dh_set_u64(&down.time_lo, &down.time_hi, 0x123456789ull);
    cgs_event_decode(&w, &down, &a);
    CHECK(a.kind == CGS_ACTION_MOUSE && a.cg_type == 1 && a.button == 0 && a.route_to_window && a.click_state == 1);
    CHECK_NEAR(a.x, 140);
    CHECK_NEAR(a.y, 560);
    CHECK(a.flags == 0x20000ull + 0x100000ull && a.time_ns == 0x123456789ull && w.held == 1);

    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MOUSE_DRAG, .x = 100, .y = 304}, &a);
    CHECK(a.kind == CGS_ACTION_MOUSE && a.cg_type == 6 && a.route_to_window);
    CHECK_NEAR(a.x, 150); // pixel (100, 304): local (50, 152) points, the frame's top left is (100, 408)
    CHECK_NEAR(a.y, 560);
    dh_event up = event(DH_EV_MOUSE_UP, 80, 304, 0);
    cgs_event_decode(&w, &up, &a);
    CHECK(a.cg_type == 2 && w.held == 0);

    // A move names no window: AppKit picks it. Button 0.
    dh_event move = event(DH_EV_MOUSE_MOVE, 0, 0, 0);
    cgs_event_decode(&w, &move, &a);
    CHECK(a.kind == CGS_ACTION_MOUSE && a.cg_type == 5 && !a.route_to_window && a.button == 0);
    CHECK_NEAR(a.x, 100);
    CHECK_NEAR(a.y, 408);

    // Button codes: 0 left, 1 right, 2 and up the others.
    dh_event right = event(DH_EV_MOUSE_DOWN, 0, 0, 1), other = event(DH_EV_MOUSE_DOWN, 0, 0, 2);
    cgs_event_decode(&w, &right, &a);
    CHECK(a.cg_type == 3 && a.button == 1);
    cgs_event_decode(&w, &other, &a);
    CHECK(a.cg_type == 25 && a.button == 2 && w.held == 6);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MOUSE_DRAG, .code = 1}, &a);
    CHECK(a.cg_type == 7);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MOUSE_DRAG, .code = 2}, &a);
    CHECK(a.cg_type == 27);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MOUSE_UP, .code = 2}, &a);
    CHECK(a.cg_type == 26 && w.held == 2);

    // The connection is lost with the right button held: one mouse up for it, at the last position, then none.
    cgs_action ups[4];
    CHECK(cgs_event_release_held(&w, ups, 4) == 1);
    CHECK(ups[0].kind == CGS_ACTION_MOUSE && ups[0].cg_type == 4 && ups[0].button == 1 && ups[0].route_to_window);
    CHECK_NEAR(ups[0].x, 100);
    CHECK_NEAR(ups[0].y, 408);
    CHECK(w.held == 0 && cgs_event_release_held(&w, ups, 4) == 0);
    w.held = 7; // left, right, other: the left one first
    CHECK(cgs_event_release_held(&w, ups, 2) == 2 && ups[0].cg_type == 2 && ups[1].cg_type == 4 && w.held == 0);

    cgs_event_decode(&w, &(dh_event){.type = DH_EV_CLOSE_REQUEST}, &a);
    CHECK(a.kind == CGS_ACTION_CLOSE);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_FOCUS, .code = 1}, &a);
    CHECK(a.kind == CGS_ACTION_FOCUS && a.focused);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_FOCUS, .code = 0}, &a);
    CHECK(a.kind == CGS_ACTION_FOCUS && !a.focused);

    // RESIZE: x, y the new pixel size, code the new scale_pct. A size alone is the user's resizing, within the maximum.
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 600, .y = 400, .code = 200}, &a);
    CHECK(a.kind == CGS_ACTION_SIZE && a.size_w == (600 < w.max_w ? 600 : w.max_w) &&
          a.size_h == (400 < w.max_h ? 400 : w.max_h) && w.scale_pct == 200);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 70000, .y = 80000, .code = 200}, &a);
    CHECK(a.kind == CGS_ACTION_SIZE && a.size_w == w.max_w && a.size_h == w.max_h);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 0, .y = 80, .code = 200}, &a);
    CHECK(a.kind == CGS_ACTION_LOG && a.log_type == DH_EV_RESIZE);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 80, .y = -1, .code = 200}, &a);
    CHECK(a.kind == CGS_ACTION_LOG);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 256, .y = 192, .code = 100}, &a);
    CHECK(a.kind == CGS_ACTION_SCALE && a.old_scale_pct == 200 && a.scale_pct == 100 && !a.clamped && w.scale_pct == 100);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MOUSE_DOWN, .x = 40, .y = 152}, &a); // the new scale is in use
    CHECK_NEAR(a.x, 140);
    CHECK_NEAR(a.y, 560);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 2000, .y = 400, .code = 400}, &a);
    CHECK(a.kind == CGS_ACTION_SCALE && a.clamped);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_RESIZE, .x = 10, .y = 10, .code = 0}, &a);
    CHECK(a.kind == CGS_ACTION_LOG && w.scale_pct == 400); // a scale of 0 is not one

    // MOVE: the new top left corner, global points.
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MOVE, .x = -30, .y = 45}, &a);
    CHECK(a.kind == CGS_ACTION_MOVE && a.move_x == -30 && a.move_y == 45);

    // The ones nothing needs are dropped; the first of a type is the one to log.
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_PRESENT_DONE}, &a);
    CHECK(a.kind == CGS_ACTION_NONE);
    uint32_t mask = 0;
    CHECK(cgs_event_first_of_type(&mask, DH_EV_SCROLL) && !cgs_event_first_of_type(&mask, DH_EV_SCROLL) &&
          cgs_event_first_of_type(&mask, DH_EV_TEXT));

    // The connection queue.
    cgs_event_decode(NULL, &(dh_event){.type = DH_EV_SCREEN_CHANGED}, &a);
    CHECK(a.kind == CGS_ACTION_SCREENS);
    cgs_event_decode(NULL, &(dh_event){.type = DH_EV_APP_ACTIVATE}, &a);
    CHECK(a.kind == CGS_ACTION_LOG && a.log_type == DH_EV_APP_ACTIVATE);
    cgs_event_decode(NULL, &(dh_event){.type = DH_EV_MENU, .code = 7, .x = -2}, &a);
    CHECK(a.kind == CGS_ACTION_MENU && a.menu_number == 7 && a.menu_serial == 0xFFFFFFFEu);
    cgs_event_decode(NULL, &(dh_event){.type = DH_EV_QUIT}, &a);
    CHECK(a.kind == CGS_ACTION_QUIT);
    // A window's queue has neither.
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_MENU, .code = 7}, &a);
    CHECK(a.kind == CGS_ACTION_NONE);
    cgs_event_decode(&w, &(dh_event){.type = DH_EV_QUIT}, &a);
    CHECK(a.kind == CGS_ACTION_NONE);

    CHECK(cgs_flags_from_mods(DH_MOD_CTRL | DH_MOD_ALT | DH_MOD_CAPS) == 0x40000ull + 0x80000ull + 0x10000ull);
    CHECK(cgs_flags_from_mods(0) == 0);
    CHECK_DONE();
}
