// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// The alternate title of a button cell and of a button is the empty string when there is none, never nil. The answers
// were observed with these calls on macOS 10.14.4 and 26.7.3. No window is made.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL empty(NSString *title) {
    return title != nil && title.length == 0;
}

int main(void) {
    @autoreleasepool {
        CHECK(empty([[[[NSButtonCell alloc] init] autorelease] alternateTitle]));
        CHECK(empty([[[[NSButtonCell alloc] initImageCell: nil] autorelease] alternateTitle]));

        NSButtonCell *cell = [[[NSButtonCell alloc] initTextCell: @"title"] autorelease];
        CHECK(empty([cell alternateTitle]));
        [cell setAlternateTitle: nil];
        CHECK(empty([cell alternateTitle]));
        CHECK([cell attributedAlternateTitle] != nil);
        [cell setAttributedAlternateTitle: nil];
        CHECK(empty([cell alternateTitle]));
        CHECK(empty([[[cell copy] autorelease] alternateTitle]));
        CHECK(empty([[NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: cell]] alternateTitle]));

        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        CHECK(empty([button alternateTitle]));
        [button setAlternateTitle: nil];
        CHECK(empty([button alternateTitle]));
        [button setAlternateTitle: @"other"];
        CHECK([[button alternateTitle] isEqualToString: @"other"]);
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
