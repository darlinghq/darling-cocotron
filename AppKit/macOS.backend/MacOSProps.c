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

int mab_is_popup(long level, uint64_t style_mask) {
    return level > 0 && (style_mask & MAB_STYLE_FRAME_BITS) == 0;
}

int mab_level_is_ignored(long level, uint64_t style_mask) {
    return level != 0 && (style_mask & MAB_STYLE_TITLED) != 0;
}

mab_prop_problem mab_props_problem(const mab_props *props) {
    int popup = mab_is_popup(props->level, props->style_mask);
    if (props->level != 0 && !popup && !mab_level_is_ignored(props->level, props->style_mask))
        return MAB_PROP_LEVEL;
    if (!mab_style_ok(props->style_mask))
        return MAB_PROP_STYLE;
    if (!props->opaque && !popup)
        return MAB_PROP_OPAQUE;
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
