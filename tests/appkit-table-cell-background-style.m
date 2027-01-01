/*
 * Copyright (C) 2026 Darling Team
 *
 * Cell-based NSTableView and NSOutlineView must propagate NSBackgroundStyleEmphasized to prepared
 * data cells (including NSImageCell and nil-column group cells) on selected, emphasized rows and
 * reset to NSBackgroundStyleNormal on unselected rows, unemphasized selections, and highlightStyle None.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface BgStyleSource : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
    BOOL useGroupCell;
    NSInteger groupRow;
    NSTextFieldCell *sharedTextCell;
    NSImageCell *sharedImageCell;
    NSTextFieldCell *groupCell;
    NSInteger lastWillDisplayBgRow[4];
    NSBackgroundStyle lastWillDisplayBg[4];
    NSInteger lastWillDisplayGroupRow;
    NSBackgroundStyle lastWillDisplayGroupBg;
    NSAttributedString *attrTitle;
    NSImage *templateImg;
}
@end

@implementation BgStyleSource
- (instancetype) init {
    if ((self = [super init])) {
        groupRow = -1;
        sharedTextCell = [[NSTextFieldCell alloc] initTextCell: @""];
        sharedImageCell = [[NSImageCell alloc] initImageCell: nil];
        groupCell = [[NSTextFieldCell alloc] initTextCell: @"Group"];
        for (int i = 0; i < 4; i++) {
            lastWillDisplayBgRow[i] = -1;
            lastWillDisplayBg[i] = NSBackgroundStyleNormal;
        }
        lastWillDisplayGroupRow = -1;
        lastWillDisplayGroupBg = NSBackgroundStyleNormal;
        attrTitle = [[NSAttributedString alloc] initWithString: @"Target"
                                                    attributes: @{NSForegroundColorAttributeName: [NSColor labelColor],
                                                                  NSFontAttributeName: [NSFont systemFontOfSize: 13]}];
        templateImg = [[NSImage alloc] initWithSize: NSMakeSize(12, 12)];
        [templateImg setTemplate: YES];
    }
    return self;
}
- (void) dealloc {
    [sharedTextCell release];
    [sharedImageCell release];
    [groupCell release];
    [attrTitle release];
    [templateImg release];
    [super dealloc];
}

// NSTableView
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tv { return 3; }
- (id) tableView: (NSTableView *) tv objectValueForTableColumn: (NSTableColumn *) col row: (NSInteger) row {
    return [[col identifier] isEqual: @"img"] ? (id)templateImg : (id)attrTitle;
}
- (NSCell *) tableView: (NSTableView *) tv dataCellForTableColumn: (NSTableColumn *) col row: (NSInteger) row {
    if (col == nil)
        return (useGroupCell && row == groupRow) ? groupCell : nil;
    return [[col identifier] isEqual: @"img"] ? (NSCell *)sharedImageCell : (NSCell *)sharedTextCell;
}
- (void) tableView: (NSTableView *) tv willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) col row: (NSInteger) row {
    if (col == nil) {
        lastWillDisplayGroupRow = row;
        lastWillDisplayGroupBg = [cell backgroundStyle];
    } else if (row >= 0 && row < 4) {
        lastWillDisplayBgRow[row] = row;
        lastWillDisplayBg[row] = [cell backgroundStyle];
    }
}

// NSOutlineView
- (NSInteger) outlineView: (NSOutlineView *) ov numberOfChildrenOfItem: (id) item {
    return item == nil ? 3 : 0;
}
- (id) outlineView: (NSOutlineView *) ov child: (NSInteger) idx ofItem: (id) item {
    return [NSNumber numberWithInteger: idx];
}
- (BOOL) outlineView: (NSOutlineView *) ov isItemExpandable: (id) item { return NO; }
- (id) outlineView: (NSOutlineView *) ov objectValueForTableColumn: (NSTableColumn *) col byItem: (id) item {
    return (col != nil && [[col identifier] isEqual: @"img"]) ? (id)templateImg : (id)attrTitle;
}
- (NSCell *) outlineView: (NSOutlineView *) ov dataCellForTableColumn: (NSTableColumn *) col item: (id) item {
    if (col == nil)
        return (useGroupCell && [item integerValue] == groupRow) ? groupCell : nil;
    return [[col identifier] isEqual: @"img"] ? (NSCell *)sharedImageCell : (NSCell *)sharedTextCell;
}
- (void) outlineView: (NSOutlineView *) ov willDisplayCell: (id) cell forTableColumn: (NSTableColumn *) col item: (id) item {
    NSInteger row = [item integerValue];
    if (col == nil) {
        lastWillDisplayGroupRow = row;
        lastWillDisplayGroupBg = [cell backgroundStyle];
    } else if (row >= 0 && row < 4) {
        lastWillDisplayBgRow[row] = row;
        lastWillDisplayBg[row] = [cell backgroundStyle];
    }
}
@end

static void spin(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *e = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES];
        if (e != nil)
            [NSApp sendEvent: e];
    }
}

static double brightestCellPixel(NSCell *cell, NSView *controlView) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                       pixelsWide: 100
                                                                       pixelsHigh: 22
                                                                    bitsPerSample: 8
                                                                  samplesPerPixel: 4
                                                                         hasAlpha: YES
                                                                         isPlanar: NO
                                                                   colorSpaceName: NSCalibratedRGBColorSpace
                                                                      bytesPerRow: 0
                                                                     bitsPerPixel: 0] autorelease];
    memset([rep bitmapData], 0, [rep bytesPerRow] * [rep pixelsHigh]);
    NSGraphicsContext *prev = [NSGraphicsContext currentContext];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: ctx];
    [cell drawWithFrame: NSMakeRect(0, 0, 100, 22) inView: controlView];
    [ctx flushGraphics];
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext setCurrentContext: prev];

    double best = 0;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++) {
        for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if ([c alphaComponent] < 0.25)
                continue;
            double m = fmax([c redComponent], fmax([c greenComponent], [c blueComponent]));
            if (m > best)
                best = m;
        }
    }
    return best;
}

static void checkTableKind(BOOL outline, const char *kind) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 260, 160)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered
                                                    defer: NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 260, 160)];
    NSTableView *tv = outline ? [[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 260, 160)]
                              : [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 260, 160)];
    NSTableColumn *cText = [[NSTableColumn alloc] initWithIdentifier: @"txt"];
    [cText setWidth: 160];
    [tv addTableColumn: cText];
    NSTableColumn *cImg = [[NSTableColumn alloc] initWithIdentifier: @"img"];
    [cImg setWidth: 60];
    [tv addTableColumn: cImg];
    if (outline)
        [(NSOutlineView *)tv setOutlineTableColumn: cText];

    BgStyleSource *src = [[BgStyleSource alloc] init];
    [tv setDataSource: src];
    [tv setDelegate: src];
    [scroll setDocumentView: tv];
    [win setContentView: scroll];
    [tv reloadData];
    [win makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    [win makeFirstResponder: tv];
    spin(0.8);
    CHECK([win isKeyWindow] && [win firstResponder] == tv, "%s: table not key first responder", kind);

    [tv selectRowIndexes: [NSIndexSet indexSetWithIndex: 1] byExtendingSelection: NO];
    spin(0.2);

    // 1. Selected emphasized text cell (attributed NSColor labelColor)
    NSCell *c1 = [tv preparedCellAtColumn: 0 row: 1];
    CHECK([c1 backgroundStyle] == NSBackgroundStyleEmphasized,
          "%s: selected text cell backgroundStyle=%ld, want Emphasized (%ld)",
          kind, (long)[c1 backgroundStyle], (long)NSBackgroundStyleEmphasized);
    CHECK(src->lastWillDisplayBgRow[1] == 1 && src->lastWillDisplayBg[1] == NSBackgroundStyleEmphasized,
          "%s: willDisplayCell row 1 saw backgroundStyle=%ld, want Emphasized",
          kind, (long)src->lastWillDisplayBg[1]);
    double light = brightestCellPixel(c1, tv);
    CHECK(light > 0.85, "%s: selected attributed text pixel brightness=%.2f, want > 0.85", kind, light);

    // Unselected row reusing the same cell must reset to Normal
    NSCell *c0 = [tv preparedCellAtColumn: 0 row: 0];
    CHECK([c0 backgroundStyle] == NSBackgroundStyleNormal,
          "%s: unselected text cell backgroundStyle=%ld, want Normal", kind, (long)[c0 backgroundStyle]);
    double dark = brightestCellPixel(c0, tv);
    CHECK(dark < 0.6, "%s: unselected attributed text pixel brightness=%.2f, want < 0.6", kind, dark);

    // Selected vs unselected NSImageCell (does NOT respond to setTextColor:)
    NSCell *img1 = [tv preparedCellAtColumn: 1 row: 1];
    CHECK([img1 backgroundStyle] == NSBackgroundStyleEmphasized,
          "%s: selected image cell backgroundStyle=%ld, want Emphasized", kind, (long)[img1 backgroundStyle]);
    NSCell *img0 = [tv preparedCellAtColumn: 1 row: 0];
    CHECK([img0 backgroundStyle] == NSBackgroundStyleNormal,
          "%s: unselected image cell backgroundStyle=%ld, want Normal", kind, (long)[img0 backgroundStyle]);

    // 2. Resigning first responder clears Emphasized on both text and image cells
    [win makeFirstResponder: nil];
    spin(0.2);
    CHECK([[tv preparedCellAtColumn: 0 row: 1] backgroundStyle] == NSBackgroundStyleNormal,
          "%s: unemphasized text cell should be Normal", kind);
    CHECK([[tv preparedCellAtColumn: 1 row: 1] backgroundStyle] == NSBackgroundStyleNormal,
          "%s: unemphasized image cell should be Normal", kind);

    // 3. SelectionHighlightStyleNone keeps Normal even when table is first responder
    [win makeFirstResponder: tv];
    spin(0.2);
    [tv setSelectionHighlightStyle: NSTableViewSelectionHighlightStyleNone];
    CHECK([[tv preparedCellAtColumn: 0 row: 1] backgroundStyle] == NSBackgroundStyleNormal,
          "%s: HighlightStyleNone text cell should be Normal", kind);
    CHECK([[tv preparedCellAtColumn: 1 row: 1] backgroundStyle] == NSBackgroundStyleNormal,
          "%s: HighlightStyleNone image cell should be Normal", kind);

    // 4. Nil-column group cell receives Emphasized when selected & emphasized, Normal otherwise
    [tv setSelectionHighlightStyle: NSTableViewSelectionHighlightStyleRegular];
    src->useGroupCell = YES;
    src->groupRow = 1;
    src->lastWillDisplayGroupRow = -1;
    NSBitmapImageRep *rep = [tv bitmapImageRepForCachingDisplayInRect: [tv bounds]];
    [tv cacheDisplayInRect: [tv bounds] toBitmapImageRep: rep];
    CHECK(src->lastWillDisplayGroupRow == 1 && src->lastWillDisplayGroupBg == NSBackgroundStyleEmphasized,
          "%s: selected group cell willDisplayCell saw backgroundStyle=%ld, want Emphasized",
          kind, (long)src->lastWillDisplayGroupBg);

    src->groupRow = 0;
    src->lastWillDisplayGroupRow = -1;
    rep = [tv bitmapImageRepForCachingDisplayInRect: [tv bounds]];
    [tv cacheDisplayInRect: [tv bounds] toBitmapImageRep: rep];
    CHECK(src->lastWillDisplayGroupRow == 0 && src->lastWillDisplayGroupBg == NSBackgroundStyleNormal,
          "%s: unselected group cell willDisplayCell saw backgroundStyle=%ld, want Normal",
          kind, (long)src->lastWillDisplayGroupBg);

    [tv setDelegate: nil];
    [tv setDataSource: nil];
    [cText release];
    [cImg release];
    [tv release];
    [scroll release];
    [win release];
    [src release];
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        checkTableKind(NO, "table");
        checkTableKind(YES, "outline");
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
