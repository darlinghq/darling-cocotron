/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Verifies NSMenuItemCell needsSizing, needsDisplay, and calcSize semantics
// across initializers (-init, -initTextCell:, -initImageCell:, -initWithCoder:),
// mutators (-setMenuItem:, -setFont:), -copyWithZone: isolation/lifetime,
// and NSPopUpButtonCell inheritance.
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

        // Default initializers start with needsSizing == YES and needsDisplay == YES.
        NSMenuItemCell *initCell = [[[NSMenuItemCell alloc] init] autorelease];
        CHECK([initCell needsSizing], "-init sets needsSizing = YES");
        CHECK([initCell needsDisplay], "-init sets needsDisplay = YES");

        NSMenuItemCell *textCell = [[[NSMenuItemCell alloc] initTextCell: @"Item"] autorelease];
        CHECK([textCell needsSizing], "-initTextCell: sets needsSizing = YES");
        CHECK([textCell needsDisplay], "-initTextCell: sets needsDisplay = YES");

        NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(12, 12)] autorelease];
        NSMenuItemCell *imageCell = [[[NSMenuItemCell alloc] initImageCell: img] autorelease];
        CHECK([imageCell needsSizing], "-initImageCell: sets needsSizing = YES");
        CHECK([imageCell needsDisplay], "-initImageCell: sets needsDisplay = YES");

        // calcSize clears needsSizing without altering needsDisplay.
        [textCell calcSize];
        CHECK(![textCell needsSizing], "-calcSize clears needsSizing to NO");
        CHECK([textCell needsDisplay], "-calcSize keeps needsDisplay");

        // Explicit property setters work.
        [textCell setNeedsDisplay: NO];
        CHECK(![textCell needsDisplay], "-setNeedsDisplay:NO clears needsDisplay");
        [textCell setNeedsSizing: YES];
        CHECK([textCell needsSizing], "-setNeedsSizing:YES sets needsSizing");
        [textCell setNeedsSizing: NO];
        CHECK(![textCell needsSizing], "-setNeedsSizing:NO clears needsSizing");

        // setMenuItem: marks both needsSizing and needsDisplay as YES.
        NSMenuItem *item1 = [[[NSMenuItem alloc] initWithTitle: @"First"
                                                        action: NULL
                                                 keyEquivalent: @""] autorelease];
        [textCell setMenuItem: item1];
        CHECK([textCell menuItem] == item1, "-menuItem returns assigned item");
        CHECK([textCell needsSizing], "-setMenuItem: sets needsSizing = YES");
        CHECK([textCell needsDisplay], "-setMenuItem: sets needsDisplay = YES");

        // Clear both, then change font -> both become YES again.
        [textCell calcSize];
        [textCell setNeedsDisplay: NO];
        CHECK(![textCell needsSizing] && ![textCell needsDisplay],
              "precondition before setFont:");
        [textCell setFont: [NSFont systemFontOfSize: 16]];
        CHECK([textCell needsSizing], "-setFont: sets needsSizing = YES");
        CHECK([textCell needsDisplay], "-setFont: sets needsDisplay = YES");

        // Clearing menuItem back to nil also marks needsSizing and needsDisplay.
        [textCell calcSize];
        [textCell setNeedsDisplay: NO];
        [textCell setMenuItem: nil];
        CHECK([textCell menuItem] == nil, "-setMenuItem:nil clears menuItem");
        CHECK([textCell needsSizing], "-setMenuItem:nil sets needsSizing = YES");
        CHECK([textCell needsDisplay], "-setMenuItem:nil sets needsDisplay = YES");
        [textCell setMenuItem: item1];

        // Keyed archive/unarchive (initWithCoder:) starts with needsSizing/needsDisplay = YES.
        [textCell calcSize];
        [textCell setNeedsDisplay: NO];
        NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: textCell];
        NSMenuItemCell *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: archived];
        CHECK(decoded != nil, "keyed unarchive succeeded");
        CHECK([decoded needsSizing], "-initWithCoder: sets needsSizing = YES");
        CHECK([decoded needsDisplay], "-initWithCoder: sets needsDisplay = YES");

        // copyWithZone: copies state independently and retains menuItem safely.
        [textCell calcSize];
        [textCell setNeedsDisplay: NO];
        NSMenuItemCell *copyNoSizing = [[textCell copy] autorelease];
        CHECK(![copyNoSizing needsSizing], "copy preserves needsSizing = NO");
        CHECK(![copyNoSizing needsDisplay], "copy preserves needsDisplay = NO");
        CHECK([copyNoSizing menuItem] == item1, "copy keeps menuItem");

        [copyNoSizing setNeedsSizing: YES];
        [copyNoSizing setNeedsDisplay: YES];
        CHECK(![textCell needsSizing], "mutating copy needsSizing does not affect original");
        CHECK(![textCell needsDisplay], "mutating copy needsDisplay does not affect original");

        [textCell setNeedsSizing: YES];
        [textCell setNeedsDisplay: YES];
        NSMenuItemCell *copyYes = [textCell copy];
        [textCell calcSize];
        [textCell setNeedsDisplay: NO];
        CHECK([copyYes needsSizing], "mutating original needsSizing does not affect copy");
        CHECK([copyYes needsDisplay], "mutating original needsDisplay does not affect copy");
        [copyYes release];

        // NSPopUpButtonCell inherits needsSizing, needsDisplay, calcSize, setMenuItem:, setFont:, copyWithZone:.
        NSPopUpButtonCell *popUp = [[[NSPopUpButtonCell alloc] initTextCell: @"One"
                                                                  pullsDown: NO] autorelease];
        CHECK([popUp needsSizing], "NSPopUpButtonCell inherits initial needsSizing = YES");
        CHECK([popUp needsDisplay], "NSPopUpButtonCell inherits initial needsDisplay = YES");
        [popUp calcSize];
        CHECK(![popUp needsSizing], "NSPopUpButtonCell -calcSize clears needsSizing");
        [popUp setNeedsDisplay: NO];
        [popUp setFont: [NSFont systemFontOfSize: 14]];
        CHECK([popUp needsSizing] && [popUp needsDisplay],
              "NSPopUpButtonCell -setFont: sets needsSizing and needsDisplay");

        [popUp calcSize];
        [popUp setNeedsDisplay: NO];
        [popUp setMenuItem: item1];
        CHECK([popUp needsSizing] && [popUp needsDisplay],
              "NSPopUpButtonCell -setMenuItem: sets needsSizing and needsDisplay");

        [popUp calcSize];
        [popUp setNeedsDisplay: NO];
        NSPopUpButtonCell *popUpCopy = [popUp copy];
        CHECK(![popUpCopy needsSizing] && ![popUpCopy needsDisplay],
              "NSPopUpButtonCell copy preserves needsSizing and needsDisplay");
        [popUpCopy setNeedsSizing: YES];
        CHECK(![popUp needsSizing], "NSPopUpButtonCell copy does not alias original extras");
        [popUpCopy release];
    }

    if (failures != 0)
        return 1;
    printf("PASS: appkit-menuitemcell-sizing\n");
    return 0;
}
