/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -framework Foundation -framework AppKit
// -[NSCell cellAttribute:] and -setCellAttribute:to:. Evidence: black-box probe on Mac OS X 10.14.4 (runtime only):
// a plain cell answers the state, enabled, editable, highlighted, bordered and mixed state attributes and reads 0 for the
// others, which setting does not change; a button cell's highlight and state attributes are the bits of -highlightsBy and
// -showsStateBy for each button type, setting one sets its bit, and a switch or radio button has a horizontal image on
// the left; a button cell's bordered attribute reads 0 although the cell is bordered, and the two are set apart. Every value
// expected below was seen on that system.
// Prints PASS or FAIL per row; the exit code is 1 on any FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// Attributes 0 to 14 and 16 (attribute 15 is not checked).
static BOOL attributesAre(NSCell *cell, const int *expected) {
    for (int a = 0; a <= 16; a++) {
        if (a == NSCellIsInsetButton)
            continue;
        if ([cell cellAttribute: (NSCellAttribute) a] != expected[a]) {
            printf("  attribute %d is %ld, expected %d\n", a, (long) [cell cellAttribute: (NSCellAttribute) a], expected[a]);
            return NO;
        }
    }
    return YES;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSCell *cell = [[[NSCell alloc] initTextCell: @"x"] autorelease];
        static const int none[17] = { 0 };
        expect(attributesAre(cell, none), "a new text cell has no attributes set");
        [cell setEnabled: NO];
        [cell setState: NSControlStateValueOn];
        [cell setEditable: YES];
        [cell setHighlighted: YES];
        [cell setBordered: YES];
        [cell setAllowsMixedState: YES];
        static const int changed[17] = { 1, 1, 0, 1, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1 };
        expect(attributesAre(cell, changed), "a text cell reports its flags through its attributes");

        BOOL plainOK = YES;
        for (int a = 0; a <= 16; a++) {
            NSCell *c = [[[NSCell alloc] initTextCell: @"x"] autorelease];
            [c setCellAttribute: (NSCellAttribute) a to: 1];
            int expected[17] = { 0 };
            if (a == 0 || a == 1 || a == 3 || a == 5 || a == 10 || a == 16)
                expected[a] = 1;
            if (!attributesAre(c, expected)) {
                printf("  after setting attribute %d\n", a);
                plainOK = NO;
            }
        }
        expect(plainOK, "a text cell sets only the attributes it has");
        NSCell *d = [[[NSCell alloc] initTextCell: @"x"] autorelease];
        [d setCellAttribute: NSCellDisabled to: 1];
        [d setCellAttribute: NSCellState to: 1];
        expect(![d isEnabled] && [d state] == NSControlStateValueOn, "setting the disabled and state attributes changes the cell");

        struct { NSButtonType type; int attributes[17]; int highlights, shows; } rows[] = {
            { NSButtonTypeMomentaryLight, { 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0 }, 12, 0 },
            { NSButtonTypePushOnPushOff, { 0, 0, 1, 0, 1, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0 }, 14, 12 },
            { NSButtonTypeToggle, { 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0 }, 3, 1 },
            { NSButtonTypeSwitch, { 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 1, 1, 0, 0 }, 1, 1 },
            { NSButtonTypeRadio, { 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 1, 1, 0, 0 }, 1, 1 },
            { NSButtonTypeMomentaryChange, { 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 1, 0 },
            { NSButtonTypeOnOff, { 0, 0, 0, 0, 1, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0 }, 12, 12 },
            { NSButtonTypeMomentaryPushIn, { 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0 }, 14, 0 },
        };
        for (size_t i = 0; i < sizeof rows / sizeof rows[0]; i++) {
            NSButtonCell *b = [[[NSButtonCell alloc] initTextCell: @"b"] autorelease];
            [b setButtonType: rows[i].type];
            char what[96];
            snprintf(what, sizeof what, "button type %d: highlightsBy %d showsStateBy %d and its attributes", (int) rows[i].type,
                     rows[i].highlights, rows[i].shows);
            expect([b highlightsBy] == rows[i].highlights && [b showsStateBy] == rows[i].shows && attributesAre(b, rows[i].attributes),
                   what);
        }

        struct { NSCellAttribute attribute; int highlights, shows; } sets[] = {
            { NSChangeGrayCell, 14, 4 }, { NSCellLightsByContents, 15, 0 }, { NSChangeBackgroundCell, 14, 8 },
            { NSCellChangesContents, 14, 1 },
        };
        for (size_t i = 0; i < sizeof sets / sizeof sets[0]; i++) {
            NSButtonCell *b = [[[NSButtonCell alloc] initTextCell: @"b"] autorelease];
            [b setCellAttribute: sets[i].attribute to: 1];
            BOOL on = [b cellAttribute: sets[i].attribute] == 1;
            BOOL masks = [b highlightsBy] == sets[i].highlights && [b showsStateBy] == sets[i].shows;
            [b setCellAttribute: sets[i].attribute to: 0];
            char what[96];
            snprintf(what, sizeof what, "button: setting attribute %d sets its bit, clearing it clears it", (int) sets[i].attribute);
            expect(on && masks && [b cellAttribute: sets[i].attribute] == 0, what);
        }
        NSButtonCell *b = [[[NSButtonCell alloc] initTextCell: @"b"] autorelease];
        [b setCellAttribute: NSCellLightsByGray to: 0];
        [b setCellAttribute: NSCellLightsByBackground to: 0];
        [b setCellAttribute: NSPushInCell to: 0];
        expect([b highlightsBy] == 0, "button: clearing the highlight attributes clears highlightsBy");
        [b setCellAttribute: NSCellDisabled to: 1];
        [b setCellAttribute: NSCellState to: 1];
        expect(![b isEnabled] && [b state] == NSControlStateValueOn && [b cellAttribute: NSCellDisabled] == 1,
               "button: the plain cell attributes still work");

        // A button cell's bordered attribute is its own flag, apart from -isBordered.
        NSButtonCell *e = [[[NSButtonCell alloc] initTextCell: @"b"] autorelease];
        BOOL apart = [e isBordered] && [e cellAttribute: NSCellIsBordered] == 0;
        [e setCellAttribute: NSCellIsBordered to: 1];
        apart = apart && [e isBordered] && [e cellAttribute: NSCellIsBordered] == 1;
        [e setBordered: NO];
        apart = apart && ![e isBordered] && [e cellAttribute: NSCellIsBordered] == 1;
        [e setCellAttribute: NSCellIsBordered to: 0];
        apart = apart && ![e isBordered] && [e cellAttribute: NSCellIsBordered] == 0;
        expect(apart, "button: the bordered attribute and -isBordered are apart");
    }
    return failures == 0 ? 0 : 1;
}
