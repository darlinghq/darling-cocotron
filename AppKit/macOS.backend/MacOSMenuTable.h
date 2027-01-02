/* Permission is hereby granted, free of charge, to any person obtaining a copy of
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

// Plain C. The main menu as the table that dh_menu_set() takes. The host refuses a table that breaks one of its rules as a
// whole, so what does not fit is left out or cut here, item by item, and the rest is still shown.

#ifndef MACOSMENUTABLE_H
#define MACOSMENUTABLE_H

#include <darlinghost.h>
#include <stdint.h>

enum { MAB_MENU_ITEMS = 1024, MAB_MENU_DEPTH = 6, MAB_MENU_BAR = 32, MAB_MENU_TITLE = 256, MAB_MENU_TEXT = 32768 };

typedef struct mab_menu_table {
    uint32_t count, bar, text_len;
    dh_menu_item items[MAB_MENU_ITEMS];
    uint8_t depth[MAB_MENU_ITEMS];
    char text[MAB_MENU_TEXT];
} mab_menu_table;

void mab_menu_clear(mab_menu_table *table);
// Adds an item behind the ones that are there. parent: what this returned for its submenu, 0 for the bar. key: the character
// of the shortcut as a UTF-32 scalar (0: none), flags: NSEventModifierFlags. Returns its number (its place, from 1), 0 when it
// does not fit.
uint32_t mab_menu_add(mab_menu_table *table, uint32_t parent, uint32_t kind, uint32_t state, uint32_t key, uint64_t flags,
                      const char *utf8);
int mab_menu_equal(const mab_menu_table *a, const mab_menu_table *b);

#endif
