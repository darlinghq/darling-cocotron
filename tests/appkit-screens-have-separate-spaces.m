// Copyright (C) 2026 Darling contributors
//
// +[NSScreen screensHaveSeparateSpaces] (macOS 10.9) can be called and gives a BOOL. On macOS the value is a setting
// of the user, so the test prints it there; Darling has no Spaces and answers NO (run with "darling" to check that).
//
// No ARC, no window. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

@interface NSScreen (SeparateSpacesTestDeclaration)
+ (BOOL) screensHaveSeparateSpaces;
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        if (![NSScreen respondsToSelector: @selector(screensHaveSeparateSpaces)]) {
            printf("FAIL NSScreen has no screensHaveSeparateSpaces\n");
            return 1;
        }
        BOOL separate = [NSScreen screensHaveSeparateSpaces];
        BOOL pass = argc < 2 || strcmp(argv[1], "darling") != 0 || !separate;
        printf("%s screensHaveSeparateSpaces is %s\n", pass ? "PASS" : "FAIL", separate ? "YES" : "NO");
        return pass ? 0 : 1;
    }
}
