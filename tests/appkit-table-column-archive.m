// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A table column keeps its identifier, title, widths, flags and cells through a keyed archive round trip.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static id roundTrip(id object)
{
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

// Writes a few of the keys a nib has for a column, under the class name of a table column
@interface ArchivedColumn : NSObject <NSCoding>
@end

@implementation ArchivedColumn

- (id) initWithCoder: (NSCoder *) coder
{
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder
{
    [coder encodeFloat: 50 forKey: @"NSWidth"];
    [coder encodeBool: YES forKey: @"NSHidden"];
    [coder encodeObject: @"tip" forKey: @"NSHeaderToolTip"];
    [coder encodeObject: [NSSortDescriptor sortDescriptorWithKey: @"size" ascending: YES]
                 forKey: @"NSSortDescriptorPrototype"];
}

@end

static NSTableColumn *decodedColumn(void)
{
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSTableColumn" forClass: [ArchivedColumn class]];
    [archiver encodeObject: [[[ArchivedColumn alloc] init] autorelease] forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    return [unarchiver decodeObjectForKey: @"root"];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease];
    [column setTitle: @"Name"];
    [column setMinWidth: 20];
    [column setMaxWidth: 300];
    [column setWidth: 140];
    [column setEditable: NO];
    [column setResizable: NO];
    [column setDataCell: [[[NSButtonCell alloc] initTextCell: @"go"] autorelease]];

    [column setHidden: YES];
    [column setHeaderToolTip: @"the name"];
    [column setResizingMask: NSTableColumnAutoresizingMask];
    NSSortDescriptor *order = [NSSortDescriptor sortDescriptorWithKey: @"name" ascending: NO];
    [column setSortDescriptorPrototype: order];

    NSTableColumn *copy = roundTrip(column);
    expect([copy isHidden] && [[copy headerToolTip] isEqual: @"the name"], "hidden and the tool tip are kept");
    expect([copy resizingMask] == NSTableColumnAutoresizingMask, "the resizing mask is kept");
    // NSSortDescriptor has no -isEqual: of its own here
    expect([[[copy sortDescriptorPrototype] key] isEqual: @"name"] && ![[copy sortDescriptorPrototype] ascending] &&
           [copy sortDescriptorPrototype] != nil, "the sort descriptor prototype is kept");
    expect([[copy identifier] isEqual: @"name"] && [[copy title] isEqual: @"Name"], "the identifier and title are kept");
    expect([copy width] == 140 && [copy minWidth] == 20 && [copy maxWidth] == 300, "the widths are kept");
    expect(copy != nil && ![copy isEditable] && ![copy isResizable], "the flags are kept");
    expect([[copy headerCell] isKindOfClass: [NSTableHeaderCell class]] &&
           [[copy dataCell] isKindOfClass: [NSButtonCell class]], "the cells are kept");

    NSTableColumn *fresh = roundTrip([[[NSTableColumn alloc] initWithIdentifier: @"size"] autorelease]);
    expect([fresh isEditable] && [fresh isResizable] && [fresh width] == 100 && ![fresh isHidden] &&
           [fresh headerToolTip] == nil && [fresh sortDescriptorPrototype] == nil, "a new column keeps its defaults");

    NSTableColumn *read = decodedColumn();
    expect([read width] == 50 && [read isHidden] && [[read headerToolTip] isEqual: @"tip"] &&
           [[[read sortDescriptorPrototype] key] isEqual: @"size"] && [[read sortDescriptorPrototype] ascending],
           "a nib's hidden, tool tip and sort descriptor keys are read");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
