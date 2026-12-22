// Copyright (C) 2026 Lubos Dolezel
//
// CALayerGetDelegate, a private QuartzCore function that SwiftUICore imports and calls at launch. It is not documented and
// no SDK header declares it; the macOS QuartzCore tbd exports it. The expectation is the C form of -[CALayer delegate]:
// the delegate that was set, nil for a layer without one, nil for NULL, with no reference kept beyond the caller's autorelease pool.
// Observed on macOS 26.1 (probe X27) and 26.7.3: the results above; the retain count of the delegate returns to its value once the pool is drained. Only the signature (a CALayer in) is inferred (see QuartzCore/CAPrivateNames.m).
// The function also comes from QuartzCore itself, where SwiftUICore binds it (dladdr; observed on macOS 26.1).
// Build: clang -framework QuartzCore -framework Foundation quartzcore-private-layer-delegate.m (no ARC)
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

id CALayerGetDelegate(CALayer *layer);

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CALayer *layer = [CALayer layer];
    id delegate = [[NSObject new] autorelease];

    CHECK(CALayerGetDelegate(layer) == nil);

    layer.delegate = delegate;
    NSUInteger retainsBefore = [delegate retainCount];
    // Like -[CALayer delegate] (macOS 26.7.3, black box): the result may be autoreleased, so it holds a reference only
    // until the pool that was current at the call is drained; afterwards the delegate's retain count is what it was.
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    CHECK(CALayerGetDelegate(layer) == delegate);
    CHECK(CALayerGetDelegate(layer) == layer.delegate);
    [inner drain];
    CHECK([delegate retainCount] == retainsBefore);

    CALayer *other = [CALayer layer];
    CHECK(CALayerGetDelegate(other) == nil);

    layer.delegate = nil;
    CHECK(CALayerGetDelegate(layer) == nil);
    CHECK(CALayerGetDelegate(NULL) == nil);

    // The function is exported by QuartzCore itself, where SwiftUICore binds it.
    Dl_info info;
    CHECK(dladdr((void *) CALayerGetDelegate, &info) && info.dli_fname && strstr(info.dli_fname, "QuartzCore") != NULL);

    [pool drain];
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures ? 1 : 0;
}
