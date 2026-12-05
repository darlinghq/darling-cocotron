// CFLAGS: -framework CoreGraphics
// Copyright (C) 2026 Lubos Dolezel
//
// CGSSetDebugOptions(), the window server's debugging options (SPI without a public header), is exported by
// CoreGraphics and succeeds: Darling's window server has no debugging options to set, so whatever it is passed
// changes nothing, and the call returns kCGErrorSuccess. (macOS 10.14.4 and 26.7.3 return
// kCGErrorInvalidConnection to an ordinary application; Darling does not refuse what macOS reserves to
// privileged clients.)
// The function is looked up at run time, so that a CoreGraphics without it is a FAIL and not a load error.
// Usage: coregraphics-cgs-set-debug-options (no arguments). Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>

typedef CGError (*SetDebugOptionsFunction)(uint32_t options);

static int failures;
static void expect(int ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    void *coreGraphics = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
    expect(coreGraphics != NULL, "CoreGraphics loads");
    SetDebugOptionsFunction setDebugOptions =
            coreGraphics != NULL ? (SetDebugOptionsFunction) dlsym(coreGraphics, "CGSSetDebugOptions") : NULL;
    expect(setDebugOptions != NULL, "CoreGraphics exports CGSSetDebugOptions");
    if (setDebugOptions != NULL) {
        expect(setDebugOptions(0) == kCGErrorSuccess, "CGSSetDebugOptions(0) returns kCGErrorSuccess");
        expect(setDebugOptions(0x08000000) == kCGErrorSuccess, "CGSSetDebugOptions(0x08000000) returns kCGErrorSuccess");
        expect(setDebugOptions(0) == kCGErrorSuccess, "clearing the options again returns kCGErrorSuccess");
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures ? 1 : 0;
}
