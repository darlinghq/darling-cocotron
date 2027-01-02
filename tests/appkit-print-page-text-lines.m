// The bottom of a page does not cut a line of an NSTextView, also when the text view is a subview of the printed
// view. Needs a display (a private Xvfb).
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what, BOOL nested) {
    if (!ok) {
        printf("FAIL: %s (%s)\n", what, nested ? "in a plain view" : "printed text view");
        failures++;
    }
}

static NSMutableArray *pages;

@interface PagedView : NSView
@end
@implementation PagedView
- (BOOL) isFlipped {
    return YES;
}
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

@interface PagedTextView : NSTextView
@end
@implementation PagedTextView
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

static BOOL print(NSView *view) {
    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent: @"page-text.XXXXXX"];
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
    NSPrintOperation *operation = [NSPrintOperation printOperationWithView: view printInfo: info];
    [[operation printInfo] setJobDisposition: NSPrintSaveJob];
    [[[operation printInfo] dictionary] setObject: path forKey: NSPrintSavePath];
    [operation setShowsPrintPanel: NO];
    [operation setShowsProgressPanel: NO];
    BOOL ran = [operation runOperation];
    unlink([path fileSystemRepresentation]);
    rmdir(dir);
    return ran;
}

static NSTextView *filledTextView(void) {
    NSTextView *text = [[[PagedTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [text setTextContainerInset: NSMakeSize(10, 7)];
    for (int i = 0; i < 90; i++) {
        NSFont *font = [NSFont systemFontOfSize: 11 + 6 * (i % 3)];
        NSDictionary *attributes = [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName];
        [[text textStorage] appendAttributedString: [[[NSAttributedString alloc]
                initWithString: [NSString stringWithFormat: @"line %d\n", i]
                    attributes: attributes] autorelease]];
    }
    NSLayoutManager *layoutManager = [text layoutManager];
    [layoutManager ensureLayoutForTextContainer: [text textContainer]];
    return text;
}

// The view ends inside a line, past the middle of the 400 point page: the end is not moved to another page.
static void testEndInsideLine(void) {
    NSTextView *text = filledTextView();
    NSLayoutManager *layoutManager = [text layoutManager];
    CGFloat origin = [text textContainerOrigin].y;
    NSRange glyphs = [layoutManager glyphRangeForBoundingRect: NSMakeRect(0, 300 - origin, 200, 1)
                                              inTextContainer: [text textContainer]];
    NSRect line = [layoutManager lineFragmentRectForGlyphAtIndex: glyphs.location effectiveRange: NULL];
    [text setVerticallyResizable: NO];
    [text setFrameSize: NSMakeSize(200, NSMidY(line) + origin)];

    pages = [NSMutableArray array];
    expect(print(text), "the operation ran", NO);
    expect([pages count] == 1, "one page for a view that ends inside a line", NO); // guard
}

static void test(BOOL nested) {
    NSTextView *text = filledTextView();
    NSLayoutManager *layoutManager = [text layoutManager];
    CGFloat height = NSMaxY([layoutManager usedRectForTextContainer: [text textContainer]]) + 14;
    [text setFrameSize: NSMakeSize(200, height)];

    NSView *printed = text;
    CGFloat offset = 0;
    if (nested) {
        offset = 5;
        printed = [[[PagedView alloc] initWithFrame: NSMakeRect(0, 0, 200, height + offset)] autorelease];
        [text setFrameOrigin: NSMakePoint(0, offset)];
        [printed addSubview: text];
    }
    pages = [NSMutableArray array];
    expect(print(printed), "the operation ran", nested);
    expect([pages count] > 2, "several pages", nested);

    CGFloat top = [text textContainerOrigin].y + offset;
    BOOL whole = YES, contiguous = YES;
    for (NSUInteger page = 0; page + 1 < [pages count]; page++) {
        CGFloat edge = NSMaxY([[pages objectAtIndex: page] rectValue]);
        contiguous = contiguous && fabs(edge - NSMinY([[pages objectAtIndex: page + 1] rectValue])) < 0.01;
        for (NSUInteger glyph = 0; glyph < [layoutManager numberOfGlyphs];) {
            NSRange line = NSMakeRange(glyph, 1);
            NSRect rect = [layoutManager lineFragmentRectForGlyphAtIndex: glyph effectiveRange: &line];
            if (NSMinY(rect) + top < edge - 0.01 && NSMaxY(rect) + top > edge + 0.01)
                whole = NO;
            glyph = MAX(NSMaxRange(line), glyph + 1);
        }
    }
    expect(whole, "no line is cut", nested);
    // guard: holds before the fix too
    expect(contiguous, "each page starts where the one before ends", nested);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test(NO);
        test(YES);
        testEndInsideLine();
    }
    printf(failures ? "FAIL appkit-print-page-text-lines\n" : "PASS appkit-print-page-text-lines\n");
    return failures != 0;
}
