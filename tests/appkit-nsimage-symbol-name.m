// Copyright (C) 2026 Lubos Dolezel
//
// Contract: Apple AppKit documentation page of NSImage init(symbolName:variableValue:)
// (macOS 13), which documents the Objective-C declaration
// + (instancetype) imageWithSymbolName:(NSString *) name variableValue:(double) value;
// as a symbol image of the application's own (the bundle's asset catalog) from a symbol name and a
// variable value between 0 and 1. Without such a catalog (tests/appkit-nsimage-symbol-name-catalog.m
// has one) every name gives nil, also a system symbol name such as "star" (observed on macOS 26.7.3);
// the value is accepted inside and outside 0..1 without an exception, and an empty name gives nil. A nil
// name is not tested: the parameter is nonnull.
// Exit codes: 5 the selector is missing, 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void test_named_image(void) {
    CHECK([NSImage imageWithSymbolName: @"star" variableValue: 0.5] == nil);
    // the system symbol method still answers it
    CHECK([NSImage imageWithSystemSymbolName: @"star" variableValue: 0.5 accessibilityDescription: nil] != nil);
}

static void test_empty_name(void) {
    CHECK([NSImage imageWithSymbolName: @"" variableValue: 0.5] == nil);
}

static void test_values(void) {
    const double values[] = {0, 0.5, 1, -1, 2};
    for (unsigned i = 0; i < sizeof(values) / sizeof(values[0]); i++) {
        NSImage *image = nil;
        @try {
            image = [NSImage imageWithSymbolName: @"wifi" variableValue: values[i]];
        } @catch (id e) {
            fprintf(stderr, "FAIL: value %g raised %s\n", values[i], [[e description] UTF8String]);
            failures++;
            continue;
        }
        CHECK(image == nil);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (![NSImage respondsToSelector: @selector(imageWithSymbolName:variableValue:)]) {
            fputs("+[NSImage imageWithSymbolName:variableValue:] is missing\n", stderr);
            return 5;
        }
        test_named_image();
        test_empty_name();
        test_values();
        if (failures == 0)
            puts("PASS appkit-nsimage-symbol-name");
    }
    return failures != 0;
}
