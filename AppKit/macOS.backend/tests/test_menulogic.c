/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of what the menu bar and the menu window decide (MacOSMenuBar.m, MacOSMenuWindow.m): when the table is looked at
// anew, which item a number names, what Quit answers, and when the window of the menu is shown, fitted or hidden.

#include "MacOSProps.h"
#include "check.h"

static mab_menu_update_state ready(void) {
    return (mab_menu_update_state){.own_wake = 0, .building = 0, .choices = 0, .has_menu = 1, .running = 1, .last = 100, .now = 100.1,
                                   .gap = 0.3};
}

int main(void) {
    // The menu bar.
    double wait = -1;
    mab_menu_update_state s = ready();
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_WAIT && wait > 0.19 && wait < 0.21); // looked at 0.1 s ago
    s.now = 100.3;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_BUILD); // the gap is over, to the instant
    s.now = 105;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_BUILD);
    s.now = 99; // the clock was set back
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_BUILD);
    s = ready();
    s.now = 100;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_WAIT && wait > 0.29 && wait <= 0.3); // just looked
    // Nothing is done while the old table is in use, and without a menu or a running program.
    s = ready(); s.now = 200; s.own_wake = 1;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_NONE);
    s = ready(); s.now = 200; s.building = 1;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_NONE);
    s = ready(); s.now = 200; s.choices = 1;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_NONE);
    s = ready(); s.now = 200; s.has_menu = 0;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_NONE);
    s = ready(); s.now = 200; s.running = 0;
    CHECK(mab_menu_bar_update(&s, &wait) == MAB_MENU_UPDATE_NONE);

    // The number of a choice, against the items of the newest table (numbers run from 1).
    CHECK(mab_menu_choice_index(1, 3) == 0 && mab_menu_choice_index(3, 3) == 2);
    CHECK(mab_menu_choice_index(0, 3) == -1 && mab_menu_choice_index(4, 3) == -1); // the menu got smaller
    CHECK(mab_menu_choice_index(1, 0) == -1 && mab_menu_choice_index(0, 0) == -1);
    CHECK(mab_menu_choice_index(0xFFFFFFFFu, 5) == -1);

    // Quit.
    mab_quit q = {0};
    CHECK(mab_quit_request(&q, 0) == 1 && q.asked);      // the program is asked to terminate
    CHECK(mab_quit_ended(&q, 1) == 0 && q.asked);        // still asking the documents
    CHECK(mab_quit_ended(&q, 0) == 1 && !q.asked);       // it ended without a termination: the host is told No, once
    CHECK(mab_quit_ended(&q, 0) == 0);
    q = (mab_quit){0};
    CHECK(mab_quit_ended(&q, 0) == 0);                   // nobody asked: nothing to answer
    CHECK(mab_quit_request(&q, 1) == 0 && q.asked);      // a second Quit during the asking does not ask again
    CHECK(mab_quit_ended(&q, 1) == 0 && q.asked);
    CHECK(mab_quit_ended(&q, 0) == 1);

    // The window that carries the menu.
    CHECK(mab_menu_window_update(1, 0, 0, 0) == MAB_MENU_WINDOW_ARM);     // wanted, not shown: after the delay
    CHECK(mab_menu_window_update(1, 0, 1, 0) == MAB_MENU_WINDOW_NONE);    // the timer runs already
    CHECK(mab_menu_window_update(1, 1, 0, 0) == MAB_MENU_WINDOW_NONE);    // shown and fits
    CHECK(mab_menu_window_update(1, 1, 1, 1) == MAB_MENU_WINDOW_REFIT);   // shown and the titles changed
    CHECK(mab_menu_window_update(0, 1, 0, 0) == MAB_MENU_WINDOW_HIDE);    // not wanted any more
    CHECK(mab_menu_window_update(0, 0, 1, 0) == MAB_MENU_WINDOW_HIDE);    // the timer is stopped
    CHECK(mab_menu_window_update(0, 0, 0, 0) == MAB_MENU_WINDOW_NONE);
    CHECK(mab_menu_window_update(0, 1, 0, 1) == MAB_MENU_WINDOW_HIDE);
    // Showing it orders it in only when it is not shown: ordering in takes the keyboard.
    CHECK(mab_menu_window_orders_in(0) == 1 && mab_menu_window_orders_in(1) == 0);
    CHECK_DONE();
}
