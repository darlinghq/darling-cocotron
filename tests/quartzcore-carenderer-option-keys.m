// The option keys of CARenderer: kCARendererColorSpace, kCARendererMetalCommandQueue and
// kCARendererClearsDestination. Each key is a string with the name of the constant (macOS 15.8.4, black-box
// observation through dlsym). Exits 1 on the first failure.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

static int check(const char *symbol)
{
    NSString *const *key = dlsym(RTLD_DEFAULT, symbol);
    if (key == NULL || *key == nil || ![*key isEqualToString:[NSString stringWithUTF8String:symbol]]) {
        fprintf(stderr, "FAIL: %s\n", symbol);
        return 1;
    }
    return 0;
}

int main(void)
{
    @autoreleasepool {
        void *handle = dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW);
        if (handle == NULL) {
            fprintf(stderr, "FAIL: QuartzCore did not load\n");
            return 1;
        }
        int failures = check("kCARendererColorSpace") + check("kCARendererMetalCommandQueue") +
                       check("kCARendererClearsDestination");
        if (failures != 0)
            return 1;
        printf("PASS\n");
    }
    return 0;
}
