/* Copyright (C) 2026 Lubos Dolezel. */
#include <CoreGraphics/CoreGraphics.h>
#include <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>

typedef CGError (*AcceleratorQuery)(CGDirectDisplayID, io_service_t *, uint32_t *);

static int check(AcceleratorQuery query, const char *label, CGDirectDisplayID display,
                 CGError expected)
{
    io_service_t accelerator = UINT32_MAX;
    uint32_t index = UINT32_MAX;
    CGError error = query(display, &accelerator, &index);
    if (error == expected && accelerator == IO_OBJECT_NULL && index == 0)
        return 0;
    fprintf(stderr, "%s returned error %d, accelerator %u, index %u, expected error %d and two zeros\n",
            label, error, accelerator, index, expected);
    return 1;
}

int main(void)
{
    AcceleratorQuery query = (AcceleratorQuery)dlsym(RTLD_DEFAULT, "CGSAcceleratorForDisplayNumber");
    if (query == NULL) {
        fputs("CoreGraphics display accelerator query is missing\n", stderr);
        return 2;
    }

    CGDirectDisplayID mainDisplay = CGMainDisplayID();
    if (mainDisplay == kCGNullDirectDisplay) {
        fputs("This test requires an active software display\n", stderr);
        return 3;
    }
    return check(query, "main display", mainDisplay, kCGErrorSuccess) ||
           check(query, "display zero", kCGNullDirectDisplay, kCGErrorSuccess) ||
           check(query, "unknown display", UINT32_MAX, kCGErrorFailure);
}
