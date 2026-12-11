// AppKit.tbd in the macOS SDK lists these string constants, so a binary linked against the SDK imports them. No
// header or documentation gives their values; the expected strings are what the constants hold on macOS 26.7.3
// (read through dlsym there).
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static NSString *expected(const char *name)
{
    if (strcmp(name, "NSImageNameAudioOutputVolumeHighTemplate") == 0)
        return @"NSAudioOutputVolumeHighTemplate";
    if (strcmp(name, "NSAccessibilityContentIdentifier") == 0)
        return @"AXContent";
    if (strcmp(name, "NSAccessibilitySectionObjectKey") == 0)
        return @"SectionObject";
    if (strcmp(name, "NSAccessibilitySectionUniqueIDKey") == 0)
        return @"SectionUniqueID";
    return [NSString stringWithUTF8String: name];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    static const char *names[] = {
        "NSAccessibilityContentIdentifier",
        "NSAccessibilitySectionObjectKey",
        "NSAccessibilitySectionUniqueIDKey",
        "NSImageNameAudioOutputVolumeHighTemplate",
        "NSTouchBarItemIdentifierSystemCloseButton",
        "NSWorkspaceMenuBarAppearanceDidChangeNotification",
        "_NSTextInputContextKeyboardTypeDidChangeNotification",
    };
    void *appkit = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_NOW);
    if (appkit == NULL) {
        printf("FAIL AppKit does not load: %s\n", dlerror());
        return 1;
    }
    int failures = 0;
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        NSString *const *symbol = (NSString *const *) dlsym(appkit, names[i]);
        if (symbol == NULL) {
            printf("FAIL %s is not exported\n", names[i]);
            failures++;
        } else if (![*symbol isEqualToString: expected(names[i])]) {
            printf("FAIL %s has value %s\n", names[i], [*symbol UTF8String]);
            failures++;
        }
    }
    [pool drain];
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}
