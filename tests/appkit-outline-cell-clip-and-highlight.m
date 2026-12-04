// Verifies NSOutlineView indented cell frames clamp within column bounds
// (including deep indentation and negative delegate widths), text drawing is
// clipped to column bounds, and selected outline rows highlight continuously
// across the indentation gutter.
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

@interface RecordingOutlineView : NSOutlineView {
@public
    NSMutableArray *highlightRects;
}
@end
@implementation RecordingOutlineView
- (void)drawHighlightedSelectionForColumn:(NSInteger)column row:(NSInteger)row inRect:(NSRect)rect {
    [highlightRects addObject:[NSValue valueWithRect:rect]];
    [super drawHighlightedSelectionForColumn:column row:row inRect:rect];
}
- (void)dealloc {
    [highlightRects release];
    [super dealloc];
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

        RecordingOutlineView *ov = [[[RecordingOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 360, 220)] autorelease];
        ov->highlightRects = [[NSMutableArray alloc] init];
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

        // 1. Deeply indented cell frame clamps origin.x and width within col0.
        NSRect col0 = [ov rectOfColumn:0];
        NSRect col1 = [ov rectOfColumn:1];
        NSRect deepFrame = [ov frameOfCellAtColumn:0 row:[ov numberOfRows] - 1];
        EXPECT(NSWidth(deepFrame) == 0.0);
        EXPECT(NSMinX(deepFrame) <= NSMaxX(col0) + 0.01);
        EXPECT(NSMaxX(deepFrame) <= NSMaxX(col0) + 0.01);

        // 2. Overflowing col0 text and deep disclosure triangles must be clipped before col1 pixels.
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

        // 3. Negative delegate width must not produce negative widths or crash drawing.
        ds->returnNegativeWidth = YES;
        NSBitmapImageRep *negRep = [ov bitmapImageRepForCachingDisplayInRect:[ov bounds]];
        [ov cacheDisplayInRect:[ov bounds] toBitmapImageRep:negRep];
        EXPECT([negRep pixelsWide] > 0);
        ds->returnNegativeWidth = NO;

        // 4. Selected row highlight covers column 0 continuously across the indent gutter.
        [ov selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        NSBitmapImageRep *selRep = [ov bitmapImageRepForCachingDisplayInRect:[ov bounds]];
        [ov cacheDisplayInRect:[ov bounds] toBitmapImageRep:selRep];

        BOOL coveredCol0Gutter = NO;
        for (NSValue *val in ov->highlightRects) {
            NSRect r = [val rectValue];
            if (NSMinX(r) <= NSMinX(col0) + 0.5 && NSMaxX(r) >= NSMaxX(col0) - 0.5) {
                coveredCol0Gutter = YES;
            }
        }
        EXPECT(coveredCol0Gutter);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
