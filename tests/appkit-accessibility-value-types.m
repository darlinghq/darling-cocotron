// Copyright (C) 2026 Darling contributors
//
// Setting the accessibility value of a text view, text field or slider to an object of the wrong class does nothing and
// raises nothing. No window is shown.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what, id value, BOOL old) {
    printf("%s: %s, %s, %s setter\n", ok ? "PASS" : "FAIL", what, value ? [[[value class] description] UTF8String] : "nil",
           old ? "old" : "new");
    failures += !ok;
}

// Sets the value and says whether that raised nothing.
static BOOL set(id element, id value, BOOL old) {
    @try {
        if (old)
            [element accessibilitySetValue: value forAttribute: NSAccessibilityValueAttribute];
        else
            [element setAccessibilityValue: value];
    } @catch (NSException *e) {
        printf("  %s\n", [[e reason] UTF8String]);
        return NO;
    }
    return YES;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 100, 24);
        NSTextView *text = [[[NSTextView alloc] initWithFrame: frame] autorelease];
        NSTextField *field = [[[NSTextField alloc] initWithFrame: frame] autorelease];
        NSSlider *slider = [[[NSSlider alloc] initWithFrame: frame] autorelease];
        id string = @"7", number = [NSNumber numberWithInt: 5];
        id wrong[] = {[[[NSAttributedString alloc] initWithString: @"red"] autorelease], [NSArray arrayWithObject: string], nil};
        [text setString: @"text"];
        [field setStringValue: @"text"];
        [slider setMaxValue: 10];
        [slider setDoubleValue: 1];

        for (int old = 0; old < 2; old++) {
            for (int i = 0; i < 4; i++) {
                id other = i < 3 ? wrong[i] : number;
                expect(set(text, other, old) && [[text string] isEqual: @"text"], "text view", other, old);
                expect(set([field cell], other, old) && [[field stringValue] isEqual: @"text"], "text field", other, old);
                other = i < 3 ? wrong[i] : string;
                expect(set([slider cell], other, old) && [slider doubleValue] == 1, "slider", other, old);
            }
        }
        for (int old = 0; old < 2; old++) {
            expect(set(text, string, old) && [[text string] isEqual: string], "text view", string, old);
            expect(set([field cell], string, old) && [[field stringValue] isEqual: string], "text field", string, old);
            expect(set([slider cell], number, old) && [slider doubleValue] == 5, "slider", number, old);
            [text setString: @"text"];
            [field setStringValue: @"text"];
            [slider setDoubleValue: 1];
        }
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
