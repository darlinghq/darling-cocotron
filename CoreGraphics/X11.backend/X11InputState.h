/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The X server as a source of the input state (../CGSInputState.h): what its events say and what is asked of it.
// The server's coordinates are root coordinates. Header only, so that it is tested on the host against a real server.
#ifndef X11_INPUT_STATE_H
#define X11_INPUT_STATE_H

#include <X11/XKBlib.h>
#include <X11/Xlib.h>

#include "../CGSInputState.h"

static inline uint32_t X11InputStateButtons(unsigned int mask) {
    // CGMouseButton counts left, right, center; X counts left, center, right.
    return (mask & Button1Mask ? 1u : 0) | (mask & Button3Mask ? 2u : 0) | (mask & Button2Mask ? 4u : 0);
}

// Motion over other clients' windows is not reported, which is why every event that can precede such motion forgets
// the pointer. A button or a key event carries the state from before it, so the reply in hand is older than the event.
static inline void X11InputStateTrackEvent(CGSInputState *state, Window root, const XEvent *event) {
    switch (event->type) {
    case MotionNotify:
        if (!event->xmotion.send_event && event->xmotion.same_screen && event->xmotion.root == root)
            CGSInputStateFeedPointer(state, event->xmotion.x_root, event->xmotion.y_root);
        else
            CGSInputStateForget(state, CGSInputPointer);
        break;
    case KeyPress:
    case KeyRelease:
        CGSInputStateForget(state, CGSInputAll);
        break;
    case ButtonPress:
    case ButtonRelease:
    case EnterNotify:
    case LeaveNotify:
    case FocusIn:
    case FocusOut:
    case KeymapNotify:
        CGSInputStateForget(state, CGSInputPointer);
        break;
    default:
        break;
    }
}

static inline void X11InputStateTrackXkbEvent(CGSInputState *state, const XkbEvent *event) {
    if (event->any.xkb_type == XkbStateNotify)
        CGSInputStateForget(state, CGSInputModifiers);
}

// A drain takes the input events only. The crossing and focus events that stay in the queue say that the pointer may
// be elsewhere by now, so the drain looks at them where they are.
typedef struct {
    int xkbEventBase;
    bool pointerStale;
} X11InputDrain;

static inline Bool X11InputStateDrains(const XEvent *event, X11InputDrain *drain) {
    switch (event->type) {
    case KeyPress:
    case KeyRelease:
    case ButtonPress:
    case ButtonRelease:
    case MotionNotify:
    case MappingNotify:
    case GenericEvent:
        return True;
    case EnterNotify:
    case LeaveNotify:
    case FocusIn:
    case FocusOut:
    case KeymapNotify:
        drain->pointerStale = true;
        return False;
    default:
        return event->type == drain->xkbEventBase;
    }
}

// Called on the main thread when the events that -X11InputStateDrains: picks have been taken and tracked.
static inline void X11InputStateDrained(CGSInputState *state, const X11InputDrain *drain) {
    if (drain->pointerStale)
        CGSInputStateForget(state, CGSInputPointer);
}

static inline void X11InputStateQueryPointer(Display *display, CGSInputState *state, uint64_t (*clock)(void),
                                             double *x, double *y, uint32_t *buttons) {
    Window root, child;
    int rootX = 0, rootY = 0, windowX, windowY;
    unsigned int mask = 0;
    uint64_t generation = CGSInputStateGeneration(state);
    // False when the pointer is on another screen: the root position is still the one there.
    Bool here = XQueryPointer(display, DefaultRootWindow(display), &root, &child, &rootX, &rootY, &windowX, &windowY,
                              &mask);
    *x = rootX;
    *y = rootY;
    *buttons = here ? X11InputStateButtons(mask) : 0;
    CGSInputStateStorePointer(state, generation, clock(), rootX, rootY, *buttons);
}

static inline void X11InputStatePosition(Display *display, CGSInputState *state, uint64_t (*clock)(void),
                                         double *x, double *y) {
    uint32_t buttons;
    if (!CGSInputStateReadPosition(state, clock(), x, y))
        X11InputStateQueryPointer(display, state, clock, x, y, &buttons);
}

// Bit n of the answer is CGMouseButton n.
static inline uint32_t X11InputStateButtonsDown(Display *display, CGSInputState *state, uint64_t (*clock)(void)) {
    double x, y;
    uint32_t buttons;
    if (!CGSInputStateReadButtons(state, clock(), &buttons))
        X11InputStateQueryPointer(display, state, clock, &x, &y, &buttons);
    return buttons;
}

// The keys that are down, by virtual key code: toKeycode has the X key code of each of the first `count` codes, 0 for
// a code without a key.
static inline void X11InputStateKeys(Display *display, CGSInputState *state, uint64_t (*clock)(void),
                                     const uint8_t *toKeycode, unsigned int count, uint8_t keys[32]) {
    if (CGSInputStateReadKeys(state, clock(), keys))
        return;
    uint64_t generation = CGSInputStateGeneration(state);
    char keymap[32];
    XQueryKeymap(display, keymap);
    memset(keys, 0, 32);
    for (unsigned int code = 0; code < count && code < 256; code++) {
        unsigned int keycode = toKeycode[code];
        if (keycode != 0 && (keymap[keycode / 8] & (1 << (keycode % 8))) != 0)
            keys[code >> 3] |= (uint8_t) (1 << (code & 7));
    }
    CGSInputStateStoreKeys(state, generation, clock(), keys);
}

// The server's modifier state, as flagsForState says it. False when the server does not say.
static inline bool X11InputStateModifiers(Display *display, CGSInputState *state, uint64_t (*clock)(void),
                                          uint64_t (*flagsForState)(void *context, unsigned int modifiers),
                                          void *context, uint64_t *flags) {
    if (CGSInputStateReadModifiers(state, clock(), flags))
        return true;
    uint64_t generation = CGSInputStateGeneration(state);
    XkbStateRec server;
    if (XkbGetState(display, XkbUseCoreKbd, &server) != Success)
        return false;
    *flags = flagsForState(context, server.mods);
    CGSInputStateStoreModifiers(state, generation, clock(), *flags);
    return true;
}

#endif
