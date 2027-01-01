// Copyright (C) 2027 Lubos Dolezel
//
// Editing the objects of a tree controller through its arranged nodes: insertion, removal and moves reach the model, the selection
// follows them, and the actions create their object after the event. Observed on macOS 10.14.4 and 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void expectString(int line, NSString *got, NSString *want) {
    if (![got isEqual: want]) {
        printf("FAIL %d:\n  got  %s\n  want %s\n", line, [got UTF8String], [want UTF8String]);
        failures++;
    }
}
#define EXPECT(got, want) expectString(__LINE__, got, want)
#define EXPECT_EXCEPTION(wanted, ...) do { \
        NSString *raised = nil; \
        @try { __VA_ARGS__; } @catch (NSException *e) { raised = [e name]; } \
        expectString(__LINE__, raised, wanted); \
    } while (0)

static NSMutableDictionary *object(NSString *name, NSArray *children) {
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithObject: name forKey: @"name"];
    if (children != nil)
        [result setObject: [NSMutableArray arrayWithArray: children] forKey: @"kids"];
    return result;
}

static NSString *describe(NSArray *objects) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSDictionary *each in objects) {
        NSString *name = [each objectForKey: @"name"] ?: @"?";
        NSArray *kids = [each objectForKey: @"kids"];
        [parts addObject: [kids count] > 0 ? [NSString stringWithFormat: @"%@(%@)", name, describe(kids)] : name];
    }
    return [parts componentsJoinedByString: @" "];
}

static NSString *describeNodes(NSArray *nodes) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSTreeNode *node in nodes) {
        NSString *name = [[node representedObject] objectForKey: @"name"] ?: @"?";
        [parts addObject: [[node childNodes] count] > 0 ? [NSString stringWithFormat: @"%@(%@)", name, describeNodes([node childNodes])] : name];
    }
    return [parts componentsJoinedByString: @" "];
}

static NSIndexPath *path2(NSUInteger first, NSUInteger second) {
    NSUInteger indexes[] = {first, second};
    return [NSIndexPath indexPathWithIndexes: indexes length: 2];
}

static NSString *selection(NSTreeController *controller) {
    NSIndexPath *path = [controller selectionIndexPath];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < [path length]; i++)
        [parts addObject: [NSString stringWithFormat: @"%lu", (unsigned long) [path indexAtPosition: i]]];
    return [parts componentsJoinedByString: @","];
}

static NSTreeNode *nodeAt(NSTreeController *controller, NSIndexPath *path) {
    return [[controller arrangedObjects] descendantNodeAtIndexPath: path];
}

static void runFor(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
}

static void testInsertAndRemove(void) {
    NSTreeController *controller = [[NSTreeController alloc] init];
    CHECK([controller canInsert]);
    // macOS 10.14.4 and 26.7.3 raise from canAddChild until there is a childrenKeyPath; the documentation has no such exception
    if (access("/Volumes/SystemRoot", F_OK) == 0)
        CHECK(![controller canAddChild]);
    [controller setChildrenKeyPath: @"kids"];
    NSMutableArray *root = [NSMutableArray arrayWithObjects:
        object(@"a", [NSArray arrayWithObjects: object(@"a0", nil), object(@"a1", [NSArray arrayWithObject: object(@"a10", nil)]), nil]),
        object(@"b", [NSArray arrayWithObject: object(@"b0", nil)]), object(@"d", nil), nil];
    [controller setContent: root];
    CHECK([controller content] == root);
    EXPECT(selection(controller), @"0");

    [controller insertObject: object(@"x", nil) atArrangedObjectIndexPath: path2(0, 1)];
    EXPECT(describe(root), @"a(a0 x a1(a10)) b(b0) d");
    EXPECT(describeNodes([[controller arrangedObjects] childNodes]), @"a(a0 x a1(a10)) b(b0) d");
    EXPECT(selection(controller), @"0,1");
    [controller insertObject: object(@"y", nil) atArrangedObjectIndexPath: [NSIndexPath indexPathWithIndex: 0]];
    EXPECT(describe(root), @"y a(a0 x a1(a10)) b(b0) d");
    EXPECT(selection(controller), @"0");
    EXPECT_EXCEPTION(NSRangeException, [controller insertObject: object(@"bad", nil) atArrangedObjectIndexPath: path2(0, 7)]);
    EXPECT(describe(root), @"y a(a0 x a1(a10)) b(b0) d");
    [controller removeObjectAtArrangedObjectIndexPath: path2(1, 1)];
    EXPECT(describe(root), @"y a(a0 a1(a10)) b(b0) d");
    EXPECT(describeNodes([[controller arrangedObjects] childNodes]), @"y a(a0 a1(a10)) b(b0) d");
    [controller release];
}

static void testMoves(void) {
    NSTreeController *controller = [[NSTreeController alloc] init];
    [controller setChildrenKeyPath: @"kids"];
    NSMutableArray *root = [NSMutableArray arrayWithObjects:
        object(@"a", [NSArray arrayWithObjects: object(@"1", nil), object(@"2", nil), object(@"3", nil), object(@"4", nil), nil]),
        object(@"b", [NSArray array]), nil];
    [controller setContent: root];
    [controller setSelectionIndexPath: path2(0, 0)];
    NSTreeNode *node = nodeAt(controller, path2(0, 0));
    // the destination counts the moved node where it was
    [controller moveNode: node toIndexPath: path2(0, 2)];
    EXPECT(describe(root), @"a(2 1 3 4) b");
    EXPECT(selection(controller), @"0,1");
    CHECK(nodeAt(controller, path2(0, 1)) == node);
    [controller moveNode: nodeAt(controller, path2(0, 3)) toIndexPath: path2(0, 0)];
    EXPECT(describe(root), @"a(4 2 1 3) b");
    EXPECT(selection(controller), @"0,2");
    [controller moveNode: nodeAt(controller, path2(0, 0)) toIndexPath: path2(0, 4)];
    EXPECT(describe(root), @"a(2 1 3 4) b");
    [controller moveNodes: [NSArray arrayWithObjects: nodeAt(controller, path2(0, 0)), nodeAt(controller, path2(0, 1)), nil]
              toIndexPath: path2(1, 0)];
    EXPECT(describe(root), @"a(3 4) b(2 1)");
    EXPECT(selection(controller), @"1,1");

    NSArray *paths = [NSArray arrayWithObjects: path2(0, 0), path2(0, 1), nil];
    [controller insertObjects: [NSArray arrayWithObjects: object(@"p", nil), object(@"q", nil), nil] atArrangedObjectIndexPaths: paths];
    EXPECT(describe(root), @"a(p q 3 4) b(2 1)");
    [controller removeObjectsAtArrangedObjectIndexPaths: paths];
    EXPECT(describe(root), @"a(3 4) b(2 1)");
    [controller release];
}

static void testActions(void) {
    NSTreeController *controller = [[NSTreeController alloc] init];
    [controller setChildrenKeyPath: @"kids"];
    NSMutableArray *root = [NSMutableArray arrayWithObjects: object(@"a", [NSArray arrayWithObject: object(@"1", nil)]), object(@"b", nil), nil];
    NSIndexPath *first = [NSIndexPath indexPathWithIndex: 0];
    [controller setContent: root];
    [controller setSelectionIndexPath: first];
    [controller add: nil];
    EXPECT(describe(root), @"a(1) b"); // later, when the event is over
    runFor();
    EXPECT(describe(root), @"a(1) b ?");
    EXPECT(selection(controller), @"2");
    [controller setSelectionIndexPath: first];
    [controller addChild: nil];
    runFor();
    EXPECT(describe(root), @"a(1 ?) b ?");
    EXPECT(selection(controller), @"0,1");
    [controller setSelectionIndexPath: first];
    [controller insert: nil];
    runFor();
    EXPECT(describe(root), @"? a(1 ?) b ?");
    EXPECT(selection(controller), @"0");
    [controller setSelectionIndexPath: first];
    [controller insertChild: nil];
    runFor();
    EXPECT(describe(root), @"?(?) a(1 ?) b ?");
    EXPECT(selection(controller), @"0,0");

    [controller setContent: [NSMutableArray arrayWithObjects: object(@"m", nil), object(@"c", nil), nil]];
    NSTreeController *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: controller]];
    EXPECT([copy childrenKeyPath], @"kids");
    [controller release];

    NSTreeController *flagged = [[NSTreeController alloc] init];
    [flagged setChildrenKeyPath: @"kids"];
    [flagged setLeafKeyPath: @"leaf"];
    NSMutableDictionary *leaf = object(@"a", [NSArray arrayWithObject: object(@"1", nil)]);
    [leaf setObject: [NSNumber numberWithBool: YES] forKey: @"leaf"];
    [flagged setContent: [NSMutableArray arrayWithObject: leaf]];
    NSTreeNode *node = [[[flagged arrangedObjects] childNodes] objectAtIndex: 0];
    CHECK([node isLeaf] && [[node childNodes] count] == 0);
    [flagged setSelectionIndexPath: first];
    CHECK(![flagged canAddChild] && ![flagged canInsertChild]);
    [flagged release];
}

// A column bound to the tree: the rows are the tree's, and the text begins after the disclosure triangle.
static void testBoundOutline(void) {
    NSTreeController *controller = [[NSTreeController alloc] init];
    [controller setChildrenKeyPath: @"kids"];
    [controller setContent: [NSMutableArray arrayWithObject: object(@"a", [NSArray arrayWithObject: object(@"1", nil)])]];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease];
    [column setWidth: 200];
    [outline addTableColumn: column];
    [outline setOutlineTableColumn: column];
    [[window contentView] addSubview: outline];
    [column bind: @"value" toObject: controller withKeyPath: @"arrangedObjects.name" options: nil];
    runFor();
    CHECK([outline numberOfRows] == 1);
    [outline expandItem: nil expandChildren: YES];
    CHECK([outline numberOfRows] == 2);
    CGFloat top = NSMinX([outline frameOfCellAtColumn: 0 row: 0]);
    CHECK(top >= 16);
    CHECK(NSMinX([outline frameOfCellAtColumn: 0 row: 1]) == top + [outline indentationPerLevel]);
    [column unbind: @"value"];
    [outline removeFromSuperview];
    [window release];
    [controller release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    testInsertAndRemove();
    testMoves();
    testActions();
    testBoundOutline();
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
