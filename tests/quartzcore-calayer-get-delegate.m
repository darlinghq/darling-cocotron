// Copyright (C) 2026 Lubos Dolezel
//
// CALayerGetDelegate, a private QuartzCore function that cached SwiftUICore imports. GUESS: it is the C form of
// -[CALayer delegate] (id in, +0), nil for a nil layer. No window server needed.
// Build: clang -framework QuartzCore -framework Foundation quartzcore-calayer-get-delegate.m (no ARC)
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
    NSObject *delegate = [[NSObject new] autorelease];

    CHECK(CALayerGetDelegate(layer) == nil);
    [layer setDelegate: delegate];
    CHECK(CALayerGetDelegate(layer) == delegate);
    CHECK(CALayerGetDelegate(layer) == [layer delegate]);
    [layer setDelegate: nil];
    CHECK(CALayerGetDelegate(layer) == nil);
    CHECK(CALayerGetDelegate(nil) == nil);

    Dl_info info = {0};
    CHECK(dladdr((void *) CALayerGetDelegate, &info) && info.dli_fname && strstr(info.dli_fname, "QuartzCore") != NULL);
    if (info.dli_fname) printf("resolved in %s\n", info.dli_fname);

    [pool drain];
    puts(failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
