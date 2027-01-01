// An application imports these two names at launch. Also passes on macOS 26.
// Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSString *const *name = dlsym(RTLD_DEFAULT, "NSAppearanceNameFunctionRow");
        CHECK(name != NULL && [*name isEqualToString: @"NSAppearanceNameFunctionRow"]);
#if __OBJC2__
        Ivar ivar = class_getInstanceVariable(NSClassFromString(@"NSPredicateEditor"), "_rootTrees");
        const int *offset = dlsym(RTLD_DEFAULT, "OBJC_IVAR_$_NSPredicateEditor._rootTrees");
        CHECK(ivar != NULL && offset != NULL && *offset == ivar_getOffset(ivar));
#endif
    }
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
