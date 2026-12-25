// SPDX-License-Identifier: GPL-3.0-or-later
//
// NSDetailedErrorsKey is exported by CoreData (Mac OS X 10.14.4: value "NSDetailedErrors") and by Foundation (macOS 26.7.3: value
// "NSDetailedErrorsKey"). Where the versions differ Darling follows the older value, so both exports read "NSDetailedErrors".
// The values were read through dlsym on both systems.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;

static void expect(const char *name, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    failures += !ok;
}

static NSString *exported(const char *image)
{
    void *handle = dlopen(image, RTLD_NOW);
    if (!handle)
        return nil;
    NSString *const *symbol = (NSString *const *)dlsym(handle, "NSDetailedErrorsKey");
    return symbol ? *symbol : nil;
}

int main(void)
{
    @autoreleasepool {
        NSString *coreData = exported("/System/Library/Frameworks/CoreData.framework/CoreData");
        NSString *foundation = exported("/System/Library/Frameworks/Foundation.framework/Foundation");
        expect("CoreData exports NSDetailedErrorsKey", coreData != nil);
        expect("CoreData's value is NSDetailedErrors", [coreData isEqualToString:@"NSDetailedErrors"]);
        expect("Foundation exports NSDetailedErrorsKey", foundation != nil);
        expect("Foundation's value is NSDetailedErrors", [foundation isEqualToString:@"NSDetailedErrors"]);
        expect("both exports are equal", [coreData isEqualToString:foundation]);
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASS");
    return failures != 0;
}
