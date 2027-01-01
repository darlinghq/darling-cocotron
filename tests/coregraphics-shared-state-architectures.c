// CFLAGS: -framework CoreFoundation -framework CoreGraphics
// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The programs of a system share the window server's state, whatever the architecture of each is: the window ids come
// from one counter, CGWindowListCopyWindowInfo() lists the windows of the others, a display fade reservation is held by
// one program at a time (CGDisplayFade.h), and the pointer size is one setting. The processors differ in byte order and
// in the size of a CFIndex.
//
// Run as `coregraphics-shared-state-architectures [program ...]`, where each program is this test built for another
// architecture; it is started as a second process (argument "child"), and the two compare what they see. Without a
// program the test starts itself. Needs an X server or a Wayland compositor.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

// The window server calls are private: no public header declares them.
typedef uint32_t CGSConnectionID;
typedef unsigned CGSWindowID;
typedef CFTypeRef RegionRef;
extern CGSConnectionID CGSMainConnectionID(void);
extern CGError CGSNewRegionWithRect(const CGRect *rect, RegionRef *newRegion);
extern CGError CGSNewWindow(CGSConnectionID cid, CFIndex flags, float x, float y, const RegionRef region, CGSWindowID *windowID);
extern OSStatus CGSOrderWindow(CGSConnectionID cid, CGSWindowID wid, int place, CGSWindowID relativeTo);
extern CGError CGSGetCursorScale(CGSConnectionID cid, float *outScale);
extern CGError CGSSetCursorScale(CGSConnectionID cid, float scale);
extern void *_CGSNativeDisplay(CGSConnectionID cid);
extern char **environ;

static int failures;

static void check(int ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static CGSWindowID makeWindow(CGSConnectionID cid, CGRect frame) {
    RegionRef region = NULL;
    CGSWindowID wid = 0;
    if (CGSNewRegionWithRect(&frame, &region) != kCGErrorSuccess || CGSNewWindow(cid, 0, 0, 0, region, &wid) != kCGErrorSuccess ||
        CGSOrderWindow(cid, wid, 1, 0) != kCGErrorSuccess)
        return 0;
    return wid;
}

// Whether the window list has the window, with this owner and this size.
static int isListed(CGSWindowID wid, int owner, CGSize size) {
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID);
    int found = 0;
    for (CFIndex i = 0; list != NULL && i < CFArrayGetCount(list); i++) {
        CFDictionaryRef entry = CFArrayGetValueAtIndex(list, i);
        CFNumberRef number = CFDictionaryGetValue(entry, kCGWindowNumber), pid = CFDictionaryGetValue(entry, kCGWindowOwnerPID);
        CFDictionaryRef bounds = CFDictionaryGetValue(entry, kCGWindowBounds);
        int value = 0, process = 0;
        CGRect frame = CGRectZero;
        if (number == NULL || !CFNumberGetValue(number, kCFNumberIntType, &value) || (CGSWindowID) value != wid)
            continue;
        found = pid != NULL && CFNumberGetValue(pid, kCFNumberIntType, &process) && process == owner && bounds != NULL &&
            CGRectMakeWithDictionaryRepresentation(bounds, &frame) && CGSizeEqualToSize(frame.size, size);
        if (!found)
            printf("  window %u: owner %d, %g x %g\n", wid, process, frame.size.width, frame.size.height);
    }
    if (list != NULL)
        CFRelease(list);
    return found;
}

// Says what this process sees, and stays until the other one ends it. The arguments: a window of the other process, its
// process id.
static int child(CGSConnectionID cid, CGSWindowID other, int owner) {
    CGSWindowID mine = makeWindow(cid, CGRectMake(300, 60, 210, 130));
    CGDisplayFadeReservationToken token = kCGDisplayFadeReservationInvalidToken;
    float scale = 0;
    CGError held = CGAcquireDisplayFadeReservation(5, &token);
    if (held == kCGErrorSuccess)
        CGReleaseDisplayFadeReservation(token);
    CGSGetCursorScale(cid, &scale);
    CGSSetCursorScale(cid, 3);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
    printf("CHILD %u %d %g %d\n", mine, held == kCGErrorNoneAvailable, scale, isListed(other, owner, CGSizeMake(200, 150)));
    fflush(stdout);
    for (;;)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1, false);
}

static void compareWith(CGSConnectionID cid, const char *program) {
    CGSWindowID mine = makeWindow(cid, CGRectMake(60, 60, 200, 150)), theirs = 0;
    CGDisplayFadeReservationToken token = kCGDisplayFadeReservationInvalidToken;
    char window[16], owner[16], line[256];
    int ends[2], refused = 0, listed = 0;
    float scale = 0;
    pid_t pid = 0;

    printf("with %s\n", program);
    check(CGAcquireDisplayFadeReservation(15, &token) == kCGErrorSuccess, "a fade reservation is had");
    check(CGSSetCursorScale(cid, 2) == kCGErrorSuccess, "the pointer size is set");
    snprintf(window, sizeof(window), "%u", mine);
    snprintf(owner, sizeof(owner), "%d", (int) getpid());
    if (pipe(ends) != 0)
        return;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, ends[1], 1);
    posix_spawn_file_actions_addclose(&actions, ends[0]);
    char *arguments[] = {(char *) program, "child", window, owner, NULL};
    int started = posix_spawn(&pid, program, &actions, NULL, arguments, environ) == 0;
    posix_spawn_file_actions_destroy(&actions);
    close(ends[1]);
    FILE *in = fdopen(ends[0], "r");
    alarm(100); // a process that says nothing ends the test
    while (started && fgets(line, sizeof(line), in) != NULL &&
           sscanf(line, "CHILD %u %d %f %d", &theirs, &refused, &scale, &listed) != 4)
        ;
    alarm(0);
    CGSWindowID next = makeWindow(cid, CGRectMake(60, 260, 200, 150));
    printf("  windows %u, %u of the other process, %u\n", mine, theirs, next);
    check(theirs != 0, "the other process has a window");
    // Other tests may make windows at the same time, but not this many.
    check(theirs > mine && theirs - mine < 10000 && next > theirs && next - theirs < 10000, "the window ids come from one counter");
    check(refused, "the other process cannot have the fade reservation too");
    check(CGReleaseDisplayFadeReservation(token) == kCGErrorSuccess, "the reservation is still the one of this process");
    check(scale == 2, "the other process sees the pointer size");
    check(CGSGetCursorScale(cid, &scale) == kCGErrorSuccess && scale == 3, "this process sees the one the other set");
    check(listed, "the other process lists the window of this one");
    check(isListed(theirs, pid, CGSizeMake(210, 130)), "this process lists the window of the other one");
    if (started) {
        kill(pid, SIGKILL);
        waitpid(pid, NULL, 0);
    }
    fclose(in);
}

int main(int argc, char **argv) {
    CGSConnectionID cid = CGSMainConnectionID();
    unsigned window = 0;
    int owner = 0;

    if (cid == 0 || _CGSNativeDisplay(cid) == NULL) {
        printf("FAIL: no connection to the window system\n");
        return 1;
    }
    if (argc == 4 && strcmp(argv[1], "child") == 0 && sscanf(argv[2], "%u", &window) == 1 && sscanf(argv[3], "%d", &owner) == 1)
        return child(cid, window, owner);

    char path[4096];
    uint32_t size = sizeof(path);
    float before = 1;
    CGSGetCursorScale(cid, &before);
    for (int i = 1; i < argc; i++)
        compareWith(cid, argv[i]);
    if (argc < 2 && _NSGetExecutablePath(path, &size) == 0)
        compareWith(cid, path);
    CGSSetCursorScale(cid, before);
    printf(failures == 0 ? "ALL PASSED\n" : "FAILURES: %d\n", failures);
    return failures != 0;
}
