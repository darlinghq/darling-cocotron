// The menu table against the check that the host itself runs on it (dh_menu_proto.h).
#include "MacOSMenuTable.h"
#include "check.h"

#include <dh_menu_proto.h>
#include <stdlib.h>
#include <string.h>

static mab_menu_table t, u;

static int host_takes(const mab_menu_table *m) {
    uint32_t size = dhw_menu_size(m->count, m->text_len);
    dhw_menu_body *b = calloc(1, size); // exactly as large, so that a sanitizer sees a read past it
    b->count = m->count;
    b->text_len = m->text_len;
    memcpy(b + 1, m->items, m->count * sizeof m->items[0]);
    memcpy((char *) (b + 1) + m->count * sizeof m->items[0], m->text, m->text_len);
    dhw_ctx c = {.is_queue = 1, .can_show = 1};
    int ok = dhw_check_menu(b, size, &c) == DH_OK;
    free(b);
    return ok;
}
static int title_is(uint32_t number, const char *s) {
    const dh_menu_item *i = &t.items[number - 1];
    return i->title_len == strlen(s) && memcmp(t.text + i->title_off, s, i->title_len) == 0;
}
static uint32_t item(uint32_t parent, uint32_t key, uint64_t flags, const char *s) {
    return mab_menu_add(&t, parent, DH_MENU_ITEM, DH_MENU_ENABLED, key, flags, s);
}
#define SHIFT (1u << 17)
#define CTRL (1u << 18)
#define ALT (1u << 19)
#define CMD (1u << 20)

int main(void) {
    mab_menu_clear(&t);
    CHECK(host_takes(&t));
    uint32_t file = mab_menu_add(&t, 0, DH_MENU_SUBMENU, DH_MENU_ENABLED, 'x', CMD, "File");
    uint32_t n = item(file, 'n', CMD | SHIFT | ALT | CTRL, "New");
    CHECK(file == 1 && n == 2 && t.items[1].parent == 1 && t.items[1].number == 2);
    CHECK(t.items[0].key == 0 && t.items[0].mods == 0); // a menu has no shortcut
    CHECK(t.items[1].key == 'n' && t.items[1].mods == (DH_MOD_CMD | DH_MOD_SHIFT | DH_MOD_ALT | DH_MOD_CTRL));
    CHECK(title_is(file, "File") && title_is(n, "New"));
    CHECK(t.items[item(file, 'n', CMD, "") - 1].mods == DH_MOD_CMD);
    CHECK(t.items[item(file, 'n', SHIFT, "") - 1].key == 0 && t.items[item(file, 0, CMD, "") - 1].mods == 0);
    CHECK(t.items[item(file, 0xF746, CMD, "") - 1].key == 0 && t.items[item(file, 0xF700, CMD, "") - 1].key == 0xF700);
    CHECK(mab_menu_add(&t, file, DH_MENU_SEPARATOR, 0, 0, 0, NULL) != 0 && host_takes(&t));

    // Titles the host would refuse the whole menu for.
    CHECK(title_is(item(file, 0, 0, "a\tb\nc\x7f"), "a b c "));
    CHECK(title_is(item(file, 0, 0, "\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80"), "\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80"));
    CHECK(title_is(item(file, 0, 0, "\xc2\x85|\xff|\xed\xa0\x80|\xc0\x80|\xe2\x82"), "  | |   |  |  "));
    CHECK(title_is(item(file, 0, 0, "\xf4\x90\x80\x80\xe0\x80\x80\xf0\x80\x80\x80"), "           "));
    CHECK(host_takes(&t));
    char longer[400];
    memset(longer, 'x', sizeof longer);
    longer[399] = 0;
    memcpy(longer + 255, "\xe2\x82\xac", 3); // does not fit any more: not cut in two
    n = item(file, 0, 0, longer);
    CHECK(t.items[n - 1].title_len == 255 && host_takes(&t));

    // Equal says whether anything would change.
    memcpy(&u, &t, sizeof t);
    CHECK(mab_menu_equal(&t, &u));
    u.items[3].state ^= DH_MENU_CHECKED;
    CHECK(!mab_menu_equal(&t, &u));
    memcpy(&u, &t, sizeof t);
    u.text[0] = 'P';
    CHECK(!mab_menu_equal(&t, &u));
    memcpy(&u, &t, sizeof t);
    u.count--;
    CHECK(!mab_menu_equal(&t, &u));

    // Every limit: the table stays one the host takes.
    mab_menu_clear(&t);
    CHECK(mab_menu_add(&t, 0, DH_MENU_SUBMENU, DH_MENU_ENABLED, 0, 0, "T") == 1);
    for (int i = 0; i < 40; i++)
        CHECK(item(1, 0, 0, "only titles count for the bar") != 0);
    CHECK(mab_menu_add(&t, 0, DH_MENU_SUBMENU, DH_MENU_ENABLED, 0, 0, "T") != 0);
    mab_menu_clear(&t);
    for (int i = 0; i < 40; i++)
        CHECK((mab_menu_add(&t, 0, DH_MENU_SUBMENU, DH_MENU_ENABLED, 0, 0, "T") != 0) == (i < 32));
    uint32_t p = 1;
    for (int d = 2; d <= 6; d++)
        CHECK((p = mab_menu_add(&t, p, DH_MENU_SUBMENU, DH_MENU_ENABLED, 0, 0, "S")) != 0);
    CHECK(item(p, 0, 0, "too deep") == 0 && host_takes(&t));
    while (item(1, 0, 0, longer) != 0)
        ;
    CHECK(t.count == 1024 && t.text_len <= 32768 && host_takes(&t));
    mab_menu_clear(&t);
    CHECK(t.count == 0 && t.bar == 0 && t.text_len == 0);

    // Anything at all.
    srand(1);
    for (int round = 0; round < 3000; round++) {
        mab_menu_clear(&t);
        for (int i = rand() % 60; i > 0; i--) {
            char s[40];
            int len = rand() % 39;
            for (int k = 0; k < len; k++)
                s[k] = (char) (rand() % 255 + 1);
            s[len] = 0;
            uint32_t parent = t.count != 0 ? (uint32_t) rand() % (t.count + 1) : 0;
            while (parent != 0 && t.items[parent - 1].kind != DH_MENU_SUBMENU)
                parent--;
            static const uint32_t bases[] = {0, 0x80, 0xC0, 0x200, 0x600, 0x2000, 0xF700, 0xFF00};
            mab_menu_add(&t, parent, parent == 0 || rand() % 4 == 0 ? DH_MENU_SUBMENU : DH_MENU_ITEM,
                         (uint32_t) rand() % 4, bases[rand() % 8] + (uint32_t) rand() % 256,
                         (uint64_t) (rand() % 32) << 16, s);
        }
        if (!host_takes(&t)) {
            CHECK(!"the host takes every table");
            break;
        }
    }
    CHECK_DONE();
}
