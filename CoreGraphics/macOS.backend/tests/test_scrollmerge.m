/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// SPDX-License-Identifier: GPL-3.0-only

// Two scroll wheel events that wait in the event stream are merged into one only if they are one scroll. The scroll
// events of macOS.backend name their window in kCGSTouchWindowNumber, and the scrolls of two windows must not merge.
// This compiles the real tables and -copyMergedScroll of CoreGraphics/CGEventStream.m (merge.inc, cut out by run.sh)
// against a stand-in CGEvent.

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum {
    kCGScrollWheelEventDeltaAxis1 = 1, kCGScrollWheelEventDeltaAxis2, kCGScrollWheelEventDeltaAxis3,
    kCGScrollWheelEventFixedPtDeltaAxis1, kCGScrollWheelEventFixedPtDeltaAxis2, kCGScrollWheelEventFixedPtDeltaAxis3,
    kCGScrollWheelEventPointDeltaAxis1, kCGScrollWheelEventPointDeltaAxis2, kCGScrollWheelEventPointDeltaAxis3,
    kCGScrollWheelEventAcceleratedDeltaAxis1, kCGScrollWheelEventAcceleratedDeltaAxis2,
    kCGScrollWheelEventRawDeltaAxis1, kCGScrollWheelEventRawDeltaAxis2,
    kCGScrollWheelEventIsContinuous, kCGScrollWheelEventScrollPhase, kCGScrollWheelEventMomentumPhase,
    kCGScrollWheelEventMomentumOptionPhase, kCGSEventNativeWindow, kCGSTouchWindowNumber, kFieldCount
};
enum { kCGEventScrollWheel = 22 };
enum { kCGScrollPhaseChanged = 4 };
enum { kCGMomentumScrollPhaseNone = 0, kCGMomentumScrollPhaseContinue = 1 };
typedef int CGEventField;
typedef uint64_t CGEventFlags;

typedef struct CGEvent {
    int _type;
    void *_eventRecord;
    id _clientData;
    CGEventFlags _flags;
    int64_t _fields[kFieldCount];
} CGEvent;
typedef CGEvent *CGEventRef;

static CGEventRef CGEventCreateCopy(CGEventRef e) {
    CGEvent *c = malloc(sizeof *c);
    *c = *e;
    return c;
}

#pragma clang diagnostic ignored "-Wunused-function"
#include "merge.inc"

static int bad;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #c); bad = 1; } } while (0)

static CGEvent scroll(int64_t window, int64_t dy) {
    CGEvent e;
    memset(&e, 0, sizeof e);
    e._type = kCGEventScrollWheel;
    e._fields[kCGSTouchWindowNumber] = window;
    e._fields[kCGScrollWheelEventDeltaAxis1] = dy;
    e._fields[kCGScrollWheelEventFixedPtDeltaAxis1] = dy * 65536;
    return e;
}

int main(void) {
    // The same window: one scroll, the amounts add up, the later event keeps the rest.
    CGEvent a = scroll(7, 2), b = scroll(7, 3);
    b._flags = a._flags = 0x20000;
    CGEventRef m = copyMergedScroll(&a, &b);
    CHECK(m != NULL && m->_fields[kCGScrollWheelEventDeltaAxis1] == 5 && m->_fields[kCGSTouchWindowNumber] == 7);
    CHECK(m != NULL && m->_fields[kCGScrollWheelEventFixedPtDeltaAxis1] == 5 * 65536);
    // Two windows: two scrolls.
    b = scroll(8, 3);
    b._flags = 0x20000;
    CHECK(copyMergedScroll(&a, &b) == NULL);
    // The native window still counts, and so do the unit and the flags.
    b = scroll(7, 3);
    b._flags = 0x20000;
    b._fields[kCGSEventNativeWindow] = 5;
    CHECK(copyMergedScroll(&a, &b) == NULL);
    b._fields[kCGSEventNativeWindow] = 0;
    b._fields[kCGScrollWheelEventIsContinuous] = 1;
    CHECK(copyMergedScroll(&a, &b) == NULL);
    b._fields[kCGScrollWheelEventIsContinuous] = 0;
    b._flags = 0;
    CHECK(copyMergedScroll(&a, &b) == NULL);
    b._flags = 0x20000;
    CHECK(copyMergedScroll(&a, &b) != NULL);
    return bad;
}
