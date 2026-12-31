// The cell of a segmented control has one accessibility element for each segment. Code that walks the control the
// documented way (NSAccessibility protocol, "accessibilityChildren") finds them, and what it sets on one stays.
// Xcode 26 asserts when a segment has no element (DVTNSSegmentedControlAdditions). Roles are not checked: not verified
// on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        [control setSegmentCount: 3];
        [control setLabel: @"One" forSegment: 0];

        NSArray *elements = [NSAccessibilityUnignoredDescendant(control) accessibilityChildren];
        CHECK([elements count] == 3);
        if ([elements count] != 3)
            return 1;
        CHECK([[[elements objectAtIndex: 0] accessibilityLabel] isEqual: @"One"]);
        [[elements objectAtIndex: 1] setAccessibilityLabel: @"Second"];
        NSArray *again = [[control cell] accessibilityChildren];
        CHECK([again objectAtIndex: 1] == [elements objectAtIndex: 1]);
        CHECK([[[again objectAtIndex: 1] accessibilityLabel] isEqual: @"Second"]);
        [control setSegmentCount: 2];
        CHECK([[[control cell] accessibilityChildren] count] == 2);
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
