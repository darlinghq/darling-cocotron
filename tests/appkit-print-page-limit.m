// The bottom edge of a page that a view adjusts itself (NSView -adjustPageHeightNew:top:bottom:limit:): the
// limit is the proposed bottom raised by heightAdjustLimit of the page, and an edge past the limit is replaced
// by the limit. An edge below the proposed one, not a number, or leaving less than a point is not used.
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what, BOOL flipped) {
    if (!ok) {
        printf("FAIL: %s (%s view)\n", what, flipped ? "flipped" : "unflipped");
        failures++;
    }
}

enum { Keep, PastLimit, PastBottom, ToTop, NotANumber, Sliver };

@interface PagedView : NSView {
@public
    BOOL flipped;
    int mode;
    CGFloat fraction;
    int calls;
    CGFloat tops[64], bottoms[64], limits[64];
    NSMutableArray *pages;
}
@end

@implementation PagedView
- (BOOL) isFlipped {
    return flipped;
}
- (CGFloat) heightAdjustLimit {
    return fraction;
}
- (void) adjustPageHeightNew: (CGFloat *) adjusted top: (CGFloat) top bottom: (CGFloat) bottom limit: (CGFloat) limit {
    CGFloat down = flipped ? 1 : -1;

    if (calls < 64) {
        tops[calls] = top;
        bottoms[calls] = bottom;
        limits[calls] = limit;
        calls++;
    }
    if (mode == PastLimit)
        *adjusted = limit - down * 50;
    else if (mode == PastBottom)
        *adjusted = bottom + down * 100;
    else if (mode == ToTop)
        *adjusted = top;
    else if (mode == NotANumber)
        *adjusted = NAN;
    else if (mode == Sliver)
        *adjusted = top + down * 0.5;
}
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

static PagedView *print(BOOL flipped, int mode, CGFloat fraction) {
    PagedView *view = [[[PagedView alloc] initWithFrame: NSMakeRect(0, 0, 200, 2000)] autorelease];
    view->flipped = flipped;
    view->mode = mode;
    view->fraction = fraction;
    view->pages = [NSMutableArray array];

    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent: @"page-limit.XXXXXX"];
    char dir[1024];
    snprintf(dir, sizeof dir, "%s", [pattern fileSystemRepresentation]);
    if (mkdtemp(dir) == NULL) {
        expect(NO, "temporary directory", flipped);
        return view;
    }
    NSString *path = [[NSString stringWithUTF8String: dir] stringByAppendingPathComponent: @"job.pdf"];
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    [info setPaperSize: NSMakeSize(300, 400)];
    [info setLeftMargin: 0];
    [info setRightMargin: 0];
    [info setTopMargin: 0];
    [info setBottomMargin: 0];
    NSPrintOperation *operation = [NSPrintOperation printOperationWithView: view printInfo: info];
    [[operation printInfo] setJobDisposition: NSPrintSaveJob];
    [[[operation printInfo] dictionary] setObject: path forKey: NSPrintSavePath];
    [operation setShowsPrintPanel: NO];
    [operation setShowsProgressPanel: NO];
    expect([operation runOperation], "the operation ran", flipped);
    unlink([path fileSystemRepresentation]);
    rmdir(dir);
    return view;
}

static CGFloat firstHeight(PagedView *view) {
    return [view->pages count] > 0 ? NSHeight([[view->pages objectAtIndex: 0] rectValue]) : -1;
}

static void test(BOOL flipped) {
    PagedView *view = print(flipped, Keep, 0.25);
    CGFloat height = firstHeight(view), down = flipped ? 1 : -1;
    expect(height > 10 && view->calls > 1, "several pages", flipped);

    BOOL formula = YES, within = YES;
    for (int i = 0; i < view->calls; i++) {
        CGFloat proposed = view->tops[i] + down * height;
        CGFloat wanted = proposed - down * 0.25 * height;
        if (down * (wanted - view->bottoms[i]) > 0)
            wanted = view->bottoms[i];
        formula = formula && fabs(view->limits[i] - wanted) < 0.01;
        within = within && down * (view->limits[i] - view->bottoms[i]) <= 0.01;
    }
    expect(formula, "the limit is a quarter of the page above the proposed bottom", flipped);
    expect(within, "the limit is not past the proposed bottom, on the last page too", flipped);

    expect(fabs(firstHeight(print(flipped, PastLimit, 0.25)) - 0.75 * height) < 0.01, "an edge past the limit", flipped);
    expect(fabs(firstHeight(print(flipped, PastBottom, 0.25)) - height) < 0.01, "an edge below the proposed one", flipped);
    expect(fabs(firstHeight(print(flipped, ToTop, 1)) - height) < 0.01, "an edge at the top", flipped);
    expect(fabs(firstHeight(print(flipped, NotANumber, 0.25)) - height) < 0.01, "an edge that is not a number", flipped);
    expect(fabs(firstHeight(print(flipped, Sliver, 1)) - height) < 0.01, "half a point of progress", flipped);
    expect(fabs(firstHeight(print(flipped, PastLimit, 2)) - height) < 0.01, "a fraction above 1 counts as 1", flipped);
    expect(fabs(firstHeight(print(flipped, PastLimit, -1)) - height) < 0.01, "a fraction below 0 counts as 0", flipped);
}

int main(void) {
    @autoreleasepool {
        test(YES);
        test(NO);
    }
    printf(failures ? "FAIL appkit-print-page-limit\n" : "PASS appkit-print-page-limit\n");
    return failures != 0;
}
