// Copyright (C) 2026 Darling developers
//
// NSSearchFieldCell and NSSearchField: recentSearches is an array of strings, empty when there are none.
// Swift declares the property as a non-optional array of strings and reads it without a nil check, so a
// field or cell that was never given searches must answer an empty array, not nil.
// - a new cell, a new field and a copy of a new cell answer a non-nil empty array;
// - searches that are set come back unchanged, on the cell and through the field;
// - setting nil gives an empty array too.
// A copy of a cell that holds searches has none (observed on macOS 26.7.3 and 10.14.4).
// Observed on macOS 26.1 (probe p33-search-recents.m): new cell, copy of a new cell, new field, field after an empty array,
// field after nil and cell after nil all answer a non-nil empty array; two searches come back as two.
// Build: clang -framework AppKit appkit-search-field-recent-searches.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSSearchFieldCell *cell = [[[NSSearchFieldCell alloc] initTextCell: @""] autorelease];
        CHECK([cell recentSearches] != nil);
        CHECK([[cell recentSearches] isKindOfClass: [NSArray class]]);
        CHECK([[cell recentSearches] count] == 0);

        NSSearchField *field = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)] autorelease];
        CHECK([field recentSearches] != nil);
        CHECK([[field recentSearches] count] == 0);

        NSSearchFieldCell *copy = [[cell copy] autorelease];
        CHECK([copy recentSearches] != nil);
        CHECK([[copy recentSearches] count] == 0);

        NSArray *searches = @[@"first", @"second"];
        [cell setRecentSearches: searches];
        CHECK([[cell recentSearches] isEqualToArray: searches]);
        [field setRecentSearches: searches];
        CHECK([[field recentSearches] isEqualToArray: searches]);
        // a copy does not carry the searches (macOS 26.7.3 and 10.14.4: an empty array; the original keeps them)
        copy = [[cell copy] autorelease];
        CHECK([copy recentSearches] != nil);
        CHECK([[copy recentSearches] count] == 0);
        CHECK([[cell recentSearches] isEqualToArray: searches]);

        [field setRecentSearches: @[]];
        CHECK([field recentSearches] != nil);
        CHECK([[field recentSearches] count] == 0);

        [field setRecentSearches: searches];
        [field setRecentSearches: nil];
        CHECK([field recentSearches] != nil);
        CHECK([[field recentSearches] count] == 0);
        [cell setRecentSearches: nil];
        CHECK([cell recentSearches] != nil);
        CHECK([[cell recentSearches] count] == 0);
    }
    printf(failures ? "FAILED %d\n" : "PASS\n", failures);
    return failures != 0;
}
