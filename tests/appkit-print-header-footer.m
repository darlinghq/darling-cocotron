// NSView printing headers and footers: -pageHeader, -pageFooter, NSPrintHeaderAndFooter
// in NSPrintInfo / NSUserDefaults, margin clipping, and landscape page size.
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

@interface HeaderFooterView : NSView {
@public
    int pageCount;
    int headerCalls;
    int footerCalls;
    BOOL ownBorder;
    NSSize borderSize;
    NSMutableArray *headers;
    NSMutableArray *footers;
}
@end

@implementation HeaderFooterView

- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    if (self != nil) {
        pageCount = 2;
        headers = [[NSMutableArray alloc] init];
        footers = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void) dealloc {
    [headers release];
    [footers release];
    [super dealloc];
}

- (BOOL) knowsPageRange: (NSRangePointer) range {
    *range = NSMakeRange(1, (NSUInteger) pageCount);
    return YES;
}

- (NSRect) rectForPage: (NSInteger) page {
    return NSMakeRect(0, 0, 100, 100);
}

// The header and footer are AppKit's page border: without the call of super there are none.
- (void) drawPageBorderWithSize: (NSSize) size {
    borderSize = size;
    if (!ownBorder)
        [super drawPageBorderWithSize: size];
}

- (NSAttributedString *) pageHeader {
    headerCalls++;
    NSAttributedString *result = [super pageHeader];
    [headers addObject: result != nil ? [result string] : @""];
    return result;
}

- (NSAttributedString *) pageFooter {
    footerCalls++;
    NSAttributedString *result = [super pageFooter];
    [footers addObject: result != nil ? [result string] : @""];
    return result;
}

- (void) drawRect: (NSRect) dirtyRect {
    // Leave content area blank so any ink there proves margin overflow.
}

@end

typedef struct {
    int pages;
    int width;
    int height;
    int topInk;
    int middleInk;
    int bottomInk;
} PageScan;

static PageScan scanPDF(NSString *path, int pageIndex, int topMargin, int bottomMargin) {
    PageScan scan = { 0, 0, 0, 0, 0, 0 };
    NSURL *url = [NSURL fileURLWithPath: path];
    CGPDFDocumentRef doc = CGPDFDocumentCreateWithURL((CFURLRef) url);
    if (doc == NULL)
        return scan;

    scan.pages = (int) CGPDFDocumentGetNumberOfPages(doc);
    CGPDFPageRef page = CGPDFDocumentGetPage(doc, (size_t) pageIndex);
    if (page == NULL) {
        CGPDFDocumentRelease(doc);
        return scan;
    }

    CGRect box = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);
    int w = (int) ceil(box.size.width);
    int h = (int) ceil(box.size.height);
    scan.width = w;
    scan.height = h;
    if (w <= 0 || h <= 0) {
        CGPDFDocumentRelease(doc);
        return scan;
    }

    size_t stride = (size_t) w * 4;
    unsigned char *pixels = malloc(stride * (size_t) h);
    if (pixels == NULL) {
        CGPDFDocumentRelease(doc);
        return scan;
    }
    memset(pixels, 255, stride * (size_t) h);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, (size_t) w, (size_t) h, 8, stride, space,
                                             (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    if (ctx != NULL) {
        CGContextDrawPDFPage(ctx, page);
        CGContextRelease(ctx);
    }
    CGColorSpaceRelease(space);

    // Bitmap row 0 is the top of the page; row h - 1 is the bottom.
    for (int row = 0; row < h; row++) {
        for (int col = 0; col < w; col++) {
            const unsigned char *p = pixels + (size_t) row * stride + (size_t) col * 4;
            if (p[0] < 240 || p[1] < 240 || p[2] < 240) {
                if (row < topMargin)
                    scan.topInk++;
                else if (row >= h - bottomMargin)
                    scan.bottomInk++;
                else
                    scan.middleInk++;
            }
        }
    }

    free(pixels);
    CGPDFDocumentRelease(doc);
    return scan;
}

static BOOL runPrint(HeaderFooterView *view, NSPrintInfo *info, NSString *jobTitle, NSString *path) {
    view->headerCalls = 0;
    view->footerCalls = 0;
    [view->headers removeAllObjects];
    [view->footers removeAllObjects];

    NSPrintOperation *op = [NSPrintOperation printOperationWithView: view printInfo: info];
    [[op printInfo] setJobDisposition: NSPrintSaveJob];
    [[[op printInfo] dictionary] setObject: path forKey: NSPrintSavePath];
    if (jobTitle != nil)
        [op setJobTitle: jobTitle];
    [op setShowsPrintPanel: NO];
    [op setShowsProgressPanel: NO];
    return [op runOperation];
}

static NSPrintInfo *makePrintInfo(NSSize paper, CGFloat top, CGFloat bottom, NSPrintingOrientation orientation) {
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    [info setPaperSize: paper];
    [info setOrientation: orientation];
    [info setLeftMargin: 36];
    [info setRightMargin: 36];
    [info setTopMargin: top];
    [info setBottomMargin: bottom];
    return info;
}

int main(void) {
    @autoreleasepool {
        NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent: @"print-hf.XXXXXX"];
        char dir[1024];
        snprintf(dir, sizeof dir, "%s", [pattern fileSystemRepresentation]);
        CHECK(mkdtemp(dir) != NULL, "temporary directory");
        NSString *path = [[NSString stringWithUTF8String: dir] stringByAppendingPathComponent: @"job.pdf"];

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults removeObjectForKey: NSPrintHeaderAndFooter];

        HeaderFooterView *view = [[[HeaderFooterView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];

        // 1. Default off: pageHeader/pageFooter not called, no ink in margins.
        NSPrintInfo *info = makePrintInfo(NSMakeSize(300, 400), 36, 36, NSPortraitOrientation);
        CHECK(runPrint(view, info, @"Default Off", path), "default-off operation ran");
        CHECK(view->headerCalls == 0 && view->footerCalls == 0, "default off does not call pageHeader/pageFooter");
        PageScan off1 = scanPDF(path, 1, 36, 36);
        CHECK(off1.pages == 2, "default off produces 2 pages");
        CHECK(off1.topInk == 0 && off1.bottomInk == 0 && off1.middleInk == 0, "default off draws no margin ink");

        // 2. Enabled via NSPrintInfo dictionary: called once per page, ink in top/bottom margins only.
        info = makePrintInfo(NSMakeSize(300, 400), 36, 36, NSPortraitOrientation);
        [[info dictionary] setObject: [NSNumber numberWithBool: YES] forKey: NSPrintHeaderAndFooter];
        CHECK(runPrint(view, info, @"Quarterly Report", path), "printInfo-enabled operation ran");
        CHECK(view->headerCalls == 2 && view->footerCalls == 2, "pageHeader/pageFooter called once per page");
        CHECK([view->headers count] == 2 &&
              [[view->headers objectAtIndex: 0] hasPrefix: @"Quarterly Report\t"],
              "default pageHeader is the job title, a tab and the date");
        CHECK([view->footers count] == 2 &&
              [[view->footers objectAtIndex: 0] hasSuffix: @"\tPage 1 of 2"] &&
              [[view->footers objectAtIndex: 1] hasSuffix: @"\tPage 2 of 2"],
              "default pageFooter includes page number");
        for (int p = 1; p <= 2; p++) {
            PageScan s = scanPDF(path, p, 36, 36);
            CHECK(s.pages == 2 && s.topInk > 0 && s.bottomInk > 0 && s.middleInk == 0,
                  "enabled page has ink in top and bottom margins only");
        }

        // The same with a scaling factor, which is not theirs, and nothing for a view with a border of its own
        PageScan full = scanPDF(path, 1, 36, 36);
        [info setScalingFactor: 0.5];
        CHECK(runPrint(view, info, @"Quarterly Report", path), "scaled operation ran");
        PageScan half = scanPDF(path, 1, 36, 36);
        CHECK(abs(half.topInk - full.topInk) * 4 < full.topInk && abs(half.bottomInk - full.bottomInk) * 4 < full.bottomInk &&
              half.middleInk == 0, "the scaling factor does not change the header and footer");
        [info setScalingFactor: 1];
        view->ownBorder = YES;
        CHECK(runPrint(view, info, @"Quarterly Report", path), "operation with an own border ran");
        PageScan own = scanPDF(path, 1, 36, 36);
        CHECK(view->headerCalls == 0 && view->footerCalls == 0 && own.topInk == 0 && own.bottomInk == 0,
              "a border without super has no header and footer");
        view->ownBorder = NO;

        // 3. Enabled via NSUserDefaults when absent from NSPrintInfo, overridden to NO by NSPrintInfo.
        [defaults setBool: YES forKey: NSPrintHeaderAndFooter];
        info = makePrintInfo(NSMakeSize(300, 400), 36, 36, NSPortraitOrientation);
        CHECK(runPrint(view, info, @"Defaults On", path), "defaults-enabled operation ran");
        CHECK(view->headerCalls == 2 && view->footerCalls == 2, "NSUserDefaults enables pageHeader/pageFooter");
        PageScan defOn = scanPDF(path, 1, 36, 36);
        CHECK(defOn.topInk > 0 && defOn.bottomInk > 0 && defOn.middleInk == 0, "defaults-enabled draws margin ink");

        info = makePrintInfo(NSMakeSize(300, 400), 36, 36, NSPortraitOrientation);
        [[info dictionary] setObject: [NSNumber numberWithBool: NO] forKey: NSPrintHeaderAndFooter];
        CHECK(runPrint(view, info, @"Override Off", path), "printInfo-override-off operation ran");
        CHECK(view->headerCalls == 0 && view->footerCalls == 0, "NSPrintInfo NO overrides NSUserDefaults YES");
        PageScan defOff = scanPDF(path, 1, 36, 36);
        CHECK(defOff.topInk == 0 && defOff.bottomInk == 0 && defOff.middleInk == 0, "override-off draws no ink");
        [defaults removeObjectForKey: NSPrintHeaderAndFooter];

        // 4. Zero top/bottom margins: draws nothing into content area or outside page.
        info = makePrintInfo(NSMakeSize(300, 400), 0, 0, NSPortraitOrientation);
        [[info dictionary] setObject: [NSNumber numberWithBool: YES] forKey: NSPrintHeaderAndFooter];
        CHECK(runPrint(view, info, @"Zero Margins", path), "zero-margin operation ran");
        PageScan zero = scanPDF(path, 1, 0, 0);
        CHECK(zero.pages == 2 && zero.topInk == 0 && zero.bottomInk == 0 && zero.middleInk == 0,
              "zero margins draw nothing");

        // 5. Landscape orientation: swapped paperSize places header/footer in landscape margins.
        info = makePrintInfo(NSMakeSize(300, 400), 36, 36, NSLandscapeOrientation);
        [[info dictionary] setObject: [NSNumber numberWithBool: YES] forKey: NSPrintHeaderAndFooter];
        CHECK(runPrint(view, info, @"Landscape Report", path), "landscape operation ran");
        PageScan land = scanPDF(path, 1, 36, 36);
        CHECK(land.pages == 2 && land.width > land.height, "landscape PDF has landscape media box");
        CHECK(NSEqualSizes(view->borderSize, NSMakeSize(400, 300)), "the border has the size of the turned paper");
        CHECK(land.topInk > 0 && land.bottomInk > 0 && land.middleInk == 0,
              "landscape page has ink in top and bottom margins only");

        unlink([path fileSystemRepresentation]);
        rmdir(dir);
    }
    printf(failures ? "FAIL appkit-print-header-footer\n" : "PASS appkit-print-header-footer\n");
    return failures != 0;
}
