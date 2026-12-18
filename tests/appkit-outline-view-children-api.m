// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// -[NSOutlineView numberOfChildrenOfItem:] and -child:ofItem:  answer the child count and the children of an item
// from the data source, nil being the root; an outline view that is sent them before it has rows raised an unrecognized selector
// in a Notes launch run (handover cl-notes-20261210.md nm-41). With no data source it has no items: 0 children and nil. The test checks
// the root and one nested level of a data source, that repeated calls do not depend on earlier ones, and the no data source case.
// Build: clang -framework AppKit appkit-outline-view-children-api.m (non-ARC: it releases explicitly; -fobjc-arc also works)
// Not covered: a tree controller bound as the content, child indexes out of range.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Source : NSObject <NSOutlineViewDataSource>
@end
@implementation Source
- (NSInteger) outlineView: (NSOutlineView *) view numberOfChildrenOfItem: (id) item {
    if (item == nil) return 2;
    return [item isEqual:@"folder"] ? 3 : 0;
}
- (id) outlineView: (NSOutlineView *) view child: (NSInteger) index ofItem: (id) item {
    if (item == nil) return index == 0 ? @"folder" : @"note";
    return [NSString stringWithFormat:@"child%ld", (long)index];
}
- (BOOL) outlineView: (NSOutlineView *) view isItemExpandable: (id) item {
    return [item isEqual:@"folder"];
}
@end

int main(void) {
    @autoreleasepool {
        NSOutlineView *outline = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK([outline numberOfChildrenOfItem:nil] == 0);
        CHECK([outline child:0 ofItem:nil] == nil);

        Source *source = [[Source alloc] init];
        [outline setDataSource:source];
        CHECK([outline numberOfChildrenOfItem:nil] == 2);
        CHECK([[outline child:0 ofItem:nil] isEqual:@"folder"]);
        CHECK([[outline child:1 ofItem:nil] isEqual:@"note"]);
        CHECK([outline numberOfChildrenOfItem:@"folder"] == 3);
        CHECK([[outline child:2 ofItem:@"folder"] isEqual:@"child2"]);
        CHECK([outline numberOfChildrenOfItem:@"note"] == 0);
        CHECK([outline numberOfChildrenOfItem:nil] == 2);
        [outline setDataSource:nil];
        CHECK([outline numberOfChildrenOfItem:nil] == 0);
        [outline release];
        [source release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
