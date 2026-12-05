#import <AppKit/AppKit.h>
#include <stdlib.h>

// An outline view retains and releases the objects its data source returns when stronglyReferencesItems is YES, which is
// the default (documented for applications linked on macOS 10.12 and later). A data source may therefore return a new,
// autoreleased object on every call (a bridged value type does), and -itemAtRow: must still give back a live object once
// the autorelease pool of the load is gone. (The property is reached through key-value coding so that the test also
// builds against SDK headers that do not declare it.) With the property set to NO the view assumes the client holds the items.

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

#define MAX_ITEMS 256
static void *g_created[MAX_ITEMS];
static BOOL g_dead[MAX_ITEMS];
static int g_count;

static int indexOfCreated(void *p)
{
    for (int i = g_count - 1; i >= 0; i--)
        if (g_created[i] == p)
            return i;
    return -1;
}

@interface Item : NSObject
@end

@implementation Item
- (instancetype)init
{
    self = [super init];
    expect(g_count < MAX_ITEMS, @"test item table is large enough");
    g_created[g_count] = self;
    g_dead[g_count] = NO;
    g_count++;
    return self;
}
- (void)dealloc
{
    g_dead[indexOfCreated(self)] = YES;
    [super dealloc];
}
@end

@interface Source : NSObject
@end

@implementation Source
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
    return item == nil ? 3 : 0;
}
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
    return [[[Item alloc] init] autorelease];
}
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
    return NO;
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
    // -setDataSource: loads the rows; its autoreleased items must not be kept alive by the caller's pool
    @autoreleasepool
    {
        outline.dataSource = (id)source;
        expect(outline.numberOfRows == 3, @"the root children are rows");
    }
    return outline;
}

// Every row's item is a live object (the pointer is only compared, never dereferenced, so a freed item fails cleanly).
static BOOL rowItemsAreAlive(NSOutlineView *outline)
{
    for (NSInteger row = 0; row < outline.numberOfRows; row++)
    {
        int i = indexOfCreated([outline itemAtRow:row]);
        if (i < 0 || g_dead[i])
            return NO;
    }
    return YES;
}

int main(void)
{
    @autoreleasepool
    {
        Source *source = [[[Source alloc] init] autorelease];
        NSOutlineView *outline = makeOutline(source);

        @autoreleasepool
        {
            [outline reloadData];
            expect(outline.numberOfRows == 3, @"the root children are rows");
        }
        expect(rowItemsAreAlive(outline), @"items returned autoreleased by the data source outlive the load");
        expect([[outline valueForKey:@"stronglyReferencesItems"] boolValue], @"stronglyReferencesItems defaults to YES");

        @autoreleasepool
        {
            [outline reloadData];
            expect(outline.numberOfRows == 3, @"the root children are rows again");
        }
        expect(rowItemsAreAlive(outline), @"items of a second load are alive");
        int liveAfterReload = 0;
        for (int i = 0; i < g_count; i++)
            if (!g_dead[i])
                liveAfterReload++;
        expect(liveAfterReload == 3, @"the items of the first load were released once the second load replaced them");

        [outline setValue:@NO forKey:@"stronglyReferencesItems"];
        expect(![[outline valueForKey:@"stronglyReferencesItems"] boolValue], @"stronglyReferencesItems can be set to NO");
        @autoreleasepool
        {
            [outline reloadData];
            expect(outline.numberOfRows == 3, @"the root children are rows with NO");
        }
        int liveWithoutRetain = 0;
        for (int i = 0; i < g_count; i++)
            if (!g_dead[i])
                liveWithoutRetain++;
        expect(liveWithoutRetain == 0, @"with NO the view holds none of the items of a load made with NO");

        [outline release];

        int before = g_count;
        outline = makeOutline(source);
        expect(g_count > before, @"a new outline view loads its rows");
        [outline release];
        for (int i = before; i < g_count; i++)
            expect(g_dead[i], @"releasing the outline view releases its items");
        NSLog(@"PASS: outline view retains the items of its data source");
    }
    return 0;
}
