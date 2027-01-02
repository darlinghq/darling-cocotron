// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A table view decoded from a nib's keys allows type select unless they say NO: without NSAllowsTypeSelect it has the
// documented default, YES.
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

// Writes a few of the keys a nib has for a table, under the class name of a table view
// -1 leaves the type select key out
static int typeSelect;

@interface ArchivedTable : NSObject <NSCoding>
@end

@implementation ArchivedTable

- (id) initWithCoder: (NSCoder *) coder
{
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder
{
    [coder encodeInt: 0 forKey: @"NSTvFlags"];
    [coder encodeFloat: 17 forKey: @"NSRowHeight"];
    if (typeSelect >= 0)
        [coder encodeBool: typeSelect forKey: @"NSAllowsTypeSelect"];
}

@end

static NSTableView *decodedTable(int says)
{
    typeSelect = says;
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSTableView" forClass: [ArchivedTable class]];
    [archiver encodeObject: [[[ArchivedTable alloc] init] autorelease] forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    return [unarchiver decodeObjectForKey: @"root"];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSTableView *table = decodedTable(-1);
    expect([table isKindOfClass: [NSTableView class]] && [table rowHeight] == 17, "the table is decoded");
    expect([table allowsTypeSelect], "type select is allowed without the key");
    expect([decodedTable(1) allowsTypeSelect], "a YES is read");
    NSTableView *off = decodedTable(0);
    expect([off rowHeight] == 17 && ![off allowsTypeSelect], "a NO stays NO");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
