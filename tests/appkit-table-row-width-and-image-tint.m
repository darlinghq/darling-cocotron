/*
 * Guest test: NSTableView rows span the full table width (rectOfRow:,
 * rowAtPoint:, rowsInRect:, NSTableRowView) and NSImageCell draws template
 * images in solid white on NSBackgroundStyleEmphasized regardless of
 * contentTintColor or enabled state, dimming disabled non-emphasized images.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures;
static int g_checks;

#define CHECK(cond, fmt, ...) do { \
    g_checks++; \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__); \
        g_failures++; \
    } \
} while (0)

typedef struct {
    CGFloat r, g, b, a;
} Pixel;

@interface TableWidthSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSInteger rowCount;
}
@end

@implementation TableWidthSource

- (id)init {
    self = [super init];
    if (self)
        rowCount = 3;
    return self;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return rowCount;
}

- (NSView *)tableView:(NSTableView *)tableView
   viewForTableColumn:(NSTableColumn *)tableColumn
                  row:(NSInteger)row {
    NSTableCellView *cellView = [[[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)] autorelease];
    return cellView;
}

@end

static NSImage *redSquareImage(BOOL isTemplate) {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    [image lockFocus];
    [[NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1] set];
    NSRectFill(NSMakeRect(2, 2, 12, 12));
    [image unlockFocus];
    [image setTemplate:isTemplate];
    return [image autorelease];
}

static Pixel sampleCenter(NSView *view) {
    NSRect bounds = [view bounds];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:bounds];
    [view cacheDisplayInRect:bounds toBitmapImageRep:rep];
    CGFloat sx = [rep pixelsWide] / NSWidth(bounds);
    CGFloat sy = [rep pixelsHigh] / NSHeight(bounds);
    NSInteger x = (NSInteger)(NSMidX(bounds) * sx);
    NSInteger y = (NSInteger)(NSMidY(bounds) * sy);
    NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    Pixel p = {[c redComponent], [c greenComponent], [c blueComponent], [c alphaComponent]};
    return p;
}

static void testTableRowWidth(void) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 420, 220)
                                                styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [win setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 400, 172)];
    [scroll setHasVerticalScroller:NO];
    [scroll setHasHorizontalScroller:NO];

    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 400, 172)];
    [table setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
    [table setIntercellSpacing:NSMakeSize(3, 2)];
    [table setRowHeight:20.0];

    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"c0"];
    [col setWidth:100.0];
    [table addTableColumn:col];
    [col release];

    TableWidthSource *src = [[TableWidthSource alloc] init];
    [table setDataSource:src];
    [table setDelegate:src];
    [scroll setDocumentView:table];
    [[win contentView] addSubview:scroll];
    [table reloadData];

    NSTableRowView *rowView = [table rowViewAtRow:0 makeIfNecessary:YES];
    NSRect rowRect = [table rectOfRow:0];
    CHECK(fabs(NSWidth(rowRect) - 400.0) < 0.5,
          "rectOfRow:0 width=%.1f want 400", (double)NSWidth(rowRect));
    CHECK(rowView != nil && fabs(NSWidth([rowView frame]) - 400.0) < 0.5,
          "rowView width=%.1f want 400", (double)(rowView ? NSWidth([rowView frame]) : -1.0));
    CHECK([table rowAtPoint:NSMakePoint(250, 10)] == 0,
          "rowAtPoint(250,10)=%ld want 0", (long)[table rowAtPoint:NSMakePoint(250, 10)]);
    CHECK([table rowAtPoint:NSMakePoint(399, 10)] == 0,
          "rowAtPoint(399,10)=%ld want 0", (long)[table rowAtPoint:NSMakePoint(399, 10)]);
    CHECK([table rowAtPoint:NSMakePoint(400, 10)] == -1,
          "rowAtPoint(400,10)=%ld want -1", (long)[table rowAtPoint:NSMakePoint(400, 10)]);
    NSRange hit = [table rowsInRect:NSMakeRect(250, 0, 10, 20)];
    CHECK(NSEqualRanges(hit, NSMakeRange(0, 1)),
          "rowsInRect(250,0,10,20)={%lu,%lu} want {0,1}",
          (unsigned long)hit.location, (unsigned long)hit.length);

    /* Shrinking the scroll view must shrink the table and row width too, including for a 0-row table. */
    [scroll setFrameSize:NSMakeSize(250, 172)];
    [table tile];
    NSRect shrunkRect = [table rectOfRow:0];
    CHECK(fabs(NSWidth(shrunkRect) - 250.0) < 0.5,
          "after shrink rectOfRow:0 width=%.1f want 250", (double)NSWidth(shrunkRect));

    [scroll setFrameSize:NSMakeSize(320, 172)];
    [table tile];
    src->rowCount = 0;
    [table reloadData];
    [scroll setFrameSize:NSMakeSize(250, 172)];
    [table tile];
    CHECK(fabs(NSWidth([table frame]) - 250.0) < 0.5,
          "0-row after shrink table width=%.1f want 250", (double)NSWidth([table frame]));

    /* Standalone table wider than its column (P19 Part A Case 3 shape). */
    NSTableView *standalone = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 160, 70)];
    [standalone setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
    [standalone setIntercellSpacing:NSMakeSize(0, 0)];
    [standalone setRowHeight:20.0];
    NSTableColumn *scol = [[NSTableColumn alloc] initWithIdentifier:@"s0"];
    [scol setWidth:100.0];
    [standalone addTableColumn:scol];
    [scol release];
    src->rowCount = 2;
    [standalone setDataSource:src];
    [standalone reloadData];
    CHECK(fabs(NSWidth([standalone rectOfRow:0]) - 100.0) < 0.5,
          "standalone reloadData rectOfRow:0 width=%.1f want 100", (double)NSWidth([standalone rectOfRow:0]));
    CHECK([standalone rowAtPoint:NSMakePoint(99, 10)] == 0,
          "standalone rowAtPoint(99,10)=%ld want 0", (long)[standalone rowAtPoint:NSMakePoint(99, 10)]);
    CHECK([standalone rowAtPoint:NSMakePoint(100, 10)] == -1,
          "standalone rowAtPoint(100,10)=%ld want -1", (long)[standalone rowAtPoint:NSMakePoint(100, 10)]);
    [standalone setFrameSize:NSMakeSize(160, 70)];
    CHECK(fabs(NSWidth([standalone rectOfRow:0]) - 160.0) < 0.5,
          "standalone widened rectOfRow:0 width=%.1f want 160", (double)NSWidth([standalone rectOfRow:0]));
    CHECK([standalone rowAtPoint:NSMakePoint(120, 10)] == 0,
          "standalone rowAtPoint(120,10)=%ld want 0", (long)[standalone rowAtPoint:NSMakePoint(120, 10)]);
    CHECK([standalone rowAtPoint:NSMakePoint(160, 10)] == -1,
          "standalone rowAtPoint(160,10)=%ld want -1", (long)[standalone rowAtPoint:NSMakePoint(160, 10)]);
    [standalone release];

    [win close];
    [win release];
    [scroll release];
    [table release];
    [src release];
}

static void testImageCellTint(void) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 120, 120)
                                                styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [win setReleasedWhenClosed:NO];
    [win setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
    NSImage *tmpl = redSquareImage(YES);
    NSImage *plain = redSquareImage(NO);
    NSColor *blue = [NSColor colorWithCalibratedRed:0 green:0 blue:1 alpha:1];

    NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(10, 10, 24, 24)];
    [iv setImage:tmpl];
    [iv setImageScaling:NSImageScaleNone];
    [[win contentView] addSubview:iv];

    [[iv cell] setBackgroundStyle:NSBackgroundStyleNormal];
    [iv setContentTintColor:nil];
    [iv setEnabled:YES];
    Pixel p = sampleCenter(iv);
    CHECK(p.r < 0.1 && p.g < 0.1 && p.b < 0.1 && fabs(p.a - 0.5) < 0.15,
          "Aqua Normal nil enabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setEnabled:NO];
    p = sampleCenter(iv);
    CHECK(p.r < 0.1 && p.g < 0.1 && p.b < 0.1 && fabs(p.a - 0.25) < 0.15,
          "Aqua Normal nil disabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setContentTintColor:blue];
    [iv setEnabled:YES];
    p = sampleCenter(iv);
    CHECK(p.r < 0.1 && p.g < 0.1 && p.b > 0.85 && p.a > 0.9,
          "Aqua Normal blue enabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setEnabled:NO];
    p = sampleCenter(iv);
    CHECK(p.r < 0.15 && p.g < 0.15 && p.b > 0.8 && fabs(p.a - 0.5) < 0.15,
          "Aqua Normal blue disabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [[iv cell] setBackgroundStyle:NSBackgroundStyleEmphasized];
    [iv setContentTintColor:nil];
    [iv setEnabled:YES];
    p = sampleCenter(iv);
    CHECK(p.r > 0.9 && p.g > 0.9 && p.b > 0.9 && p.a > 0.9,
          "Aqua Emphasized nil enabled want white: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setContentTintColor:blue];
    [iv setEnabled:YES];
    p = sampleCenter(iv);
    CHECK(p.r > 0.9 && p.g > 0.9 && p.b > 0.9 && p.a > 0.9,
          "Aqua Emphasized blue enabled want white: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setEnabled:NO];
    p = sampleCenter(iv);
    CHECK(p.r > 0.9 && p.g > 0.9 && p.b > 0.9 && p.a > 0.9,
          "Aqua Emphasized blue disabled want white: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    /* Non-template image stays untinted even on Emphasized background */
    [iv setEnabled:YES];
    [iv setImage:plain];
    p = sampleCenter(iv);
    CHECK(p.r > 0.9 && p.g < 0.1 && p.b < 0.1 && p.a > 0.9,
          "Emphasized non-template want red: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);
    [iv setImage:tmpl];

    /* DarkAqua coverage (Normal nil/blue enabled/disabled, Emphasized blue) */
    [win setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]];
    [[iv cell] setBackgroundStyle:NSBackgroundStyleNormal];
    [iv setContentTintColor:nil];
    [iv setEnabled:YES];
    p = sampleCenter(iv);
    CHECK(p.r > 0.45 && p.g > 0.45 && p.b > 0.45 && fabs(p.a - 0.5) < 0.2,
          "DarkAqua Normal nil enabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setEnabled:NO];
    p = sampleCenter(iv);
    CHECK(p.r > 0.15 && fabs(p.a - 0.25) < 0.15,
          "DarkAqua Normal nil disabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setContentTintColor:blue];
    [iv setEnabled:YES];
    p = sampleCenter(iv);
    CHECK(p.r < 0.1 && p.g < 0.1 && p.b > 0.85 && p.a > 0.9,
          "DarkAqua Normal blue enabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [iv setEnabled:NO];
    p = sampleCenter(iv);
    CHECK(p.r < 0.15 && p.g < 0.15 && p.b > 0.8 && fabs(p.a - 0.5) < 0.15,
          "DarkAqua Normal blue disabled: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [[iv cell] setBackgroundStyle:NSBackgroundStyleEmphasized];
    [iv setEnabled:YES];
    p = sampleCenter(iv);
    CHECK(p.r > 0.9 && p.g > 0.9 && p.b > 0.9 && p.a > 0.9,
          "DarkAqua Emphasized blue enabled want white: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [win setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
    [[iv cell] setBackgroundStyle:NSBackgroundStyleNormal];
    CHECK([[iv cell] backgroundStyle] == NSBackgroundStyleNormal, "expected Normal reset");
    [iv removeFromSuperview];

    /* End-to-end table row -> cell view -> tinted template image view */
    NSTableRowView *rowView = [[NSTableRowView alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)];
    NSTableCellView *cellView = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)];
    [iv setFrame:NSMakeRect(2, 0, 24, 24)];
    [cellView setImageView:iv];
    [cellView addSubview:iv];
    [rowView addSubview:cellView];
    [rowView setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleRegular];
    [rowView setSelected:YES];
    [rowView setEmphasized:YES];
    [[win contentView] addSubview:rowView];

    CHECK([[iv cell] backgroundStyle] == NSBackgroundStyleEmphasized,
          "row->cell->imageView backgroundStyle=%ld want 1",
          (long)[[iv cell] backgroundStyle]);
    p = sampleCenter(iv);
    CHECK(p.r > 0.9 && p.g > 0.9 && p.b > 0.9 && p.a > 0.9,
          "row->cell->imageView want white: (%.2f,%.2f,%.2f,a%.2f)", p.r, p.g, p.b, p.a);

    [rowView release];
    [cellView release];
    [iv release];
    [win close];
    [win release];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    testTableRowWidth();
    testImageCellTint();

    if (g_failures == 0) {
        printf("ALL PASSED (%d checks)\n", g_checks);
    } else {
        printf("FAILED %d of %d checks\n", g_failures, g_checks);
    }
    [pool release];
    return g_failures ? 1 : 0;
}
