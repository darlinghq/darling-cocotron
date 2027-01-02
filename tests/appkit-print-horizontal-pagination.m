// Horizontal pagination, Fit/Clip modes, default 0.2 adjust limits, and NSView/NSTableView
// adjustPageWidthNew:left:right:limit:. Needs a display (a private Xvfb).
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

enum { ModeKeep, ModePastLimit, ModePastRight, ModeToLeft, ModeNaN, ModeSliver };

@interface FlipView : NSView { @public BOOL flipped; }
@end
@implementation FlipView
- (BOOL) isFlipped { return flipped; }
@end

@interface WidthPagedView : FlipView {
@public
    int mode, calls;
    BOOL customLimit;
    CGFloat fraction, lefts[64], rights[64], limits[64], lastScaleX, lastScaleY;
    NSMutableArray *pages;
}
@end
@implementation WidthPagedView
- (CGFloat) widthAdjustLimit { return customLimit ? fraction : [super widthAdjustLimit]; }
- (void) adjustPageWidthNew: (CGFloat *) adjusted left: (CGFloat) left right: (CGFloat) right limit: (CGFloat) limit {
    if (calls < 64) {
        lefts[calls] = left;
        rights[calls] = right;
        limits[calls] = limit;
        calls++;
    }
    if (mode == ModePastLimit) *adjusted = limit - 50;
    else if (mode == ModePastRight) *adjusted = right + 100;
    else if (mode == ModeToLeft) *adjusted = left;
    else if (mode == ModeNaN) *adjusted = NAN;
    else if (mode == ModeSliver) *adjusted = left + 0.5;
    else [super adjustPageWidthNew: adjusted left: left right: right limit: limit];
}
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
- (void) drawRect: (NSRect) dirtyRect {
    CGAffineTransform ctm = CGContextGetCTM([[NSGraphicsContext currentContext] graphicsPort]);
    lastScaleX = fabs(ctm.a);
    lastScaleY = fabs(ctm.d);
}
@end

@interface TableSource : NSObject <NSTableViewDataSource>
@end
@implementation TableSource
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table { return 5; }
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) col row: (NSInteger) row {
    return @"cell";
}
@end

@interface PagedTable : NSTableView { @public NSMutableArray *pages; }
@end
@implementation PagedTable
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

static BOOL runPrint(NSView *view, NSPrintingPaginationMode hMode, NSPrintingPaginationMode vMode) {
    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent: @"print-horiz.XXXXXX"];
    char dir[1024];
    snprintf(dir, sizeof dir, "%s", [pattern fileSystemRepresentation]);
    if (mkdtemp(dir) == NULL)
        return NO;
    NSString *path = [[NSString stringWithUTF8String: dir] stringByAppendingPathComponent: @"job.pdf"];
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    [info setPaperSize: NSMakeSize(300, 400)];
    [info setLeftMargin: 0];
    [info setRightMargin: 0];
    [info setTopMargin: 0];
    [info setBottomMargin: 0];
    [info setHorizontalPagination: hMode];
    [info setVerticalPagination: vMode];
    NSPrintOperation *op = [NSPrintOperation printOperationWithView: view printInfo: info];
    [[op printInfo] setJobDisposition: NSPrintSaveJob];
    [[[op printInfo] dictionary] setObject: path forKey: NSPrintSavePath];
    [op setShowsPrintPanel: NO];
    [op setShowsProgressPanel: NO];
    BOOL ran = [op runOperation];
    unlink([path fileSystemRepresentation]);
    rmdir(dir);
    return ran;
}

static WidthPagedView *makeView(CGFloat w, CGFloat h, BOOL flipped) {
    WidthPagedView *v = [[[WidthPagedView alloc] initWithFrame: NSMakeRect(0, 0, w, h)] autorelease];
    v->flipped = flipped;
    v->pages = [NSMutableArray array];
    return v;
}

static CGFloat firstWidth(WidthPagedView *v) {
    return [v->pages count] > 0 ? NSWidth([[v->pages objectAtIndex: 0] rectValue]) : -1;
}

static void testDefaultLimits(void) {
    NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSTextView *tv = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSTableView *tbl = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    expect(fabs([v heightAdjustLimit] - 0.2) < 1e-6 && fabs([v widthAdjustLimit] - 0.2) < 1e-6, "NSView limits == 0.2");
    expect(fabs([tv heightAdjustLimit] - 0.2) < 1e-6 && fabs([tv widthAdjustLimit] - 0.2) < 1e-6, "NSTextView limits == 0.2");
    expect(fabs([tbl heightAdjustLimit] - 0.2) < 1e-6 && fabs([tbl widthAdjustLimit] - 0.2) < 1e-6, "NSTableView limits == 0.2");
}

static void testAutoAndLimits(BOOL flipped) {
    WidthPagedView *v = makeView(800, 1000, flipped);
    v->customLimit = YES;
    v->fraction = 0.25;
    expect(runPrint(v, NSAutoPagination, NSAutoPagination), "auto grid ran");
    CGFloat pw = firstWidth(v), ph = NSHeight([[v->pages objectAtIndex: 0] rectValue]);
    expect(pw > 10 && v->calls > 1 && [v->pages count] >= 6, "multi-row and multi-column grid");

    CGFloat row0Y = NSMinY([[v->pages objectAtIndex: 0] rectValue]), coveredX = 0;
    NSUInteger cols = 0;
    while (cols < [v->pages count] && fabs(NSMinY([[v->pages objectAtIndex: cols] rectValue]) - row0Y) < 0.01) {
        NSRect r = [[v->pages objectAtIndex: cols] rectValue];
        expect(fabs(NSMinX(r) - coveredX) < 0.01, "horizontal pages contiguous");
        coveredX = NSMaxX(r);
        cols++;
    }
    expect(fabs(coveredX - 800) < 0.01, "full width covered");
    expect(cols < [v->pages count] && fabs(NSMinX([[v->pages objectAtIndex: cols] rectValue])) < 0.01,
           "next row wraps to x=0");

    BOOL formula = YES;
    for (int i = 0; i < v->calls; i++)
        formula = formula && fabs(v->limits[i] - MIN(v->lefts[i] + pw - 0.25 * pw, v->rights[i])) < 0.01;
    expect(formula, "width limit formula");

    int modes[] = { ModePastLimit, ModePastRight, ModeToLeft, ModeNaN, ModeSliver, ModePastLimit, ModePastLimit };
    CGFloat fracs[] = { 0.25, 0.25, 1.0, 0.25, 1.0, 2.0, -1.0 };
    CGFloat expected[] = { 0.75 * pw, pw, pw, pw, pw, pw, pw };
    const char *names[] = { "past limit", "past right", "to left", "NaN", "sliver", "fraction > 1", "fraction < 0" };
    for (int i = 0; i < 7; i++) {
        WidthPagedView *t = makeView(800, ph, flipped);
        t->customLimit = YES;
        t->mode = modes[i];
        t->fraction = fracs[i];
        runPrint(t, NSAutoPagination, NSAutoPagination);
        expect(fabs(firstWidth(t) - expected[i]) < 0.01, names[i]);
    }
}

static void testClipAndFit(void) {
    WidthPagedView *ref = makeView(800, 1000, YES);
    runPrint(ref, NSAutoPagination, NSAutoPagination);
    CGFloat pw = NSWidth([[ref->pages objectAtIndex: 0] rectValue]);
    CGFloat ph = NSHeight([[ref->pages objectAtIndex: 0] rectValue]);

    WidthPagedView *hc = makeView(800, 1000, YES);
    expect(runPrint(hc, NSClipPagination, NSAutoPagination) && [hc->pages count] > 1, "horizontal clip ran");
    BOOL clipOK = YES;
    for (NSValue *val in hc->pages) {
        NSRect r = [val rectValue];
        if (fabs(NSMinX(r)) > 0.01 || fabs(NSWidth(r) - pw) > 0.01) clipOK = NO;
    }
    expect(clipOK, "horizontal clip produces 1 column of width pw");

    WidthPagedView *vc = makeView(800, 1000, YES);
    expect(runPrint(vc, NSAutoPagination, NSClipPagination) && [vc->pages count] > 1, "vertical clip ran");
    expect(fabs(NSHeight([[vc->pages objectAtIndex: 0] rectValue]) - ph) < 0.01, "vertical clip height == ph");

    WidthPagedView *vcu = makeView(800, 1000, NO);
    expect(runPrint(vcu, NSAutoPagination, NSClipPagination) && [vcu->pages count] > 1, "unflipped vertical clip ran");
    NSRect vcuR = [[vcu->pages objectAtIndex: 0] rectValue];
    expect(fabs(NSMinY(vcuR) - (1000.0 - ph)) < 0.01 && fabs(NSHeight(vcuR) - ph) < 0.01,
           "unflipped vertical clip takes top strip y = maxY - ph");

    WidthPagedView *hf = makeView(800, 2500, YES);
    expect(runPrint(hf, NSFitPagination, NSAutoPagination) && [hf->pages count] > 1,
           "horizontal fit with tall view spans multiple vertical pages");
    expect(fabs(NSWidth([[hf->pages objectAtIndex: 0] rectValue]) - 800) < 0.01, "horizontal fit covers full width");
    expect(fabs(hf->lastScaleX - pw / 800.0) < 0.01, "horizontal fit scales down CTM");

    WidthPagedView *bf = makeView(800, 1600, YES);
    expect(runPrint(bf, NSFitPagination, NSFitPagination) && [bf->pages count] == 1, "both fit produces 1 page");
    CGFloat fitScale = MIN(pw / 800.0, ph / 1600.0);
    expect(fabs(bf->lastScaleX - fitScale) < 0.01 && fabs(bf->lastScaleY - fitScale) < 0.01, "both fit preserves aspect");

    WidthPagedView *sm = makeView(100, 100, YES);
    expect(runPrint(sm, NSFitPagination, NSFitPagination) && [sm->pages count] == 1 &&
           fabs(sm->lastScaleX - 1.0) < 0.01, "fit never scales up");
}

static void testSubviewWidth(BOOL flipped) {
    WidthPagedView *ref = makeView(1200, 200, flipped);
    runPrint(ref, NSAutoPagination, NSAutoPagination);
    CGFloat w = firstWidth(ref);

    WidthPagedView *v = makeView(1200, 200, flipped);
    [v addSubview: [[[NSButton alloc] initWithFrame: NSMakeRect(w - 10, 20, 40, 30)] autorelease]];
    runPrint(v, NSAutoPagination, NSAutoPagination);
    expect(fabs(firstWidth(v) - (w - 10)) < 0.01, "button across right edge nudges left");
    expect([v->pages count] >= 2 && fabs(NSMinX([[v->pages objectAtIndex: 1] rectValue]) - (w - 10)) < 0.01,
           "second column starts at nudged edge");

    v = makeView(1200, 200, flipped);
    NSClipView *clip = [[[NSClipView alloc] initWithFrame: NSMakeRect(100, 0, w, 200)] autorelease];
    FlipView *doc = [[[FlipView alloc] initWithFrame: NSMakeRect(0, 0, 2 * w, 200)] autorelease];
    doc->flipped = YES;
    [clip setDocumentView: doc];
    [doc addSubview: [[[NSButton alloc] initWithFrame: NSMakeRect(w - 80, 20, 40, 30)] autorelease]];
    [clip scrollToPoint: NSMakePoint(30, 0)];
    [v addSubview: clip];
    runPrint(v, NSAutoPagination, NSAutoPagination);
    expect(fabs(firstWidth(v) - (w - 10)) < 0.01, "button in scrolled clip view nudges left");

    v = makeView(1200, 200, flipped);
    NSButton *hidden = [[[NSButton alloc] initWithFrame: NSMakeRect(w - 10, 20, 40, 30)] autorelease];
    [hidden setHidden: YES];
    [v addSubview: hidden];
    [v addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(w - 10, 60, 40, 30)] autorelease]];
    runPrint(v, NSAutoPagination, NSAutoPagination);
    expect(fabs(firstWidth(v) - w) < 0.01, "hidden button and plain view do not nudge");

    v = makeView(1200, 200, flipped);
    [v addSubview: [[[NSButton alloc] initWithFrame: NSMakeRect(w - 30, 20, 25, 30)] autorelease]];
    [v addSubview: [[[NSButton alloc] initWithFrame: NSMakeRect(w - 10, 60, 40, 30)] autorelease]];
    runPrint(v, NSAutoPagination, NSAutoPagination);
    expect(fabs(firstWidth(v) - (w - 30)) < 0.01, "staggered buttons nudge to fixed point");
}

static void testTableColumns(void) {
    TableSource *src = [[[TableSource alloc] init] autorelease];
    PagedTable *table = [[[PagedTable alloc] initWithFrame: NSMakeRect(0, 0, 100, 200)] autorelease];
    table->pages = [NSMutableArray array];
    [table setIntercellSpacing: NSMakeSize(4, 2)];
    CGFloat widths[] = { 32, 44, 36, 40, 30, 42, 34, 46, 38, 32, 44, 36, 40, 34, 42 };
    for (int i = 0; i < 15; i++) {
        NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier:
                [NSString stringWithFormat: @"c%d", i]] autorelease];
        [col setWidth: widths[i]];
        if (i == 4) [col setHidden: YES];
        [table addTableColumn: col];
    }
    [table setDataSource: src];
    [table reloadData];
    [table setFrameSize: NSMakeSize(NSMaxX([table rectOfColumn: 14]), 200)];

    expect(runPrint(table, NSAutoPagination, NSAutoPagination) && [table->pages count] >= 2, "table spans columns");
    BOOL whole = YES, contiguous = YES;
    for (NSUInteger p = 0; p + 1 < [table->pages count]; p++) {
        CGFloat edge = NSMaxX([[table->pages objectAtIndex: p] rectValue]);
        contiguous = contiguous && fabs(edge - NSMinX([[table->pages objectAtIndex: p + 1] rectValue])) < 0.01;
        for (NSInteger c = 0; c < [table numberOfColumns]; c++) {
            NSRect cr = [table rectOfColumn: c];
            if (!NSIsEmptyRect(cr) && NSMinX(cr) < edge - 0.01 && NSMaxX(cr) > edge + 0.01)
                whole = NO;
        }
    }
    expect(whole, "no table column is cut at horizontal page break");
    expect(contiguous, "table horizontal pages are contiguous");

    [table setFrameSize: NSMakeSize(NSMidX([table rectOfColumn: 3]), 200)];
    table->pages = [NSMutableArray array];
    expect(runPrint(table, NSAutoPagination, NSAutoPagination) && [table->pages count] == 1,
           "narrow table ending inside column is 1 page");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testDefaultLimits();
        testAutoAndLimits(YES);
        testAutoAndLimits(NO);
        testClipAndFit();
        testSubviewWidth(YES);
        testSubviewWidth(NO);
        testTableColumns();
    }
    printf(failures ? "FAIL appkit-print-horizontal-pagination\n" : "PASS appkit-print-horizontal-pagination\n");
    return failures != 0;
}
