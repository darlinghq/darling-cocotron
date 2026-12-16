// Copyright (C) 2026 Darling Developers
//
// SwiftUI's outline list view (an NSOutlineView subclass) sends the private -_totalHeightOfTableView and
// -_styleData, seen as unrecognized selectors in a run of Xcode on Darling. The names are from runtime
// observation; the height is the sum of the row heights and the intercell spacing, and -_styleData returns
// an NSTableViewStyleData record.
// Needs no window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Source : NSObject <NSTableViewDataSource> @end
@implementation Source
- (NSInteger) numberOfRowsInTableView: (NSTableView *) t { return 5; }
- (id) tableView: (NSTableView *) t objectValueForTableColumn: (NSTableColumn *) c row: (NSInteger) r { return @"x"; }
@end

int main(void) {
    @autoreleasepool {
        Source *source = [[Source alloc] init];
        NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [table addTableColumn: [[NSTableColumn alloc] initWithIdentifier: @"c"]];
        [table setRowHeight: 20];
        [table setIntercellSpacing: NSMakeSize(3, 2)];
        [table setDataSource: source];
        [table reloadData];

        NSOutlineView *outline = [[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        SEL total = sel_registerName("_totalHeightOfTableView");
        SEL style = sel_registerName("_styleData");

        if (![table respondsToSelector: total] || ![outline respondsToSelector: total] ||
            ![table respondsToSelector: style] || ![outline respondsToSelector: style]) {
            fprintf(stderr, "FAIL: unrecognized selector _totalHeightOfTableView or _styleData\n"); failures++;
        } else {
            CHECK(((CGFloat (*)(id, SEL)) objc_msgSend)(table, total) == 5 * (20 + 2));
            CHECK(((CGFloat (*)(id, SEL)) objc_msgSend)(outline, total) == 0);   // no rows
            id sd = ((id (*)(id, SEL)) objc_msgSend)(table, style);
            CHECK(sd != nil && [sd isKindOfClass: NSClassFromString(@"NSTableViewStyleData")]);
        }
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
