// https://developer.apple.com/documentation/appkit/nsbutton/isspringloaded
// NSButton.springLoaded (macOS 10.10.3+, declared getter=isSpringLoaded) is a stored flag, NO by default.
// Behaviour (action fires while a drag hovers) is not implemented; only the stored property is. Built without ARC.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        Dl_info info;
        printf("image=%s\n", dladdr((const void *) [NSButton class], &info) ? info.dli_fname : "none");
        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)] autorelease];
        CHECK([button respondsToSelector: @selector(isSpringLoaded)]);
        CHECK([button respondsToSelector: @selector(setSpringLoaded:)]);
        if (g_failures) { printf("FAIL\n"); return 1; }

        CHECK(![button isSpringLoaded]);
        [button setSpringLoaded: YES];
        CHECK([button isSpringLoaded]);
        NSButton *other = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
        CHECK(![other isSpringLoaded]);
        [button setSpringLoaded: NO];
        CHECK(![button isSpringLoaded]);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
