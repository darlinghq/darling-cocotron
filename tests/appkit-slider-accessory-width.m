// Verifies NSSliderAccessoryWidthDefault (36.0) and NSSliderAccessoryWidthWide (72.0), matching Xcode 26.3
// NSSliderTouchBarItem.h and macOS 26.1 black-box observation (probe X54).
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    int failures = 0;

    NSSliderAccessoryWidth defaultWidth = NSSliderAccessoryWidthDefault;
    NSSliderAccessoryWidth wideWidth = NSSliderAccessoryWidthWide;

    EXPECT(defaultWidth == (NSSliderAccessoryWidth)36.0, "NSSliderAccessoryWidthDefault == 36.0");
    EXPECT(wideWidth == (NSSliderAccessoryWidth)72.0, "NSSliderAccessoryWidthWide == 72.0");
    EXPECT(defaultWidth != wideWidth, "NSSliderAccessoryWidthDefault != NSSliderAccessoryWidthWide");

    const NSSliderAccessoryWidth *symDefault =
        (const NSSliderAccessoryWidth *)dlsym(RTLD_DEFAULT, "NSSliderAccessoryWidthDefault");
    const NSSliderAccessoryWidth *symWide =
        (const NSSliderAccessoryWidth *)dlsym(RTLD_DEFAULT, "NSSliderAccessoryWidthWide");
    EXPECT(symDefault != NULL && *symDefault == (NSSliderAccessoryWidth)36.0,
           "dlsym NSSliderAccessoryWidthDefault == 36.0");
    EXPECT(symWide != NULL && *symWide == (NSSliderAccessoryWidth)72.0,
           "dlsym NSSliderAccessoryWidthWide == 72.0");

    [pool drain];
    printf(failures ? "FAILED (%d failures)\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
