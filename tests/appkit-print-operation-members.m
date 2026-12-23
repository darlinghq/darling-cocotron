// Copyright (C) 2026 Lubos Dolezel
//
// The pages NSPrintOperation prints (pageOrder, pageRange, the selection of the print info), the delivery of
// its result and the end of the operation. No display connection is needed.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int checks, failures;
#define CHECK(cond, msg) do { checks++; if (!(cond)) { printf("FAIL: line %d: %s\n", __LINE__, msg); failures++; } } while (0)

// What the view saw while it was printed
static NSMutableString *drawn;
static NSMutableString *calls; // r: UncountedView was asked for a page, d: a page was drawn
static NSRange rangeAtBegin, rangeAtDraw;
static int documentsEnded;

@interface RecordingView : NSView {
@public
    BOOL _raises;
}
@end
@implementation RecordingView
- (void) beginDocument {
    [super beginDocument];
    rangeAtBegin = [[NSPrintOperation currentOperation] pageRange];
}
- (void) endDocument {
    documentsEnded++;
    [super endDocument];
}
- (void) drawRect: (NSRect) rect {
    NSPrintOperation *operation = [NSPrintOperation currentOperation];
    rangeAtDraw = [operation pageRange];
    [drawn appendFormat: @"%d ", (int) [operation currentPage]];
    [calls appendFormat: @"d%d ", (int) [operation currentPage]];
    if (_raises)
        [NSException raise: @"RecordingViewException" format: @"raised while drawing"];
}
@end

// Pages 2, 3 and 4
@interface PagedView : RecordingView
@end
@implementation PagedView
- (BOOL) knowsPageRange: (NSRange *) range {
    *range = NSMakeRange(2, 3);
    return YES;
}
- (NSRect) rectForPage: (NSInteger) page {
    return NSMakeRect(0, (page - 2) * 100, 100, 100);
}
@end

// Pages 1 to 3 of a view that does not tell how many it has
@interface UncountedView : RecordingView
@end
@implementation UncountedView
- (BOOL) knowsPageRange: (NSRange *) range {
    *range = NSMakeRange(1, NSIntegerMax);
    return YES;
}
- (NSRect) rectForPage: (NSInteger) page {
    [calls appendFormat: @"r%d ", (int) page];
    return page >= 1 && page <= 3 ? NSMakeRect(0, (page - 1) * 100, 100, 100) : NSZeroRect;
}
@end

// Runs other operations while its first page is drawn, and records what is left of its own
@interface NestingView : PagedView {
@public
    int _kept, _pages;
}
@end
@implementation NestingView
- (void) drawRect: (NSRect) rect {
    NSPrintOperation *operation = [NSPrintOperation currentOperation];

    if (_pages++ == 0) {
        NSRect inside = NSMakeRect(0, 0, 10, 10);
        RecordingView *raising = [[[RecordingView alloc] initWithFrame: inside] autorelease];
        NSMutableString *outerDrawn = drawn;

        raising->_raises = YES;
        drawn = [NSMutableString string];
        [self dataWithEPSInsideRect: inside];
        [[[[RecordingView alloc] initWithFrame: inside] autorelease] dataWithPDFInsideRect: inside];
        @try {
            [raising dataWithPDFInsideRect: inside];
        } @catch (NSException *exception) {
        }
        drawn = outerDrawn;
    }
    if ([NSPrintOperation currentOperation] == operation && operation != nil && [self canDraw])
        _kept++;
}
@end

// Runs its own operation again while its first page is drawn
@interface SelfRunningView : PagedView {
@public
    int _pages, _refused;
}
@end
@implementation SelfRunningView
- (void) drawRect: (NSRect) rect {
    NSPrintOperation *operation = [NSPrintOperation currentOperation];

    if (_pages++ == 0 && ![operation runOperation] &&
        NSEqualRanges([operation pageRange], NSMakeRange(2, 3)) && [NSPrintOperation currentOperation] == operation)
        _refused++;
}
@end

// Reports pages 1 to 3 but has no rectangle for page 2
@interface GapView : UncountedView
@end
@implementation GapView
- (BOOL) knowsPageRange: (NSRange *) range {
    *range = NSMakeRange(1, 3);
    return YES;
}
- (NSRect) rectForPage: (NSInteger) page {
    return page == 2 ? NSZeroRect : [super rectForPage: page];
}
@end

@interface CountingOperation : NSPrintOperation
@end
static int delivered, cleanedUp;
@implementation CountingOperation
- (BOOL) deliverResult {
    delivered++;
    return [super deliverResult];
}
- (void) cleanUpOperation {
    cleanedUp++;
    [super cleanUpOperation];
}
@end

static NSString *directory;

// A printing operation that saves its job, without panels
static NSPrintOperation *saving(Class class, NSView *view) {
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    NSPrintOperation *operation = [class printOperationWithView: view printInfo: info];

    [[operation printInfo] setJobDisposition: NSPrintSaveJob];
    [[[operation printInfo] dictionary] setObject: [directory stringByAppendingPathComponent: @"job.pdf"]
                                           forKey: NSPrintSavePath];
    [operation setShowsPrintPanel: NO];
    [operation setShowsProgressPanel: NO];
    return operation;
}

static BOOL run(NSPrintOperation *operation) {
    drawn = [NSMutableString string];
    calls = [NSMutableString string];
    delivered = cleanedUp = documentsEnded = 0;
    return [operation runOperation];
}

static size_t pagesInFile(void) {
    NSURL *url = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: @"job.pdf"]];
    CGPDFDocumentRef document = CGPDFDocumentCreateWithURL((CFURLRef) url);
    size_t count = document ? CGPDFDocumentGetNumberOfPages(document) : 0;

    CGPDFDocumentRelease(document);
    unlink([[url path] fileSystemRepresentation]);
    return count;
}

static void select_pages(NSPrintOperation *operation, int first, int last) {
    NSMutableDictionary *dictionary = [[operation printInfo] dictionary];

    [dictionary setObject: [NSNumber numberWithBool: NO] forKey: NSPrintAllPages];
    [dictionary setObject: [NSNumber numberWithInt: first] forKey: NSPrintFirstPage];
    [dictionary setObject: [NSNumber numberWithInt: last] forKey: NSPrintLastPage];
}

// NSPrintAllPages NO with a first page and no last page; first 0 sets neither
static void select_from(NSPrintOperation *operation, int first) {
    NSMutableDictionary *dictionary = [[operation printInfo] dictionary];

    [dictionary setObject: [NSNumber numberWithBool: NO] forKey: NSPrintAllPages];
    if (first > 0)
        [dictionary setObject: [NSNumber numberWithInt: first] forKey: NSPrintFirstPage];
}

static NSGraphicsContext *bitmap_context(void) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: 8
                                                                     pixelsHigh: 8
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSCalibratedRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];

    return [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
}

int main(void) {
    @autoreleasepool {
        char name[] = "/tmp/appkit-print-operation-members.XXXXXX";
        if (mkdtemp(name) == NULL) {
            printf("FAIL: temporary directory\n");
            return 1;
        }
        directory = [NSString stringWithUTF8String: name];

        NSView *paged = [[[PagedView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        NSPrintOperation *operation = saving([CountingOperation class], paged);

        // what macOS 26.7.3 has before a run
        NSDictionary *selection = [[operation printInfo] dictionary];
        CHECK([[selection objectForKey: NSPrintAllPages] boolValue], "all pages by default");
        CHECK([[selection objectForKey: NSPrintFirstPage] intValue] == 1, "default first page");
        CHECK([[selection objectForKey: NSPrintLastPage] intValue] == INT_MAX, "default last page");
        CHECK([operation pageOrder] == NSAscendingPageOrder, "initial page order");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(2, 3)), "page range before the run");
        CHECK(![operation canSpawnSeparateThread], "initial canSpawnSeparateThread");
        operation.canSpawnSeparateThread = YES;
        CHECK(operation.canSpawnSeparateThread, "canSpawnSeparateThread is kept");
        CHECK(operation.preferredRenderingQuality == NSPrintRenderingQualityBest, "rendering quality");
        CHECK(![operation deliverResult], "nothing to deliver before the run");

        CHECK(run(operation), "ascending run");
        CHECK([drawn isEqualToString: @"2 3 4 "], "pages in ascending order");
        CHECK(NSEqualRanges(rangeAtDraw, NSMakeRange(2, 3)), "page range while drawing");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(2, 3)), "page range after the run");
        CHECK(delivered == 1 && cleanedUp == 1, "delivered and cleaned up once");
        CHECK(documentsEnded == 1, "document ended once");
        CHECK([NSPrintOperation currentOperation] == nil, "no current operation after the run");
        CHECK(pagesInFile() == 3, "three pages in the file");

        operation = saving([NSPrintOperation class], paged);
        operation.pageOrder = NSDescendingPageOrder;
        CHECK(operation.pageOrder == NSDescendingPageOrder, "page order is kept");
        CHECK(run(operation), "descending run");
        CHECK([drawn isEqualToString: @"4 3 2 "], "pages in descending order");
        CHECK(pagesInFile() == 3, "three pages in the file");

        operation = saving([NSPrintOperation class], paged);
        select_pages(operation, 3, 9);
        CHECK(run(operation), "selection run");
        CHECK([drawn isEqualToString: @"3 4 "], "selected pages that the view has");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(2, 3)), "a selection leaves the page range");
        CHECK(pagesInFile() == 2, "two pages in the file");

        // a view that is paginated automatically: three pages high
        NSView *tall = [[[RecordingView alloc] initWithFrame: NSMakeRect(0, 0, 400, 2000)] autorelease];
        operation = saving([NSPrintOperation class], tall);
        operation.pageOrder = NSDescendingPageOrder;
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(1, 3)), "automatic pages before the run");
        CHECK(run(operation), "automatic pagination run");
        CHECK(NSEqualRanges(rangeAtBegin, NSMakeRange(1, 3)), "automatic pages at the start");
        CHECK([[[[operation printInfo] dictionary] objectForKey: NSPrintLastPage] intValue] == INT_MAX, "the run leaves the last page");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(1, 3)), "page range of automatic pagination");
        CHECK([drawn isEqualToString: @"3 2 1 "], "automatic pages in descending order");
        CHECK(pagesInFile() == 3, "three pages in the file");

        operation = saving([NSPrintOperation class], tall);
        select_pages(operation, 2, 2);
        CHECK(run(operation), "selected automatic page run");
        CHECK([drawn isEqualToString: @"2 "], "only the selected automatic page");
        CHECK(pagesInFile() == 1, "one page in the file");

        operation = saving([NSPrintOperation class], tall);
        select_from(operation, 2);
        CHECK(run(operation), "selection without a last page");
        CHECK([drawn isEqualToString: @"2 3 "], "automatic pages from the first selected one");
        CHECK(pagesInFile() == 2, "two pages in the file");

        operation = saving([NSPrintOperation class], tall);
        select_from(operation, 0);
        CHECK(run(operation), "selection without first and last page");
        CHECK([drawn isEqualToString: @"1 2 3 "], "every automatic page");
        CHECK(pagesInFile() == 3, "three pages in the file");

        // a page without room for the view: pagination ends
        NSPrintInfo *noPaper = [[[NSPrintInfo alloc] init] autorelease];
        [noPaper setPaperSize: NSZeroSize];
        [noPaper setTopMargin: 0];
        [noPaper setBottomMargin: 0];
        CHECK([[NSPrintOperation printOperationWithView: tall printInfo: noPaper] pageRange].length == 1,
              "one page without a paper size");

        NSView *uncounted = [[[UncountedView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        operation = saving([NSPrintOperation class], uncounted);
        CHECK(run(operation), "uncounted ascending run");
        CHECK(NSEqualRanges(rangeAtDraw, NSMakeRange(1, NSIntegerMax)), "uncounted pages while drawing");
        CHECK([drawn isEqualToString: @"1 2 3 "], "uncounted pages in ascending order");
        CHECK([calls isEqualToString: @"r1 d1 r2 d2 r3 d3 r4 "], "each page is asked for before it is drawn");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(1, 3)), "counted page range");
        CHECK(pagesInFile() == 3, "three pages in the file");

        operation = saving([NSPrintOperation class], uncounted);
        operation.pageOrder = NSDescendingPageOrder;
        CHECK(run(operation), "uncounted descending run");
        CHECK([drawn isEqualToString: @"3 2 1 "], "uncounted pages in descending order");
        CHECK(pagesInFile() == 3, "three pages in the file");

        operation = saving([NSPrintOperation class], uncounted);
        select_from(operation, 2);
        CHECK(run(operation), "uncounted selection run");
        CHECK([drawn isEqualToString: @"2 3 "], "uncounted pages from the first selected one");
        CHECK(pagesInFile() == 2, "two pages in the file");

        NSView *gap = [[[GapView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        operation = saving([NSPrintOperation class], gap);
        CHECK(run(operation), "run with an empty page");
        CHECK([drawn isEqualToString: @"1 "], "an empty page ends the job");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(1, 3)), "the reported pages stay");
        CHECK(pagesInFile() == 1, "one page in the file");

        // the context and the states saved by the caller survive a job
        NSGraphicsContext *outer = bitmap_context(), *inner = bitmap_context();
        [NSGraphicsContext setCurrentContext: outer];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: inner];
        CHECK(run(saving([NSPrintOperation class], paged)), "run inside a bitmap context");
        CHECK([NSGraphicsContext currentContext] == inner, "current context after the run");
        pagesInFile();

        RecordingView *raisingPDF = [[[RecordingView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        raisingPDF->_raises = YES;
        BOOL raisedPDF = NO;
        @try {
            run([NSPrintOperation PDFOperationWithView: raisingPDF
                                            insideRect: NSMakeRect(0, 0, 100, 100)
                                                toData: [NSMutableData data]]);
        } @catch (NSException *exception) {
            raisedPDF = [[exception name] isEqualToString: @"RecordingViewException"];
        }
        CHECK(raisedPDF, "the exception of a PDF operation reaches the caller");
        CHECK([NSGraphicsContext currentContext] == inner, "current context after the exception");
        [NSGraphicsContext restoreGraphicsState];
        CHECK([NSGraphicsContext currentContext] == outer, "the caller's saved state is on top");
        [NSGraphicsContext setCurrentContext: nil];

        RecordingView *raising = [[[PagedView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        raising->_raises = YES;
        operation = saving([CountingOperation class], raising);
        BOOL raised = NO;
        @try {
            run(operation);
        } @catch (NSException *exception) {
            raised = [[exception name] isEqualToString: @"RecordingViewException"];
        }
        CHECK(raised, "the exception reaches the caller");
        CHECK(delivered == 0 && cleanedUp == 1, "cleaned up, nothing delivered");
        CHECK(documentsEnded == 1, "document ended after the exception");
        CHECK([NSPrintOperation currentOperation] == nil, "no current operation after the exception");
        pagesInFile();
        CHECK(run(saving([NSPrintOperation class], paged)), "the next operation runs");
        CHECK(pagesInFile() == 3, "three pages in the file");

        NestingView *nesting = [[[NestingView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        CHECK(run(saving([NSPrintOperation class], nesting)), "run with operations inside it");
        CHECK(nesting->_pages == 3 && nesting->_kept == 3, "the outer operation stays current on every page");
        CHECK([NSPrintOperation currentOperation] == nil, "no current operation after nested runs");
        CHECK(pagesInFile() == 3, "nested runs add no pages");

        // one that the application set as current is not running, and no run leaves it current
        operation = saving([NSPrintOperation class], paged);
        [NSPrintOperation setCurrentOperation: operation];
        CHECK(run(operation), "run of the operation set as current");
        CHECK([NSPrintOperation currentOperation] == nil, "no current operation after it");
        pagesInFile();

        SelfRunningView *again = [[[SelfRunningView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
        CHECK(run(saving([NSPrintOperation class], again)), "run that tries to run itself");
        CHECK(again->_refused == 1 && again->_pages == 3, "the second run is refused and changes nothing");
        CHECK([NSPrintOperation currentOperation] == nil, "no current operation after the refused run");
        CHECK(pagesInFile() == 3, "three pages in the file");

        NSString *missing = [directory stringByAppendingPathComponent: @"missing/job.pdf"];
        NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
        operation = [NSPrintOperation PDFOperationWithView: paged
                                                insideRect: NSMakeRect(0, 0, 100, 100)
                                                    toPath: missing
                                                 printInfo: info];
        CHECK(!run(operation), "a file that cannot be written is a failure");
        CHECK(NSEqualRanges([operation pageRange], NSMakeRange(2, 3)), "the pages of the view for a rectangle");
        CHECK([drawn isEqualToString: @"0 "], "no current page for a rectangle");

        rmdir(name);
    }
    if (checks != 82) {
        printf("FAIL appkit-print-operation-members: %d checks ran, 82 expected\n", checks);
        return 1;
    }
    printf("%s appkit-print-operation-members\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
