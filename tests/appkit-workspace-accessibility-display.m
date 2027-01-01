#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        // the answers checked are those without the preference; another test may have left it set
        CFPreferencesSetAppValue(CFSTR("increaseContrast"), NULL, CFSTR("com.apple.universalaccess"));
        CFPreferencesAppSynchronize(CFSTR("com.apple.universalaccess"));

        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        BOOL passed = ![workspace accessibilityDisplayShouldDifferentiateWithoutColor]
                   && ![workspace accessibilityDisplayShouldIncreaseContrast]
                   && ![workspace accessibilityDisplayShouldReduceTransparency]
                   && ![workspace accessibilityDisplayShouldInvertColors]
                   && ![workspace accessibilityDisplayShouldReduceMotion];
        printf("workspace accessibility display: %s\n", passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}
