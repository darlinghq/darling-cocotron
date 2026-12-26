/* CoreGraphics X11 backend: what the X server's modifier mapping means.

 The server's modifier state is eight bits. Shift, Lock and Control have fixed meanings; which keys drive Mod1 to
 Mod5, and so what those bits stand for, is the server's modifier mapping (XGetModifierMapping), which xmodmap and
 the XKB options change. Plain C on Xlib (no CoreGraphics, no Objective-C), so that tests/x11-modifier-map.c can
 compile it natively. */

#ifndef COCOTRON_X11_MODIFIER_MAP_H
#define COCOTRON_X11_MODIFIER_MAP_H

#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <string.h>

// The modifiers as macOS tells them apart.
enum {
    X11ModifierShift = 1 << 0,
    X11ModifierCapsLock = 1 << 1,
    X11ModifierControl = 1 << 2,
    X11ModifierOption = 1 << 3,
    X11ModifierCommand = 1 << 4,
    X11ModifierThirdLevel = 1 << 5,
    X11ModifierNumLock = 1 << 6, // no event flag stands for it
};

typedef struct {
    unsigned char meaning[8];    // of each bit of the state
    unsigned char keyMask[256];  // the bits each key code drives
} X11ModifierMap;

// The keysym of a key code in the given column of the keyboard mapping.
typedef KeySym (*X11KeysymLookup)(void *context, KeyCode keycode, int column);

static inline unsigned X11ModifierForKeysym(KeySym symbol) {
    switch (symbol) {
    case XK_Shift_L: case XK_Shift_R: return X11ModifierShift;
    case XK_Control_L: case XK_Control_R: return X11ModifierControl;
    case XK_Caps_Lock: return X11ModifierCapsLock;
    case XK_Alt_L: case XK_Alt_R: return X11ModifierOption;
    case XK_Super_L: case XK_Super_R: return X11ModifierCommand;
    case XK_ISO_Level3_Shift: case XK_Mode_switch: return X11ModifierThirdLevel;
    case XK_Num_Lock: return X11ModifierNumLock;
    default: return 0;
    }
}

static inline void X11ModifierMapBuild(X11ModifierMap *map, const XModifierKeymap *keymap, X11KeysymLookup lookup,
                                       void *context) {
    // A bit that no key with a known keysym drives keeps its usual meaning.
    static const unsigned char usual[8] = {X11ModifierShift, X11ModifierCapsLock, X11ModifierControl,
                                           X11ModifierOption, 0, 0, X11ModifierCommand, X11ModifierThirdLevel};
    memset(map, 0, sizeof(*map));
    for (int bit = 0; bit < 8; bit++) {
        unsigned found = 0;
        for (int i = 0; i < keymap->max_keypermod; i++) {
            KeyCode keycode = keymap->modifiermap[bit * keymap->max_keypermod + i];
            if (keycode == 0)
                continue;
            map->keyMask[keycode] |= (unsigned char) (1 << bit);
            // The keys XKB adds for Alt, Super and others have their keysym in the second column only.
            KeySym symbol = lookup(context, keycode, 0);
            if (symbol == NoSymbol)
                symbol = lookup(context, keycode, 1);
            found |= X11ModifierForKeysym(symbol);
        }
        // A bit stands for one modifier: AltGr wins over an Alt key moved next to it, Super over Alt.
        if (bit >= Mod1MapIndex && (found & X11ModifierThirdLevel))
            map->meaning[bit] = X11ModifierThirdLevel;
        else if (bit >= Mod1MapIndex && (found & X11ModifierCommand))
            map->meaning[bit] = X11ModifierCommand;
        else if (bit >= Mod1MapIndex && found != 0)
            map->meaning[bit] = (unsigned char) found;
        else
            map->meaning[bit] = usual[bit];
    }
}

static inline unsigned X11ModifiersForState(const X11ModifierMap *map, unsigned state) {
    unsigned modifiers = 0;
    for (int bit = 0; bit < 8; bit++) {
        if (state & (1u << bit))
            modifiers |= map->meaning[bit];
    }
    return modifiers;
}

// The state bits a key drives. A key that XKB drives by an action (lv3:ralt_switch, or Caps_Lock taken out of Lock)
// is in no bit of the core mapping: it takes the first bit that stands for its keysym's modifier.
static inline unsigned X11ModifierMaskForKey(const X11ModifierMap *map, unsigned keycode, KeySym symbol) {
    if (keycode < 256 && map->keyMask[keycode] != 0)
        return map->keyMask[keycode];
    unsigned modifier = X11ModifierForKeysym(symbol);
    for (int bit = 0; bit < 8; bit++) {
        if (map->meaning[bit] & modifier)
            return 1u << bit;
    }
    return 0;
}

// Whether a press flips the key's bits instead of holding them. XKB can leave a key its Caps_Lock keysym and make it
// hold Control (caps:ctrl_modifier).
static inline Bool X11ModifierKeyToggles(KeySym symbol, unsigned mask) {
    return symbol == XK_Caps_Lock && (mask & LockMask) != 0;
}

// The modifier keys held down by X key code, as they were when they went down: the mapping may change before they
// come up.
typedef struct {
    short virtualKey[256]; // -1: no key held
    unsigned char mask[256];
} X11HeldModifiers;

static inline void X11HeldModifiersRelease(X11HeldModifiers *held, unsigned keycode) {
    if (keycode < 256) {
        held->virtualKey[keycode] = -1;
        held->mask[keycode] = 0;
    }
}

static inline void X11HeldModifiersInit(X11HeldModifiers *held) {
    for (unsigned code = 0; code < 256; code++)
        X11HeldModifiersRelease(held, code);
}

static inline void X11HeldModifiersHold(X11HeldModifiers *held, unsigned keycode, int virtualKey, unsigned mask) {
    if (keycode < 256) {
        held->virtualKey[keycode] = (short) virtualKey;
        held->mask[keycode] = (unsigned char) mask;
    }
}

// The virtual key code and bits a held key went down with. False when the key is not held.
static inline Bool X11HeldModifiersFind(const X11HeldModifiers *held, unsigned keycode, int *virtualKey,
                                        unsigned *mask) {
    if (keycode >= 256 || held->virtualKey[keycode] < 0)
        return False;
    *virtualKey = held->virtualKey[keycode];
    *mask = held->mask[keycode];
    return True;
}

// Applies a press or release of a modifier key to `state`, the server's state before the event, and tracks the key.
// A lock key (`toggle`) flips Lock on the press and is not tracked. Its other bits stay as they are: XKB locks Lock
// alone for Caps_Lock (compat/caps), whatever else the core mapping puts the key in.
static inline unsigned X11StateAfterModifierKey(X11HeldModifiers *held, unsigned keycode, int virtualKey,
                                                unsigned mask, Bool toggle, Bool pressed, unsigned state) {
    if (toggle)
        return pressed ? state ^ (mask & LockMask) : state;
    if (pressed) {
        X11HeldModifiersHold(held, keycode, virtualKey, mask);
        return state | mask;
    }
    X11HeldModifiersRelease(held, keycode);
    // A bit stays while another held key drives it: the other Shift key.
    unsigned others = 0;
    for (unsigned code = 0; code < 256; code++)
        others |= held->mask[code];
    return (state & ~mask) | (others & mask);
}

#endif
