#import <AppKit/AppKit.h>
#include <stdlib.h>

// QUIRK test (see the QUIRK note in AppKit/NSOutlineView.m). While stronglyReferencesItems is YES (the default) an outline view identifies an item by -isEqual: and -hash, so a data
// source that returns a new object for the same item on every call (a bridged Swift value does) keeps its expansion
// state: the item found at a row can be expanded, and the rows of its children show. With NO the items stay identified
// by address (not verified against macOS, so only what follows from it is tested). (The property is reached through key-value coding so that the test also builds against SDK headers that do
// not declare it.)

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

// Every Node ever made, and whether it was freed: a message to a freed Node fails the test (an address that a new Node
// reuses is alive again).
#define MAX_NODES 1024
static void *g_nodes[MAX_NODES];
static BOOL g_freed[MAX_NODES];
static int g_nodeCount;

static int indexOfNode(void *p)
{
    for (int i = g_nodeCount - 1; i >= 0; i--)
        if (g_nodes[i] == p)
            return i;
    return -1;
}

// An item that is equal to every other item with the same identifier.
// Instance variables are declared and synthesized: the i386 (fragile) runtime does neither by itself.
@interface Node : NSObject {
    int identifier;
}
@property (nonatomic, assign) int identifier;
@end

// Added to every hash: an item whose hash changes while the view holds it as the key of its expansion state.
static NSUInteger g_hashSalt;

@implementation Node
@synthesize identifier;
+ (Node *)nodeWithIdentifier:(int)identifier
{
    Node *node = [[[Node alloc] init] autorelease];
    node.identifier = identifier;
    return node;
}
- (instancetype)init
{
    self = [super init];
    int i = indexOfNode(self);
    if (i < 0)
    {
        expect(g_nodeCount < MAX_NODES, @"test node table is large enough");
        i = g_nodeCount++;
        g_nodes[i] = self;
    }
    g_freed[i] = NO;
    return self;
}
- (void)dealloc
{
    g_freed[indexOfNode(self)] = YES;
    [super dealloc];
}
- (void)checkAlive
{
    int i = indexOfNode(self);
    expect(i >= 0 && !g_freed[i], @"the outline view sent a message to a freed item");
}
- (BOOL)isEqual:(id)other
{
    [self checkAlive];
    if ([other isKindOfClass:[Node class]])
        [other checkAlive];
    return [other isKindOfClass:[Node class]] && [other identifier] == self.identifier;
}
- (NSUInteger)hash
{
    [self checkAlive];
    return (NSUInteger)self.identifier + g_hashSalt;
}
@end

// Item 1 holds items 2 and 3; every call returns a new object, unless the source is asked to hand out held ones.
@interface Source : NSObject {
    NSMutableDictionary *held;
}
@property (nonatomic, retain) NSMutableDictionary *held;
@end

@implementation Source
@synthesize held;
- (Node *)nodeWithIdentifier:(int)identifier
{
    if (self.held == nil)
        return [Node nodeWithIdentifier:identifier];
    NSNumber *key = @(identifier);
    if ([self.held objectForKey:key] == nil)
        [self.held setObject:[Node nodeWithIdentifier:identifier] forKey:key];
    return [self.held objectForKey:key];
}
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
    if (item == nil)
        return 1;
    return [item identifier] == 1 ? 2 : 0;
}
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
    return [self nodeWithIdentifier:item == nil ? 1 : (int)index + 2];
}
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
    return [item identifier] == 1;
}
- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
    return @"item";
}
@end

static NSOutlineView *makeOutline(Source *source)
{
    NSOutlineView *outline = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 300)];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    [outline addTableColumn:column];
    outline.outlineTableColumn = column;
    outline.dataSource = (id)source;
    expect(outline.numberOfRows == 1, @"the root child is a row");
    return outline;
}

int main(void)
{
    @autoreleasepool
    {
        Source *source = [[[Source alloc] init] autorelease];
        NSOutlineView *outline = makeOutline(source);

        // Expanding the item found at a row (what a click on its disclosure triangle does)
        [outline expandItem:[outline itemAtRow:0]];
        expect(outline.numberOfRows == 3, @"the item found at a row expands although the data source returns a new object per call");
        expect([outline levelForRow:1] == 1 && [outline levelForRow:2] == 1, @"the children are one level below");

        // Lookups with a new object equal to the item
        Node *one = [Node nodeWithIdentifier:1], *two = [Node nodeWithIdentifier:2];
        expect([outline isItemExpanded:one], @"an equal object is expanded");
        expect([outline rowForItem:two] == 1, @"an equal object has the row of the item");
        expect([outline levelForItem:two] == 1, @"an equal object has the level of the item");
        expect([outline parentForItem:two] == [outline itemAtRow:0] && [[outline parentForItem:two] isEqual:one],
               @"an equal object has the parent of the item");

        // The expansion state survives loads
        @autoreleasepool { [outline reloadData]; }
        expect(outline.numberOfRows == 3, @"the item stays expanded after reloadData");
        @autoreleasepool { [outline reloadItem:one reloadChildren:YES]; }
        expect(outline.numberOfRows == 3, @"the item stays expanded after reloadItem:");
        expect([outline isItemExpanded:[outline itemAtRow:0]], @"the item at the row is expanded after loads");

        // Collapsing and expanding with a new equal object
        [outline collapseItem:[Node nodeWithIdentifier:1]];
        expect(outline.numberOfRows == 1 && ![outline isItemExpanded:one], @"an equal object collapses the item");
        [outline expandItem:[Node nodeWithIdentifier:1]];
        expect(outline.numberOfRows == 3, @"an equal object expands the item");
        @autoreleasepool { [outline reloadData]; }
        @autoreleasepool { [outline reloadData]; }
        expect(outline.numberOfRows == 3, @"the item stays expanded after several loads");

        // With NO the items are identified by address: the data source holds them
        source.held = [NSMutableDictionary dictionary];
        [outline setValue:@NO forKey:@"stronglyReferencesItems"];
        expect(![[outline valueForKey:@"stronglyReferencesItems"] boolValue], @"stronglyReferencesItems can be set to NO");
        @autoreleasepool { [outline reloadData]; }
        [outline expandItem:[outline itemAtRow:0]];
        expect(outline.numberOfRows == 3, @"the held item expands with NO");
        expect([outline isItemExpanded:[outline itemAtRow:0]], @"the held item is expanded with NO");
        @autoreleasepool { [outline reloadData]; }
        expect(outline.numberOfRows == 3, @"the held item stays expanded after a load with NO");
        // Back to YES
        [outline setValue:@YES forKey:@"stronglyReferencesItems"];
        source.held = nil;
        @autoreleasepool { [outline reloadData]; }
        [outline expandItem:[outline itemAtRow:0]];
        expect(outline.numberOfRows == 3, @"the item expands after the switch back to YES");
        expect([outline isItemExpanded:[Node nodeWithIdentifier:1]], @"an equal object is expanded after the switch back to YES");

        // An item whose hash changed after it became a key is never asked for its hash again once a load replaced it
        g_hashSalt = 7;
        @autoreleasepool { [outline reloadData]; }
        @autoreleasepool { [outline reloadData]; }
        g_hashSalt = 0;
        @autoreleasepool { [outline reloadData]; }
        [outline expandItem:[outline itemAtRow:0]];
        @autoreleasepool { [outline reloadData]; }
        expect(outline.numberOfRows == 3, @"the item expands after its hash changed and changed back");

        [outline release];
        NSLog(@"PASS: outline view identifies the items of its data source by equality");
    }
    return 0;
}
