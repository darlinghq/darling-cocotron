/* Copyright (C) 2026 Lubos Dolezel */
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        NSFont *(*sidebar_group_font)(void) = dlsym(RTLD_DEFAULT, "NSSidebarGroupRowFont");
        if (!sidebar_group_font) {
            puts("FAIL: missing sidebar group row font");
            return 1;
        }

        NSFont *font = sidebar_group_font();
        NSFont *expected = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
        NSDictionary *traits = [font.fontDescriptor objectForKey:NSFontTraitsAttribute];
        NSDictionary *expectedTraits = [expected.fontDescriptor objectForKey:NSFontTraitsAttribute];
        NSNumber *weight = traits[NSFontWeightTrait];
        NSNumber *expectedWeight = expectedTraits[NSFontWeightTrait];
        BOOL matches = font && weight && expectedWeight &&
            fabs(font.pointSize - 11.0) < 0.001 &&
            fabs(weight.doubleValue - expectedWeight.doubleValue) < 0.001 &&
            font.fontDescriptor.symbolicTraits == expected.fontDescriptor.symbolicTraits;
        printf("%s: sidebar group font matches the 11-point semibold system font\n",
               matches ? "PASS" : "FAIL");
        return matches ? 0 : 1;
    }
}
