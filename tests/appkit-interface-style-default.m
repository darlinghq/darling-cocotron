/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSInterfaceStyleDefault is the user defaults key for the interface style. Its value is
// "NSInterfaceStyle" (black-box probe on macOS 26.1: public symbol, dlsym/NSLog).
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void)
{
    int failures = 0;
    @autoreleasepool {
        if (![NSInterfaceStyleDefault isEqualToString:@"NSInterfaceStyle"]) {
            printf("FAIL NSInterfaceStyleDefault is %s\n", [NSInterfaceStyleDefault UTF8String]);
            failures++;
        }
    }
    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
