// Copyright (C) 2026 Lubos Dolezel
//
// +[NSImage imageWithSystemSymbolName:accessibilityDescription:] (documented: nil when no suitable image is
// found; the Swift initializer is failable) gives nil for a name that is not a symbol, also with a symbol
// configuration applied and for the variable value variant; there is no stand-in image. A name that has a
// drawing gives an image. Observed on macOS 26.7.3 (nil for an unknown name and for an empty one), where the
// test passes unchanged. Test string: "unknown symbol names give nil".
// Build: clang -framework AppKit appkit-system-symbol-unknown-nil.m (no ARC)
// Exit codes: 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    CHECK([NSImage imageWithSystemSymbolName: @"no.such.symbol.a" accessibilityDescription: nil] == nil);
    CHECK([NSImage imageWithSystemSymbolName: @"no.such.symbol.b" accessibilityDescription: @"described"] == nil);
    CHECK([NSImage imageWithSystemSymbolName: @"" accessibilityDescription: nil] == nil);
    if ([NSImage respondsToSelector: @selector(imageWithSystemSymbolName:variableValue:accessibilityDescription:)])
        CHECK([NSImage imageWithSystemSymbolName: @"no.such.symbol.a" variableValue: 0.5 accessibilityDescription: nil] == nil);

    NSImage *globe = [NSImage imageWithSystemSymbolName: @"globe" accessibilityDescription: @"globe"];
    CHECK(globe != nil);
    // "questionmark.diamond" is in the public SF Symbols catalog (not part of the macOS 26.7.3 observation above)
    CHECK([NSImage imageWithSystemSymbolName: @"questionmark.diamond" accessibilityDescription: nil] != nil);
    if (globe != nil) {
        NSImage *large = [globe imageWithSymbolConfiguration:
                [NSImageSymbolConfiguration configurationWithScale: NSImageSymbolScaleLarge]];
        CHECK(large != nil);
        CHECK([NSImage imageWithSystemSymbolName: @"globe" variableValue: 0.5 accessibilityDescription: nil] != nil);
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
