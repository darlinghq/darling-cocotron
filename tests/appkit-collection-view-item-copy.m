// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A copy of a collection view item leaves the prototype's delegates and next responder as they were, points the copy's
// at itself, and is refused for a view that can't be archived.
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

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSCollectionViewItem *prototype = [[[NSCollectionViewItem alloc] init] autorelease];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    [field setDelegate: (id) prototype];
    [root addSubview: field];
    [prototype setView: root];
    NSResponder *next = [root nextResponder];

    NSCollectionViewItem *copy = [prototype copy];
    NSTextField *copied = copy != nil ? [[[copy view] subviews] objectAtIndex: 0] : nil;
    expect(copied != nil && copied != field, "the item is copied with its view");
    expect([field delegate] == (id) prototype && [root nextResponder] == next && next == prototype,
           "the prototype keeps its delegate and next responder");
    expect([copied delegate] == (id) copy && [[copy view] nextResponder] == copy, "the copy's point at the copy");
    [copy release];

    NSTextView *text = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 20, 100, 40)] autorelease];
    [root addSubview: text];
    expect([prototype copy] == nil, "a view with a text view in it is not copied");
    [text removeFromSuperview];
    [root addSubview: [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 20, 100, 40)] autorelease]];
    expect([prototype copy] == nil, "nor one with a table view");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
