// Copyright (C) 2026 Lubos Dolezel
//
// CALayerGetDelegate, a private QuartzCore function that SwiftUICore imports and calls at launch. It is not documented and
// no SDK header declares it; the macOS QuartzCore tbd exports it. The expectation is the C form of -[CALayer delegate]:
// the delegate that was set, nil for a layer without one, nil for NULL, not retained and not changed by the call.
// Observed on macOS 26.1 (probe X27): the results above and the +0 return. Only the signature (a CALayer in) is inferred (see QuartzCore/CAPrivateNames.m).
// Build: clang -framework QuartzCore -framework Foundation quartzcore-private-layer-delegate.m (no ARC)
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

id CALayerGetDelegate(CALayer *layer);

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CALayer *layer = [CALayer layer];
    id delegate = [[NSObject new] autorelease];

    CHECK(CALayerGetDelegate(layer) == nil);

    NSUInteger retainsBefore = [delegate retainCount];
    layer.delegate = delegate;
    CHECK(CALayerGetDelegate(layer) == delegate);
    CHECK(CALayerGetDelegate(layer) == layer.delegate);
    CHECK([delegate retainCount] == retainsBefore);

    CALayer *other = [CALayer layer];
    CHECK(CALayerGetDelegate(other) == nil);

    layer.delegate = nil;
    CHECK(CALayerGetDelegate(layer) == nil);
    CHECK(CALayerGetDelegate(NULL) == nil);

    [pool drain];
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures ? 1 : 0;
}
