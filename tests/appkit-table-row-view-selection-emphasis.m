/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test verifying that view-based NSTableView selection drawing
 * honors each NSTableRowView's isSelected, isEmphasized,
 * selectionHighlightStyle, and custom drawSelectionInRect: override, and that
 * NSTableRowView state setters invalidate the owning NSTableView.
 *
 * Source: public NSTableRowView and NSTableView documentation (emphasized,
 * selectionHighlightStyle, drawSelectionInRect:).
 *
 * Needs a display.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int gFailures = 0;

static void expect(BOOL cond, const char *msg)
{
    printf("%s %s\n", cond ? "PASS" : "FAIL", msg);
    if (!cond)
        gFailures++;
}

static NSBitmapImageRep *bitmapRepOnePixelPerPoint(NSRect rect)
{
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                   pixelsWide:(NSInteger)ceil(NSWidth(rect))
                                                   pixelsHigh:(NSInteger)ceil(NSHeight(rect))
                                                bitsPerSample:8
                                              samplesPerPixel:4
                                                     hasAlpha:YES
                                                     isPlanar:NO
                                               colorSpaceName:NSDeviceRGBColorSpace
                                                  bytesPerRow:0
                                                 bitsPerPixel:0] autorelease];
}

static BOOL isRGB(NSColor *color, int r, int g, int b, int tolerance)
{
    if (color == nil)
        return NO;
    NSColor *s = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (s == nil)
        return NO;
    return abs((int)lround([s redComponent] * 255.0) - r) <= tolerance &&
           abs((int)lround([s greenComponent] * 255.0) - g) <= tolerance &&
           abs((int)lround([s blueComponent] * 255.0) - b) <= tolerance;
}

static void spin(double seconds)
{
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny
                                        untilDate:until
                                           inMode:NSDefaultRunLoopMode
                                          dequeue:YES];
        if (e != nil)
            [NSApp sendEvent:e];
    }
}

static NSColor *sampleRowPixel(NSTableView *table, NSScrollView *sv, NSWindow *w, NSInteger row, CGFloat xInTable)
{
    spin(0.15);
    [w displayIfNeeded];
    NSBitmapImageRep *rep = bitmapRepOnePixelPerPoint([sv bounds]);
    [sv cacheDisplayInRect:[sv bounds] toBitmapImageRep:rep];
    NSRect r = [sv convertRect:[table rectOfRow:row] fromView:table];
    NSPoint pt = [sv convertPoint:NSMakePoint(xInTable, NSMidY([table rectOfRow:row])) fromView:table];
    NSInteger py = (NSInteger)([sv isFlipped] ? pt.y : [sv bounds].size.height - NSMidY(r));
    return [rep colorAtX:(NSInteger)pt.x y:py];
}

static BOOL sampleLayerCenterPixel(CALayer *layer, int width, int height, unsigned char rgba[4])
{
    id contents = [layer contents];
    if (contents == nil || CFGetTypeID((CFTypeRef)contents) != CGImageGetTypeID())
        return NO;

    CGImageRef cgImg = (CGImageRef)contents;
    size_t w = CGImageGetWidth(cgImg);
    size_t h = CGImageGetHeight(cgImg);
    if (w == 0 || h == 0)
        return NO;

    unsigned char *px = calloc((size_t)width * (size_t)height, 4);
    if (px == NULL)
        return NO;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, width, height, 8, width * 4, cs,
                                             kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (ctx == NULL) {
        free(px);
        return NO;
    }

    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), cgImg);
    CGContextRelease(ctx);

    unsigned char *p = px + ((height / 2) * width + (width - 20)) * 4;
    memcpy(rgba, p, 4);
    free(px);
    return YES;
}

@interface AlwaysEmphasizedRowView : NSTableRowView
@end
@implementation AlwaysEmphasizedRowView
- (BOOL)isEmphasized {
    return YES;
}
@end

@interface InsetGreenRowView : NSTableRowView
@end
@implementation InsetGreenRowView
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    NSRect inner = NSInsetRect([self bounds], 40, 0);
    [[NSColor colorWithCalibratedRed:0.0 green:0.8 blue:0.0 alpha:1.0] setFill];
    NSRectFill(inner);
}
@end

enum {
    kModeAlwaysEmphasized = 0,
    kModeRowHighlightNone = 1,
    kModeCustomDrawSelection = 2,
    kModePlainRow = 3
};

@interface TestTableSource : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, assign) int mode;
@end

@implementation TestTableSource
@synthesize mode = _mode;

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return 1;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    NSTableCellView *cell = [[[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 260, 22)] autorelease];
    NSTextField *tf = [NSTextField labelWithString:@"Item"];
    [tf setFrame:NSMakeRect(4, 2, 60, 18)];
    [cell addSubview:tf];
    [cell setTextField:tf];
    return cell;
}

- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row {
    NSRect f = NSMakeRect(0, 0, 260, 22);
    if (_mode == kModeAlwaysEmphasized) {
        return [[[AlwaysEmphasizedRowView alloc] initWithFrame:f] autorelease];
    } else if (_mode == kModeRowHighlightNone) {
        NSTableRowView *rv = [[[NSTableRowView alloc] initWithFrame:f] autorelease];
        [rv setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleNone];
        return rv;
    } else if (_mode == kModeCustomDrawSelection) {
        return [[[InsetGreenRowView alloc] initWithFrame:f] autorelease];
    }
    return [[[NSTableRowView alloc] initWithFrame:f] autorelease];
}
@end

static NSTableView *buildTableInScroll(NSScrollView **outScroll, TestTableSource *source, NSRect frame)
{
    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame:frame] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)] autorelease];
    NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier:@"col"] autorelease];
    [col setWidth:frame.size.width];
    [table addTableColumn:col];
    [table setHeaderView:nil];
    [table setRowHeight:22];
    [table setIntercellSpacing:NSZeroSize];
    [table setDataSource:source];
    [table setDelegate:source];
    [sv setDocumentView:table];
    [table reloadData];
    if (outScroll)
        *outScroll = sv;
    return table;
}

int main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSWindow *window = [[NSWindow alloc]
                initWithContentRect:NSMakeRect(100, 100, 320, 220)
                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing:NSBackingStoreBuffered
                              defer:NO];

        NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 320, 220)] autorelease];
        [window setContentView:root];

        NSTextField *searchField = [[[NSTextField alloc] initWithFrame:NSMakeRect(10, 180, 260, 24)] autorelease];
        [root addSubview:searchField];

        TestTableSource *source = [[[TestTableSource alloc] init] autorelease];
        NSScrollView *sv = nil;
        NSTableView *table = buildTableInScroll(&sv, source, NSMakeRect(10, 40, 260, 120));
        [root addSubview:sv];

        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        spin(0.8);
        expect([window isKeyWindow], "window became key");

        // Case 1: NSTableRowView.isEmphasized == YES while table is NOT firstResponder
        [source setMode:kModeAlwaysEmphasized];
        [table reloadData];
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [window makeFirstResponder:searchField];
        expect([window firstResponder] != table, "table is not first responder in Case 1");

        NSColor *c1 = sampleRowPixel(table, sv, window, 0, 200.0);
        expect(isRGB(c1, 0, 99, 225, 12),
               "emphasized NSTableRowView draws blue selection even when table is not firstResponder");

        // Case 2: per-row selectionHighlightStyle == NSTableViewSelectionHighlightStyleNone
        [source setMode:kModeRowHighlightNone];
        [table reloadData];
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [window makeFirstResponder:table];

        NSColor *c2 = sampleRowPixel(table, sv, window, 0, 200.0);
        expect(isRGB(c2, 255, 255, 255, 12),
               "rowView selectionHighlightStyle None suppresses selection fill even when table is firstResponder");

        // Case 3: custom NSTableRowView drawSelectionInRect: suppresses table default blue fill
        [source setMode:kModeCustomDrawSelection];
        [table reloadData];
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [window makeFirstResponder:table];

        NSColor *c3Right = sampleRowPixel(table, sv, window, 0, 240.0);
        NSColor *c3Center = sampleRowPixel(table, sv, window, 0, 150.0);
        expect(isRGB(c3Right, 255, 255, 255, 12),
               "custom drawSelectionInRect leaves right inset unpainted by table default highlight");
        NSColor *c3s = [c3Center colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        expect(c3s != nil && [c3s greenComponent] > 0.7 && [c3s redComponent] < 0.15 && [c3s blueComponent] < 0.15,
               "custom drawSelectionInRect paints inset green selection");

        // Case 4: layer-backed table/row invalidates owning NSTableView on [rowView setEmphasized:YES]
        NSScrollView *svLayer = nil;
        TestTableSource *layerSource = [[[TestTableSource alloc] init] autorelease];
        [layerSource setMode:kModePlainRow];
        NSTableView *layerTable = buildTableInScroll(&svLayer, layerSource, NSMakeRect(10, 10, 260, 22));
        [layerTable setWantsLayer:YES];
        [root addSubview:svLayer];

        [layerTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [window makeFirstResponder:searchField];
        spin(0.3);
        [window displayIfNeeded];

        NSTableRowView *rv = [layerTable rowViewAtRow:0 makeIfNecessary:YES];
        expect(rv != nil && [rv layer] != nil, "layer-backed table gives rowView a backing layer");

        unsigned char rgbaBefore[4] = {0, 0, 0, 0};
        BOOL gotBefore = sampleLayerCenterPixel([layerTable layer], 260, 22, rgbaBefore);
        expect(gotBefore && abs((int)rgbaBefore[0] - 220) <= 15 &&
                   abs((int)rgbaBefore[1] - 220) <= 15 && abs((int)rgbaBefore[2] - 220) <= 15,
               "layer-backed table starts with unemphasized gray highlight");

        [layerTable setNeedsDisplay:NO];
        [rv setEmphasized:YES];
        expect([layerTable needsDisplay],
               "[rowView setEmphasized:YES] marks owning layer-backed NSTableView needsDisplay");

        [window displayIfNeeded];
        unsigned char rgbaAfter[4] = {0, 0, 0, 0};
        BOOL gotAfter = sampleLayerCenterPixel([layerTable layer], 260, 22, rgbaAfter);
        expect(gotAfter && rgbaAfter[0] <= 20 && rgbaAfter[1] >= 75 && rgbaAfter[1] <= 125 && rgbaAfter[2] >= 200,
               "layer-backed table layer contents redraw blue after [rowView setEmphasized:YES]");

        [window close];
    }
    printf("%s\n", gFailures ? "FAIL" : "PASS");
    return gFailures ? 1 : 0;
}
