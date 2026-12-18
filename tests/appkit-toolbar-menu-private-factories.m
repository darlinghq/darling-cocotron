// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// A Notes selector survey (handover cl-notes-20261210.md nm-44) lists three selectors AppKit did not answer: -[NSSearchToolbarItem
// setSearchField:] (the property was read-only), +[NSSeparatorToolbarItem separatorToolbarItemWithIdentifier:trackingSplitView:dividerIndex:]
// and +[NSMenu standardImportFromDeviceMenuWithOptions:]. The last two are private, so their answers are GUESS: the separator
// factory answers the public tracking separator item, the menu is empty. The test checks that the new search field becomes the item's
// view and is returned, that the factory returns a tracking separator with the identifier and split view, and that the menu is a
// non-nil NSMenu with no items.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-menu-private-factories.m
// Not covered: the class of the separator item (a guess), the options argument, layout.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSSearchToolbarItem (SetterUnderTest)
- (void) setSearchField: (NSSearchField *) field;
@end

@interface NSToolbarItem (SeparatorFactoryUnderTest)
+ (NSToolbarItem *) separatorToolbarItemWithIdentifier: (NSToolbarItemIdentifier) identifier
                                     trackingSplitView: (NSSplitView *) splitView
                                          dividerIndex: (NSInteger) dividerIndex;
@end

@interface NSMenu (ImportUnderTest)
+ (NSMenu *) standardImportFromDeviceMenuWithOptions: (NSUInteger) options;
@end

int main(void) {
    @autoreleasepool {
        NSSearchToolbarItem *searchItem = [[NSSearchToolbarItem alloc] initWithItemIdentifier:@"test.search"];
        NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        [searchItem setSearchField:field];
        CHECK([searchItem searchField] == field);
        CHECK([searchItem view] == field);

        NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        NSToolbarItem *separator = [NSClassFromString(@"NSSeparatorToolbarItem")
                separatorToolbarItemWithIdentifier:@"test.separator" trackingSplitView:split dividerIndex:0];
        CHECK(separator != nil);
        CHECK([[separator itemIdentifier] isEqualToString:@"test.separator"]);
        CHECK([separator isKindOfClass:[NSTrackingSeparatorToolbarItem class]]);
        CHECK([(NSTrackingSeparatorToolbarItem *)separator splitView] == split);

        NSMenu *menu = [NSMenu standardImportFromDeviceMenuWithOptions:0];
        CHECK(menu != nil);
        CHECK([menu numberOfItems] == 0);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
