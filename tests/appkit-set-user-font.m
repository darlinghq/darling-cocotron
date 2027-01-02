// +[NSFont setUserFont:] and +[NSFont setUserFixedPitchFont:] write the NSFont/NSFontSize
// and NSFixedPitchFont/NSFixedPitchFontSize user defaults read by +userFontOfSize: and
// +userFixedPitchFontOfSize:, and passing nil clears them back to defaults.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

        @try {
            // Start clean
            [defaults removeObjectForKey: @"NSFont"];
            [defaults removeObjectForKey: @"NSFontSize"];
            [defaults removeObjectForKey: @"NSFixedPitchFont"];
            [defaults removeObjectForKey: @"NSFixedPitchFontSize"];

            NSFont *defaultUser = [NSFont userFontOfSize: 0];
            NSFont *defaultFixed = [NSFont userFixedPitchFontOfSize: 0];
            CHECK(defaultUser != nil && fabs([defaultUser pointSize] - 12.0) < 0.01, "default userFont is 12pt");
            CHECK(defaultFixed != nil && [defaultFixed pointSize] > 0, "default userFixedPitchFont valid");

            // setUserFont: updates NSFont / NSFontSize defaults and userFontOfSize:
            NSFont *custom = [NSFont fontWithName: @"Times-Roman" size: 17.0];
            CHECK(custom != nil, "Times-Roman 17pt loads");
            [NSFont setUserFont: custom];
            CHECK([[defaults stringForKey: @"NSFont"] isEqualToString: [custom fontName]], "NSFont default set");
            CHECK(fabs([defaults floatForKey: @"NSFontSize"] - 17.0) < 0.01, "NSFontSize default set");

            NSFont *got0 = [NSFont userFontOfSize: 0];
            NSFont *got9 = [NSFont userFontOfSize: 9.0];
            CHECK(got0 != nil && [[got0 fontName] isEqualToString: [custom fontName]] && fabs([got0 pointSize] - 17.0) < 0.01,
                  "userFontOfSize:0 reflects setUserFont:");
            CHECK(got9 != nil && [[got9 fontName] isEqualToString: [custom fontName]] && fabs([got9 pointSize] - 9.0) < 0.01,
                  "userFontOfSize:9 keeps custom face at requested size");

            // setUserFixedPitchFont: updates NSFixedPitchFont / NSFixedPitchFontSize without touching NSFont
            NSFont *customFixed = [NSFont fontWithName: @"Courier-Bold" size: 15.0];
            CHECK(customFixed != nil, "Courier-Bold 15pt loads");
            [NSFont setUserFixedPitchFont: customFixed];
            CHECK([[defaults stringForKey: @"NSFixedPitchFont"] isEqualToString: [customFixed fontName]],
                  "NSFixedPitchFont default set");
            CHECK(fabs([defaults floatForKey: @"NSFixedPitchFontSize"] - 15.0) < 0.01,
                  "NSFixedPitchFontSize default set");
            CHECK([[defaults stringForKey: @"NSFont"] isEqualToString: [custom fontName]],
                  "setUserFixedPitchFont: preserves NSFont");
            CHECK(fabs([defaults floatForKey: @"NSFontSize"] - 17.0) < 0.01,
                  "setUserFixedPitchFont: preserves NSFontSize");

            NSFont *gotF0 = [NSFont userFixedPitchFontOfSize: 0];
            NSFont *gotF13 = [NSFont userFixedPitchFontOfSize: 13.0];
            CHECK(gotF0 != nil && [[gotF0 fontName] isEqualToString: [customFixed fontName]] && fabs([gotF0 pointSize] - 15.0) < 0.01,
                  "userFixedPitchFontOfSize:0 reflects setUserFixedPitchFont:");
            CHECK(gotF13 != nil && [[gotF13 fontName] isEqualToString: [customFixed fontName]] && fabs([gotF13 pointSize] - 13.0) < 0.01,
                  "userFixedPitchFontOfSize:13 keeps custom fixed face at requested size");

            // Clearing userFont clears only NSFont/NSFontSize and preserves fixed-pitch defaults
            [NSFont setUserFont: nil];
            CHECK([defaults objectForKey: @"NSFont"] == nil, "NSFont cleared on nil");
            CHECK([defaults objectForKey: @"NSFontSize"] == nil, "NSFontSize cleared on nil");
            CHECK([[defaults stringForKey: @"NSFixedPitchFont"] isEqualToString: [customFixed fontName]],
                  "setUserFont:nil preserves NSFixedPitchFont");
            CHECK(fabs([defaults floatForKey: @"NSFixedPitchFontSize"] - 15.0) < 0.01,
                  "setUserFont:nil preserves NSFixedPitchFontSize");

            NSFont *restored = [NSFont userFontOfSize: 0];
            CHECK(restored != nil && [[restored fontName] isEqualToString: [defaultUser fontName]] &&
                  fabs([restored pointSize] - [defaultUser pointSize]) < 0.01,
                  "userFont restored after nil");

            // Clearing userFixedPitchFont restores fixed-pitch baseline
            [NSFont setUserFixedPitchFont: nil];
            CHECK([defaults objectForKey: @"NSFixedPitchFont"] == nil, "NSFixedPitchFont cleared on nil");
            CHECK([defaults objectForKey: @"NSFixedPitchFontSize"] == nil, "NSFixedPitchFontSize cleared on nil");

            NSFont *restoredFixed = [NSFont userFixedPitchFontOfSize: 0];
            CHECK(restoredFixed != nil && [[restoredFixed fontName] isEqualToString: [defaultFixed fontName]] &&
                  fabs([restoredFixed pointSize] - [defaultFixed pointSize]) < 0.01,
                  "userFixedPitchFont restored after nil");
        } @finally {
            [defaults removeObjectForKey: @"NSFont"];
            [defaults removeObjectForKey: @"NSFontSize"];
            [defaults removeObjectForKey: @"NSFixedPitchFont"];
            [defaults removeObjectForKey: @"NSFixedPitchFontSize"];
            [defaults synchronize];
        }
    }
    printf(failures ? "FAIL appkit-set-user-font\n" : "PASS appkit-set-user-font\n");
    return failures != 0;
}
