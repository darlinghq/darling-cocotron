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


// Plain C. The list is the shown windows, front to back.

#ifndef CGSMACOSORDER_H
#define CGSMACOSORDER_H

#include <stddef.h>
#include <stdint.h>

// The values of CGSWindowOrderingMode (kCGSOrderBelow, kCGSOrderOut, kCGSOrderAbove, kCGSOrderIn); CGSConnectionMacOS.m asserts it.
typedef enum { CGS_ORDER_BELOW = -1, CGS_ORDER_OUT = 0, CGS_ORDER_ABOVE = 1, CGS_ORDER_IN = 2 } cgs_order_mode;

// Puts id in ids (count entries, room for count + 1) as the mode says and returns the new count. Out takes it out.
// Above or below the window relative (0 for none, or not in the list): above is in front of it, below directly behind
// it; with none, above is the front and below the back.
size_t cgs_order_place(int32_t *ids, size_t count, int32_t id, cgs_order_mode mode, int32_t relative);

// Whether an order is told to the host as a SHOW, which the host takes as "bring to the front and make key". A window that is
// not shown yet is always shown. One that is shown already gets it only when the order asks for the front (kCGSOrderIn, or
// above with no window to be above): placing it behind or next to another window, which AppKit does for a child window when its
// parent loses the focus, must not take the keyboard from the user who has gone to another program. Out is a HIDE, never a SHOW.
int cgs_order_needs_show(int already_shown, cgs_order_mode mode, int32_t relative);

#endif
