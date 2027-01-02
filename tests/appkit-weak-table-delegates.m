/*
 * Copyright (C) 2027 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// The target, data source and delegate of a table view and of an outline view, and the target of a cell-based control,
// are zeroing weak references, as the public documentation declares them: once the object is deallocated they read nil
// and nothing is sent to it, also by a reload or by a click. A copy of a cell has a weak reference of its own.
//
// An owner whose last reference goes away inside a callback stays alive until the pool drains.
//
// No display needed. No ARC. Prints PASS/FAIL lines.
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
static int messagesToDead;
static int heard;
static BOOL releaseInCallback, heldInCallback;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// A deallocated owner takes this class, so a message sent to it is counted. Seeing the message relies on the allocator
// leaving the freed object's isa word alone; without that the message crashes, which fails the test as well.
@interface DeadOwner : NSObject
@end
@implementation DeadOwner
- (BOOL) respondsToSelector: (SEL) selector {
    messagesToDead++;
    return NO;
}
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table { messagesToDead++; return 0; }
- (NSInteger) outlineView: (NSOutlineView *) view numberOfChildrenOfItem: (id) item { messagesToDead++; return 0; }
- (void) tableViewSelectionDidChange: (NSNotification *) note { messagesToDead++; }
- (void) outlineViewSelectionDidChange: (NSNotification *) note { messagesToDead++; }
- (void) act: (id) sender { messagesToDead++; }
@end

// A controller: the data source, delegate and target of the views below
@interface Owner : NSObject
- (void) releaseIfAsked;
@end
@implementation Owner
// Gives up the only reference, as a controller that closes itself from a callback does
- (void) releaseIfAsked {
    if (!releaseInCallback)
        return;
    releaseInCallback = NO;
    [self release];
    heldInCallback = object_getClass(self) == [Owner class];
}
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    [self releaseIfAsked];
    return 2;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return @"row";
}
- (NSInteger) outlineView: (NSOutlineView *) view numberOfChildrenOfItem: (id) item {
    [self releaseIfAsked];
    return item == nil ? 2 : 0;
}
- (id) outlineView: (NSOutlineView *) view child: (NSInteger) index ofItem: (id) item {
    return index == 0 ? @"first" : @"second";
}
- (BOOL) outlineView: (NSOutlineView *) view isItemExpandable: (id) item { return NO; }
- (id) outlineView: (NSOutlineView *) view objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item {
    return item;
}
- (void) tableViewSelectionDidChange: (NSNotification *) note { heard++; }
- (void) outlineViewSelectionDidChange: (NSNotification *) note { heard++; }
- (void) act: (id) sender {}
- (void) dealloc {
    object_setClass(self, [DeadOwner class]);
    [super dealloc];
}
@end

// Makes itself the delegate and target of a table while it is deallocated: neither may abort nor be recorded
@interface SetsItselfInDealloc : NSObject {
  @public
    NSTableView *table;
}
@end
@implementation SetsItselfInDealloc
- (void) dealloc {
    [table setDelegate: (id) self];
    [table setTarget: self];
    [super dealloc];
}
@end

static void checkTable(Class cls, NSString *selectionNote) {
    printf("-- %s\n", class_getName(cls));
    NSTableView *table = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: @"c"];
    [table addTableColumn: column];
    [column release];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    Owner *first = [[Owner alloc] init], *owner = [[Owner alloc] init];

    // reading a weak reference autoreleases its object: nothing may outlive the pool
    @autoreleasepool {
        [table setDelegate: (id) first];
        [table setDelegate: (id) owner];
        [table setDataSource: (id) owner];
        [table setTarget: owner];
        [table setAction: @selector(act:)];
        [table reloadData];
        expect([table delegate] == (id) owner && [table dataSource] == (id) owner && [table target] == owner,
               "live objects are answered");
        expect([table numberOfRows] == 2, "rows come from the data source");
        heard = 0;
        [center postNotificationName: selectionNote object: table];
        expect(heard == 1, "only the delegate that replaced the first hears notifications");
    }
    [first release];
    [owner release];

    int before = messagesToDead;
    @autoreleasepool {
        expect([table delegate] == nil, "delegate reads nil");
        expect([table dataSource] == nil, "data source reads nil");
        expect([table target] == nil, "target reads nil");
        [table reloadData];
        expect([table numberOfRows] == 0, "no rows after the data source died");
        [table sendAction: [table action] to: [table target]];
        [center postNotificationName: selectionNote object: table];
    }
    expect(messagesToDead == before, "nothing was sent to the dead owner");

    SetsItselfInDealloc *late = [[SetsItselfInDealloc alloc] init];
    late->table = table;
    [late release];
    @autoreleasepool {
        expect([table delegate] == nil && [table target] == nil, "a deallocating object is not recorded");
    }
    owner = [[Owner alloc] init];
    @autoreleasepool {
        [table setDataSource: (id) owner];
        releaseInCallback = YES;
        heldInCallback = NO;
        [table reloadData];
        [table numberOfRows];
        expect(heldInCallback, "an owner released in its callback is held");
    }
    @autoreleasepool {
        expect([table dataSource] == nil, "and reads nil after the pool");
    }
    [table release];

    // the view dies first: its weak slots must go with it
    owner = [[Owner alloc] init];
    table = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    @autoreleasepool {
        [table setDelegate: (id) owner];
        [table setDataSource: (id) owner];
        [table setTarget: owner];
    }
    [table release];
    [owner release];
}

static void checkControlsAndCells(void) {
    printf("-- cells\n");
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 30)];
    Owner *owner = [[Owner alloc] init];
    NSButtonCell *copy, *shortLived;

    @autoreleasepool {
        [button setTarget: owner];
        [button setAction: @selector(act:)];
        copy = [[button cell] copy];
        shortLived = [[button cell] copy];
        expect([button target] == owner && [copy target] == owner, "cell and copy answer the target");
    }
    [shortLived release];
    [owner release];

    int before = messagesToDead;
    @autoreleasepool {
        expect([button target] == nil, "control target reads nil");
        expect([copy target] == nil, "copied cell's target reads nil");
        [button performClick: nil];
    }
    expect(messagesToDead == before, "a click sends nothing to the dead target");
    [copy release];
    [button release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkTable([NSTableView class], NSTableViewSelectionDidChangeNotification);
        checkTable([NSOutlineView class], NSOutlineViewSelectionDidChangeNotification);
        checkControlsAndCells();
    }
    printf("%s weak-table-delegates\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
