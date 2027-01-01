/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <objc/runtime.h>
#include <stdio.h>

// The window server calls from a program that has no autorelease pool: a window that is released must be deallocated,
// and looking a window up many times must not add up to memory. Needs a window system connection (X11 or Wayland).

typedef int ConnectionID;
typedef unsigned WindowID;

#define WINDOWS 100
#define LOOKUPS 1000000
// the resident size moves by a couple of megabytes on its own; a leak of 8 bytes per lookup is more than this
#define ALLOWED_GROWTH (6 * 1024 * 1024)

static int deallocated;
static void (*originalDealloc)(id, SEL);

static void countingDealloc(id self, SEL selector) {
    deallocated++;
    originalDealloc(self, selector);
}

static long long residentSize(void) {
    struct mach_task_basic_info info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;

    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t) &info, &count) != KERN_SUCCESS)
        return -1;
    return (long long) info.resident_size;
}

int main(void) {
    ConnectionID (*mainConnection)(void) = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    CGError (*newRegionWithRect)(const CGRect *, CFTypeRef *) = dlsym(RTLD_DEFAULT, "CGSNewRegionWithRect");
    CGError (*newWindow)(ConnectionID, int, float, float, CFTypeRef, WindowID *) = dlsym(RTLD_DEFAULT, "CGSNewWindow");
    CGError (*releaseWindow)(ConnectionID, WindowID) = dlsym(RTLD_DEFAULT, "CGSReleaseWindow");
    CGError (*orderWindow)(ConnectionID, WindowID, int, WindowID) = dlsym(RTLD_DEFAULT, "CGSOrderWindow");
    CGError (*getWindowBounds)(ConnectionID, WindowID, CGRect *) = dlsym(RTLD_DEFAULT, "CGSGetWindowBounds");

    if (!mainConnection || !newRegionWithRect || !newWindow || !releaseWindow || !orderWindow || !getWindowBounds) {
        printf("FAIL: window server functions missing\n");
        return 1;
    }

    ConnectionID cid = mainConnection();
    CGRect frame = CGRectMake(100, 120, 200, 150), bounds;
    CFTypeRef region = NULL;
    WindowID wid = 0, kept = 0;

    if (newRegionWithRect(&frame, &region) != 0 || newWindow(cid, 2, 100, 120, region, &kept) != 0) {
        printf("FAIL: no window (is there a window system?)\n");
        return 1;
    }

    Class windowClass = objc_getClass("CGSWindow");
    Method dealloc = class_getInstanceMethod(windowClass, sel_registerName("dealloc"));
    if (dealloc == NULL) {
        printf("FAIL: no CGSWindow class to watch\n");
        return 1;
    }
    originalDealloc = (void (*)(id, SEL)) method_setImplementation(dealloc, (IMP) countingDealloc);

    int failures = 0;
    for (int i = 0; i < WINDOWS; i++) {
        if (newWindow(cid, 2, 100, 120, region, &wid) != 0 || orderWindow(cid, wid, 1, 0) != 0
            || getWindowBounds(cid, wid, &bounds) != 0 || releaseWindow(cid, wid) != 0) {
            printf("FAIL: a call on window %d failed\n", i);
            return 1;
        }
    }
    if (deallocated != WINDOWS) {
        printf("FAIL: %d of %d released windows were deallocated\n", deallocated, WINDOWS);
        failures++;
    }

    // one round first, so that what the calls allocate once is there before the measurement
    for (int i = 0; i < 1000; i++)
        getWindowBounds(cid, kept, &bounds);
    long long before = residentSize();
    for (int i = 0; i < LOOKUPS; i++)
        getWindowBounds(cid, kept, &bounds);
    long long growth = residentSize() - before;
    if (before < 0 || growth > ALLOWED_GROWTH) {
        printf("FAIL: memory grew by %lld bytes over %d lookups\n", growth, LOOKUPS);
        failures++;
    }

    releaseWindow(cid, kept);
    CFRelease(region);
    printf("%s: %d deallocated, growth %lld bytes\n", failures ? "FAIL" : "PASS", deallocated, growth);
    return failures != 0;
}
