// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A collection view whose content and selectionIndexes are bound to an array controller follows what the controller
// adds, inserts, removes and filters, and the two keep one selection.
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

static NSMutableDictionary *named(NSString *name)
{
    return [NSMutableDictionary dictionaryWithObject: name forKey: @"name"];
}

// The names the items represent, in order
static NSString *shown(NSCollectionView *view)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSUInteger i = 0; [view itemAtIndex: i] != nil; i++)
        [names addObject: [[[view itemAtIndex: i] representedObject] objectForKey: @"name"]];
    return [names componentsJoinedByString: @" "];
}

// Holds a selection apart from the content's controller
@interface Selection : NSObject {
    NSIndexSet *_indexes;
}
@property(copy) NSIndexSet *indexes;
@end
@implementation Selection
@synthesize indexes = _indexes;
@end

// Content and selection as plain properties, and a controller reached through an owner
@interface Model : NSObject {
    NSArray *_items;
    NSIndexSet *_selection;
    NSArrayController *_controller;
}
@property(copy) NSArray *items;
@property(copy) NSIndexSet *selection;
@property(retain) NSArrayController *controller;
@end
@implementation Model
@synthesize items = _items, selection = _selection, controller = _controller;
@end

@interface Source : NSObject <NSCollectionViewDataSource>
@end
@implementation Source
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return 1;
}
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}
@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSCollectionViewItem *prototype = [[[NSCollectionViewItem alloc] init] autorelease];
    [prototype setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 40)] autorelease]];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 250, 300)] autorelease];
    [view setItemPrototype: prototype];

    NSArrayController *controller = [[[NSArrayController alloc] init] autorelease];
    [controller addObject: named(@"a")];
    [controller addObject: named(@"b")];
    [view bind: @"content" toObject: controller withKeyPath: @"arrangedObjects" options: nil];
    [view bind: @"selectionIndexes" toObject: controller withKeyPath: @"selectionIndexes" options: nil];
    expect([shown(view) isEqualToString: @"a b"], "the bound content is shown");

    [controller addObject: named(@"c")];
    expect([shown(view) isEqualToString: @"a b c"], "an added object is shown");
    [controller insertObject: named(@"d") atArrangedObjectIndex: 1];
    expect([shown(view) isEqualToString: @"a d b c"], "an inserted object is shown");
    [controller removeObjectAtArrangedObjectIndex: 0];
    expect([shown(view) isEqualToString: @"d b c"], "a removed object is gone");

    [controller setSelectionIndexes: [NSIndexSet indexSetWithIndex: 2]];
    expect([[view selectionIndexes] isEqual: [NSIndexSet indexSetWithIndex: 2]], "the controller's selection is shown");
    [view setSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
    expect([[controller selectionIndexes] isEqual: [NSIndexSet indexSetWithIndex: 1]], "the view's selection is taken");

    // the selected object moves from the end to an index within the shorter list
    [controller setSelectionIndexes: [NSIndexSet indexSetWithIndex: 2]];
    [controller setFilterPredicate: [NSPredicate predicateWithFormat: @"name != 'd' AND name != 'b'"]];
    expect([shown(view) isEqualToString: @"c"], "a filter is shown");
    expect([[controller selectionIndexes] isEqual: [NSIndexSet indexSetWithIndex: 0]] &&
           [[view selectionIndexes] isEqual: [NSIndexSet indexSetWithIndex: 0]] && [[view itemAtIndex: 0] isSelected],
           "filtering keeps the selected object selected");

    // an equal object is still another one
    NSMutableDictionary *replacement = named(@"c");
    [controller setFilterPredicate: nil];
    [controller setContent: [NSMutableArray arrayWithObject: named(@"c")]];
    [controller setContent: [NSMutableArray arrayWithObject: replacement]];
    expect([[view itemAtIndex: 0] representedObject] == replacement, "a replaced object is shown");

    Selection *selection = [[[Selection alloc] init] autorelease];
    [view unbind: @"selectionIndexes"];
    [view bind: @"selectionIndexes" toObject: selection withKeyPath: @"indexes" options: nil];
    [controller addObject: named(@"e")];
    [view setSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
    [controller removeObjectAtArrangedObjectIndex: 1];
    expect([[selection indexes] count] == 0, "another object's selection loses an index that is gone");

    [view unbind: @"selectionIndexes"];
    NSCollectionViewItem *old = [[[view itemAtIndex: 0] retain] autorelease];
    [view registerClass: [NSCollectionViewItem class] forItemWithIdentifier: @"item"];
    [view setDataSource: [[[Source alloc] init] autorelease]];
    expect([old collectionView] == nil && [view itemAtIndex: 0] != old && [view numberOfItemsInSection: 0] == 1,
           "a data source replaces the content");
    [view setDataSource: nil];
    [view unbind: @"content"];

    Model *model = [[[Model alloc] init] autorelease];
    model.items = [NSArray arrayWithObjects: named(@"x"), named(@"y"), nil];
    model.selection = [NSIndexSet indexSet];
    [view bind: @"content" toObject: model withKeyPath: @"items" options: nil];
    [view bind: @"selectionIndexes" toObject: model withKeyPath: @"selection" options: nil];
    [view setSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
    model.items = [NSArray arrayWithObject: named(@"x")];
    expect([model.selection count] == 0, "a plain selection property loses an index that is gone");
    [view unbind: @"content"];
    [view unbind: @"selectionIndexes"];

    model.controller = controller;
    [controller setContent: [NSMutableArray arrayWithObjects: named(@"f"), named(@"g"), nil]];
    [view bind: @"content" toObject: model withKeyPath: @"controller.arrangedObjects" options: nil];
    [view bind: @"selectionIndexes" toObject: model withKeyPath: @"controller.selectionIndexes" options: nil];
    [controller setSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
    [controller setFilterPredicate: [NSPredicate predicateWithFormat: @"name != 'f'"]];
    expect([[controller selectionIndexes] isEqual: [NSIndexSet indexSetWithIndex: 0]],
           "filtering through an owner keeps the selected object selected");
    [view unbind: @"content"];
    [view unbind: @"selectionIndexes"];
    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
