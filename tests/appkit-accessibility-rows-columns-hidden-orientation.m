// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// A Notes selector survey (handover cl-notes-20261210.md nm-44) lists accessibilityRows, accessibilityColumns, accessibilityHidden
// and accessibilityOrientation setters that the shared accessibility storage lacked on NSView and NSCell. They are public
// NSAccessibility properties (NSAccessibilityProtocols.h); here they are stored and returned only, defaults empty (nil), NO and
// NSAccessibilityOrientationUnknown (GUESS: the defaults; unset getters were not observed on macOS). The test checks the defaults and
// that each value round-trips on a view and on a cell, and that the orientation is stored as given.
// Build: clang -fobjc-arc -framework AppKit appkit-accessibility-rows-columns-hidden-orientation.m
// Not covered: the attribute values reported through the legacy attribute API, other classes that share the storage.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void exercise(id<NSAccessibility> object) {
    CHECK([object accessibilityRows] == nil);
    CHECK([object accessibilityColumns] == nil);
    CHECK(![object isAccessibilityHidden]);
    CHECK([object accessibilityOrientation] == NSAccessibilityOrientationUnknown);

    NSArray *rows = @[@"row0", @"row1"], *columns = @[@"column0"];
    [object setAccessibilityRows:rows];
    [object setAccessibilityColumns:columns];
    [object setAccessibilityHidden:YES];
    [object setAccessibilityOrientation:NSAccessibilityOrientationVertical];
    CHECK([[object accessibilityRows] isEqualToArray:rows]);
    CHECK([[object accessibilityColumns] isEqualToArray:columns]);
    CHECK([object isAccessibilityHidden]);
    CHECK([object accessibilityOrientation] == NSAccessibilityOrientationVertical);

    [object setAccessibilityHidden:NO];
    [object setAccessibilityOrientation:NSAccessibilityOrientationHorizontal];
    CHECK(![object isAccessibilityHidden]);
    CHECK([object accessibilityOrientation] == NSAccessibilityOrientationHorizontal);
}

int main(void) {
    @autoreleasepool {
        exercise([[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)]);
        exercise([[NSCell alloc] initTextCell:@"cell"]);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
