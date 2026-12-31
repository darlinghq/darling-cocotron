// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)
//
// The system symbols Xcode 26's navigator filter bar asks for have a drawing of Darling's own. Without one the name
// gives nil, and Xcode stops on it. Documented: NSImage init(systemSymbolName:accessibilityDescription:).
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    int failures = 0;
    NSArray *names = [NSArray arrayWithObjects: @"clock.fill",
                                               @"plusminus.circle", @"plusminus.circle.fill", nil];
    for (NSString *name in names) {
        NSImage *image = [NSImage imageWithSystemSymbolName: name accessibilityDescription: nil];
        if (image == nil || [image size].width <= 0) {
            failures++;
            printf("FAIL %s\n", [name UTF8String]);
        }
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    [pool drain];
    return failures != 0;
}
