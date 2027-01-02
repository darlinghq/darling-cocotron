// CFLAGS: -framework AppKit -fobjc-arc
// Copyright (C) 2027 Lubos Dolezel
//
// A table column made with -init is the same as one made with an empty identifier: width 100, limits 10 and FLT_MAX,
// resizable, editable, with a header and a data cell, and -init goes through -initWithIdentifier:, so a subclass's
// override runs. Observed with a separate probe of the public API on macOS 26 (x86_64). Needs a window server (a private Xvfb
// is enough): NSApplication asks for the display.
#import <AppKit/AppKit.h>
#include <float.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    failures += !ok;
}

static int calls;

@interface Column : NSTableColumn
@end
@implementation Column
- (instancetype)initWithIdentifier:(NSString *)identifier
{
    calls++;
    return [super initWithIdentifier: identifier];
}
@end

static void checkFullColumn(NSTableColumn *column, NSString *kind)
{
    expect([column.identifier isEqual: @""], [NSString stringWithFormat: @"%@: the identifier is empty, not nil", kind]);
    expect(column.width == 100 && column.minWidth == 10 && column.maxWidth == FLT_MAX,
           [NSString stringWithFormat: @"%@: width %g, limits %g and %g", kind, column.width, column.minWidth, column.maxWidth]);
    expect(column.resizingMask == (NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask),
           [NSString stringWithFormat: @"%@: resizes with the table and by the user", kind]);
    expect(column.isEditable && [column.dataCell isEditable], [NSString stringWithFormat: @"%@: editable", kind]);
    expect(column.headerCell != nil && column.dataCell != nil, [NSString stringWithFormat: @"%@: has both cells", kind]);
    column.width = 290;
    expect(column.width == 290, [NSString stringWithFormat: @"%@: setWidth: 290 holds (%g)", kind, column.width]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkFullColumn([[NSTableColumn alloc] init], @"init");
        checkFullColumn([[Column alloc] init], @"subclass init");
        expect(calls == 1, [NSString stringWithFormat: @"-init calls an overridden -initWithIdentifier: once (%d)", calls]);
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
