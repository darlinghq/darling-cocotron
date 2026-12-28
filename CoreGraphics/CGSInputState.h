/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// What a window server backend knows of the pointer, the buttons, the keys and the modifiers, so that a program that
// asks for them in a loop does not cost a question to the server each time. It knows nothing of a window system: a
// backend feeds it what its events say, and puts in the replies to the questions it asks when a read says "not valid".
// A read gives the last value in either case, for a backend that cannot ask. Plain C, so that it is tested on the host;
// the connection of a backend holds one.
#ifndef CGS_INPUT_STATE_H
#define CGS_INPUT_STATE_H

#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

// How old a reply of the server may be when a question is answered from it, in nanoseconds.
#define CGS_INPUT_STATE_MAX_AGE 1000000

enum {
    CGSInputPointer = 1, // position and buttons
    CGSInputKeys = 2,
    CGSInputModifiers = 4,
    CGSInputAll = CGSInputPointer | CGSInputKeys | CGSInputModifiers,
};

typedef struct {
    pthread_mutex_t lock;
    uint64_t generation; // counts what was fed and forgotten
    bool streamKnown;    // the position is the event stream's, until forgotten
    uint32_t buttons;    // of the last reply; bit n is CGMouseButton n
    double x, y;         // in the source's coordinates
    uint64_t pointerTime, keysTime, modifiersTime; // of the replies; 0 is none
    uint8_t keys[32]; // by virtual key code
    uint64_t modifiers;
} CGSInputState;

static inline void CGSInputStateInit(CGSInputState *state) {
    memset(state, 0, sizeof(*state));
    pthread_mutex_init(&state->lock, NULL);
}

static inline void CGSInputStateDestroy(CGSInputState *state) {
    pthread_mutex_destroy(&state->lock);
}

static inline bool CGSInputStateIsFresh(uint64_t time, uint64_t now) {
    return time != 0 && now - time < CGS_INPUT_STATE_MAX_AGE;
}

static inline void CGSInputStateForget(CGSInputState *state, unsigned what) {
    pthread_mutex_lock(&state->lock);
    state->generation++;
    if (what & CGSInputPointer) {
        state->streamKnown = false;
        state->pointerTime = 0;
    }
    if (what & CGSInputKeys)
        state->keysTime = 0;
    if (what & CGSInputModifiers)
        state->modifiersTime = 0;
    pthread_mutex_unlock(&state->lock);
}

// An event said where the pointer is. The buttons are not taken from events: one that is posted, or made where no
// event is sent, changes them before an event says so.
static inline void CGSInputStateFeedPointer(CGSInputState *state, double x, double y) {
    pthread_mutex_lock(&state->lock);
    state->generation++;
    state->streamKnown = true;
    state->x = x;
    state->y = y;
    pthread_mutex_unlock(&state->lock);
}

// The reads give the last value heard of, and false when it is no longer to be relied on.
static inline bool CGSInputStateReadPosition(CGSInputState *state, uint64_t now, double *x, double *y) {
    pthread_mutex_lock(&state->lock);
    bool valid = state->streamKnown || CGSInputStateIsFresh(state->pointerTime, now);
    *x = state->x;
    *y = state->y;
    pthread_mutex_unlock(&state->lock);
    return valid;
}

static inline bool CGSInputStateReadButtons(CGSInputState *state, uint64_t now, uint32_t *buttons) {
    pthread_mutex_lock(&state->lock);
    bool valid = CGSInputStateIsFresh(state->pointerTime, now);
    *buttons = state->buttons;
    pthread_mutex_unlock(&state->lock);
    return valid;
}

static inline bool CGSInputStateReadKeys(CGSInputState *state, uint64_t now, uint8_t keys[32]) {
    pthread_mutex_lock(&state->lock);
    bool valid = CGSInputStateIsFresh(state->keysTime, now);
    memcpy(keys, state->keys, 32);
    pthread_mutex_unlock(&state->lock);
    return valid;
}

static inline bool CGSInputStateReadModifiers(CGSInputState *state, uint64_t now, uint64_t *modifiers) {
    pthread_mutex_lock(&state->lock);
    bool valid = CGSInputStateIsFresh(state->modifiersTime, now);
    *modifiers = state->modifiers;
    pthread_mutex_unlock(&state->lock);
    return valid;
}

// Taken before a question. The lock is not held while the server is asked, so the reply is stored only when nothing
// was fed or forgotten since.
static inline uint64_t CGSInputStateGeneration(CGSInputState *state) {
    pthread_mutex_lock(&state->lock);
    uint64_t generation = state->generation;
    pthread_mutex_unlock(&state->lock);
    return generation;
}

static inline void CGSInputStateStorePointer(CGSInputState *state, uint64_t generation, uint64_t now, double x,
                                             double y, uint32_t buttons) {
    pthread_mutex_lock(&state->lock);
    if (state->generation == generation) {
        // The position of the events stays while they are current.
        if (!state->streamKnown) {
            state->x = x;
            state->y = y;
        }
        state->buttons = buttons;
        state->pointerTime = now;
    }
    pthread_mutex_unlock(&state->lock);
}

static inline void CGSInputStateStoreKeys(CGSInputState *state, uint64_t generation, uint64_t now,
                                          const uint8_t keys[32]) {
    pthread_mutex_lock(&state->lock);
    if (state->generation == generation) {
        memcpy(state->keys, keys, 32);
        state->keysTime = now;
    }
    pthread_mutex_unlock(&state->lock);
}

static inline void CGSInputStateStoreModifiers(CGSInputState *state, uint64_t generation, uint64_t now,
                                               uint64_t modifiers) {
    pthread_mutex_lock(&state->lock);
    if (state->generation == generation) {
        state->modifiers = modifiers;
        state->modifiersTime = now;
    }
    pthread_mutex_unlock(&state->lock);
}

#endif
