/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#ifndef NS_GESTURE_STATE_H
#define NS_GESTURE_STATE_H

#include <stdbool.h>

// Values of NSGestureRecognizerState, usable without AppKit.
typedef enum {
    GesturePossible, GestureBegan, GestureChanged, GestureEnded, GestureCancelled, GestureFailed
} GestureState;

typedef enum {
    GestureWaiting, GestureStarting, GestureMoving, GestureStopping, GestureInterrupted
} GestureInput;

static inline bool GestureStateIsActive(GestureState state) {
    return state == GestureBegan || state == GestureChanged;
}

static inline bool GestureStateIsTerminal(GestureState state) {
    return state == GestureEnded || state == GestureCancelled || state == GestureFailed;
}

static inline GestureState GestureContinuousTransition(GestureState state, GestureInput input) {
    if (GestureStateIsTerminal(state) || input == GestureWaiting)
        return state;

    switch (input) {
        case GestureStarting:
        case GestureMoving:
            if (state == GesturePossible)
                return GestureBegan;
            return input == GestureMoving ? GestureChanged : state;
        case GestureStopping:
            return GestureStateIsActive(state) ? GestureEnded : GestureFailed;
        case GestureInterrupted:
            return GestureStateIsActive(state) ? GestureCancelled : GestureFailed;
        case GestureWaiting:
            return state;
    }
    return state;
}

// How far the pointer moved counts only until the press is recognized.
static inline GestureState GesturePressTransition(GestureState state, GestureInput input,
                                                  bool movementAllowed) {
    if (state == GesturePossible && input != GestureInterrupted && !movementAllowed)
        return GestureFailed;
    if (state == GesturePossible && input == GestureMoving)
        return state;
    return GestureContinuousTransition(state, input);
}

#endif
