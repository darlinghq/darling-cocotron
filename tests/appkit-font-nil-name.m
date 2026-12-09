/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// +[NSFont fontWithName:size:] with a nil name returns nil and does not raise, for
// every size (macOS 26.7.3 and 10.14.4); a name that is given still makes a font.
// No display needed. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

static NSFont *fontOrRaise(NSString *name, CGFloat size, BOOL *raised) {
    NSFont *font = nil;
    *raised = NO;
    @try {
        font = [NSFont fontWithName: name size: size];
    } @catch (NSException *exception) {
        *raised = YES;
    }
    return font;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        CGFloat sizes[] = {12, 0, -3, 0.5, 100};
        for (int i = 0; i < 5; i++) {
            BOOL raised;
            NSFont *font = fontOrRaise(nil, sizes[i], &raised);
            char label[80];
            snprintf(label, sizeof label, "a nil name with size %g gives nil without raising", sizes[i]);
            expect(!raised && font == nil, label);
        }
        BOOL raised;
        NSFont *named = fontOrRaise(@"Helvetica", 12, &raised);
        expect(!raised && named != nil && [named pointSize] == 12, "a name that is given still makes a font");
        NSFont *unknown = fontOrRaise(@"No Such Font Name 12345", 12, &raised);
        expect(!raised, "an unknown name does not raise");
        (void) unknown;
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
