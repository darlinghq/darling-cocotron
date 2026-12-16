/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test for -[NSControl isEnabled] and -[NSControl setEnabled:] on
 * cell-less controls (such as NSControl, NSTableView, and NSOutlineView).
 * A control without a cell defaults to enabled, tracks enabled state on the
 * control itself, and preserves it across keyed archiving.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface CelllessControl : NSControl
@end

@implementation CelllessControl
+ (Class) cellClass
{
    return Nil;
}
@end

static void checkCelllessControl(NSControl *ctrl, const char *name)
{
    char msg[160];

    snprintf(msg, sizeof msg, "%s starts with cell == nil", name);
    expect([ctrl cell] == nil, msg);

    snprintf(msg, sizeof msg, "%s starts enabled", name);
    expect([ctrl isEnabled] == YES, msg);

    [ctrl setEnabled:NO];
    snprintf(msg, sizeof msg, "%s setEnabled:NO disables it", name);
    expect([ctrl isEnabled] == NO, msg);

    [ctrl setEnabled:YES];
    snprintf(msg, sizeof msg, "%s setEnabled:YES re-enables it", name);
    expect([ctrl isEnabled] == YES, msg);
}

static void checkKeyedArchiveRoundTrip(NSControl *ctrl, BOOL enabled, const char *name)
{
    char msg[160];
    [ctrl setEnabled:enabled];

    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:ctrl];
    snprintf(msg, sizeof msg, "%s keyed archive (enabled=%d) non-empty", name, enabled ? 1 : 0);
    expect(data != nil && [data length] > 0, msg);

    NSControl *decoded = [NSKeyedUnarchiver unarchiveObjectWithData:data];
    snprintf(msg, sizeof msg, "%s unarchived non-nil", name);
    expect(decoded != nil && [decoded isKindOfClass:[ctrl class]], msg);

    snprintf(msg, sizeof msg, "%s preserves isEnabled=%d across keyed archive", name, enabled ? 1 : 0);
    expect([decoded isEnabled] == enabled, msg);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 120, 40);

        /* Test 1 & 2: cell-less NSControl subclasses default to enabled and toggle cleanly */
        checkCelllessControl([[[NSControl alloc] initWithFrame:frame] autorelease], "NSControl");
        checkCelllessControl([[[CelllessControl alloc] initWithFrame:frame] autorelease], "CelllessControl");
        checkCelllessControl([[[NSTableView alloc] initWithFrame:frame] autorelease], "NSTableView");
        checkCelllessControl([[[NSOutlineView alloc] initWithFrame:frame] autorelease], "NSOutlineView");

        /* Test 3: keyed archiving preserves disabled/enabled state, and omitted NSEnabled defaults to YES */
        checkKeyedArchiveRoundTrip([[[NSControl alloc] initWithFrame:frame] autorelease], NO, "NSControl");
        checkKeyedArchiveRoundTrip([[[NSControl alloc] initWithFrame:frame] autorelease], YES, "NSControl");
        checkKeyedArchiveRoundTrip([[[CelllessControl alloc] initWithFrame:frame] autorelease], NO, "CelllessControl");
        checkKeyedArchiveRoundTrip([[[CelllessControl alloc] initWithFrame:frame] autorelease], YES, "CelllessControl");

        NSView *plainView = [[[NSView alloc] initWithFrame:frame] autorelease];
        NSData *noEnabledKeyData = [NSKeyedArchiver archivedDataWithRootObject:plainView];
        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData:noEnabledKeyData] autorelease];
        [unarchiver setClass:[NSControl class] forClassName:@"NSView"];
        NSControl *minimalDecoded = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarchiver finishDecoding];
        expect(minimalDecoded != nil && [minimalDecoded isKindOfClass:[NSControl class]] && [minimalDecoded isEnabled] == YES,
               "NSControl unarchived from keyed archive omitting NSEnabled defaults to enabled");

        NSMutableData *disabledTableData = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData:disabledTableData] autorelease];
        [archiver encodeRect:frame forKey:@"NSFrame"];
        [archiver encodeBool:NO forKey:@"NSEnabled"];
        [archiver finishEncoding];
        NSKeyedUnarchiver *tableUnarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData:disabledTableData] autorelease];
        NSTableView *decodedDisabledTable = [[[NSTableView alloc] initWithCoder:tableUnarchiver] autorelease];
        [tableUnarchiver finishDecoding];
        expect([decodedDisabledTable isEnabled] == NO,
               "NSTableView decoded from keyed archive with NSEnabled=NO is disabled");

        /* Test 4: cell-backed controls defer to cell and track control state when cell becomes nil */
        NSButton *btn = [[[NSButton alloc] initWithFrame:frame] autorelease];
        NSTextField *tf = [[[NSTextField alloc] initWithFrame:frame] autorelease];
        expect([btn isEnabled] == YES && [tf isEnabled] == YES,
               "NSButton and NSTextField start enabled");

        [btn setEnabled:NO];
        expect([btn isEnabled] == NO && [[btn cell] isEnabled] == NO,
               "NSButton setEnabled:NO disables both control and cell");

        [[btn cell] setEnabled:YES];
        expect([btn isEnabled] == YES,
               "NSButton isEnabled follows [[btn cell] setEnabled:YES]");

        [btn setEnabled:NO];
        [btn setCell:nil];
        expect([btn isEnabled] == NO,
               "NSButton setEnabled:NO then setCell:nil reports isEnabled == NO");

        [btn setEnabled:YES];
        expect([btn isEnabled] == YES,
               "NSButton setEnabled:YES while cell == nil reports isEnabled == YES");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
