/*
 * Regression test for NSOutlineView collapse parent selection fallback with
 * allowsEmptySelection = NO and expand/collapse notification suppression when
 * an item is already in the target expansion state.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface TestNode : NSObject {
    NSString *_name;
    NSArray *_kids;
}
- (id)initWithName:(NSString *)name kids:(NSArray *)kids;
- (NSString *)name;
- (NSArray *)kids;
@end

@implementation TestNode
- (id)initWithName:(NSString *)name kids:(NSArray *)kids
{
    self = [super init];
    if (self != nil) {
        _name = [name copy];
        _kids = [kids retain];
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_kids release];
    [super dealloc];
}

- (NSString *)name { return _name; }
- (NSArray *)kids { return _kids; }
@end

@interface TestSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
    NSArray *_roots;
    BOOL _refuseExpand;
}
- (void)setRoots:(NSArray *)roots;
- (void)setRefuseExpand:(BOOL)flag;
@end

@implementation TestSource
- (void)dealloc
{
    [_roots release];
    [super dealloc];
}

- (void)setRoots:(NSArray *)roots
{
    [roots retain];
    [_roots release];
    _roots = roots;
}

- (void)setRefuseExpand:(BOOL)flag
{
    _refuseExpand = flag;
}

- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item
{
    return item == nil ? (NSInteger)[_roots count] : (NSInteger)[[(TestNode *)item kids] count];
}

- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)index ofItem:(id)item
{
    return item == nil ? [_roots objectAtIndex:index] : [[(TestNode *)item kids] objectAtIndex:index];
}

- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item
{
    return [[(TestNode *)item kids] count] > 0;
}

- (id)outlineView:(NSOutlineView *)ov objectValueForTableColumn:(NSTableColumn *)col byItem:(id)item
{
    return [(TestNode *)item name];
}

- (BOOL)outlineView:(NSOutlineView *)ov shouldExpandItem:(id)item
{
    return !_refuseExpand;
}
@end

@interface NotifObserver : NSObject {
    int _selChanged;
    int _willExpand;
    int _didExpand;
    int _willCollapse;
    int _didCollapse;
    NSMutableArray *_expandedItems;
}
- (void)reset;
- (int)selChanged;
- (int)willExpand;
- (int)didExpand;
- (int)willCollapse;
- (int)didCollapse;
- (NSArray *)expandedItems;
@end

@implementation NotifObserver
- (id)init
{
    self = [super init];
    if (self != nil)
        _expandedItems = [[NSMutableArray alloc] init];
    return self;
}

- (void)dealloc
{
    [_expandedItems release];
    [super dealloc];
}

- (void)reset
{
    _selChanged = 0;
    _willExpand = 0;
    _didExpand = 0;
    _willCollapse = 0;
    _didCollapse = 0;
    [_expandedItems removeAllObjects];
}

- (int)selChanged { return _selChanged; }
- (int)willExpand { return _willExpand; }
- (int)didExpand { return _didExpand; }
- (int)willCollapse { return _willCollapse; }
- (int)didCollapse { return _didCollapse; }
- (NSArray *)expandedItems { return _expandedItems; }

- (void)selectionDidChange:(NSNotification *)n { _selChanged++; }
- (void)itemWillExpand:(NSNotification *)n
{
    id item = [[n userInfo] objectForKey:@"NSObject"];
    _willExpand++;
    if (item != nil)
        [_expandedItems addObject:item];
}
- (void)itemDidExpand:(NSNotification *)n { _didExpand++; }
- (void)itemWillCollapse:(NSNotification *)n { _willCollapse++; }
- (void)itemDidCollapse:(NSNotification *)n { _didCollapse++; }
@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    setvbuf(stdout, NULL, _IONBF, 0);

    TestNode *c0a = [[[TestNode alloc] initWithName:@"c0a" kids:nil] autorelease];
    TestNode *c0b = [[[TestNode alloc] initWithName:@"c0b" kids:nil] autorelease];
    TestNode *p0 = [[[TestNode alloc] initWithName:@"p0" kids:[NSArray arrayWithObjects:c0a, c0b, nil]] autorelease];
    TestNode *c1a = [[[TestNode alloc] initWithName:@"c1a" kids:nil] autorelease];
    TestNode *p1 = [[[TestNode alloc] initWithName:@"p1" kids:[NSArray arrayWithObject:c1a]] autorelease];

    TestSource *source = [[[TestSource alloc] init] autorelease];
    [source setRoots:[NSArray arrayWithObjects:p0, p1, nil]];

    NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
    NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    [ov addTableColumn:col];
    [ov setOutlineTableColumn:col];
    [ov setAllowsEmptySelection:NO];
    [ov setDataSource:source];
    [ov setDelegate:source];
    [ov reloadData];

    [ov expandItem:p0];
    [ov expandItem:p1];
    expect([ov numberOfRows] == 5, "initial expanded tree has 5 rows");

    NotifObserver *obs = [[[NotifObserver alloc] init] autorelease];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:obs selector:@selector(selectionDidChange:) name:NSOutlineViewSelectionDidChangeNotification object:ov];
    [nc addObserver:obs selector:@selector(itemWillExpand:) name:NSOutlineViewItemWillExpandNotification object:ov];
    [nc addObserver:obs selector:@selector(itemDidExpand:) name:NSOutlineViewItemDidExpandNotification object:ov];
    [nc addObserver:obs selector:@selector(itemWillCollapse:) name:NSOutlineViewItemWillCollapseNotification object:ov];
    [nc addObserver:obs selector:@selector(itemDidCollapse:) name:NSOutlineViewItemDidCollapseNotification object:ov];

    // Select c1a (row 4) and collapse p1 (row 3) with allowsEmptySelection = NO.
    [ov selectRowIndexes:[NSIndexSet indexSetWithIndex:4] byExtendingSelection:NO];
    expect([ov selectedRow] == 4, "c1a at row 4 is selected before collapse");
    [obs reset];

    [ov collapseItem:p1];
    expect([[ov selectedRowIndexes] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:3]],
           "collapsing p1 selects collapsed parent row 3 when allowsEmptySelection is NO");
    // macOS 26.7.3 posts one SelectionDidChange here, 10.14.4 posts two (one while the rows go, one for the parent).
    expect([obs selChanged] >= 1 && [obs selChanged] <= 2, "collapsing p1 posts SelectionDidChange once or twice");
    expect([obs willCollapse] == 1 && [obs didCollapse] == 1,
           "collapsing p1 posts WillCollapse and DidCollapse once");

    // Re-expanding already-expanded p0 posts 0 expand notifications.
    [obs reset];
    [ov expandItem:p0];
    expect([obs willExpand] == 0 && [obs didExpand] == 0,
           "expandItem on already-expanded p0 posts 0 expand notifications");

    [ov expandItem:p0 expandChildren:YES];
    expect([obs willExpand] == 0 && [obs didExpand] == 0,
           "expandItem:expandChildren:YES on already-expanded p0 with leaves posts 0 expand notifications");

    // Re-collapsing already-collapsed p1 posts 0 collapse notifications and keeps selection.
    [obs reset];
    [ov collapseItem:p1];
    expect([obs willCollapse] == 0 && [obs didCollapse] == 0 && [obs selChanged] == 0,
           "collapseItem on already-collapsed p1 posts 0 collapse/selection notifications");
    expect([[ov selectedRowIndexes] isEqualToIndexSet:[NSIndexSet indexSetWithIndex:3]],
           "selection stays on row 3 after collapsing already-collapsed p1");

    [ov collapseItem:p1 collapseChildren:YES];
    expect([obs willCollapse] == 0 && [obs didCollapse] == 0,
           "collapseItem:collapseChildren:YES on already-collapsed p1 with leaf posts 0 collapse notifications");

    // expandChildren:YES on already-expanded parent with one collapsed child only notifies for the child.
    TestNode *subLeaf = [[[TestNode alloc] initWithName:@"subLeaf" kids:nil] autorelease];
    TestNode *sub = [[[TestNode alloc] initWithName:@"sub" kids:[NSArray arrayWithObject:subLeaf]] autorelease];
    TestNode *top = [[[TestNode alloc] initWithName:@"top" kids:[NSArray arrayWithObject:sub]] autorelease];
    [source setRoots:[NSArray arrayWithObjects:top, nil]];
    [ov reloadData];
    [ov expandItem:top];
    expect([ov isItemExpanded:top] && ![ov isItemExpanded:sub], "top expanded, sub collapsed");

    [obs reset];
    [ov expandItem:top expandChildren:YES];
    expect([ov isItemExpanded:sub], "expandChildren:YES expands collapsed child sub");
    expect([obs willExpand] == 1 && [obs didExpand] == 1,
           "expandChildren:YES on expanded top posts expand notifications only for collapsed child");
    expect([[obs expandedItems] count] == 1 && [[obs expandedItems] objectAtIndex:0] == sub,
           "only collapsed child sub receives expand notification");

    [obs reset];
    [ov expandItem:top expandChildren:YES];
    expect([obs willExpand] == 0 && [obs didExpand] == 0,
           "expandChildren:YES when both top and sub are already expanded posts 0 expand notifications");

    // Delegate refusing expansion posts 0 notifications and leaves child collapsed.
    [ov collapseItem:sub];
    [source setRefuseExpand:YES];
    [obs reset];
    [ov expandItem:sub];
    expect(![ov isItemExpanded:sub] && [obs willExpand] == 0 && [obs didExpand] == 0,
           "refused expandItem leaves item collapsed with 0 expand notifications");
    [source setRefuseExpand:NO];

    [nc removeObserver:obs];
    [pool release];

    if (failures)
        printf("%d failures\n", failures);
    else
        printf("all passed\n");
    return failures ? 1 : 0;
}
