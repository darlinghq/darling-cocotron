// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A table view with type select uses the keys that find a row. A key that finds none goes on up the responder chain
// (black-box observation on macOS 26.7.3).
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static NSMutableString *passed;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Root : NSView
@end

@implementation Root

- (void) keyDown: (NSEvent *) event
{
    [passed appendString: [event characters]];
}

@end

@interface Source : NSObject <NSTableViewDataSource>
@end

@implementation Source

- (NSInteger) numberOfRowsInTableView: (NSTableView *) table
{
    return 3;
}

- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
    return [[NSArray arrayWithObjects: @"apple", @"banana", @"cherry", nil] objectAtIndex: row];
}

@end

static void type(NSWindow *window, NSString *character)
{
    [window sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                                       timestamp: [[NSProcessInfo processInfo] systemUptime]
                                    windowNumber: [window windowNumber] context: nil characters: character
                     charactersIgnoringModifiers: character isARepeat: NO keyCode: 0]];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    passed = [NSMutableString string];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    Root *root = [[[Root alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [window setContentView: root];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: [root bounds]] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease];
    [column setWidth: 200];
    [table addTableColumn: column];
    [table setDataSource: [[Source alloc] init]];
    [root addSubview: table];
    [window makeFirstResponder: table];

    type(window, @"b");
    expect([table selectedRow] == 1 && [passed isEqual: @""], "a key that finds a row is used");
    type(window, @"z");
    expect([table selectedRow] == 1 && [passed isEqual: @"z"], "a key that finds none goes on, also mid-search");
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 2.5]];
    type(window, @"q");
    type(window, @" ");
    expect([table selectedRow] == 1 && [passed isEqual: @"zq "], "letters and space that find none go on");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
