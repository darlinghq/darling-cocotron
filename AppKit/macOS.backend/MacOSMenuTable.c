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

#include "MacOSMenuTable.h"

#include <string.h>

void mab_menu_clear(mab_menu_table *table) {
    table->count = table->bar = table->text_len = 0;
}

// The bytes of the character at s, 0 when it is not well-formed UTF-8 or a control character.
static unsigned char_length(const unsigned char *s) {
    uint32_t c = s[0];
    unsigned n = c < 0x80 ? 1 : c >= 0xC2 && c < 0xE0 ? 2 : (c & 0xF0) == 0xE0 ? 3 : c >= 0xF0 && c < 0xF5 ? 4 : 0;
    if (n == 0 || c < 0x20 || c == 0x7F)
        return 0;
    if (n > 1)
        c &= 0x7Fu >> n;
    for (unsigned i = 1; i < n; i++) {
        if ((s[i] & 0xC0) != 0x80)
            return 0;
        c = c << 6 | (s[i] & 0x3Fu);
    }
    if ((n == 2 && c < 0xA0) || (n == 3 && (c < 0x800 || (c >= 0xD800 && c < 0xE000))) ||
        (n == 4 && (c < 0x10000 || c > 0x10FFFF)))
        return 0;
    return n;
}

// Keys every host takes: ASCII, the letters of Latin-1 and Latin Extended, and AppKit's numbers of the keys without a character.
static int key_ok(uint32_t key) {
    return (key > 0x20 && key <= 0x7F) || key == 0x08 || key == 0x09 || key == 0x0D || key == 0x1B ||
           (key >= 0xC0 && key < 0x250) || (key >= 0xF700 && key <= 0xF70F) || key == 0xF728 || key == 0xF729 ||
           (key >= 0xF72B && key <= 0xF72D);
}

uint32_t mab_menu_add(mab_menu_table *table, uint32_t parent, uint32_t kind, uint32_t state, uint32_t key, uint64_t flags,
                      const char *utf8) {
    unsigned depth = parent == 0 ? 1 : table->depth[parent - 1] + 1u;
    if (table->count == MAB_MENU_ITEMS || depth > MAB_MENU_DEPTH || (parent == 0 && table->bar >= MAB_MENU_BAR))
        return 0;
    dh_menu_item *item = &table->items[table->count];
    memset(item, 0, sizeof *item);
    item->number = table->count + 1;
    item->parent = parent;
    item->kind = kind;
    item->state = state;
    item->title_off = table->text_len;
    if (kind == DH_MENU_ITEM && key_ok(key) && (flags & (1u << 20)) != 0) {
        item->key = key;
        item->mods = DH_MOD_CMD | ((flags & (1u << 17)) != 0 ? DH_MOD_SHIFT : 0) |
                     ((flags & (1u << 18)) != 0 ? DH_MOD_CTRL : 0) | ((flags & (1u << 19)) != 0 ? DH_MOD_ALT : 0);
    }
    for (const unsigned char *s = (const unsigned char *) (utf8 != NULL ? utf8 : ""); *s != 0;) {
        unsigned n = char_length(s), size = n != 0 ? n : 1;
        if (item->title_len + size > MAB_MENU_TITLE || table->text_len + size > MAB_MENU_TEXT)
            break;
        if (n != 0)
            memcpy(table->text + table->text_len, s, n);
        else
            table->text[table->text_len] = ' ';
        table->text_len += size;
        item->title_len += size;
        s += size;
    }
    table->depth[table->count] = (uint8_t) depth;
    table->bar += parent == 0;
    return ++table->count;
}

int mab_menu_equal(const mab_menu_table *a, const mab_menu_table *b) {
    return a->count == b->count && a->text_len == b->text_len &&
           memcmp(a->items, b->items, a->count * sizeof a->items[0]) == 0 && memcmp(a->text, b->text, a->text_len) == 0;
}
