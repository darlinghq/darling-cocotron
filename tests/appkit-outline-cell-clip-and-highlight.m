// Verifies text and disclosure triangles of an NSOutlineView are clipped to their column (deeply indented
// rows, whose cell frame lies past the end of a narrow column, included), a negative delegate width does not
// break drawing, and a selected outline row is highlighted continuously across the indentation gutter.
// The checks read rendered pixels, so they hold on macOS 26.7.3 and 10.14.4 too.
// Built without ARC: clang -framework AppKit appkit-outline-cell-clip-and-highlight.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface OutlineNode : NSObject {
@public
    NSString *name;
    NSArray *children;
}
@end
@implementation OutlineNode
- (void)dealloc {
    [name release];
    [children release];
    [super dealloc];
}
@end

@interface OutlineDS : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
    NSArray *roots;
    BOOL returnNegativeWidth;
}
@end
@implementation OutlineDS
- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item {
    return item == nil ? [roots count] : [((OutlineNode *)item)->children count];
}
- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item {
    return [((OutlineNode *)item)->children count] > 0;
}
- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)index ofItem:(id)item {
    return item == nil ? [roots objectAtIndex:index] : [((OutlineNode *)item)->children objectAtIndex:index];
}
- (id)outlineView:(NSOutlineView *)ov objectValueForTableColumn:(NSTableColumn *)col byItem:(id)item {
    if ([[col identifier] isEqualToString:@"meta"])
        return @"";
    return ((OutlineNode *)item)->name;
}
- (CGFloat)outlineView:(NSOutlineView *)ov widthOfCell:(NSCell *)cell forTableColumn:(NSTableColumn *)col byItem:(id)item {
    return returnNegativeWidth ? -20.0 : 400.0;
}
@end

@interface TableDS : NSObject <NSTableViewDataSource> @end
@implementation TableDS
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return 3; }
- (id)tableView:(NSTableView *)tv objectValueForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    return [[col identifier] isEqualToString:@"b"] ? @"" : @"MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM";
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 260)
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO] autorelease];

        // Build a chain 6 levels deep so indentation exceeds a narrow column.
        OutlineNode *deepest = [[[OutlineNode alloc] init] autorelease];
        deepest->name = [@"MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM" retain];
        OutlineNode *cur = deepest;
        NSMutableArray *chain = [NSMutableArray arrayWithObject:deepest];
        for (int lvl = 0; lvl < 6; lvl++) {
            OutlineNode *p = [[[OutlineNode alloc] init] autorelease];
            p->name = [[NSString stringWithFormat:@"Level%d MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM", lvl] retain];
            p->children = [[NSArray arrayWithObject:cur] retain];
            [chain insertObject:p atIndex:0];
            cur = p;
        }

        OutlineDS *ds = [[[OutlineDS alloc] init] autorelease];
        ds->roots = [NSArray arrayWithObject:cur];

        NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 360, 220)] autorelease];
        [ov setBackgroundColor:[NSColor whiteColor]];
        [ov setIntercellSpacing:NSMakeSize(6, 2)];
        [ov setAutoresizesOutlineColumn:NO];
        [ov setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];

        NSTableColumn *c0 = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
        [c0 setWidth:60];
        NSTableColumn *c1 = [[[NSTableColumn alloc] initWithIdentifier:@"meta"] autorelease];
        [c1 setWidth:120];
        [ov addTableColumn:c0];
        [ov addTableColumn:c1];
        [ov setOutlineTableColumn:c0];
        [ov setDataSource:ds];
        [ov setDelegate:ds];
        [[win contentView] addSubview:ov];

        [ov reloadData];
        for (OutlineNode *n in chain)
            [ov expandItem:n];

        NSRect col0 = [ov rectOfColumn:0];
        NSRect col1 = [ov rectOfColumn:1];

        // 1. Overflowing col0 text and deep disclosure triangles must be clipped before col1 pixels.
        NSBitmapImageRep *unselectedRep = [ov bitmapImageRepForCachingDisplayInRect:[ov bounds]];
        [ov cacheDisplayInRect:[ov bounds] toBitmapImageRep:unselectedRep];
        CGFloat scaleX = (CGFloat)[unselectedRep pixelsWide] / NSWidth([ov bounds]);
        CGFloat scaleY = (CGFloat)[unselectedRep pixelsHigh] / NSHeight([ov bounds]);
        int darkPixelsInCol1 = 0;
        NSInteger xStart = (NSInteger)ceil((NSMinX(col1) + 2.0) * scaleX);
        NSInteger xEnd = (NSInteger)floor((NSMaxX(col1) - 2.0) * scaleX);
        NSInteger yEnd = MIN((NSInteger)[unselectedRep pixelsHigh], (NSInteger)ceil(140.0 * scaleY));
        for (NSInteger y = 2; y < yEnd; y++) {
            for (NSInteger x = xStart; x < xEnd; x++) {
                NSColor *c = [[unselectedRep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
                if (c != nil && ([c redComponent] < 0.9 || [c greenComponent] < 0.9 || [c blueComponent] < 0.9))
                    darkPixelsInCol1++;
            }
        }
        EXPECT(darkPixelsInCol1 == 0);

        // 2. Negative delegate width must not produce negative widths or crash drawing.
        ds->returnNegativeWidth = YES;
        NSBitmapImageRep *negRep = [ov bitmapImageRepForCachingDisplayInRect:[ov bounds]];
        [ov cacheDisplayInRect:[ov bounds] toBitmapImageRep:negRep];
        EXPECT([negRep pixelsWide] > 0);
        ds->returnNegativeWidth = NO;

        // 3. A selected row is highlighted from the start of the first column: the pixel in the indentation
        // gutter, left of the disclosure triangle, has the colour of the highlight in the second column.
        [ov selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        NSBitmapImageRep *selRep = [ov bitmapImageRepForCachingDisplayInRect:[ov bounds]];
        [ov cacheDisplayInRect:[ov bounds] toBitmapImageRep:selRep];
        CGFloat selY = NSMidY([ov rectOfRow:1]) * scaleY;
        NSColor *gutter = [[selRep colorAtX:(NSInteger)((NSMinX(col0) + 2.0) * scaleX) y:(NSInteger)selY]
                colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
        NSColor *beside = [[selRep colorAtX:(NSInteger)((NSMidX(col1) + 20.0) * scaleX) y:(NSInteger)selY]
                colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
        EXPECT(gutter != nil && beside != nil);
        EXPECT([gutter redComponent] < 0.95 || [gutter greenComponent] < 0.95 || [gutter blueComponent] < 0.95);
        EXPECT(fabs([gutter redComponent] - [beside redComponent]) < 0.02);
        EXPECT(fabs([gutter greenComponent] - [beside greenComponent]) < 0.02);
        EXPECT(fabs([gutter blueComponent] - [beside blueComponent]) < 0.02);

        // 4. Text of a plain table that is wider than its column does not draw into the next column.
        TableDS *tds = [[[TableDS alloc] init] autorelease];
        NSTableView *tv = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 80)] autorelease];
        [tv setBackgroundColor:[NSColor whiteColor]];
        [tv setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
        NSTableColumn *ta = [[[NSTableColumn alloc] initWithIdentifier:@"a"] autorelease];
        [ta setWidth:40];
        NSTableColumn *tb = [[[NSTableColumn alloc] initWithIdentifier:@"b"] autorelease];
        [tb setWidth:120];
        [tv addTableColumn:ta];
        [tv addTableColumn:tb];
        [tv setDataSource:tds];
        [tv reloadData];
        NSRect tcol1 = [tv rectOfColumn:1];
        NSBitmapImageRep *tRep = [tv bitmapImageRepForCachingDisplayInRect:[tv bounds]];
        [tv cacheDisplayInRect:[tv bounds] toBitmapImageRep:tRep];
        CGFloat tsx = (CGFloat)[tRep pixelsWide] / NSWidth([tv bounds]);
        CGFloat tsy = (CGFloat)[tRep pixelsHigh] / NSHeight([tv bounds]);
        int darkInTableCol1 = 0;
        for (NSInteger y = 0; y < (NSInteger)(NSMaxY([tv rectOfRow:2]) * tsy); y++) {
            for (NSInteger x = (NSInteger)((NSMinX(tcol1) + 2.0) * tsx); x < (NSInteger)((NSMaxX(tcol1) - 2.0) * tsx); x++) {
                NSColor *c = [[tRep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
                if (c != nil && ([c redComponent] < 0.9 || [c greenComponent] < 0.9 || [c blueComponent] < 0.9))
                    darkInTableCol1++;
            }
        }
        EXPECT(darkInTableCol1 == 0);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
