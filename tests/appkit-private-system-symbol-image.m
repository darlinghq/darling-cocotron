// Copyright (C) 2026 Lubos Dolezel
//
// +[NSImage imageWithPrivateSystemSymbolName:accessibilityDescription:] is the private spelling of
// imageWithSystemSymbolName:accessibilityDescription: (selector name taken from the runtime exception
// "unrecognized selector" an application raised while building its main menu). It answers like the public
// method: an image for a name that has a drawing, nil for an unknown or empty name.
// Build: clang -framework AppKit appkit-private-system-symbol-image.m (no ARC)
// Exit codes: 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    CHECK([NSImage respondsToSelector: @selector(imageWithPrivateSystemSymbolName:accessibilityDescription:)]);
    if ([NSImage respondsToSelector: @selector(imageWithPrivateSystemSymbolName:accessibilityDescription:)]) {
        CHECK([NSImage imageWithPrivateSystemSymbolName: @"no.such.symbol.a" accessibilityDescription: nil] == nil);
        CHECK([NSImage imageWithPrivateSystemSymbolName: @"" accessibilityDescription: nil] == nil);
        NSImage *pub = [NSImage imageWithSystemSymbolName: @"globe" accessibilityDescription: @"globe"];
        NSImage *priv = [NSImage imageWithPrivateSystemSymbolName: @"globe" accessibilityDescription: @"globe"];
        CHECK(pub != nil);
        CHECK(priv != nil);
        if (pub != nil && priv != nil) {
            CHECK(NSEqualSizes([pub size], [priv size]));
            CHECK([priv isTemplate] == [pub isTemplate]);
            CHECK([[priv accessibilityDescription] isEqualToString: @"globe"]);
        }
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
