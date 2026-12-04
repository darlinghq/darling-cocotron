/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Verifies NSMenuItemCell needsSizing, needsDisplay, and calcSize semantics
// across initializers (-init, -initTextCell:, -initImageCell:, -initWithCoder:),
// mutators (-setMenuItem:, -setFont:), -copyWithZone: isolation/lifetime,
// and NSPopUpButtonCell inheritance. The expectations are what macOS 26.7.3
// and 10.14.4 answer: a new cell needs sizing and has nothing to redraw,
// -setMenuItem: and -setFont: ask for sizing and leave needsDisplay alone, a copy
// needs sizing again and keeps the redraw state of the original.
// No window server needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: ", __LINE__);                       \
            fprintf(stderr, __VA_ARGS__);                                      \
            fprintf(stderr, "\n");                                             \
            failures++;                                                        \
        }                                                                      \
    } while (0)

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        // A new cell needs sizing and has nothing to redraw.
        NSMenuItemCell *initCell = [[[NSMenuItemCell alloc] init] autorelease];
        CHECK([initCell needsSizing], "-init sets needsSizing = YES");
        CHECK(![initCell needsDisplay], "-init leaves needsDisplay = NO");

        NSMenuItemCell *textCell = [[[NSMenuItemCell alloc] initTextCell: @"Item"] autorelease];
        CHECK([textCell needsSizing], "-initTextCell: sets needsSizing = YES");
        CHECK(![textCell needsDisplay], "-initTextCell: leaves needsDisplay = NO");

        NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(12, 12)] autorelease];
        NSMenuItemCell *imageCell = [[[NSMenuItemCell alloc] initImageCell: img] autorelease];
        CHECK([imageCell needsSizing], "-initImageCell: sets needsSizing = YES");
        CHECK(![imageCell needsDisplay], "-initImageCell: leaves needsDisplay = NO");

        // calcSize clears needsSizing without altering needsDisplay.
        [textCell setNeedsDisplay: YES];
        [textCell calcSize];
        CHECK(![textCell needsSizing], "-calcSize clears needsSizing to NO");
        CHECK([textCell needsDisplay], "-calcSize keeps needsDisplay");

        // test_quirk_cellsize_clears_needs_sizing: -cellSize clears needsSizing and leaves needsDisplay alone
        // (macOS 26.7.3 and 10.14.4).
        [textCell setNeedsSizing: YES];
        (void) [textCell cellSize];
        CHECK(![textCell needsSizing], "-cellSize clears needsSizing to NO");
        CHECK([textCell needsDisplay], "-cellSize keeps needsDisplay");
        [textCell setNeedsSizing: YES];
        [textCell setNeedsDisplay: NO];
        (void) [textCell cellSize];
        CHECK(![textCell needsSizing] && ![textCell needsDisplay], "-cellSize leaves needsDisplay NO");
        [textCell setNeedsDisplay: YES];

        // Explicit property setters work independently.
        [textCell setNeedsDisplay: NO];
        CHECK(![textCell needsDisplay], "-setNeedsDisplay:NO clears needsDisplay");
        [textCell setNeedsSizing: YES];
        CHECK([textCell needsSizing], "-setNeedsSizing:YES sets needsSizing");
        [textCell setNeedsSizing: NO];
        CHECK(![textCell needsSizing], "-setNeedsSizing:NO clears needsSizing");
        CHECK(![textCell needsDisplay], "-setNeedsSizing: leaves needsDisplay");

        // setMenuItem: asks for sizing and leaves needsDisplay as it is.
        NSMenuItem *item1 = [[[NSMenuItem alloc] initWithTitle: @"First"
                                                        action: NULL
                                                 keyEquivalent: @""] autorelease];
        [textCell setNeedsDisplay: YES];
        [textCell setMenuItem: item1];
        CHECK([textCell menuItem] == item1, "-menuItem returns assigned item");
        CHECK([textCell needsSizing], "-setMenuItem: sets needsSizing = YES");
        CHECK([textCell needsDisplay], "-setMenuItem: leaves needsDisplay = YES as it was");
        [textCell setNeedsDisplay: NO];

        // Changing the font asks for sizing, and leaves needsDisplay as it is.
        [textCell calcSize];
        CHECK(![textCell needsSizing] && ![textCell needsDisplay], "precondition before setFont:");
        [textCell setFont: [NSFont systemFontOfSize: 16]];
        CHECK([textCell needsSizing], "-setFont: sets needsSizing = YES");
        CHECK(![textCell needsDisplay], "-setFont: leaves needsDisplay = NO as it was");

        // Clearing menuItem back to nil also asks for sizing.
        [textCell calcSize];
        [textCell setMenuItem: nil];
        CHECK([textCell menuItem] == nil, "-setMenuItem:nil clears menuItem");
        CHECK([textCell needsSizing], "-setMenuItem:nil sets needsSizing = YES");
        [textCell setMenuItem: item1];

        // Keyed archive/unarchive (initWithCoder:) starts as a new cell does.
        [textCell calcSize];
        [textCell setNeedsDisplay: YES];
        NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: textCell];
        NSMenuItemCell *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: archived];
        CHECK(decoded != nil, "keyed unarchive succeeded");
        CHECK([decoded needsSizing], "-initWithCoder: sets needsSizing = YES");
        CHECK(![decoded needsDisplay], "-initWithCoder: leaves needsDisplay = NO");

        // copyWithZone: needs sizing again, keeps needsDisplay, retains the menu item and is independent.
        [textCell calcSize];
        [textCell setNeedsDisplay: YES];
        NSMenuItemCell *copy = [[textCell copy] autorelease];
        CHECK([copy needsSizing], "copy needs sizing again");
        CHECK([copy needsDisplay], "copy keeps needsDisplay = YES");
        CHECK([copy menuItem] == item1, "copy keeps menuItem");

        [copy calcSize];
        [copy setNeedsDisplay: NO];
        CHECK(![textCell needsSizing], "mutating copy does not affect the original needsSizing");
        CHECK([textCell needsDisplay], "mutating copy does not affect the original needsDisplay");
        [textCell setNeedsSizing: YES];
        CHECK(![copy needsSizing], "mutating original does not affect the copy");

        [textCell setNeedsDisplay: NO];
        NSMenuItemCell *copyNoDisplay = [[textCell copy] autorelease];
        CHECK(![copyNoDisplay needsDisplay], "copy keeps needsDisplay = NO");

        // NSPopUpButtonCell inherits the sizing behaviour (its needsDisplay start differs between macOS versions).
        NSPopUpButtonCell *popUp = [[[NSPopUpButtonCell alloc] initTextCell: @"One"
                                                                  pullsDown: NO] autorelease];
        CHECK([popUp needsSizing], "NSPopUpButtonCell inherits initial needsSizing = YES");
        [popUp calcSize];
        CHECK(![popUp needsSizing], "NSPopUpButtonCell -calcSize clears needsSizing");
        [popUp setFont: [NSFont systemFontOfSize: 14]];
        CHECK([popUp needsSizing], "NSPopUpButtonCell -setFont: sets needsSizing");
        [popUp calcSize];
        [popUp setMenuItem: item1];
        CHECK([popUp needsSizing], "NSPopUpButtonCell -setMenuItem: sets needsSizing");

        [popUp calcSize];
        NSPopUpButtonCell *popUpCopy = [popUp copy];
        CHECK([popUpCopy needsSizing], "NSPopUpButtonCell copy needs sizing again");
        [popUpCopy calcSize];
        CHECK(![popUp needsSizing], "NSPopUpButtonCell copy does not alias original extras");
        [popUpCopy release];
    }

    if (failures != 0)
        return 1;
    printf("PASS: appkit-menuitemcell-sizing\n");
    return 0;
}
