// The state bits of global hot keys (CoreGraphics/X11.backend/X11HotKey.h) under made-up modifier mappings: what is
// grabbed, what an event matches and which bits are Caps Lock and Num Lock. No X server.
#include <stdio.h>
#include "../CoreGraphics/X11.backend/X11HotKey.h"

enum { SHIFT = 50, CTRL = 37, CAPS = 66, ALT = 64, RALT = 108, NUM = 77, WIN = 133 };

static const KeySym symbols[256] = {[SHIFT] = XK_Shift_L, [CTRL] = XK_Control_L, [CAPS] = XK_Caps_Lock,
                                    [ALT] = XK_Alt_L,     [RALT] = XK_Alt_R,     [NUM] = XK_Num_Lock,
                                    [WIN] = XK_Super_L};
static int failures, checks;

static KeySym lookup(void *context, KeyCode keycode, int column) {
    (void) context;
    return column == 0 ? symbols[keycode] : NoSymbol;
}

// The mapping with one key in each of Shift, Lock, Control, and the given keys in Mod1 to Mod5 (0: none).
static X11ModifierMap mapping(KeyCode mod1, KeyCode mod2, KeyCode mod3, KeyCode mod4, KeyCode mod5) {
    KeyCode codes[8] = {SHIFT, CAPS, CTRL, mod1, mod2, mod3, mod4, mod5};
    XModifierKeymap keymap = {1, codes};
    X11ModifierMap map;
    X11ModifierMapBuild(&map, &keymap, lookup, NULL);
    return map;
}

// Whether a hot key is grabbed with exactly the expected masks.
static void expectMasks(int line, const X11ModifierMap *map, unsigned modifiers, int count, const unsigned *wanted) {
    unsigned char masks[256];
    int got = X11HotKeyGrabMasks(map, modifiers, masks), ok = got == count;
    for (int i = 0; i < count && ok; i++) {
        int found = 0;
        for (int j = 0; j < got; j++)
            found |= masks[j] == wanted[i];
        ok = found;
    }
    checks++;
    if (!ok) {
        printf("FAIL: line %d: %d masks, first %#x; want %d\n", line, got, got > 0 ? masks[0] : 0, count);
        failures++;
    }
}
#define MASKS(map, modifiers, ...) \
    do { \
        const unsigned w[] = {__VA_ARGS__}; \
        expectMasks(__LINE__, &map, modifiers, (int) (sizeof(w) / sizeof(w[0])), w); \
    } while (0)
#define NONE(map, modifiers) expectMasks(__LINE__, &map, modifiers, 0, NULL)
#define CHECK(condition) \
    do { \
        checks++; \
        if (!(condition)) { \
            printf("FAIL: line %d: %s\n", __LINE__, #condition); \
            failures++; \
        } \
    } while (0)

int main(void) {
    unsigned option = X11HotKeyModifiers(false, false, true, false);
    unsigned command = X11HotKeyModifiers(false, false, false, true);
    unsigned both = X11HotKeyModifiers(false, false, true, true);
    unsigned controlShift = X11HotKeyModifiers(true, true, false, false);

    X11ModifierMap us = mapping(ALT, NUM, 0, WIN, 0);
    MASKS(us, 0, 0);
    MASKS(us, controlShift, ShiftMask | ControlMask);
    MASKS(us, option, Mod1Mask);
    MASKS(us, command, Mod4Mask);
    CHECK(X11HotKeyLockMask(&us) == (LockMask | Mod2Mask));
    CHECK(X11HotKeyMatches(&us, Mod4Mask | LockMask | Mod2Mask, command));
    CHECK(!X11HotKeyMatches(&us, Mod4Mask | Mod1Mask, command));

    X11ModifierMap swapped = mapping(WIN, NUM, 0, ALT, 0);
    MASKS(swapped, option, Mod4Mask);
    MASKS(swapped, command, Mod1Mask);
    CHECK(X11HotKeyMatches(&swapped, Mod4Mask, option));
    CHECK(!X11HotKeyMatches(&swapped, Mod1Mask, option));

    // Alt keys on two bits: either one, or both held.
    X11ModifierMap two = mapping(ALT, NUM, RALT, WIN, 0);
    MASKS(two, option, Mod1Mask, Mod3Mask, Mod1Mask | Mod3Mask);
    CHECK(X11HotKeyMatches(&two, Mod3Mask, option));

    // Alt and Super on one bit, which stands for Command: there is no Option, so nothing to grab for it.
    KeyCode codes[16] = {SHIFT, 0, CAPS, 0, CTRL, 0, 0, 0, NUM, 0, 0, 0, ALT, WIN, 0, 0};
    XModifierKeymap keymap = {2, codes};
    X11ModifierMap shared;
    X11ModifierMapBuild(&shared, &keymap, lookup, NULL);
    // Mod1 has no key: it keeps its usual meaning, but nothing is grabbed with it.
    MASKS(shared, command, Mod4Mask);
    NONE(shared, option);
    // Super moved to Mod3 (xmodmap): the empty Mod4 is not grabbed any more.
    X11ModifierMap moved = mapping(ALT, NUM, WIN, 0, 0);
    MASKS(moved, command, Mod3Mask);
    // Num Lock on Mod1, where Alt would be.
    shared = mapping(NUM, 0, 0, WIN, 0);
    NONE(shared, option);
    NONE(shared, both);
    CHECK(!X11HotKeyMatches(&shared, 0, option));
    MASKS(shared, command, Mod4Mask);
    CHECK(X11HotKeyLockMask(&shared) == (LockMask | Mod1Mask));

    // Num Lock on another bit than Mod2.
    X11ModifierMap numlock = mapping(ALT, 0, NUM, WIN, 0);
    CHECK(X11HotKeyLockMask(&numlock) == (LockMask | Mod3Mask));
    CHECK(X11HotKeyMatches(&numlock, Mod4Mask | Mod3Mask, command));
    // A bit with both an Alt key and Num Lock stands for Option and is not ignored.
    KeyCode mixedCodes[16] = {SHIFT, 0, CAPS, 0, CTRL, 0, ALT, NUM, 0, 0, 0, 0, WIN, 0, 0, 0};
    keymap.modifiermap = mixedCodes;
    X11ModifierMapBuild(&shared, &keymap, lookup, NULL);
    CHECK(X11HotKeyLockMask(&shared) == LockMask);

    if (checks != 24) {
        printf("FAIL: %d checks ran\n", checks);
        failures++;
    }
    printf("%s: x11 hot key modifier map: %d checks, %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    return failures != 0;
}
