// CFLAGS: -framework CoreGraphics
// Copyright (C) 2027 Lubos Dolezel
//
// CGSGetDebugOptions() and CGSDeferredUpdates() (window server SPI without a public header) are exported by
// CoreGraphics. Darling's window server has neither debugging options nor deferred updates: the getter reports
// no options, both succeed. (macOS 26.7.3 refuses the getter to an ordinary application with
// kCGErrorInvalidConnection; Darling does not refuse what macOS reserves to privileged clients.)
// The functions are looked up at run time, so that a CoreGraphics without them is a FAIL and not a load error.
// Usage: coregraphics-cgs-debug-options (no arguments). Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>

typedef CGError (*GetDebugOptionsFunction)(uint32_t *options);
typedef CGError (*DeferredUpdatesFunction)(int mode);

static int failures;
static void expect(int ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    void *coreGraphics = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
    expect(coreGraphics != NULL, "CoreGraphics loads");
    GetDebugOptionsFunction getDebugOptions =
            coreGraphics != NULL ? (GetDebugOptionsFunction) dlsym(coreGraphics, "CGSGetDebugOptions") : NULL;
    DeferredUpdatesFunction deferredUpdates =
            coreGraphics != NULL ? (DeferredUpdatesFunction) dlsym(coreGraphics, "CGSDeferredUpdates") : NULL;
    expect(getDebugOptions != NULL, "CoreGraphics exports CGSGetDebugOptions");
    expect(deferredUpdates != NULL, "CoreGraphics exports CGSDeferredUpdates");
    if (getDebugOptions != NULL) {
        uint32_t options = 0xffffffff;
        expect(getDebugOptions(&options) == kCGErrorSuccess, "CGSGetDebugOptions returns kCGErrorSuccess");
        expect(options == 0, "CGSGetDebugOptions reports no options");
        expect(getDebugOptions(NULL) == kCGErrorIllegalArgument, "CGSGetDebugOptions(NULL) is an illegal argument");
    }
    if (deferredUpdates != NULL) {
        expect(deferredUpdates(0) == kCGErrorSuccess, "CGSDeferredUpdates(0) returns kCGErrorSuccess");
        expect(deferredUpdates(1) == kCGErrorSuccess, "CGSDeferredUpdates(1) returns kCGErrorSuccess");
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures ? 1 : 0;
}
