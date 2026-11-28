#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        BOOL passed = ![app isAutomaticCustomizeTouchBarMenuItemEnabled];
        [app setAutomaticCustomizeTouchBarMenuItemEnabled: YES];
        passed &= [app isAutomaticCustomizeTouchBarMenuItemEnabled];
        [app setAutomaticCustomizeTouchBarMenuItemEnabled: NO];
        passed &= ![app isAutomaticCustomizeTouchBarMenuItemEnabled];
        // The customization palette action exists and, without a Touch Bar, does nothing
        // for a nil or any other sender.
        SEL toggle = NSSelectorFromString(@"toggleTouchBarCustomizationPalette:");
        passed &= [app respondsToSelector: toggle];
        if ([app respondsToSelector: toggle]) {
            [app performSelector: toggle withObject: nil];
            [app performSelector: toggle withObject: app];
        }
        passed &= ![app isAutomaticCustomizeTouchBarMenuItemEnabled];
        printf("application Touch Bar customization: %s\n", passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}
