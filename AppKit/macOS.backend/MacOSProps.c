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

#include "MacOSProps.h"

int mab_style_ok(uint64_t style_mask) {
    return (style_mask & MAB_STYLE_FRAME_BITS) == 0 || (style_mask & MAB_STYLE_TITLED) != 0;
}

int mab_is_popup(long level, uint64_t style_mask, int menu_like) {
    return menu_like && level > 0 && (style_mask & MAB_STYLE_FRAME_BITS) == 0;
}

int mab_level_is_ignored(long level, uint64_t style_mask, int menu_like) {
    if (level == 0 || mab_is_popup(level, style_mask, menu_like))
        return 0;
    // Titled, or borderless (no frame bit at all): the host draws the one and has a level for neither.
    return (style_mask & MAB_STYLE_TITLED) != 0 || (style_mask & MAB_STYLE_FRAME_BITS) == 0;
}

int mab_opaque_is_ignored(int opaque, int popup) {
    return !opaque && !popup;
}

mab_prop_problem mab_props_problem(const mab_props *props) {
    int popup = mab_is_popup(props->level, props->style_mask, props->menu_like);
    if (props->level != 0 && !popup && !mab_level_is_ignored(props->level, props->style_mask, props->menu_like))
        return MAB_PROP_LEVEL;
    if (!mab_style_ok(props->style_mask))
        return MAB_PROP_STYLE;
    if (props->alpha != 1.0)
        return MAB_PROP_ALPHA;
    if (props->has_shadow && !popup && (props->style_mask & MAB_STYLE_TITLED) == 0) // the host gives a titled window its shadow
        return MAB_PROP_SHADOW;
    if (props->ignores_mouse)
        return MAB_PROP_IGNORES_MOUSE;
    return MAB_PROP_OK;
}

int mab_wants_menu_window(const mab_menu_state *state) {
    return state->items > 0 && state->regular && state->running && !state->hidden && !state->strip_shown;
}

double mab_menu_window_width(double titles, double screen) {
    double width = titles < 160 ? 160 : titles;
    return width > screen ? screen : width;
}

mab_menu_update mab_menu_bar_update(const mab_menu_update_state *state, double *wait_out) {
    if (state->own_wake || state->building || state->choices != 0 || !state->has_menu || !state->running)
        return MAB_MENU_UPDATE_NONE;
    double wait = state->last + state->gap - state->now;
    if (wait <= 0 || wait > state->gap) // or the clock was set back
        return MAB_MENU_UPDATE_BUILD;
    *wait_out = wait;
    return MAB_MENU_UPDATE_WAIT;
}

long mab_menu_choice_index(uint32_t number, uint32_t count) {
    if (number == 0 || number > count)
        return -1;
    return (long) number - 1;
}

int mab_quit_request(mab_quit *quit, int terminating) {
    quit->asked = 1;
    return !terminating;
}

int mab_quit_ended(mab_quit *quit, int terminating) {
    if (!quit->asked || terminating)
        return 0;
    quit->asked = 0;
    return 1;
}

mab_menu_window_step mab_menu_window_update(int wanted, int visible, int timer_armed, int width_changed) {
    if (!wanted)
        return visible || timer_armed ? MAB_MENU_WINDOW_HIDE : MAB_MENU_WINDOW_NONE;
    if (visible)
        return width_changed ? MAB_MENU_WINDOW_REFIT : MAB_MENU_WINDOW_NONE;
    return timer_armed ? MAB_MENU_WINDOW_NONE : MAB_MENU_WINDOW_ARM;
}

int mab_menu_window_orders_in(int visible) {
    return !visible;
}

int mab_is_menu_like(uint64_t style_mask, int class_match) {
    return class_match || ((style_mask & MAB_STYLE_PRIVATE) != 0 && (style_mask & MAB_STYLE_FRAME_BITS) == 0);
}

uint64_t mab_effective_style(uint64_t style_mask) {
    return mab_style_ok(style_mask) ? style_mask : style_mask & ~(uint64_t) MAB_STYLE_FRAME_BITS;
}

unsigned mab_props_ignored(const mab_props *props) {
    unsigned ignored = 0;
    int popup = mab_is_popup(props->level, props->style_mask, props->menu_like);
    if (props->level != 0 && !popup)
        ignored |= MAB_IGNORED_LEVEL;
    if (!mab_style_ok(props->style_mask))
        ignored |= MAB_IGNORED_STYLE;
    if (mab_opaque_is_ignored(props->opaque, popup))
        ignored |= MAB_IGNORED_OPAQUE;
    if (props->alpha != 1.0)
        ignored |= MAB_IGNORED_ALPHA;
    if (props->has_shadow && !popup && (props->style_mask & MAB_STYLE_TITLED) == 0)
        ignored |= MAB_IGNORED_SHADOW;
    if (props->ignores_mouse)
        ignored |= MAB_IGNORED_MOUSE;
    return ignored;
}

int mab_level_set_ignored(int popup, long value) {
    return popup ? value <= 0 : value != 0;
}

int mab_opaque_set_ignored(int opaque, int translucent) {
    return !opaque && !translucent;
}
