/* CoreGraphics macOS backend: the stacking order of windows.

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


#include "CGSMacOSOrder.h"

size_t cgs_order_place(int32_t *ids, size_t count, int32_t id, cgs_order_mode mode, int32_t relative) {
    size_t out = 0;
    for (size_t i = 0; i < count; i++) {
        if (ids[i] != id)
            ids[out++] = ids[i];
    }
    if (mode == CGS_ORDER_OUT)
        return out;
    // The position of the window it is placed against is taken once the window itself is out of the list.
    size_t rel = out;
    for (size_t i = 0; i < out && relative != 0; i++) {
        if (ids[i] == relative)
            rel = i;
    }
    size_t at;
    if (mode == CGS_ORDER_BELOW)
        at = rel < out ? rel + 1 : out;
    else
        at = mode == CGS_ORDER_ABOVE && rel < out ? rel : 0;
    for (size_t i = out; i > at; i--)
        ids[i] = ids[i - 1];
    ids[at] = id;
    return out + 1;
}

int cgs_order_needs_show(int already_shown, cgs_order_mode mode, int32_t relative) {
    if (mode == CGS_ORDER_OUT)
        return 0;
    if (!already_shown)
        return 1;
    return mode == CGS_ORDER_IN || (mode == CGS_ORDER_ABOVE && relative == 0);
}
