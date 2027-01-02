// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// NSCollectionView without a data source shows its content array in a grid, with a copy of the item prototype for
// each object: the style of Mac OS X 10.5 to 10.10.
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

static int finish(void)
{
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}

static NSString *text(NSCollectionViewItem *item)
{
    return [[item textField] stringValue];
}

static int loaded, ended;

@interface LoadingItem : NSCollectionViewItem
@end
@implementation LoadingItem
- (void) loadView {
    loaded++;
    self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
}
@end

@interface Source : NSObject <NSCollectionViewDataSource, NSCollectionViewDelegate>
@end
@implementation Source
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return 2;
}
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}
- (void) collectionView: (NSCollectionView *) view
    didEndDisplayingItem: (NSCollectionViewItem *) item
    forRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    ended++;
}
@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSCollectionViewItem *prototype = [[[NSCollectionViewItem alloc] init] autorelease];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
    NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 20, 100, 40)] autorelease];
    [box setTitlePosition: NSNoTitle];
    [root addSubview: box];
    NSTextField *label = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    [label setAutoresizingMask: NSViewWidthSizable];
    [label bind: @"value" toObject: prototype withKeyPath: @"representedObject.name" options: nil];
    [root addSubview: label];
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 20, 40, 20)] autorelease];
    [button setTarget: prototype];
    [button setAction: @selector(description)];
    [root addSubview: button];
    NSButton *sibling = [[[NSButton alloc] initWithFrame: NSMakeRect(40, 20, 40, 20)] autorelease];
    [sibling setTarget: label];
    [root addSubview: sibling];
    [prototype setView: root];
    [prototype setTextField: label];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 250, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 250, 300)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 250, 300)] autorelease];
    [scroll setDocumentView: view];
    [[window contentView] addSubview: scroll];

    NSMutableArray *content = [NSMutableArray array];
    for (NSString *name in [NSArray arrayWithObjects: @"one", @"two", @"three", nil])
        [content addObject: [NSDictionary dictionaryWithObject: name forKey: @"name"]];
    // content before the prototype
    [view setContent: content];
    [view setItemPrototype: prototype];
    [view layoutSubtreeIfNeeded];

    NSArray *visible = [view visibleItems];
    expect([visible count] == 3, "three objects give three items");
    if ([visible count] != 3)
        return finish();

    NSCollectionViewItem *first = [view itemAtIndex: 0], *second = [view itemAtIndex: 1], *third = [view itemAtIndex: 2];
    expect(first != second && first != prototype && [first view] != [second view], "each item has its own view");
    expect([first representedObject] == [content objectAtIndex: 0] &&
           [third representedObject] == [content objectAtIndex: 2], "each item represents its object");
    expect([text(first) isEqualToString: @"one"] && [text(third) isEqualToString: @"three"], "bindings are copied");
    expect([[[[first view] subviews] objectAtIndex: 0] titlePosition] == NSNoTitle, "the box is copied");
    expect([[[[first view] subviews] objectAtIndex: 2] target] == first, "a target of the prototype is the item");
    expect([button target] == prototype && [label superview] == root, "the prototype is left as it was");
    expect([[first view] superview] == view && NSEqualPoints([[first view] frame].origin, NSMakePoint(0, 0)) &&
           NSEqualPoints([[second view] frame].origin, NSMakePoint(100, 0)) &&
           NSEqualPoints([[third view] frame].origin, NSMakePoint(0, 60)), "the items are placed in a grid");

    expect([[[[first view] subviews] objectAtIndex: 3] target] == [first textField], "a sibling target is the copy's");

    [view setMinItemSize: NSMakeSize(110, 70)];
    [view setMaxItemSize: NSMakeSize(120, 80)];
    [view layoutSubtreeIfNeeded];
    expect(NSEqualRects([[second view] frame], NSMakeRect(120, 0, 120, 70)), "the item size keeps within its limits");
    [view setMaxNumberOfRows: 1];
    [view layoutSubtreeIfNeeded];
    expect([[view visibleItems] count] == 2, "the maximum number of rows limits the items shown");
    [view setMaxNumberOfRows: 0];
    [view setMinItemSize: NSZeroSize];
    [view setMaxItemSize: NSZeroSize];
    [view layoutSubtreeIfNeeded];

    [view setSelectionIndexes: [NSIndexSet indexSetWithIndex: 2]];
    expect([third isSelected] && ![first isSelected], "selection reaches the items");

    [view setMaxNumberOfColumns: 1];
    [view layoutSubtreeIfNeeded];
    expect(NSEqualPoints([[second view] frame].origin, NSMakePoint(0, 60)), "the maximum number of columns applies");

    [[first retain] autorelease];
    [[third retain] autorelease];
    [content removeLastObject];
    [view setContent: content];
    [view layoutSubtreeIfNeeded];
    expect([[view visibleItems] count] == 2, "the items follow the content");
    expect([[view selectionIndexes] count] == 0, "selection past the end is dropped");
    expect([first collectionView] == nil && [third collectionView] == nil, "old items are let go");

    [view setContent: nil];
    [view layoutSubtreeIfNeeded];
    expect([[view visibleItems] count] == 0 && [view itemAtIndex: 0] == nil, "nil content shows nothing");

    [view setItemPrototype: [[[LoadingItem alloc] init] autorelease]];
    [view setContent: content];
    [view layoutSubtreeIfNeeded];
    expect(loaded == 2 && [[view itemAtIndex: 0] isKindOfClass: [LoadingItem class]] &&
           [[view itemAtIndex: 0] view] != [[view itemAtIndex: 1] view], "an item with its own loadView loads each view");

    // A data source taken away from a view without content is a plain assignment
    Source *source = [[[Source alloc] init] autorelease];
    NSCollectionView *modern = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 250, 300)] autorelease];
    [modern setCollectionViewLayout: [[[NSCollectionViewFlowLayout alloc] init] autorelease]];
    [modern registerClass: [LoadingItem class] forItemWithIdentifier: @"item"];
    [modern setDataSource: source];
    [modern setDelegate: source];
    [[window contentView] addSubview: modern];
    [modern reloadData];
    [modern layoutSubtreeIfNeeded];
    NSUInteger shown = [[modern visibleItems] count];
    [modern setDataSource: nil];
    expect(shown == 2 && [[modern visibleItems] count] == 2 && ended == 0, "no delegate calls and no removal");

    [window release];
    [pool drain];
    return finish();
}
