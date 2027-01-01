// Checks the called-at-launch AppKit stand-ins resolve in Darling's AppKit with the observed macOS 26.1
// values. No window server needed. Swift symbols are only resolved, never called.
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#include <dlfcn.h>

NSInteger NSColorGetUserAccentColor(void);
NSInteger NSViewGetEffectiveVibrantBlendingStyle(NSView *view);
id _NSUpdateCycleRegisterIdleObserver(id observer);

static int fails;
#define CHECK(c, msg) do { if (!(c)) { printf("FAIL: %s\n", msg); fails++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setInteger: -1 forKey: @"AppleAccentColor"];
        CHECK(NSColorGetUserAccentColor() == -2, "accent -1 == -2");
        [ud setInteger: 3 forKey: @"AppleAccentColor"];
        CHECK(NSColorGetUserAccentColor() == 3, "accent 3 == 3");
        [ud removeObjectForKey: @"AppleAccentColor"];
        CHECK(NSColorGetUserAccentColor() == -2, "accent unset == -2");
        CHECK(NSViewGetEffectiveVibrantBlendingStyle([[[NSView alloc] initWithFrame: NSZeroRect] autorelease]) == 1, "plain view == 1");
        NSVisualEffectView *v = [[[NSVisualEffectView alloc] initWithFrame: NSZeroRect] autorelease];
        v.material = NSVisualEffectMaterialSidebar;
        CHECK(NSViewGetEffectiveVibrantBlendingStyle(v) == 2, "sidebar == 2");
        v.material = NSVisualEffectMaterialTitlebar;
        v.blendingMode = NSVisualEffectBlendingModeWithinWindow;
        CHECK(NSViewGetEffectiveVibrantBlendingStyle(v) == 2, "within-window == 2");
        void (^b)(void) = ^{};
        CHECK(_NSUpdateCycleRegisterIdleObserver(b) == (id) b, "idle observer returns the block itself");
        NSObject *o = [[NSObject alloc] init]; // like SwiftUI.ScrollViewHelper: not copyable
        CHECK(_NSUpdateCycleRegisterIdleObserver(o) == o, "idle observer returns a non-copyable observer unchanged");
        [o release];
        const char *s1 = "_$sSo17NSGlassEffectViewC6AppKitE10LegibilityO5apply2toy7SwiftUI17EnvironmentValuesVz_tFZ";
        const char *s2 = "_$sSo11NSTableViewC6AppKitE36_appIntentsDataSourcePayloadProvider21UIIntelligenceSupport012IntelligencecfghI9Providing_pSgvs";
        CHECK(dlsym(RTLD_DEFAULT, s1 + 1) != NULL, "dlsym Legibility.apply");
        CHECK(dlsym(RTLD_DEFAULT, s2 + 1) != NULL, "dlsym appIntents setter");
    }
    printf(fails ? "FAIL\n" : "PASS\n");
    return fails != 0;
}
