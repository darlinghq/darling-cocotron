// Copyright (C) 2026 Lubos Dolezel
//
// NSTableView type select: typing selects a row whose text begins with the typed string.
// The delegate can veto an event (tableView:shouldTypeSelectForEvent:withCurrentSearchString:),
// supply the row text (tableView:typeSelectStringForTableColumn:row:) or do the search itself
// (tableView:nextTypeSelectMatchFromRow:toRow:forString:, the range including the start row
// and excluding the end row). Modifier shortcuts and allowsTypeSelect NO do not type select.
// The original table cases were observed on macOS 26 and Mojave.
#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSArray *names;
    NSMutableArray *log;
    BOOL hideString, hideShould, hideNext;
    BOOL vetoEvents, reloadOnSelectionChange;
    NSUInteger selectionReloads;
    NSInteger nextRow;
}
@end

@implementation Source
- (BOOL)respondsToSelector:(SEL)selector
{
    if (hideString && selector == @selector(tableView:typeSelectStringForTableColumn:row:))
        return NO;
    if (hideShould && selector == @selector(tableView:shouldTypeSelectForEvent:withCurrentSearchString:))
        return NO;
    if (hideNext && selector == @selector(tableView:nextTypeSelectMatchFromRow:toRow:forString:))
        return NO;
    return [super respondsToSelector:selector];
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return [names count]; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return [names objectAtIndex:row];
}
- (NSString *)tableView:(NSTableView *)t typeSelectStringForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return [@"z" stringByAppendingString:[names objectAtIndex:row]];
}
- (BOOL)tableView:(NSTableView *)t shouldTypeSelectForEvent:(NSEvent *)event withCurrentSearchString:(NSString *)s
{
    [log addObject:[NSString stringWithFormat:@"should %@ %@", [event characters], s ? s : @"(nil)"]];
    return !vetoEvents;
}
- (NSInteger)tableView:(NSTableView *)t nextTypeSelectMatchFromRow:(NSInteger)start toRow:(NSInteger)end forString:(NSString *)s
{
    [log addObject:[NSString stringWithFormat:@"next %ld %ld %@", (long)start, (long)end, s]];
    return nextRow;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    if (reloadOnSelectionChange) {
        ++selectionReloads;
        [[notification object] reloadData];
    }
}
@end

@interface OutlineSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
    BOOL vetoEvents, customMatch, legacyText;
    NSString *lastSearch;
    id startItem, endItem, matchItem;
}
@end

@implementation OutlineSource
- (void)dealloc
{
    [lastSearch release];
    [super dealloc];
}
- (BOOL)respondsToSelector:(SEL)selector
{
    if (selector == @selector(outlineView:nextTypeSelectMatchFromItem:toItem:forString:))
        return customMatch;
    if (selector == @selector(outlineView:typeSelectStringForTableColumn:item:))
        return !legacyText;
    return [super respondsToSelector:selector];
}
- (NSInteger)outlineView:(NSOutlineView *)outline numberOfChildrenOfItem:(id)item
{
    return item == nil ? 3 : [item isEqual:@"Branch"] ? 1 : 0;
}
- (id)outlineView:(NSOutlineView *)outline child:(NSInteger)index ofItem:(id)item
{
    return item != nil ? @"Leaf" : [[NSArray arrayWithObjects:@"Alpha", @"Branch", @"Gamma", nil] objectAtIndex:index];
}
- (BOOL)outlineView:(NSOutlineView *)outline isItemExpandable:(id)item
{
    return [item isEqual:@"Branch"];
}
- (id)outlineView:(NSOutlineView *)outline objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
    return item;
}
- (NSString *)outlineView:(NSOutlineView *)outline typeSelectStringForTableColumn:(NSTableColumn *)column item:(id)item
{
    return [@"x" stringByAppendingString:item];
}
- (NSString *)tableView:(NSTableView *)table typeSelectStringForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    return [@"p" stringByAppendingString:[(NSOutlineView *) table itemAtRow:row]];
}
- (BOOL)outlineView:(NSOutlineView *)outline shouldTypeSelectForEvent:(NSEvent *)event withCurrentSearchString:(NSString *)search
{
    [lastSearch release];
    lastSearch = [search copy];
    return !vetoEvents;
}
- (id)outlineView:(NSOutlineView *)outline nextTypeSelectMatchFromItem:(id)start toItem:(id)end forString:(NSString *)search
{
    startItem = start;
    endItem = end;
    return matchItem;
}
@end

static NSWindow *window;
static NSTableView *table;

static void drain(void)
{
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask:NSAnyEventMask untilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]
                                         inMode:NSDefaultRunLoopMode dequeue:YES]) != nil)
        [NSApp sendEvent:event];
}

static void keyWithTimestamp(NSString *characters, unsigned short code, NSUInteger flags, NSTimeInterval timestamp)
{
    [window sendEvent:[NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:flags
                                     timestamp:timestamp
                                   windowNumber:[window windowNumber] context:nil characters:characters charactersIgnoringModifiers:characters
                                      isARepeat:NO keyCode:code]];
    drain();
}

static void key(NSString *characters, unsigned short code, NSUInteger flags)
{
    keyWithTimestamp(characters, code, flags, [[NSProcessInfo processInfo] systemUptime]);
}

static Source *setup(BOOL hideString, BOOL hideShould, BOOL hideNext)
{
    [window close];
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 250) styleMask:NSBorderlessWindowMask
                                           backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 250)] autorelease];
    table = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 250)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    [column setWidth:250];
    [table addTableColumn:column];
    Source *source = [[[Source alloc] init] autorelease];
    source->names = [[NSArray arrayWithObjects:@"Alpha", @"Bravo", @"Charlie", @"Delta", @"Echo", @"Foxtrot", @"Golf", @"Hotel", @"India", @"Juliet", nil] retain];
    source->log = [[NSMutableArray array] retain];
    source->hideString = hideString;
    source->hideShould = hideShould;
    source->hideNext = hideNext;
    source->nextRow = -1;
    [table setDataSource:source];
    [table setDelegate:source];
    [scroll setDocumentView:table];
    [window setContentView:scroll];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:table];
    [table reloadData];
    [table deselectAll:nil];
    drain();
    [source->log removeAllObjects];
    return source;
}

static void checkOutline(void)
{
    [window close];
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 250) styleMask:NSBorderlessWindowMask
                                           backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 250)] autorelease];
    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 300, 250)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    [outline addTableColumn:column];
    [outline setOutlineTableColumn:column];
    OutlineSource *source = [[[OutlineSource alloc] init] autorelease];
    [outline setDataSource:source];
    [outline setDelegate:source];
    [scroll setDocumentView:outline];
    [window setContentView:scroll];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:outline];
    [outline expandItem:@"Branch"];
    [outline deselectAll:nil];

    source->vetoEvents = YES;
    key(@"x", 7, 0);
    expect([outline selectedRow] == -1, @"the outline delegate can veto type select");
    source->vetoEvents = NO;
    key(@"x", 7, 0);
    expect([[outline itemAtRow:[outline selectedRow]] isEqual:@"Alpha"], @"the outline delegate supplies item text");
    key(@"l", 37, 0);
    expect([source->lastSearch isEqual:@"x"], @"the outline delegate sees the prefix before the next character");
    expect([[outline itemAtRow:[outline selectedRow]] isEqual:@"Leaf"], @"an expanded child can match");

    [outline reloadData];
    [outline expandItem:@"Branch"];
    [outline selectRowIndexes:[NSIndexSet indexSetWithIndex:[outline rowForItem:@"Branch"]] byExtendingSelection:NO];
    source->customMatch = YES;
    source->matchItem = @"Gamma";
    // A reload keeps the prefix, and this case checks the range of a new search.
    [outline setAllowsTypeSelect:NO];
    [outline setAllowsTypeSelect:YES];
    key(@"q", 12, 0);
    expect([source->startItem isEqual:@"Leaf"] && [source->endItem isEqual:@"Branch"],
           @"the outline search range contains items");
    expect([[outline itemAtRow:[outline selectedRow]] isEqual:@"Gamma"], @"the returned item becomes the selected row");
    source->matchItem = nil;
    key(@"z", 6, 0);
    expect([[outline itemAtRow:[outline selectedRow]] isEqual:@"Gamma"], @"nil means no matching item");
    [outline setAllowsTypeSelect:NO];
    source->matchItem = @"Alpha";
    key(@"a", 0, 0);
    expect([[outline itemAtRow:[outline selectedRow]] isEqual:@"Gamma"], @"an outline inherits allowsTypeSelect");
#ifdef DARLING
    // Existing row-based delegates still supply strings to an outline view.
    [outline setAllowsTypeSelect:YES];
    source->legacyText = YES;
    source->customMatch = NO;
    key(@"p", 35, 0);
    expect([[outline itemAtRow:[outline selectedRow]] isEqual:@"Alpha"], @"an outline preserves the old row callback");
#endif
}

int main(void)
{
    @autoreleasepool
    {
        [NSApplication sharedApplication];

        // The text of the cells decides without any delegate help
        Source *source = setup(YES, YES, YES);
        expect([table allowsTypeSelect], @"type select is on by default");
        key(@"d", 2, 0);
        expect([table selectedRow] == 3, @"typing d selects Delta");
        key(@"e", 14, 0);
        expect([table selectedRow] == 3, @"the typed string continues: de still matches Delta");
        key(@"c", 8, 0);
        expect([table selectedRow] == 3, @"a string that matches nothing keeps the selection");

        // Case is ignored; the search starts after the selected row and wraps
        setup(YES, YES, YES);
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:6] byExtendingSelection:NO];
        key(@"C", 8, NSShiftKeyMask);
        expect([table selectedRow] == 2, @"c after row 6 wraps around to Charlie");

        // Shortcuts and the property switch it off
        setup(YES, YES, YES);
        key(@"c", 8, NSCommandKeyMask);
        expect([table selectedRow] == -1, @"command+c does not type select");
        [table setAllowsTypeSelect:NO];
        key(@"c", 8, 0);
        expect([table selectedRow] == -1, @"allowsTypeSelect NO does not type select");

        // The delegate supplies the text
        source = setup(NO, YES, YES);
        key(@"z", 6, 0);
        expect([table selectedRow] == 0, @"the delegate's strings (z-prefixed) are searched");

        // The delegate vetoes an event, and sees the current search string
        source = setup(YES, NO, YES);
        source->vetoEvents = YES;
        key(@"c", 8, 0);
        expect([table selectedRow] == -1, @"a vetoed event does not select");
        expect([source->log containsObject:@"should c (nil)"], @"the search string is nil before a search began");
        source->vetoEvents = NO;
        key(@"c", 8, 0);
        key(@"h", 4, 0);
        expect([source->log containsObject:@"should h c"], @"the search string so far is passed on");

        // The delegate searches itself: the range starts at the row after the selection and ends at the selection
        source = setup(YES, YES, NO);
        source->nextRow = 4;
        key(@"c", 8, 0);
        expect([source->log containsObject:@"next 0 0 c"], @"without a selection the range is 0 to 0");
        expect([table selectedRow] == 4, @"the row the delegate names is selected");
        setup(YES, YES, NO);
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:6] byExtendingSelection:NO];
        key(@"c", 8, 0);
        // (a new Source is in use here; its log is reached through the table's delegate)
        Source *current = [table delegate];
        expect([current->log containsObject:@"next 7 6 c"], @"with row 6 selected a new search runs from 7 to 6");

        setup(YES, YES, YES);
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:3] byExtendingSelection:NO];
        keyWithTimestamp(@"d", 2, 0, 0);
        keyWithTimestamp(@"e", 14, 0, 0);
        expect([table selectedRow] == 3, @"a matching row that is already selected starts a prefix");
        [NSThread sleepForTimeInterval:1.1];
        keyWithTimestamp(@"z", 6, 0, 0);
        keyWithTimestamp(@"c", 8, 0, 0);
        expect([table selectedRow] == 2, @"a miss after a pause cannot revive the expired prefix");

        source = setup(YES, YES, YES);
        source->reloadOnSelectionChange = YES;
        keyWithTimestamp(@"d", 2, 0, 0);
        expect([table selectedRow] == 3 && source->selectionReloads == 1, @"selection reloads the table");
        keyWithTimestamp(@"e", 14, 0, [NSDate timeIntervalSinceReferenceDate]);
        expect([table selectedRow] == 3, @"a prefix continues across a reload and unrelated event timestamps");

        checkOutline();
        [window close];
    }
    printf("PASS\n");
    return 0;
}
