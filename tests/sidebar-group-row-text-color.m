/* Copyright (C) 2026 Lubos Dolezel */
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        NSColor *(*sidebar_group_color)(BOOL) =
            dlsym(RTLD_DEFAULT, "NSSidebarGroupRowTextColor_isEmphasized");
        if (!sidebar_group_color) {
            puts("FAIL: missing sidebar group row text color");
            return 1;
        }

        NSColor *plain = [NSColor secondaryLabelColor];
        NSColor *emphasized = [NSColor alternateSelectedControlTextColor];
        BOOL matches = plain && emphasized && ![plain isEqual:emphasized] &&
            [sidebar_group_color(NO) isEqual:plain] &&
            [sidebar_group_color(YES) isEqual:emphasized];
        printf("%s: sidebar group text uses the expected system colors\n",
               matches ? "PASS" : "FAIL");
        return matches ? 0 : 1;
    }
}
