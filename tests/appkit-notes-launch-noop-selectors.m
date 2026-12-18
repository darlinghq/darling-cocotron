// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Notes sends the private -markAppLaunchComplete to its NSApplication subclass once launch is done, and its text fields send
// -_setUsesNonVibrantAppearance: from -awakeFromNib; both raised unrecognized selector exceptions (about 1230 of the latter in
// one run; handover cl-notes-20261210.md nm-53). GUESS: neither name is documented; Cocotron has no launch bookkeeping to finish
// and draws no vibrancy, so both are no-ops. The test checks that an NSApplication subclass and an NSTextField respond to them
// and that the calls do not raise.
// Build: clang -fobjc-arc -framework AppKit appkit-notes-launch-noop-selectors.m
// Not covered: any effect of the calls (there is none), signatures beyond the name and a BOOL argument.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface ProbedApplication : NSApplication
@end
@implementation ProbedApplication
@end

@interface NSApplication (NoopUnderTest)
- (void) markAppLaunchComplete;
@end

@interface NSTextField (NoopUnderTest)
- (void) _setUsesNonVibrantAppearance: (BOOL) flag;
@end

int main(void) {
    @autoreleasepool {
        // alloc only: an initialized NSApplication needs a window server
        NSApplication *application = [ProbedApplication alloc];
        NSTextField *field = [[NSTextField alloc] init];
        CHECK([application respondsToSelector:@selector(markAppLaunchComplete)]);
        CHECK([field respondsToSelector:@selector(_setUsesNonVibrantAppearance:)]);
        @try {
            [application markAppLaunchComplete];
            [field _setUsesNonVibrantAppearance:YES];
            [field _setUsesNonVibrantAppearance:NO];
        } @catch (NSException *exception) {
            fprintf(stderr, "FAIL: raised %s\n", [[exception name] UTF8String]);
            failures++;
        }
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
