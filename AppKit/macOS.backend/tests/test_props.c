/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the window properties the host can honour.

// The values come from plans/gui-backend-contract.md section 9 ("CGWindow -setLevel:, -setOpaque:, -setAlphaValue:,
// -setHasShadow:") and the CGWindow -setStyleMask: row: a borderless, opaque window of alpha 1 without a shadow at the
// normal level that takes the mouse is accepted; Titled, Closable, Miniaturizable or Resizable are refused.

#include "MacOSProps.h"
#include "check.h"

int main(void) {
    mab_props ok = {0, 0, 1, 1.0, 0, 0, 0};
    CHECK(mab_props_problem(&ok) == MAB_PROP_OK);

    mab_props p = ok;
    p.level = 3; // NSFloatingWindowLevel, borderless, not a menu (a splash screen): an ordinary borderless window, level left out
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    CHECK(!mab_is_popup(3, 0, 0) && mab_level_is_ignored(3, 0, 0));
    p.opaque = 0; // a rounded splash: shown, opaque towards the host
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    p.has_shadow = 1;
    CHECK(mab_props_problem(&p) == MAB_PROP_SHADOW);
    p.opaque = 1;
    CHECK(mab_props_problem(&p) == MAB_PROP_SHADOW);
    p.level = 1000; // NSScreenSaverWindowLevel: a game that fills the screen
    p.has_shadow = 0;
    CHECK(mab_props_problem(&p) == MAB_PROP_OK && !mab_is_popup(1000, 0, 0));
    p = ok;
    p.menu_like = 1;
    p.level = 3; // the window of a menu: a pop-up, which may be translucent and has the host's shadow
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    CHECK(mab_is_popup(3, 0, 1) && mab_is_popup(101, 0x8000000, 1) && !mab_level_is_ignored(3, 0, 1));
    p.opaque = 0;
    p.has_shadow = 1;
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    p.alpha = 0.5;
    CHECK(mab_props_problem(&p) == MAB_PROP_ALPHA);
    p = ok;
    p.menu_like = 1;
    p.level = 3;
    p.style_mask = 0x01; // a titled window above the others is shown as an ordinary one: the host has no levels for it
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    p.level = 8; // NSModalPanelWindowLevel, the level of an alert
    p.style_mask = 0x0F;
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    p.level = -1;
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    CHECK(mab_level_is_ignored(8, 0x01, 0) && mab_level_is_ignored(3, 0x0F, 0) && mab_level_is_ignored(-1, 0x01, 0));
    CHECK(mab_level_is_ignored(8, 0x01, 1)); // titled: ignored even for a menu-like window
    CHECK(!mab_level_is_ignored(0, 0x01, 0) && !mab_level_is_ignored(8, 0, 1) && !mab_level_is_ignored(8, 0x8000000, 1));
    CHECK(mab_level_is_ignored(8, 0, 0) && mab_level_is_ignored(8, 0x8000000, 0) && mab_level_is_ignored(-1, 0, 1));
    CHECK(!mab_level_is_ignored(0, 0, 0));
    p.level = 8;
    p.style_mask = 0x02; // a level on a window that is neither titled nor a pop-up is still refused
    CHECK(mab_props_problem(&p) == MAB_PROP_LEVEL);
    CHECK(mab_is_popup(1, 0, 1) && mab_is_popup(101, 0x8000000, 1));
    CHECK(!mab_is_popup(1, 0, 0) && !mab_is_popup(101, 0x8000000, 0));
    CHECK(!mab_is_popup(0, 0, 1) && !mab_is_popup(-1, 0, 1) && !mab_is_popup(3, 0x01, 1));
    p = ok;
    p.level = -1; // below the normal level, borderless: ordinary, the level left out
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);

    // NSWindowStyleMaskClosable, Miniaturizable, Resizable: only with a title bar (Titled, 0x01), which the host draws.
    const uint64_t frame_bits[] = {0x02, 0x04, 0x08};
    for (int i = 0; i < 3; i++) {
        CHECK(!mab_style_ok(frame_bits[i]));
        CHECK(mab_style_ok(frame_bits[i] | 0x01));
        p = ok;
        p.style_mask = frame_bits[i];
        CHECK(mab_props_problem(&p) == MAB_PROP_STYLE);
        p.style_mask |= 0x01;
        CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    }
    CHECK(mab_style_ok(0x01) && mab_style_ok(0x0F) && mab_style_ok(0x8000001));
    CHECK(!mab_style_ok(0x0E) && !mab_style_ok(0x8000002));
    CHECK(mab_style_ok(0)); // NSWindowStyleMaskBorderless
    CHECK(mab_style_ok(0x8000000)); // NSAppKitPrivateWindow, which AppKit's own windows carry
    p = ok;
    p.style_mask = 0x8000000;
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);

    p = ok;
    p.opaque = 0; // an ordinary window that is not opaque is made opaque towards the host, it raises nothing
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    p.style_mask = 0x01;
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    CHECK(mab_opaque_is_ignored(0, 0) && !mab_opaque_is_ignored(1, 0) && !mab_opaque_is_ignored(0, 1) &&
          !mab_opaque_is_ignored(1, 1));
    p = ok;
    p.alpha = 0.5;
    CHECK(mab_props_problem(&p) == MAB_PROP_ALPHA);
    p.alpha = 0;
    CHECK(mab_props_problem(&p) == MAB_PROP_ALPHA);
    p.alpha = 1.5;
    CHECK(mab_props_problem(&p) == MAB_PROP_ALPHA);
    p = ok;
    p.has_shadow = 1;
    CHECK(mab_props_problem(&p) == MAB_PROP_SHADOW);
    p.style_mask = 0x01; // the host gives a titled window its shadow
    CHECK(mab_props_problem(&p) == MAB_PROP_OK);
    p = ok;
    p.ignores_mouse = 1;
    CHECK(mab_props_problem(&p) == MAB_PROP_IGNORES_MOUSE);

    // The first problem in the order of the list is the one reported.
    p = (mab_props){2, 0x02, 0, 0.5, 1, 1, 0};
    CHECK(mab_props_problem(&p) == MAB_PROP_LEVEL);
    p.level = 0;
    CHECK(mab_props_problem(&p) == MAB_PROP_STYLE);
    p.style_mask = 0;
    CHECK(mab_props_problem(&p) == MAB_PROP_ALPHA);
    p.alpha = 1.0;
    CHECK(mab_props_problem(&p) == MAB_PROP_SHADOW);
    p.has_shadow = 0;
    CHECK(mab_props_problem(&p) == MAB_PROP_IGNORES_MOUSE);

    // The window for the main menu: only for an application with a menu that runs, is not hidden and shows the menu nowhere.
    mab_menu_state wanted = {.items = 1, .regular = 1, .running = 1}, m = wanted;
    CHECK(mab_wants_menu_window(&m));
    m.items = 0;
    CHECK(!mab_wants_menu_window(&m));
    m = wanted;
    m.regular = 0;
    CHECK(!mab_wants_menu_window(&m));
    m = wanted;
    m.running = 0;
    CHECK(!mab_wants_menu_window(&m));
    m = wanted;
    m.hidden = 1;
    CHECK(!mab_wants_menu_window(&m));
    m = wanted;
    m.strip_shown = 1;
    CHECK(!mab_wants_menu_window(&m));
    CHECK(mab_menu_window_width(300, 1440) == 300);
    CHECK(mab_menu_window_width(20, 1440) == 160);
    CHECK(mab_menu_window_width(2000, 1440) == 1440);

    CHECK_DONE();
}
