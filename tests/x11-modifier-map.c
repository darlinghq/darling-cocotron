// The X11 modifier mapping (CoreGraphics/X11.backend/X11ModifierMap.h) against made-up keyboards: the flags of a
// press and of the release that follows it, under the mappings xmodmap and the XKB options make. No X server.
#include <stdio.h>
#include "../CoreGraphics/X11.backend/X11ModifierMap.h"

enum { LFSH = 50, RTSH = 62, LCTL = 37, RCTL = 105, CAPS = 66, LALT = 64, RALT = 108, NMLK = 77, LVL3 = 92,
       LWIN = 133, RWIN = 134, ALT = 204, SUPR = 206 };
enum { PER_MODIFIER = 4, SHIFT = X11ModifierShift, LOCK = X11ModifierCapsLock, CTRL = X11ModifierControl,
       ALTFLAG = X11ModifierOption, CMD = X11ModifierCommand, FN = X11ModifierThirdLevel };

typedef struct {
    KeySym symbols[256][2];
    KeyCode codes[8 * PER_MODIFIER];
    X11ModifierMap map;
    X11HeldModifiers held;
    unsigned state; // the server's
} Keyboard;

static int failures, checks;

static KeySym lookup(void *context, KeyCode keycode, int column) {
    return ((Keyboard *) context)->symbols[keycode][column];
}

static void symbol(Keyboard *keyboard, KeyCode code, KeySym first) { keyboard->symbols[code][0] = first; }

static void bind(Keyboard *keyboard, int bit, KeyCode code) {
    for (int i = 0; i < PER_MODIFIER; i++) {
        if (keyboard->codes[bit * PER_MODIFIER + i] == 0) {
            keyboard->codes[bit * PER_MODIFIER + i] = code;
            return;
        }
    }
    printf("FAIL: modifier %d is full\n", bit);
    failures++;
}

static void unbind(Keyboard *keyboard, KeyCode code) {
    for (int i = 0; i < 8 * PER_MODIFIER; i++) {
        if (keyboard->codes[i] == code)
            keyboard->codes[i] = 0;
    }
}

static void remap(Keyboard *keyboard) {
    XModifierKeymap keymap = {PER_MODIFIER, keyboard->codes};
    X11ModifierMapBuild(&keyboard->map, &keymap, lookup, keyboard);
}

// The keyboard of xkeyboard-config's "us" layout.
static void usKeyboard(Keyboard *k) {
    memset(k, 0, sizeof(*k));
    X11HeldModifiersInit(&k->held);
    symbol(k, LFSH, XK_Shift_L), symbol(k, RTSH, XK_Shift_R), symbol(k, CAPS, XK_Caps_Lock);
    symbol(k, LCTL, XK_Control_L), symbol(k, RCTL, XK_Control_R);
    symbol(k, LALT, XK_Alt_L), symbol(k, RALT, XK_Alt_R), symbol(k, NMLK, XK_Num_Lock);
    symbol(k, LWIN, XK_Super_L), symbol(k, RWIN, XK_Super_R), symbol(k, LVL3, XK_ISO_Level3_Shift);
    k->symbols[ALT][1] = XK_Alt_L, k->symbols[SUPR][1] = XK_Super_L;
    bind(k, ShiftMapIndex, LFSH), bind(k, ShiftMapIndex, RTSH), bind(k, LockMapIndex, CAPS);
    bind(k, ControlMapIndex, LCTL), bind(k, ControlMapIndex, RCTL);
    bind(k, Mod1MapIndex, LALT), bind(k, Mod1MapIndex, RALT), bind(k, Mod1MapIndex, ALT);
    bind(k, Mod2MapIndex, NMLK), bind(k, Mod5MapIndex, LVL3);
    bind(k, Mod4MapIndex, LWIN), bind(k, Mod4MapIndex, RWIN), bind(k, Mod4MapIndex, SUPR);
    remap(k);
}

// A press or release as CGSX11Keyboard handles it; returns the modifiers reported for it. The server's own state
// changes by the key's bits in the core mapping, or by `action` for a key XKB drives without one.
static unsigned key(Keyboard *k, KeyCode code, int pressed, unsigned action) {
    int virtualKey = code;
    unsigned mask;
    Bool toggle = False;
    if (pressed || !X11HeldModifiersFind(&k->held, code, &virtualKey, &mask)) {
        KeySym sym = k->symbols[code][0];
        mask = X11ModifierMaskForKey(&k->map, code, sym);
        toggle = X11ModifierKeyToggles(sym, mask);
    }
    unsigned serverMask = action != 0 ? action : k->map.keyMask[code];
    unsigned after = X11StateAfterModifierKey(&k->held, code, virtualKey, mask, toggle, pressed, k->state);
    if (serverMask & LockMask) // the server locks on the press and keeps the lock over the release
        k->state ^= pressed ? serverMask : 0;
    else
        k->state = pressed ? k->state | serverMask : k->state & ~serverMask;
    return X11ModifiersForState(&k->map, after);
}

static void expect(int line, unsigned got, unsigned wanted) {
    checks++;
    if (got != wanted) {
        printf("FAIL: line %d: modifiers 0x%x, want 0x%x\n", line, got, wanted);
        failures++;
    }
}
#define EXPECT(got, wanted) expect(__LINE__, got, wanted)
// A press and release of one key: what the press reports, and nothing left after the release.
#define TAP(k, code, wanted) (EXPECT(key(k, code, 1, 0), wanted), EXPECT(key(k, code, 0, 0), 0))

int main(void) {
    static Keyboard k;

    usKeyboard(&k);
    TAP(&k, LFSH, SHIFT), TAP(&k, RTSH, SHIFT), TAP(&k, LCTL, CTRL), TAP(&k, RCTL, CTRL);
    TAP(&k, LALT, ALTFLAG), TAP(&k, RALT, ALTFLAG), TAP(&k, LWIN, CMD), TAP(&k, RWIN, CMD);
    TAP(&k, LVL3, FN);
    // Num Lock has no event flag.
    EXPECT(key(&k, NMLK, 1, 0) & ~X11ModifierNumLock, 0);
    EXPECT(key(&k, NMLK, 0, 0) & ~X11ModifierNumLock, 0);

    // Left and right, and two keys of one modifier: the other one keeps the flag.
    key(&k, LFSH, 1, 0), key(&k, RTSH, 1, 0);
    EXPECT(key(&k, LFSH, 0, 0), SHIFT);
    EXPECT(key(&k, RTSH, 0, 0), 0);
    key(&k, LALT, 1, 0), key(&k, RALT, 1, 0);
    EXPECT(key(&k, RALT, 0, 0), ALTFLAG);
    EXPECT(key(&k, LALT, 0, 0), 0);

    // xmodmap -e 'remove mod1 = Alt_R' -e 'add mod5 = Alt_R'
    usKeyboard(&k);
    unbind(&k, RALT), bind(&k, Mod5MapIndex, RALT), remap(&k);
    TAP(&k, RALT, FN), TAP(&k, LALT, ALTFLAG);
    EXPECT(X11ModifiersForState(&k.map, Mod5Mask), FN);

    // remove mod4 = Super_L, add mod3 = Super_L
    usKeyboard(&k);
    unbind(&k, LWIN), bind(&k, Mod3MapIndex, LWIN), remap(&k);
    TAP(&k, LWIN, CMD), TAP(&k, RWIN, CMD);
    EXPECT(X11ModifiersForState(&k.map, Mod3Mask), CMD);

    // Alt and Super swapped between Mod1 and Mod4.
    usKeyboard(&k);
    unbind(&k, LALT), unbind(&k, RALT), unbind(&k, ALT), unbind(&k, LWIN), unbind(&k, RWIN), unbind(&k, SUPR);
    bind(&k, Mod4MapIndex, LALT), bind(&k, Mod4MapIndex, RALT), bind(&k, Mod4MapIndex, ALT);
    bind(&k, Mod1MapIndex, LWIN), bind(&k, Mod1MapIndex, RWIN), bind(&k, Mod1MapIndex, SUPR);
    remap(&k);
    TAP(&k, LALT, ALTFLAG), TAP(&k, LWIN, CMD);
    EXPECT(X11ModifiersForState(&k.map, Mod1Mask), CMD);
    EXPECT(X11ModifiersForState(&k.map, Mod4Mask), ALTFLAG);

    // Caps Lock swapped with Control (ctrl:swapcaps): the key codes trade keysyms and bits.
    usKeyboard(&k);
    symbol(&k, CAPS, XK_Control_L), symbol(&k, LCTL, XK_Caps_Lock);
    unbind(&k, CAPS), unbind(&k, LCTL), bind(&k, ControlMapIndex, CAPS), bind(&k, LockMapIndex, LCTL);
    remap(&k);
    TAP(&k, CAPS, CTRL);
    EXPECT(key(&k, LCTL, 1, 0), LOCK);
    EXPECT(key(&k, LCTL, 0, 0), LOCK); // still locked
    EXPECT(key(&k, LCTL, 1, 0), 0);

    // A key code without a modifier takes the bit that stands for its keysym, and leaves no flag behind.
    usKeyboard(&k);
    unbind(&k, RALT), remap(&k);
    TAP(&k, RALT, ALTFLAG);
    // lv3:ralt_switch: key code 108 is in no bit, and XKB sets Mod5 for it.
    symbol(&k, RALT, XK_ISO_Level3_Shift), remap(&k);
    EXPECT(key(&k, RALT, 1, Mod5Mask), FN);
    EXPECT(key(&k, RALT, 0, Mod5Mask), 0);
    // Caps Lock taken out of Lock: XKB still locks with it.
    unbind(&k, CAPS), remap(&k);
    EXPECT(key(&k, CAPS, 1, LockMask), LOCK);
    EXPECT(key(&k, CAPS, 0, LockMask), LOCK);
    EXPECT(key(&k, CAPS, 1, LockMask), 0);
    // Caps_Lock in Lock and Control (an XKB modifier_map; the core request refuses that): only Lock is locked.
    usKeyboard(&k);
    bind(&k, ControlMapIndex, CAPS), remap(&k);
    EXPECT(key(&k, CAPS, 1, LockMask), LOCK);
    EXPECT(key(&k, CAPS, 0, LockMask), LOCK);
    EXPECT(key(&k, CAPS, 1, LockMask), 0);
    // caps:ctrl_modifier: the keysym stays Caps_Lock, the key holds Control.
    usKeyboard(&k);
    unbind(&k, CAPS), bind(&k, ControlMapIndex, CAPS), remap(&k);
    TAP(&k, CAPS, CTRL);
    // No bit at all stands for Option.
    usKeyboard(&k);
    unbind(&k, LALT), unbind(&k, RALT), unbind(&k, ALT);
    symbol(&k, LVL3, XK_Alt_L);
    unbind(&k, LVL3), bind(&k, Mod1MapIndex, LWIN), remap(&k);
    TAP(&k, RALT, 0);

    // The mapping changes while a key is down: its release still takes its flag away.
    usKeyboard(&k);
    EXPECT(key(&k, RALT, 1, 0), ALTFLAG);
    unbind(&k, RALT), bind(&k, Mod5MapIndex, RALT), remap(&k);
    // The server releases what the press set, Mod1.
    EXPECT(key(&k, RALT, 0, Mod1Mask), 0);
    // The key then stops being a modifier altogether while it is down.
    usKeyboard(&k);
    key(&k, LWIN, 1, 0);
    symbol(&k, LWIN, XK_a), unbind(&k, LWIN), remap(&k);
    EXPECT(key(&k, LWIN, 0, Mod4Mask), 0);

    // Num Lock moved to Mod1 is still not Option.
    usKeyboard(&k);
    unbind(&k, LALT), unbind(&k, RALT), unbind(&k, ALT), unbind(&k, NMLK), bind(&k, Mod1MapIndex, NMLK), remap(&k);
    EXPECT(X11ModifiersForState(&k.map, Mod1Mask) & ALTFLAG, 0);

    // A bit driven only by one of the keys XKB adds, whose keysym is in the second column.
    usKeyboard(&k);
    unbind(&k, SUPR), bind(&k, Mod3MapIndex, SUPR), remap(&k);
    EXPECT(X11ModifiersForState(&k.map, Mod3Mask), CMD);

    // AltGr given as Mode_switch only, and a bit driven by a key with an unknown keysym.
    usKeyboard(&k);
    symbol(&k, LVL3, XK_Mode_switch), symbol(&k, LWIN, XK_Hyper_L), symbol(&k, RWIN, XK_Hyper_R);
    k.symbols[SUPR][1] = XK_Hyper_L;
    unbind(&k, LVL3), bind(&k, Mod3MapIndex, LVL3), remap(&k);
    EXPECT(X11ModifiersForState(&k.map, Mod3Mask), FN);
    EXPECT(X11ModifiersForState(&k.map, Mod4Mask), CMD);
    EXPECT(X11ModifiersForState(&k.map, LockMask | ControlMask), LOCK | CTRL);

    if (checks < 50) {
        printf("FAIL: only %d checks ran\n", checks);
        failures++;
    }
    printf("%s: x11 modifier map: %d checks, %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    return failures != 0;
}
