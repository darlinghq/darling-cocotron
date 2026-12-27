// Copyright (C) 2026 Lubos Dolezel

#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define SYM(n) dlsym(RTLD_DEFAULT, n)

typedef CGImageRef (*ForRectFn)(CGDirectDisplayID, CGRect);
typedef CGImageRef (*FullFn)(CGDirectDisplayID);

// CGPreflightScreenCaptureAccess and CGRequestScreenCaptureAccess answer whether the process may
// capture the screen, not whether a capture can succeed. Without permission the functions return
// NULL. Darling keeps no such permission, so there both answer yes; a host that cannot capture (no
// ScreenCast portal), or a user who declines the host's dialog, shows as a NULL image.
int main(void) {
    ForRectFn forRect = (ForRectFn) SYM("CGDisplayCreateImageForRect");
    FullFn full = (FullFn) SYM("CGDisplayCreateImage");
    CHECK(forRect != NULL);
    CHECK(full != NULL);
    if (!forRect || !full) { printf("FAILED\n"); return 1; }

    bool allowed = CGPreflightScreenCaptureAccess();
    // True in Darling (seen by the host's root directory, which only the guest there has).
    if (access("/Volumes/SystemRoot/proc", F_OK) == 0) {
        CHECK(allowed);
        CHECK(CGRequestScreenCaptureAccess());
    }

    CGDirectDisplayID main = CGMainDisplayID();
    CGImageRef part = forRect(main, CGRectMake(0, 0, 16, 16));
    CGImageRef whole = full(main);
    if (!allowed) {
        CHECK(part == NULL);
        CHECK(whole == NULL);
    } else if (part == NULL && whole == NULL) {
        printf("SKIP image checks: the screen cannot be captured here\n");
    } else {
        CHECK(part != NULL && CGImageGetWidth(part) > 0);
        CHECK(whole != NULL);
    }
    // Empty and non-existent regions, and unknown displays, never yield an image.
    CHECK(forRect(main, CGRectMake(0, 0, 0, 0)) == NULL);
    CHECK(forRect(main, CGRectMake(-100000, -100000, 16, 16)) == NULL);
    CHECK(forRect(0xdeadbeef, CGRectMake(0, 0, 16, 16)) == NULL);
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
