// NSView -adjustPageHeightNew:top:bottom:limit: asks the subviews, and a small control that the bottom of a page
// would cut moves to the next page whole. Needs a display (a private Xvfb).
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

@interface FlipView : NSView {
@public
    BOOL flipped;
}
@end
@implementation FlipView
- (BOOL) isFlipped {
    return flipped;
}
@end

@interface PagedView : FlipView {
@public
    // when positive, the view raises the first page itself to this distance from its top before calling super
    CGFloat own;
    NSMutableArray *pages;
}
@end
@implementation PagedView
- (void) adjustPageHeightNew: (CGFloat *) adjusted top: (CGFloat) top bottom: (CGFloat) bottom limit: (CGFloat) limit {
    if (own > 0 && fabs(top - (flipped ? 0 : NSHeight([self bounds]))) < 0.01)
        *adjusted = flipped ? own : NSHeight([self bounds]) - own;
    [super adjustPageHeightNew: adjusted top: top bottom: bottom limit: limit];
}
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

// removes its sibling when it is asked
@interface RemovingView : FlipView {
@public
    NSView *sibling;
}
@end
@implementation RemovingView
- (void) adjustPageHeightNew: (CGFloat *) adjusted top: (CGFloat) top bottom: (CGFloat) bottom limit: (CGFloat) limit {
    [sibling removeFromSuperview];
    sibling = nil;
    [super adjustPageHeightNew: adjusted top: top bottom: bottom limit: limit];
}
@end

static const CGFloat total = 2000;

static PagedView *pagedView(BOOL flipped) {
    PagedView *view = [[[PagedView alloc] initWithFrame: NSMakeRect(0, 0, 200, total)] autorelease];
    view->flipped = flipped;
    view->pages = [NSMutableArray array];
    return view;
}

// Adds child to parent, from and height measured from the visual top of the parent.
static id place(NSView *parent, NSView *child, CGFloat from, CGFloat height) {
    CGFloat y = [parent isFlipped] ? from : NSHeight([parent bounds]) - from - height;
    [child setFrame: NSMakeRect(10, y, 100, height)];
    [parent addSubview: child];
    return child;
}

static NSView *button(NSView *parent, CGFloat from, CGFloat height) {
    return place(parent, [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease], from, height);
}

static FlipView *container(BOOL flipped) {
    FlipView *view = [[[FlipView alloc] initWithFrame: NSZeroRect] autorelease];
    view->flipped = flipped;
    return view;
}

// Prints the view and returns the height of the first page; the next page must start where it ends.
static CGFloat firstHeight(PagedView *view) {
    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent: @"page-subviews.XXXXXX"];
    char dir[1024];
    snprintf(dir, sizeof dir, "%s", [pattern fileSystemRepresentation]);
    if (mkdtemp(dir) == NULL) {
        expect(NO, "temporary directory", view->flipped);
        return -1;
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
    expect([operation runOperation], "the operation ran", view->flipped);
    unlink([path fileSystemRepresentation]);
    rmdir(dir);

    if ([view->pages count] < 2) {
        expect(NO, "several pages", view->flipped);
        return -1;
    }
    NSRect first = [[view->pages objectAtIndex: 0] rectValue];
    NSRect second = [[view->pages objectAtIndex: 1] rectValue];
    // guard: holds before the fix too
    expect(fabs(view->flipped ? NSMaxY(first) - NSMinY(second) : NSMinY(first) - NSMaxY(second)) < 0.01,
           "the second page starts where the first ends", view->flipped);
    return NSHeight(first);
}

#define HEIGHT_IS(view, wanted, what) expect(fabs(firstHeight(view) - (wanted)) < 0.01, what, flipped)

static void test(BOOL flipped) {
    CGFloat h = firstHeight(pagedView(flipped));
    expect(h > 100, "page height", flipped);

    PagedView *view = pagedView(flipped);
    button(view, h - 10, 40);
    HEIGHT_IS(view, h - 10, "a button across the edge");

    view = pagedView(flipped);
    FlipView *outer = place(view, container(!flipped), h - 100, 200);
    FlipView *inner = place(outer, container(flipped), 20, 150);
    button(inner, 70, 40);
    HEIGHT_IS(view, h - 10, "a button in nested views");

    view = pagedView(flipped);
    NSClipView *clip = place(view, [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease], 100, h);
    FlipView *document = container(YES);
    [document setFrame: NSMakeRect(0, 0, 100, 2 * h)];
    [clip setDocumentView: document];
    button(document, h - 80, 40);
    [clip scrollToPoint: NSMakePoint(0, 30)];
    // the button starts 100 + (h - 80) - 30 below the top of the printed view
    HEIGHT_IS(view, h - 10, "a button in a scrolled clip view");

    // the cases marked guard hold before the fix too
    view = pagedView(flipped);
    clip = place(view, [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease], 100, h - 120);
    document = container(YES);
    [document setFrame: NSMakeRect(0, 0, 100, 2 * h)];
    [clip setDocumentView: document];
    button(document, h - 130, 40);
    HEIGHT_IS(view, h, "a button clipped off above the edge"); // guard

    view = pagedView(flipped);
    [button(view, h - 10, 40) setHidden: YES];
    HEIGHT_IS(view, h, "a hidden button"); // guard

    view = pagedView(flipped);
    place(view, container(flipped), h - 10, 40);
    HEIGHT_IS(view, h, "a plain view"); // guard

    view = pagedView(flipped);
    button(view, h / 4, h);
    HEIGHT_IS(view, h, "a control that starts above the limit is cut"); // guard

    view = pagedView(flipped);
    view->own = h - 50;
    button(view, h - 10, 40);
    HEIGHT_IS(view, h - 50, "the edge the view raised itself is not lowered"); // guard

    view = pagedView(flipped);
    NSScrollView *scroll = place(view, [[[NSScrollView alloc] initWithFrame: NSZeroRect] autorelease], h - 100, 200);
    [scroll setHasVerticalScroller: YES];
    expect(![[scroll verticalScroller] isHidden] && NSHeight([[scroll verticalScroller] frame]) > 100,
           "the scroller crosses the edge", flipped);
    HEIGHT_IS(view, h, "a scroller is not a small control"); // guard

    view = pagedView(flipped);
    RemovingView *remover = place(view, [[[RemovingView alloc] initWithFrame: NSZeroRect] autorelease], h - 20, 40);
    remover->sibling = button(view, h - 10, 40);
    HEIGHT_IS(view, h, "a sibling removed by an override"); // guard

    // the second sibling is only cut once the first one has raised the edge
    view = pagedView(flipped);
    button(view, h - 30, 25);
    button(view, h - 10, 40);
    HEIGHT_IS(view, h - 30, "two staggered buttons");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test(YES);
        test(NO);
    }
    printf(failures ? "FAIL appkit-print-page-subviews\n" : "PASS appkit-print-page-subviews\n");
    return failures != 0;
}
