/*
 * Copyright (C) 2026 Darling Team
 *
 * Cell-based and view-based NSOutlineView must honour outlineView:shouldShowOutlineCellForItem: in
 * frameOfOutlineCellAtRow: and drawRow:clipRect:, and call outlineView:willDisplayOutlineCell:forTableColumn:item:
 * uniformly for cell-based outline rows (including nil-column group cells) while skipping it for view-based rows.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface BlankCell : NSTextFieldCell
@end
@implementation BlankCell
- (void) drawWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {}
- (void) drawInteriorWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {}
@end

@interface OutlineShowDelegate : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
    BOOL viewBased;
    BOOL useGroupCell;
    BOOL hideProject;
    NSMutableArray *willDisplayItems;
    NSMutableArray *willDisplayColumns;
    BlankCell *blankCell;
}
@end

@implementation OutlineShowDelegate
- (instancetype) init {
    if ((self = [super init])) {
        hideProject = YES;
        willDisplayItems = [[NSMutableArray alloc] init];
        willDisplayColumns = [[NSMutableArray alloc] init];
        blankCell = [[BlankCell alloc] initTextCell: @""];
    }
    return self;
}
- (void) dealloc {
    [willDisplayItems release];
    [willDisplayColumns release];
    [blankCell release];
    [super dealloc];
}
- (BOOL) respondsToSelector: (SEL) aSelector {
    if (aSelector == @selector(outlineView:viewForTableColumn:item:))
        return viewBased;
    return [super respondsToSelector: aSelector];
}
- (NSInteger) outlineView: (NSOutlineView *) ov numberOfChildrenOfItem: (id) item {
    if (item == nil)
        return 2;
    if ([item isEqual: @"PROJECT"] || [item isEqual: @"Subgroup"])
        return 1;
    return 0;
}
- (id) outlineView: (NSOutlineView *) ov child: (NSInteger) index ofItem: (id) item {
    if (item == nil)
        return index == 0 ? @"PROJECT" : @"Subgroup";
    if ([item isEqual: @"PROJECT"])
        return @"AppTarget";
    return @"LeafFile";
}
- (BOOL) outlineView: (NSOutlineView *) ov isItemExpandable: (id) item {
    return [item isEqual: @"PROJECT"] || [item isEqual: @"Subgroup"];
}
- (id) outlineView: (NSOutlineView *) ov objectValueForTableColumn: (NSTableColumn *) col byItem: (id) item {
    return item;
}
- (BOOL) outlineView: (NSOutlineView *) ov shouldShowOutlineCellForItem: (id) item {
    return !(hideProject && [item isEqual: @"PROJECT"]);
}
- (NSCell *) outlineView: (NSOutlineView *) ov dataCellForTableColumn: (NSTableColumn *) col item: (id) item {
    if (col == nil)
        return (useGroupCell && [item isEqual: @"PROJECT"]) ? blankCell : nil;
    return blankCell;
}
- (NSView *) outlineView: (NSOutlineView *) ov viewForTableColumn: (NSTableColumn *) col item: (id) item {
    NSTextField *tf = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 120, 18)] autorelease];
    [tf setStringValue: [item description]];
    [tf setBordered: NO];
    [tf setDrawsBackground: NO];
    return tf;
}
- (void) outlineView: (NSOutlineView *) ov willDisplayOutlineCell: (id) cell forTableColumn: (NSTableColumn *) col item: (id) item {
    if (item != nil)
        [willDisplayItems addObject: item];
    [willDisplayColumns addObject: col ?: (id)[NSNull null]];
}
@end

static NSOutlineView *makeOutline(NSWindow *win, OutlineShowDelegate *del, BOOL expandInitial) {
    NSOutlineView *ov = [[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 260, 120)];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"main"];
    [col setWidth: 240];
    [ov addTableColumn: col];
    [col release];
    [ov setOutlineTableColumn: col];
    [ov setAutoresizesOutlineColumn: NO];
    [ov setRowSizeStyle: NSTableViewRowSizeStyleCustom];
    [ov setRowHeight: 20];
    [ov setIntercellSpacing: NSMakeSize(2, 2)];
    [ov setSelectionHighlightStyle: NSTableViewSelectionHighlightStyleNone];
    [ov setDataSource: del];
    [ov setDelegate: del];
    [win setContentView: ov];
    [ov reloadData];
    if (expandInitial)
        [ov expandItem: @"PROJECT"];
    [ov layoutSubtreeIfNeeded];
    return ov;
}

static long countNonBackgroundPixelsInRect(NSBitmapImageRep *rep, NSRect viewBounds, NSRect box) {
    double scale = (double)[rep pixelsWide] / NSWidth(viewBounds);
    long x0 = (long)(NSMinX(box) * scale), y0 = (long)(NSMinY(box) * scale);
    long x1 = (long)(NSMaxX(box) * scale), y1 = (long)(NSMaxY(box) * scale);
    long ink = 0;
    NSColor *bg = [rep colorAtX: 0 y: 0];
    for (long y = y0; y < y1; y++)
        for (long x = x0; x < x1; x++)
            if (![[rep colorAtX: x y: y] isEqual: bg])
                ink++;
    return ink;
}

static void clickOutlineAtPoint(NSOutlineView *ov, NSWindow *win, NSPoint viewPt) {
    NSPoint winPt = [ov convertPoint: viewPt toView: nil];
    NSEvent *ev = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                     location: winPt
                                modifierFlags: 0
                                    timestamp: 0
                                 windowNumber: [win windowNumber]
                                      context: nil
                                  eventNumber: 1
                                   clickCount: 1
                                     pressure: 1.0];
    [ov mouseDown: ev];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 260, 120)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO];
        OutlineShowDelegate *del = [[OutlineShowDelegate alloc] init];

        // 1. Cell-based outline view (non-group PROJECT row hides outline cell, Subgroup shows it)
        del->viewBased = NO;
        del->useGroupCell = NO;
        NSOutlineView *ov = makeOutline(win, del, NO);
        CHECK([ov numberOfRows] == 2, "initial rows=%ld, want 2", (long)[ov numberOfRows]);
        CHECK(NSEqualRects([ov frameOfOutlineCellAtRow: 0], NSZeroRect),
              "cell-based hidden row 0 frameOfOutlineCellAtRow should be NSZeroRect, got %s",
              [NSStringFromRect([ov frameOfOutlineCellAtRow: 0]) UTF8String]);
        NSRect shownRect = [ov frameOfOutlineCellAtRow: 1];
        CHECK(!NSIsEmptyRect(shownRect) && NSWidth(shownRect) == 12,
              "cell-based visible row 1 frameOfOutlineCellAtRow expected non-empty 12w, got %s",
              [NSStringFromRect(shownRect) UTF8String]);

        [del->willDisplayItems removeAllObjects];
        [del->willDisplayColumns removeAllObjects];
        NSBitmapImageRep *rep = [ov bitmapImageRepForCachingDisplayInRect: [ov bounds]];
        [ov cacheDisplayInRect: [ov bounds] toBitmapImageRep: rep];
        CHECK(![del->willDisplayItems containsObject: @"PROJECT"],
              "willDisplayOutlineCell called for hidden row PROJECT");
        CHECK([del->willDisplayItems containsObject: @"Subgroup"],
              "willDisplayOutlineCell missing for visible row Subgroup");
        CHECK(![del->willDisplayColumns containsObject: [NSNull null]],
              "willDisplayOutlineCell received nil column");

        // Compare rendered pixels in expected hidden marker box (6,1,12,19) vs shown row 1 marker box
        long hiddenInk = countNonBackgroundPixelsInRect(rep, [ov bounds], NSMakeRect(6, 1, 12, 19));
        long shownInk = countNonBackgroundPixelsInRect(rep, [ov bounds], shownRect);
        CHECK(hiddenInk == 0, "hidden outline cell drew %ld pixels in (6,1,12,19)", hiddenInk);
        CHECK(shownInk > 0, "visible outline cell drew %ld pixels in %s", shownInk, [NSStringFromRect(shownRect) UTF8String]);

        // mouseDown in hidden marker rect must NOT expand PROJECT; clicking Subgroup marker MUST expand it
        clickOutlineAtPoint(ov, win, NSMakePoint(10, 10));
        CHECK(![ov isItemExpanded: @"PROJECT"], "click in hidden row 0 marker area expanded PROJECT");
        clickOutlineAtPoint(ov, win, NSMakePoint(NSMidX(shownRect), NSMidY(shownRect)));
        CHECK([ov isItemExpanded: @"Subgroup"], "click in visible row 1 marker did not expand Subgroup");

        // 2. Nil-column group cell path honours shouldShowOutlineCellForItem: and calls willDisplayOutlineCell:
        [ov collapseItem: @"Subgroup"];
        del->useGroupCell = YES;
        del->hideProject = YES;
        [del->willDisplayItems removeAllObjects];
        rep = [ov bitmapImageRepForCachingDisplayInRect: [ov bounds]];
        [ov cacheDisplayInRect: [ov bounds] toBitmapImageRep: rep];
        CHECK(NSEqualRects([ov frameOfOutlineCellAtRow: 0], NSZeroRect),
              "group row with shouldShowOutlineCell=NO frame must be NSZeroRect");
        CHECK(![del->willDisplayItems containsObject: @"PROJECT"],
              "willDisplayOutlineCell called for hidden group row PROJECT");
        CHECK([del->willDisplayItems containsObject: @"Subgroup"],
              "willDisplayOutlineCell not called on visible row with group cell mode active");

        del->hideProject = NO;
        [del->willDisplayItems removeAllObjects];
        rep = [ov bitmapImageRepForCachingDisplayInRect: [ov bounds]];
        [ov cacheDisplayInRect: [ov bounds] toBitmapImageRep: rep];
        CHECK(!NSIsEmptyRect([ov frameOfOutlineCellAtRow: 0]),
              "visible group row frameOfOutlineCellAtRow should be non-empty");
        CHECK([del->willDisplayItems containsObject: @"PROJECT"],
              "willDisplayOutlineCell not called for visible nil-column group row PROJECT");
        del->hideProject = YES;

        // Hidden / nil outlineTableColumn guards
        NSTableColumn *col = [ov outlineTableColumn];
        [col setHidden: YES];
        CHECK(NSEqualRects([ov frameOfOutlineCellAtRow: 1], NSZeroRect),
              "hidden outline column should yield NSZeroRect");
        [col setHidden: NO];
        [ov setOutlineTableColumn: nil];
        CHECK(NSEqualRects([ov frameOfOutlineCellAtRow: 1], NSZeroRect),
              "nil outline column should yield NSZeroRect");
        [ov release];

        // 3. View-based outline view honours shouldShowOutlineCellForItem: and skips willDisplayOutlineCell:
        del->viewBased = YES;
        del->useGroupCell = NO;
        NSOutlineView *vov = makeOutline(win, del, NO);
        CHECK(NSEqualRects([vov frameOfOutlineCellAtRow: 0], NSZeroRect),
              "view-based hidden row 0 frameOfOutlineCellAtRow should be NSZeroRect");
        CHECK(!NSIsEmptyRect([vov frameOfOutlineCellAtRow: 1]),
              "view-based visible row 1 frameOfOutlineCellAtRow should be non-empty");
        [del->willDisplayItems removeAllObjects];
        rep = [vov bitmapImageRepForCachingDisplayInRect: [vov bounds]];
        [vov cacheDisplayInRect: [vov bounds] toBitmapImageRep: rep];
        CHECK([del->willDisplayItems count] == 0,
              "willDisplayOutlineCell should not be called for view-based outline view (count=%lu)",
              (unsigned long)[del->willDisplayItems count]);
        [vov setDelegate: nil];
        [vov setDataSource: nil];
        [vov release];

        [win release];
        [del release];
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
