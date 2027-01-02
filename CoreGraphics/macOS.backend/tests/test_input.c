/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of key, text and scroll decoding: the characters of a KEY_DOWN (x, y), modifier keys, repeats, TEXT with no key,
// held keys and the scroll signs. Codes are macOS virtual key codes (0 is A, 36 Return, 56 left Shift, 123 left arrow).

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

// A key event: x the character, y the one without modifiers.
static dh_event kev(uint32_t type, uint32_t code, int32_t x, int32_t y, uint32_t mods, uint32_t flags) {
    dh_event e;
    memset(&e, 0, sizeof e);
    e.type = type;
    e.code = code;
    e.x = x;
    e.y = y;
    e.mods = mods;
    e.flags = flags;
    dh_set_u64(&e.time_lo, &e.time_hi, 1000 + code);
    return e;
}

static cgs_action dec(cgs_evwin *w, dh_event e) {
    cgs_action a;
    cgs_event_decode(w, &e, &a);
    return a;
}

int main(void) {
    cgs_evwin w = window();
    cgs_action a;

    // Shift and a: the key event has its characters at once, the key's time and the flags of mods.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 'A', 'A', DH_MOD_SHIFT, 0));
    CHECK(a.kind == CGS_ACTION_KEY && a.cg_type == CGS_CGEVENT_KEY_DOWN && a.key_code == 0 && a.down && !a.repeat);
    CHECK(a.chars_len == 1 && a.chars[0] == 'A' && a.unmod_len == 1 && a.unmod[0] == 'A' && !a.no_chars && !a.text_only);
    CHECK(a.flags == CGS_FLAG_SHIFT && a.time_ns == 1000 && w.keys_held[0] == 1);
    a = dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    CHECK(a.kind == CGS_ACTION_KEY && a.cg_type == CGS_CGEVENT_KEY_UP && !a.down && w.keys_held[0] == 0);
    // The key up has the characters of its key down, as on macOS, and only once.
    CHECK(a.chars_len == 1 && a.chars[0] == 'A' && a.unmod_len == 1 && a.unmod[0] == 'A' && !a.no_chars);
    // A key up whose down was not sent is dropped: nothing is left down.
    a = dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    CHECK(a.kind == CGS_ACTION_NONE && w.keys_held[0] == 0);
    a = dec(&w, kev(DH_EV_KEY_UP, 56, 0, 0, 0, 0));
    CHECK(a.kind == CGS_ACTION_NONE);

    // y is its own: Option and a gives an a with a ring and an a without.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0xE5, 'a', DH_MOD_ALT, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 0xE5 && a.unmod_len == 1 && a.unmod[0] == 'a');
    a = dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    CHECK(a.chars[0] == 0xE5 && a.unmod[0] == 'a'); // Option and a, up
    // An astral character is a surrogate pair.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 1, 0x1F600, 0, 0, 0));
    CHECK(a.chars_len == 2 && a.chars[0] == 0xD83D && a.chars[1] == 0xDE00 && a.unmod_len == 0);
    // Ctrl and a: x is 1.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 1, 'a', DH_MOD_CTRL, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 1 && a.unmod[0] == 'a');
    // A value that is no scalar counts as 0.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0xD800, 0x110000, 0, 0));
    CHECK(a.chars_len == 0 && a.unmod_len == 0);
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, -1, 0x7FFFFFFF, 0, 0));
    CHECK(a.chars_len == 0 && a.unmod_len == 0);

    // A key that could carry text and has no x (a dead key, or one whose TEXT follows) is to have no characters; arrows and
    // function keys have none and keep what CoreGraphics derives from the key code.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 14, 0, 0, 0, 0));
    CHECK(a.no_chars && a.chars_len == 0);
    a = dec(&w, kev(DH_EV_KEY_UP, 14, 0, 0, 0, 0));
    CHECK(a.no_chars && a.chars_len == 0); // a dead key's up has none either
    a = dec(&w, kev(DH_EV_KEY_DOWN, 123, 0, 0, 0, 0));
    CHECK(a.kind == CGS_ACTION_KEY && a.key_code == 123 && !a.no_chars && a.chars_len == 0);
    a = dec(&w, kev(DH_EV_KEY_DOWN, 36, 13, 13, 0, 0)); // Return
    CHECK(!a.no_chars && a.chars[0] == 13);
    CHECK(cgs_key_never_text(63) && cgs_key_never_text(122) && cgs_key_never_text(117) && !cgs_key_never_text(36) &&
          !cgs_key_never_text(0) && !cgs_key_never_text(53));

    // Every key of 54 to 63 is a modifier: flags changed, with the flags of mods after the change.
    for (uint32_t k = 54; k <= 63; k++) {
        a = dec(&w, kev(DH_EV_KEY_DOWN, k, 0, 0, DH_MOD_SHIFT, 0));
        CHECK(a.cg_type == CGS_CGEVENT_FLAGS_CHANGED && a.down && !a.no_chars && (a.flags & CGS_FLAG_SHIFT) && a.sync_keys &&
              ((a.held[k >> 5] >> (k & 31)) & 1));
        a = dec(&w, kev(DH_EV_KEY_UP, k, 0, 0, 0, 0));
        CHECK(a.cg_type == CGS_CGEVENT_FLAGS_CHANGED && !a.down && a.flags == 0);
    }
    a = dec(&w, kev(DH_EV_KEY_DOWN, 53, 27, 27, 0, 0)); // Escape is not one
    CHECK(a.cg_type == CGS_CGEVENT_KEY_DOWN);
    a = dec(&w, kev(DH_EV_KEY_DOWN, 64, 0, 0, 0, 0)); // F17 is not one either
    CHECK(a.cg_type == CGS_CGEVENT_KEY_DOWN);

    // Autorepeat: the flag goes to the key down only.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 2, 'd', 'd', 0, DH_EVF_REPEAT));
    CHECK(a.repeat == 1 && a.chars[0] == 'd');
    a = dec(&w, kev(DH_EV_KEY_DOWN, 2, 'D', 'd', DH_MOD_SHIFT, DH_EVF_REPEAT)); // a repeat can have other characters
    a = dec(&w, kev(DH_EV_KEY_UP, 2, 0, 0, 0, DH_EVF_REPEAT));
    CHECK(a.repeat == 0 && a.chars[0] == 'D' && a.unmod[0] == 'd');

    // A key code above 127 is dropped and not held.
    uint32_t held_before = w.keys_held[3];
    a = dec(&w, kev(DH_EV_KEY_DOWN, 128, 'x', 'x', 0, 0));
    CHECK(a.kind == CGS_ACTION_LOG && a.log_type == DH_EV_KEY_DOWN && w.keys_held[3] == held_before);

    // TEXT has no key: a key event of the code no key has, down and up (one action), with the characters and the mods.
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0xE9, .mods = DH_MOD_SHIFT});
    CHECK(a.kind == CGS_ACTION_KEY && a.text_only && a.key_code == CGS_KEY_CODE_TEXT && a.down && a.chars_len == 1 &&
          a.chars[0] == 0xE9 && a.flags == CGS_FLAG_SHIFT && !a.no_chars);
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0x1F600, .flags = DH_EVF_REPEAT});
    CHECK(a.text_only && a.chars_len == 2 && a.repeat == 1); // a held key's text is a repeat
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 'x'});
    CHECK(a.text_only && a.repeat == 0);
    // Command and Control are not the text's: it is inserted, not tried as a shortcut.
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 'x', .mods = DH_MOD_CMD | DH_MOD_CTRL | DH_MOD_SHIFT | DH_MOD_ALT | DH_MOD_CAPS});
    CHECK(a.flags == (CGS_FLAG_SHIFT | CGS_FLAG_ALTERNATE | CGS_FLAG_CAPS));
    dh_event text = {.type = DH_EV_TEXT, .code = 'x'};
    dh_set_u64(&text.time_lo, &text.time_hi, 0x1122334455ull);
    a = dec(&w, text);
    CHECK(a.time_ns == 0x1122334455ull);
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0x10000});
    CHECK(a.chars_len == 2 && a.chars[0] == 0xD800 && a.chars[1] == 0xDC00); // the first astral scalar
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0x10FFFF});
    CHECK(a.chars_len == 2 && a.chars[0] == 0xDBFF && a.chars[1] == 0xDFFF);
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0});
    CHECK(a.kind == CGS_ACTION_NONE);
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0xDFFF});
    CHECK(a.kind == CGS_ACTION_NONE);
    a = dec(&w, (dh_event){.type = DH_EV_TEXT, .code = 0x110000});
    CHECK(a.kind == CGS_ACTION_NONE);

    // Held keys at a loss: lowest code first, no modifier flags, then none. A TEXT holds nothing.
    cgs_evwin v = window();
    dec(&v, kev(DH_EV_KEY_DOWN, 56, 0, 0, DH_MOD_SHIFT, 0));
    dec(&v, kev(DH_EV_KEY_DOWN, 126, 0, 0, DH_MOD_SHIFT, 0));
    dec(&v, kev(DH_EV_KEY_DOWN, 0, 'A', 'B', DH_MOD_SHIFT, 0));
    dec(&v, (dh_event){.type = DH_EV_TEXT, .code = 'b'});
    cgs_action ups[8];
    CHECK(cgs_event_release_keys(&v, ups, 8) == 3);
    CHECK(ups[0].key_code == 0 && ups[0].cg_type == CGS_CGEVENT_KEY_UP && ups[1].key_code == 56 &&
          ups[1].cg_type == CGS_CGEVENT_FLAGS_CHANGED && !ups[1].down && ups[2].key_code == 126 && ups[2].flags == 0);
    CHECK(ups[0].chars_len == 1 && ups[0].chars[0] == 'A' && ups[0].unmod[0] == 'B'); // the release has the characters
    CHECK(cgs_event_release_keys(&v, ups, 8) == 0);

    // Scroll: the pointer position as for the mouse (pixel (80, 304) is the CG global point (140, 560)), lines with the
    // signs of the event, flags from mods, the host's time.
    dh_event scroll = kev(DH_EV_SCROLL, DH_SCROLL_CODE(-2, 3), 0, 0, DH_MOD_CMD, 0);
    scroll.code = DH_SCROLL_CODE(-2, 3);
    scroll.x = 80;
    scroll.y = 304;
    a = dec(&w, scroll);
    CHECK(a.kind == CGS_ACTION_SCROLL && a.cg_type == CGS_CGEVENT_SCROLL_WHEEL && a.scroll_dx == -2 && a.scroll_dy == 3 &&
          a.flags == CGS_FLAG_COMMAND);
    CHECK_NEAR(a.x, 140);
    CHECK_NEAR(a.y, 560);
    CHECK(w.last_x == a.x && w.last_flags == CGS_FLAG_COMMAND);
    scroll.code = DH_SCROLL_CODE(0, -32768);
    a = dec(&w, scroll);
    CHECK(a.scroll_dx == 0 && a.scroll_dy == -32768);
    scroll.code = DH_SCROLL_CODE(32767, 0);
    a = dec(&w, scroll);
    CHECK(a.scroll_dx == 32767 && a.scroll_dy == 0);
    scroll.code = 0; // never sent
    a = dec(&w, scroll);
    CHECK(a.kind == CGS_ACTION_NONE);

    // Modifier keys by side, and a key up that still has the flag because the other side holds it.
    cgs_evwin m = window();
    a = dec(&m, kev(DH_EV_KEY_DOWN, 56, 0, 0, DH_MOD_SHIFT, 0));
    CHECK(a.flags == (CGS_FLAG_SHIFT | CGS_DEVICE_LSHIFT));
    a = dec(&m, kev(DH_EV_KEY_DOWN, 60, 0, 0, DH_MOD_SHIFT, 0));
    CHECK(a.flags == (CGS_FLAG_SHIFT | CGS_DEVICE_LSHIFT | CGS_DEVICE_RSHIFT));
    a = dec(&m, kev(DH_EV_KEY_UP, 56, 0, 0, DH_MOD_SHIFT, 0));
    CHECK(a.cg_type == CGS_CGEVENT_FLAGS_CHANGED && !a.down && a.flags == (CGS_FLAG_SHIFT | CGS_DEVICE_RSHIFT));
    CHECK(a.sync_keys && a.held[1] == (1u << (60 - 32)) && a.held[0] == 0 && a.held[2] == 0 && a.held[3] == 0);
    a = dec(&m, kev(DH_EV_KEY_UP, 60, 0, 0, 0, 0));
    CHECK(a.flags == 0 && a.sync_keys && a.held[0] == 0 && a.held[1] == 0);
    static const struct {
        uint32_t code, mod;
        uint64_t device;
    } sides[] = {{59, DH_MOD_CTRL, CGS_DEVICE_LCTL}, {62, DH_MOD_CTRL, CGS_DEVICE_RCTL}, {58, DH_MOD_ALT, CGS_DEVICE_LALT},
                 {61, DH_MOD_ALT, CGS_DEVICE_RALT}, {55, DH_MOD_CMD, CGS_DEVICE_LCMD}, {54, DH_MOD_CMD, CGS_DEVICE_RCMD}};
    for (unsigned i = 0; i < 6; i++) {
        a = dec(&m, kev(DH_EV_KEY_DOWN, sides[i].code, 0, 0, sides[i].mod, 0));
        CHECK(a.flags == (cgs_flags_from_mods(sides[i].mod) | sides[i].device));
        a = dec(&m, kev(DH_EV_KEY_DOWN, 0, 'a', 'a', sides[i].mod, 0)); // a key typed with it has the side too
        CHECK(a.flags == (cgs_flags_from_mods(sides[i].mod) | sides[i].device));
        a = dec(&m, kev(DH_EV_KEY_UP, 0, 0, 0, sides[i].mod, 0));
        CHECK(a.flags == (cgs_flags_from_mods(sides[i].mod) | sides[i].device)); // the up keeps the flags of its mods
        a = dec(&m, kev(DH_EV_KEY_UP, sides[i].code, 0, 0, 0, 0));
        CHECK(a.flags == 0);
    }
    // fn has a key code and no bit in mods: its flag comes from the key, for its own events and for keys typed with it.
    a = dec(&m, kev(DH_EV_KEY_DOWN, 63, 0, 0, 0, 0));
    CHECK(a.cg_type == CGS_CGEVENT_FLAGS_CHANGED && a.flags == CGS_FLAG_SECONDARY_FN);
    a = dec(&m, kev(DH_EV_KEY_DOWN, 123, 0, 0, 0, 0));
    CHECK(a.flags == CGS_FLAG_SECONDARY_FN);
    a = dec(&m, kev(DH_EV_KEY_UP, 123, 0, 0, 0, 0));
    a = dec(&m, kev(DH_EV_KEY_UP, 63, 0, 0, 0, 0));
    CHECK(a.flags == 0 && a.sync_keys);
    a = dec(&m, kev(DH_EV_KEY_DOWN, 123, 0, 0, 0, 0));
    CHECK(a.flags == 0);
    dec(&m, kev(DH_EV_KEY_UP, 123, 0, 0, 0, 0));
    // A key up keeps the flags of its mods; a key down of a non-modifier key makes no sync.
    dec(&m, kev(DH_EV_KEY_DOWN, 0, 'A', 'A', DH_MOD_SHIFT | DH_MOD_ALT | DH_MOD_CAPS, 0));
    a = dec(&m, kev(DH_EV_KEY_UP, 0, 0, 0, DH_MOD_SHIFT | DH_MOD_ALT | DH_MOD_CAPS, 0));
    CHECK(a.flags == (CGS_FLAG_SHIFT | CGS_FLAG_ALTERNATE | CGS_FLAG_CAPS) && !a.sync_keys);

    // Keys with and without text: the whole list of the keys without, and keys that have some.
    static const uint32_t never[] = {54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
                                     103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 71, 114, 115, 116, 117, 119, 121, 123, 124,
                                     125, 126};
    unsigned count = 0;
    for (uint32_t k = 0; k <= 200; k++)
        count += cgs_key_never_text(k) != 0;
    CHECK(count == sizeof never / sizeof never[0]);
    for (unsigned i = 0; i < sizeof never / sizeof never[0]; i++)
        CHECK(cgs_key_never_text(never[i]));
    CHECK(!cgs_key_never_text(48) && !cgs_key_never_text(51) && !cgs_key_never_text(76) && !cgs_key_never_text(49) &&
          !cgs_key_never_text(36) && !cgs_key_never_text(53) && !cgs_key_never_text(65) && !cgs_key_never_text(82));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 48, 0, 0, 0, 0)); // Tab with no x: no characters
    CHECK(a.no_chars);
    a = dec(&w, kev(DH_EV_KEY_DOWN, 122, 0, 0, 0, 0)); // F1 has none to give
    CHECK(!a.no_chars);

    // Key text v2: Control with Space or '@' is a NUL that x cannot say; keypad Clear has no text; a control character as
    // the unmodified one is no character.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 49, 0, ' ', DH_MOD_CTRL, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 0 && !a.no_chars && a.unmod_len == 1 && a.unmod[0] == ' ');
    a = dec(&w, kev(DH_EV_KEY_UP, 49, 0, 0, DH_MOD_CTRL, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 0); // the up has the characters of its down
    a = dec(&w, kev(DH_EV_KEY_DOWN, 19, 0, '@', DH_MOD_CTRL | DH_MOD_SHIFT, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 0);
    dec(&w, kev(DH_EV_KEY_UP, 19, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 49, 0, ' ', 0, 0)); // Space with no Control and no x: text follows
    CHECK(a.chars_len == 0 && a.no_chars);
    dec(&w, kev(DH_EV_KEY_UP, 49, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0, 'a', DH_MOD_CTRL, 0)); // Control with another key: no NUL
    CHECK(a.chars_len == 0 && a.no_chars);
    dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 71, 0, 0, 0, 0));
    CHECK(!a.no_chars && a.chars_len == 0);
    dec(&w, kev(DH_EV_KEY_UP, 71, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 36, 0x0D, 0, 0, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 13 && a.unmod_len == 0); // y 0: none
    dec(&w, kev(DH_EV_KEY_UP, 36, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0, 0x01, 0, 0));
    CHECK(a.unmod_len == 0);
    dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0, 0x7F, 0, 0));
    CHECK(a.unmod_len == 0);
    dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 'a', 0x01, 0, 0)); // with x, y is taken as it comes
    CHECK(a.unmod_len == 1);
    dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0, 0x1F, 0, 0)); // the last below U+0020
    CHECK(a.unmod_len == 0);
    dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));
    a = dec(&w, kev(DH_EV_KEY_DOWN, 0, 0, 0x20, 0, 0)); // the first that is one
    CHECK(a.unmod_len == 1);
    dec(&w, kev(DH_EV_KEY_UP, 0, 0, 0, 0, 0));

    // Shift and Tab give 25 (as NSEvent does) for x and y, and it is passed on: the rule for a control character in y is of
    // a key with no x only.
    a = dec(&w, kev(DH_EV_KEY_DOWN, 48, 25, 25, DH_MOD_SHIFT, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 25 && a.unmod_len == 1 && a.unmod[0] == 25 && !a.no_chars);
    a = dec(&w, kev(DH_EV_KEY_UP, 48, 0, 0, DH_MOD_SHIFT, 0));
    CHECK(a.chars_len == 1 && a.chars[0] == 25 && a.unmod_len == 1 && a.unmod[0] == 25);

    // Caps Lock is a state: it is forgotten at a loss, and nothing is posted for it (that would turn it off).
    cgs_evwin cl = window();
    dec(&cl, kev(DH_EV_KEY_DOWN, 57, 0, 0, DH_MOD_CAPS, 0));
    dec(&cl, kev(DH_EV_KEY_DOWN, 0, 'a', 'a', DH_MOD_CAPS, 0));
    cgs_action clup[4];
    CHECK(cgs_event_release_keys(&cl, clup, 4) == 1 && clup[0].key_code == 0);
    CHECK(cl.keys_held[1] == 0);
    dec(&cl, kev(DH_EV_KEY_DOWN, 57, 0, 0, DH_MOD_CAPS, 0));
    CHECK(cgs_event_release_keys(&cl, clup, 4) == 0);

    // The release at a loss stops at max and keeps the rest held.
    cgs_evwin r = window();
    dec(&r, kev(DH_EV_KEY_DOWN, 56, 0, 0, DH_MOD_SHIFT, 0));
    dec(&r, kev(DH_EV_KEY_DOWN, 123, 0, 0, 0, 0));
    dec(&r, kev(DH_EV_KEY_DOWN, 126, 0, 0, 0, 0));
    cgs_action rel[4];
    CHECK(cgs_event_release_keys(&r, rel, 2) == 2 && rel[0].key_code == 56 && rel[1].key_code == 123);
    CHECK(cgs_event_release_keys(&r, rel, 4) == 0); // a loss forgets them all: the caller gives room for every code

    // The time and the place of a scroll.
    scroll.code = DH_SCROLL_CODE(1, 1);
    dh_set_u64(&scroll.time_lo, &scroll.time_hi, 0xAABBCCDDEEull);
    scroll.x = 80;
    scroll.y = 304;
    a = dec(&w, scroll);
    CHECK(a.time_ns == 0xAABBCCDDEEull && w.last_y == a.y && w.last_y > 500);
    CHECK_DONE();
}
