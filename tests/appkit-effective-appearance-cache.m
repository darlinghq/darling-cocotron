// Copyright (C) 2026 Darling Developers
// Tests that -[NSApplication effectiveAppearance] derives the system appearance once, not on every call
// (it runs for every dynamic colour that is resolved), and that the result follows a change of
// AppleInterfaceStyle, NSRequiresAquaSystemAppearance or the application's own appearance:
// - N calls read each input (the two defaults, the Info.plist key) once after a change notification
// - NSUserDefaultsDidChangeNotification and the theme notification refresh the appearance
// - KVO on effectiveAppearance fires for a theme change and for setAppearance:
#import <AppKit/AppKit.h>
#include <CoreFoundation/CoreFoundation.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <mach-o/dyld.h>

@interface NSApplication (AppearancePrivate)
- (void) _systemAppearanceDidChange;
@end

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static int g_styleReads;    // -[NSUserDefaults stringForKey: @"AppleInterfaceStyle"]
static int g_aquaReads;     // -[NSUserDefaults objectForKey: @"NSRequiresAquaSystemAppearance"]
static int g_infoReads;     // -[NSBundle objectForInfoDictionaryKey: @"NSRequiresAquaSystemAppearance"]

// Counts the reads of the three inputs the application derives its appearance from.
static void install_counters(void) {
    Method m = class_getInstanceMethod([NSUserDefaults class], @selector(stringForKey:));
    IMP original = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^NSString *(id self, NSString *key) {
        if ([key isEqualToString: @"AppleInterfaceStyle"])
            g_styleReads++;
        return ((NSString * (*)(id, SEL, NSString *)) original)(self, @selector(stringForKey:), key);
    }));
    m = class_getInstanceMethod([NSUserDefaults class], @selector(objectForKey:));
    original = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^id(id self, NSString *key) {
        if ([key isEqualToString: @"NSRequiresAquaSystemAppearance"])
            g_aquaReads++;
        return ((id (*)(id, SEL, NSString *)) original)(self, @selector(objectForKey:), key);
    }));
    m = class_getInstanceMethod([NSBundle class], @selector(objectForInfoDictionaryKey:));
    original = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^id(id self, NSString *key) {
        if ([key isEqualToString: @"NSRequiresAquaSystemAppearance"])
            g_infoReads++;
        return ((id (*)(id, SEL, NSString *)) original)(self, @selector(objectForInfoDictionaryKey:), key);
    }));
}

static void reset_counters(void) {
    g_styleReads = g_aquaReads = g_infoReads = 0;
}

@interface KVOObserver : NSObject {
@public
    int count;
}
@end
@implementation KVOObserver
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    if ([keyPath isEqualToString: @"effectiveAppearance"])
        count++;
}
@end

static void set_global_pref(CFStringRef key, CFPropertyListRef val) {
    CFPreferencesSetValue(key, val, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication);
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static void post_defaults_changed(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                        object: [NSUserDefaults standardUserDefaults]];
}

static NSString *effective_name(void) {
    return [[NSApp effectiveAppearance] name];
}

int main(int argc, char **argv) {
    if (argc == 3 && strcmp(argv[1], "--post") == 0) {
        CFStringRef name = CFStringCreateWithCString(NULL, argv[2], kCFStringEncodingUTF8);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDistributedCenter(), name, NULL, NULL, TRUE);
        CFRelease(name);
        return 0;
    }
    char selfPath[1024];
    uint32_t selfPathSize = sizeof(selfPath);
    if (_NSGetExecutablePath(selfPath, &selfPathSize) != 0) {
        printf("FAIL: executable path\n");
        return 1;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        // Creating the standard defaults sets AppleLanguages and AppleLocale; their change notifications are
        // posted asynchronously and must not land inside a counted step.
        for (int i = 0; i < 20; i++) {
            usleep(10000);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, false);
        }
        id origStyle = [[[defs objectForKey: @"AppleInterfaceStyle"] retain] autorelease];
        id origReqAqua = [[[defs objectForKey: @"NSRequiresAquaSystemAppearance"] retain] autorelease];
        set_global_pref(CFSTR("AppleInterfaceStyle"), NULL);
        set_global_pref(CFSTR("NSRequiresAquaSystemAppearance"), NULL);
        post_defaults_changed();
        install_counters();

        // 1. N calls derive the appearance once
        reset_counters();
        CHECK([effective_name() isEqualToString: NSAppearanceNameAqua]);
        CHECK(g_styleReads == 1);
        CHECK(g_aquaReads == 1);
        CHECK(g_infoReads == 1);
        reset_counters();
        for (int i = 0; i < 100; i++)
            (void) [NSApp effectiveAppearance];
        CHECK(g_styleReads == 0);
        CHECK(g_aquaReads == 0);
        CHECK(g_infoReads == 0);

        // 2. a defaults change notification makes the next call derive it again, once
        set_global_pref(CFSTR("AppleInterfaceStyle"), CFSTR("Dark"));
        post_defaults_changed();
        reset_counters();
        for (int i = 0; i < 100; i++)
            CHECK([effective_name() isEqualToString: NSAppearanceNameDarkAqua]);
        CHECK(g_styleReads == 1);
        CHECK(g_aquaReads == 1);

        // 3. NSRequiresAquaSystemAppearance forces Aqua after the notification, and clearing it undoes that
        set_global_pref(CFSTR("NSRequiresAquaSystemAppearance"), (CFPropertyListRef) @YES);
        post_defaults_changed();
        CHECK([effective_name() isEqualToString: NSAppearanceNameAqua]);
        set_global_pref(CFSTR("NSRequiresAquaSystemAppearance"), NULL);
        post_defaults_changed();
        CHECK([effective_name() isEqualToString: NSAppearanceNameDarkAqua]);

        // 4. the theme notification from another process refreshes the appearance and tells KVO once
        // The application records the appearance it last announced only in -_systemAppearanceDidChange, so make
        // that Dark here (the state of the steps above); whatever the prefix started with must not matter.
        [NSApp _systemAppearanceDidChange];
        KVOObserver *observer = [[[KVOObserver alloc] init] autorelease];
        [NSApp addObserver: observer forKeyPath: @"effectiveAppearance" options: NSKeyValueObservingOptionNew context: NULL];
        set_global_pref(CFSTR("AppleInterfaceStyle"), NULL);
        char command[1100];
        snprintf(command, sizeof(command), "'%s' --post AppleInterfaceThemeChangedNotification", selfPath);
        system(command);
        for (int i = 0; i < 50 && observer->count == 0; i++) {
            usleep(10000);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, false);
        }
        CHECK(observer->count == 1);
        CHECK([effective_name() isEqualToString: NSAppearanceNameAqua]);
        reset_counters();
        for (int i = 0; i < 100; i++)
            (void) [NSApp effectiveAppearance];
        CHECK(g_styleReads == 0);

        // 5. an explicit application appearance wins, tells KVO, and handing control back follows the system
        set_global_pref(CFSTR("AppleInterfaceStyle"), CFSTR("Dark"));
        post_defaults_changed();
        int before = observer->count;
        NSAppearance *aqua = [NSAppearance appearanceNamed: NSAppearanceNameAqua];
        [NSApp setAppearance: aqua];
        CHECK(observer->count > before);
        CHECK([NSApp effectiveAppearance] == aqua);
        before = observer->count;
        [NSApp setAppearance: nil];
        CHECK(observer->count > before);
        CHECK([effective_name() isEqualToString: NSAppearanceNameDarkAqua]);
        [NSApp removeObserver: observer forKeyPath: @"effectiveAppearance"];

        set_global_pref(CFSTR("AppleInterfaceStyle"), (CFPropertyListRef) origStyle);
        set_global_pref(CFSTR("NSRequiresAquaSystemAppearance"), (CFPropertyListRef) origReqAqua);
    }
    if (g_failures == 0) {
        printf("PASS\n");
        return 0;
    }
    printf("FAIL: %d failure(s)\n", g_failures);
    return 1;
}
