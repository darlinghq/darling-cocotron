#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

// Pacifist binds NSContextHelpModeDidActivateNotification at launch. On macOS 26.1 both notification names
// are exported by AppKit and each string equals its own symbol name.
int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    NSString *const *activate = (NSString *const *) dlsym(RTLD_DEFAULT, "NSContextHelpModeDidActivateNotification");
    NSString *const *deactivate = (NSString *const *) dlsym(RTLD_DEFAULT, "NSContextHelpModeDidDeactivateNotification");
    EXPECT(activate != NULL, "NSContextHelpModeDidActivateNotification is exported");
    EXPECT(deactivate != NULL, "NSContextHelpModeDidDeactivateNotification is exported");
    EXPECT([*activate isEqualToString: @"NSContextHelpModeDidActivateNotification"], "activate value");
    EXPECT([*deactivate isEqualToString: @"NSContextHelpModeDidDeactivateNotification"], "deactivate value");
    EXPECT([*activate length] == 40 && [*deactivate length] == 42, "lengths");

    [pool drain];
    printf("PASS: context help mode notifications\n");
    return 0;
}
