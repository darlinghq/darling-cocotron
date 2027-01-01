// Copyright (C) 2026 Lubos Dolezel

// The deprecated screen move callbacks and the waits for screen updates exist; with no update source,
// the waits give up with an error and leave their outputs empty.
#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define SYM(n) dlsym(RTLD_DEFAULT, n)

typedef int (*RegFn)(void (*)(CGScreenUpdateMoveDelta, size_t, const CGRect *, void *), void *);
typedef void (*UnregFn)(void (*)(CGScreenUpdateMoveDelta, size_t, const CGRect *, void *), void *);
typedef int (*WaitRefreshFn)(CGRect **, uint32_t *);
typedef int (*WaitUpdateFn)(uint32_t, uint32_t *, CGRect **, size_t *, CGScreenUpdateMoveDelta *);
typedef void (*ReleaseFn)(CGRect *);

static void moved(CGScreenUpdateMoveDelta delta, size_t count, const CGRect *rects, void *info) {}

int main(void) {
    RegFn reg = (RegFn) SYM("CGScreenRegisterMoveCallback");
    UnregFn unreg = (UnregFn) SYM("CGScreenUnregisterMoveCallback");
    WaitRefreshFn waitRefresh = (WaitRefreshFn) SYM("CGWaitForScreenRefreshRects");
    WaitUpdateFn waitUpdate = (WaitUpdateFn) SYM("CGWaitForScreenUpdateRects");
    ReleaseFn release = (ReleaseFn) SYM("CGReleaseScreenRefreshRects");
    CHECK(reg != NULL);
    CHECK(unreg != NULL);
    CHECK(waitRefresh != NULL);
    CHECK(waitUpdate != NULL);
    CHECK(release != NULL);
    if (!reg || !unreg || !waitRefresh || !waitUpdate || !release) { printf("FAILED\n"); return 1; }

    CHECK(reg(moved, (void *) 1) == kCGErrorSuccess);
    CHECK(reg(moved, (void *) 1) == kCGErrorSuccess);
    unreg(moved, (void *) 1);
    unreg(moved, (void *) 1);
    unreg(moved, (void *) 2);

    CGRect *rects = (CGRect *) 1;
    uint32_t count = 5;
    CHECK(waitRefresh(&rects, &count) == kCGErrorCannotComplete);
    CHECK(rects == NULL && count == 0);

    uint32_t operation = 99;
    size_t rectCount = 5;
    CGScreenUpdateMoveDelta delta = {3, 4};
    rects = (CGRect *) 1;
    CHECK(waitUpdate(kCGScreenUpdateOperationMove, &operation, &rects, &rectCount, &delta) == kCGErrorCannotComplete);
    CHECK(operation == kCGScreenUpdateOperationRefresh && rects == NULL && rectCount == 0 && delta.dX == 0 && delta.dY == 0);

    release(NULL);
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
