/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The X server as a source of the input state (../CGSInputState.h): what its events say and what is asked of it.
// The server's coordinates are root coordinates. Header only, so that it is tested on the host against a real server.
#ifndef X11_INPUT_STATE_H
#define X11_INPUT_STATE_H

#include <X11/Xlib.h>

#include "../CGSInputState.h"

static inline uint32_t X11InputStateButtons(unsigned int mask) {
    // CGMouseButton counts left, right, center; X counts left, center, right.
    return (mask & Button1Mask ? 1u : 0) | (mask & Button3Mask ? 2u : 0) | (mask & Button2Mask ? 4u : 0);
}

// Motion over other clients' windows is not reported, which is why every event that can precede such motion forgets
// the pointer. A button or a key event carries the state from before it.
static inline void X11InputStateTrackEvent(CGSInputState *state, Window root, const XEvent *event) {
    switch (event->type) {
    case MotionNotify:
        if (!event->xmotion.send_event && event->xmotion.same_screen && event->xmotion.root == root)
            CGSInputStateFeedPointer(state, event->xmotion.x_root, event->xmotion.y_root);
        else
            CGSInputStateForget(state, CGSInputPointer);
        break;
    case ButtonPress:
    case ButtonRelease:
    case KeyPress:
    case KeyRelease:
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

#endif
