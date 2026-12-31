// The cell of a segmented control has one accessibility element for each segment. Code that walks the control the
// documented way (NSAccessibility protocol, "accessibilityChildren") finds them, and what it sets on one stays. The
// element does not own its parent (a weak property), so asking for the elements does not keep the control's cell alive.
// Xcode 26 asserts when a segment has no element (DVTNSSegmentedControlAdditions). Roles, subrole and the weak parent
// observed on macOS 27.3.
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
        CHECK([[[again objectAtIndex: 0] accessibilityRole] isEqual: NSAccessibilityRadioButtonRole]);
        CHECK([[[again objectAtIndex: 0] accessibilitySubrole] isEqual: @"AXSegment"]);
        [control setTrackingMode: NSSegmentSwitchTrackingSelectAny];
        CHECK([[[[[control cell] accessibilityChildren] objectAtIndex: 0] accessibilityRole] isEqual: NSAccessibilityCheckBoxRole]);
        [control setTrackingMode: NSSegmentSwitchTrackingMomentary];
        CHECK([[[[[control cell] accessibilityChildren] objectAtIndex: 0] accessibilityRole] isEqual: NSAccessibilityButtonRole]);
        [control setSegmentCount: 2];
        CHECK([[[control cell] accessibilityChildren] count] == 2);
    }
    NSAccessibilityElement *element;
    @autoreleasepool {
        NSView *parent = [[NSView alloc] initWithFrame: NSZeroRect];
        element = [[NSAccessibilityElement accessibilityElementWithRole: NSAccessibilityButtonRole
                                                                  frame: NSZeroRect
                                                                  label: @"x"
                                                                 parent: parent] retain];
        CHECK([element accessibilityParent] == parent);
        [parent release];
    }
    CHECK([element accessibilityParent] == nil);
    [element release];
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
