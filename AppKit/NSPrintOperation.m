/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSPDFPanel.h>
#import <objc/runtime.h>

#import <ApplicationServices/ApplicationServices.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSPrintInfo.h>
#import <AppKit/NSPrintOperation.h>
#import <AppKit/NSPrintPanel.h>
#import <AppKit/NSView.h>

#import "NSPrintPagePlan.h"
#import "NSPrintProgressPanelController.h"

// Private to the print info: the page inside its margins and the imageable area
@interface NSPrintInfo (NSPrintOperationPages)
- (NSRect) _printableArea;
@end
#import <objc/message.h>

// Private to the graphics context: what an exception may have left saved
@interface NSGraphicsContext (NSPrintOperationStates)
+ (NSUInteger) _savedGraphicsStateCount;
@end

// Private to the view: the view whose document is being printed
@interface NSView (NSPrintOperationNesting)
+ (NSView *) _viewBeingPrinted;
+ (void) _setViewBeingPrinted: (NSView *) view;
@end

static void restoreGraphicsStatesDownTo(NSUInteger count) {
    while ([NSGraphicsContext _savedGraphicsStateCount] > count)
        [NSGraphicsContext restoreGraphicsState];
}

static int viewHasPage(void *view, long page) {
    return !NSIsEmptyRect([(NSView *) view rectForPage: page]);
}

enum {
    NSPrintOperationPDFInRect,
    NSPrintOperationEPSInRect,
    NSPrintOperationPrinter,
    NSPrintOperationFile,
};

@implementation NSPrintOperation

static NSString *const NSPrintOperationCurrentKey = @"NSPrintOperationCurrent";

// Each thread has its own current operation.
+ (NSPrintOperation *) currentOperation {
    return [[[NSThread currentThread] threadDictionary] objectForKey: NSPrintOperationCurrentKey];
}

+ (void) setCurrentOperation: (NSPrintOperation *) operation {
    NSMutableDictionary *dictionary = [[NSThread currentThread] threadDictionary];
    if (operation != nil)
        [dictionary setObject: operation forKey: NSPrintOperationCurrentKey];
    else
        [dictionary removeObjectForKey: NSPrintOperationCurrentKey];
}

- initWithView: (NSView *) view
         printInfo: (NSPrintInfo *) printInfo
        insideRect: (NSRect) rect
            toData: (NSMutableData *) data
              type: (int) type
{
    NS_EXTRA(NSPrintOperation, self)->_view = [view retain];
    NS_EXTRA(NSPrintOperation, self)->_printInfo = [printInfo copy];
    if (type == NSPrintOperationPDFInRect ||
        type == NSPrintOperationEPSInRect) {
        // the paper is the rectangle, as it is; a printing operation that saves its job has the paper of its print
        // info like any other
        [NS_EXTRA(NSPrintOperation, self)->_printInfo setPaperSize: rect.size];
        [NS_EXTRA(NSPrintOperation, self)->_printInfo setOrientation: NSPortraitOrientation];
    }
    NS_EXTRA(NSPrintOperation, self)->_printPanel = [[NSPrintPanel printPanel] retain];
    NS_EXTRA(NSPrintOperation, self)->_showsPrintPanel = YES;
    NS_EXTRA(NSPrintOperation, self)->_currentPage = 0;
    NS_EXTRA(NSPrintOperation, self)->_insideRect = rect;
    NS_EXTRA(NSPrintOperation, self)->_mutableData = [data retain];
    NS_EXTRA(NSPrintOperation, self)->_type = type;
    NS_EXTRA(NSPrintOperation, self)->_pageOrder = NSAscendingPageOrder;
    return self;
}

- initWithView: (NSView *) view printInfo: (NSPrintInfo *) printInfo {
    int type = NSPrintOperationPrinter;

    if ([[printInfo jobDisposition] isEqualToString: NSPrintSaveJob]) {
        type = NSPrintOperationFile;
    }
    return [self initWithView: view
                    printInfo: printInfo
                   insideRect: [view bounds]
                       toData: nil
                         type: type];
}

- (void) dealloc {
    [NS_EXTRA(NSPrintOperation, self)->_view release];
    [NS_EXTRA(NSPrintOperation, self)->_printInfo release];
    [NS_EXTRA(NSPrintOperation, self)->_printPanel release];
    [NS_EXTRA(NSPrintOperation, self)->_path release];
    [NS_EXTRA(NSPrintOperation, self)->_context release];
    [NS_EXTRA(NSPrintOperation, self)->_mutableData release];
    [NS_EXTRA(NSPrintOperation, self)->_jobTitle release];
    [NS_EXTRA(NSPrintOperation, self)->_accessoryView release];
    NS_EXTRA_FREE(NSPrintOperation, self);
    [super dealloc];
}

+ (NSPrintOperation *) printOperationWithView: (NSView *) view {
    return [[[self alloc] initWithView: view
                             printInfo: [NSPrintInfo sharedPrintInfo]]
            autorelease];
}

+ (NSPrintOperation *) printOperationWithView: (NSView *) view
                                    printInfo: (NSPrintInfo *) printInfo
{
    return [[[self alloc] initWithView: view printInfo: printInfo] autorelease];
}

+ (NSPrintOperation *) PDFOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data
{
    return [self PDFOperationWithView: view
                           insideRect: rect
                               toData: data
                            printInfo: [NSPrintInfo sharedPrintInfo]];
}

+ (NSPrintOperation *) PDFOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data
                                  printInfo: (NSPrintInfo *) printInfo
{
    return [[[self alloc] initWithView: view
                             printInfo: printInfo
                            insideRect: rect
                                toData: data
                                  type: NSPrintOperationPDFInRect] autorelease];
}

// The PDF goes into data as for toData:, and -runOperation writes it to path.
+ (NSPrintOperation *) PDFOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toPath: (NSString *) path
                                  printInfo: (NSPrintInfo *) printInfo
{
    NSPrintOperation *operation = [self PDFOperationWithView: view
                                                  insideRect: rect
                                                      toData: [NSMutableData data]
                                                   printInfo: printInfo];
    NS_EXTRA(NSPrintOperation, operation)->_path = [path copy];
    return operation;
}

+ (NSPrintOperation *) EPSOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data
{
    return [self EPSOperationWithView: view
                           insideRect: rect
                               toData: data
                            printInfo: [NSPrintInfo sharedPrintInfo]];
}

+ (NSPrintOperation *) EPSOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data
                                  printInfo: (NSPrintInfo *) printInfo
{
    return [[[self alloc] initWithView: view
                             printInfo: printInfo
                            insideRect: rect
                                toData: data
                                  type: NSPrintOperationEPSInRect] autorelease];
}

- (BOOL) isCopyingOperation {
    return NO;
}

- (void) setAccessoryView: (NSView *) view {
    view = [view retain];
    [NS_EXTRA(NSPrintOperation, self)->_accessoryView release];
    NS_EXTRA(NSPrintOperation, self)->_accessoryView = view;
}

- (NSView *) view {
    return NS_EXTRA(NSPrintOperation, self)->_view;
}

- (NSPrintInfo *) printInfo {
    return NS_EXTRA(NSPrintOperation, self)->_printInfo;
}

- (NSPrintPanel *) printPanel {
    return NS_EXTRA(NSPrintOperation, self)->_printPanel;
}

- (BOOL) showsPrintPanel {
    return NS_EXTRA(NSPrintOperation, self)->_showsPrintPanel;
}

- (void) setShowsPrintPanel: (BOOL) flag {
    NS_EXTRA(NSPrintOperation, self)->_showsPrintPanel = flag;
}

- (int) currentPage {
    return NS_EXTRA(NSPrintOperation, self)->_currentPage;
}

- (BOOL) showsProgressPanel {
    return NS_EXTRA(NSPrintOperation, self)->_showsPrintProgressPanel;
}

- (void) setShowsProgressPanel: (BOOL) flag {
    NS_EXTRA(NSPrintOperation, self)->_showsPrintProgressPanel = flag;
}

// The rectangles of the pages of a view that does not give them itself, in the order of the page numbers
// (across each row from left to right, then down to the next row).
- (NSArray *) _autopaginatedPageRects
{
    NSMutableArray *rects = [NSMutableArray array];
    NSView *view = NS_EXTRA(NSPrintOperation, self)->_view;
    NSPrintInfo *printInfo = NS_EXTRA(NSPrintOperation, self)->_printInfo;
    NSRect bounds = [view bounds];
    CGFloat scale = [printInfo scalingFactor];
    NSRect imageableRect = [printInfo _printableArea];
    NSPrintingPaginationMode hMode = [printInfo horizontalPagination];
    NSPrintingPaginationMode vMode = [printInfo verticalPagination];
    BOOL isFlipped = [view isFlipped];
    // 1 where y grows down the view, -1 where it grows up
    CGFloat down = isFlipped ? 1 : -1;

    if (!(scale > 0))
        scale = 1;

    // Fit pagination scales down uniformly to fit one column or row, never up.
    CGFloat effectiveScale = scale;
    if (hMode == NSFitPagination && NSWidth(bounds) > 0 && NSWidth(imageableRect) > 0) {
        CGFloat fitX = NSWidth(imageableRect) / NSWidth(bounds);
        if (fitX < effectiveScale)
            effectiveScale = fitX;
    }
    if (vMode == NSFitPagination && NSHeight(bounds) > 0 && NSHeight(imageableRect) > 0) {
        CGFloat fitY = NSHeight(imageableRect) / NSHeight(bounds);
        if (fitY < effectiveScale)
            effectiveScale = fitY;
    }
    NS_EXTRA(NSPrintOperation, self)->_autopaginatedScale = effectiveScale;

    CGFloat pageWidth = NSWidth(imageableRect) / effectiveScale;
    CGFloat pageHeight = NSHeight(imageableRect) / effectiveScale;

    // Horizontal column spans (stored as x = left, y = right)
    NSMutableArray *columns = [NSMutableArray array];
    CGFloat minX = NSMinX(bounds);
    CGFloat maxX = NSMaxX(bounds);
    if (hMode == NSFitPagination) {
        [columns addObject: [NSValue valueWithPoint: NSMakePoint(minX, maxX)]];
    } else if (hMode == NSClipPagination) {
        CGFloat right = pageWidth > 0 ? MIN(minX + pageWidth, maxX) : minX;
        [columns addObject: [NSValue valueWithPoint: NSMakePoint(minX, right)]];
    } else {
        CGFloat left = minX;
        while (YES) {
            CGFloat widthAdjustLimit = fmin(fmax([view widthAdjustLimit], 0), 1);
            CGFloat right = pageWidth > 0 ? left + pageWidth : left;
            CGFloat rightLimit = right - pageWidth * widthAdjustLimit;

            if (right > maxX)
                right = maxX;
            if (rightLimit > right)
                rightLimit = right;

            CGFloat adjusted = right;
            [view adjustPageWidthNew: &adjusted
                                left: left
                               right: right
                               limit: rightLimit];
            if (adjusted < rightLimit)
                adjusted = rightLimit;
            // an edge past the proposed one, not a number, or leaving less than a point of the view to the page
            // is not used
            if (adjusted <= right && adjusted - left >= 1)
                right = adjusted;

            [columns addObject: [NSValue valueWithPoint: NSMakePoint(left, right)]];

            if (!(right > left))
                break;
            left = right;
            if (left >= maxX)
                break;
        }
    }

    // Vertical row spans (stored as x = top, y = bottom)
    NSMutableArray *rows = [NSMutableArray array];
    CGFloat startY = isFlipped ? NSMinY(bounds) : NSMaxY(bounds);
    CGFloat endY = isFlipped ? NSMaxY(bounds) : NSMinY(bounds);
    if (vMode == NSFitPagination) {
        [rows addObject: [NSValue valueWithPoint: NSMakePoint(startY, endY)]];
    } else if (vMode == NSClipPagination) {
        CGFloat bottom = pageHeight > 0 ? startY + down * pageHeight : startY;
        if (down * (bottom - endY) > 0)
            bottom = endY;
        [rows addObject: [NSValue valueWithPoint: NSMakePoint(startY, bottom)]];
    } else {
        CGFloat top = startY;
        while (YES) {
            CGFloat heightAdjustLimit = fmin(fmax([view heightAdjustLimit], 0), 1);
            CGFloat bottom = pageHeight > 0 ? top + down * pageHeight : top;
            // the highest the view may raise the bottom edge: that fraction of the page
            CGFloat bottomLimit = bottom - down * pageHeight * heightAdjustLimit;

            if (down * (bottom - endY) > 0)
                bottom = endY;
            if (down * (bottomLimit - bottom) > 0)
                bottomLimit = bottom;

            CGFloat adjusted = bottom;
            [view adjustPageHeightNew: &adjusted
                                  top: top
                               bottom: bottom
                                limit: bottomLimit];
            if (down * (adjusted - bottomLimit) < 0)
                adjusted = bottomLimit;
            // an edge past the proposed one, not a number, or leaving less than a point of the view to the page
            // is not used
            if (down * (adjusted - bottom) <= 0 && down * (adjusted - top) >= 1)
                bottom = adjusted;

            [rows addObject: [NSValue valueWithPoint: NSMakePoint(top, bottom)]];

            // no height left for the view: a page without room, or a view that moved the edge back
            if (!(isFlipped ? bottom > top : bottom < top))
                break;
            top = bottom;
            if (isFlipped ? top >= endY : top <= endY)
                break;
        }
    }

    for (NSValue *rowVal in rows) {
        NSPoint row = [rowVal pointValue];
        CGFloat y = MIN(row.x, row.y);
        CGFloat h = fabs(row.y - row.x);
        for (NSValue *colVal in columns) {
            NSPoint col = [colVal pointValue];
            [rects addObject: [NSValue valueWithRect: NSMakeRect(col.x, y, col.y - col.x, h)]];
        }
    }

    return rects;
}

- (BOOL) _printsAllPages {
    NSNumber *all = [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] objectForKey: NSPrintAllPages];

    return all == nil || [all boolValue];
}

- (long) _selectedLastPage {
    NSNumber *last = [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] objectForKey: NSPrintLastPage];

    return DarlingSelectedLast([self _printsAllPages], last != nil, [last integerValue]);
}

// The pages the view has; rects, unless NULL, gets their rectangles when the view does not give them itself. An
// operation on a rectangle does not paginate the view.
- (NSRange) _viewPages: (NSArray **) rects {
    NSRange range = NSMakeRange(1, 1);

    if (![NS_EXTRA(NSPrintOperation, self)->_view knowsPageRange: &range]) {
        range = NSMakeRange(1, 1);
        if ([self _usesPrintCore]) {
            NSArray *paginated = [self _autopaginatedPageRects];
            range.length = [paginated count];
            if (rects != NULL)
                *rects = paginated;
        }
    }
    return range;
}

// Draws the selected pages in the page order and returns how many there were. rects holds the pages found by
// pagination, and is nil when the view gives the rectangle of each page itself: then an empty one ends the job. Each
// is asked for just before its page is drawn, as on macOS 26.7.3; the descending order has to find the last page first.
- (long) _drawPages: (DarlingPageSpan) span rects: (NSArray *) rects
{
    NSView *view = NS_EXTRA(NSPrintOperation, self)->_view;
    BOOL descending = NS_EXTRA(NSPrintOperation, self)->_pageOrder == NSDescendingPageOrder;
    NSPrintProgressPanelController *printProgressPanelController = nil;
    long drawn = 0;

    NS_EXTRA(NSPrintOperation, self)->_autopaginated = rects != nil;
    if (rects == nil && descending)
        span = DarlingCountedPages(span, viewHasPage, view);

    if ([self showsProgressPanel]) {
        printProgressPanelController =
                [NSPrintProgressPanelController printProgressPanelController];
        if ([[[self printInfo] jobDisposition]
                    isEqualToString: NSPrintSaveJob]) {
            [printProgressPanelController
                    setTitle: NSLocalizedString(@"Save", @"Save a print job")];
        }
        [printProgressPanelController setMaxPages: span.count];
        [printProgressPanelController showPanel];
    }
    @try {
        for (; drawn < span.count; drawn++) {
            long page = DarlingPageAtIndex(span, drawn, descending);

            NS_EXTRA(NSPrintOperation, self)->_currentPage = page;

            NSRect rect = rects != nil ? [[rects objectAtIndex: page - 1] rectValue] : [view rectForPage: page];
            if (rects == nil && NSIsEmptyRect(rect))
                break;
            NSPoint location = [view locationOfPrintRect: rect];

            [self _beginPageInRect: rect atPlacement: location];
            [view displayRectIgnoringOpacity: rect];
            [self _endPage];
            [printProgressPanelController setCurrentPage: drawn];
        }
    } @finally {
        [printProgressPanelController hidePanel];
    }
    return drawn;
}

// The PDF document info: the job title, else the view's window title. A view
// outside any window has neither, and then there is no info dictionary.
- (NSString *) _documentTitle {
    NSString *title = [self jobTitle];
    if (title == nil)
        title = [[NS_EXTRA(NSPrintOperation, self)->_view window] title];
    return title;
}

- (NSDictionary *) _documentInfo {
    NSString *title = [self _documentTitle];
    if (title == nil)
        return nil;
    return [NSDictionary dictionaryWithObject: title
                                       forKey: (NSString *) kCGPDFContextTitle];
}

// Whether the job is made by PrintCore: the job of a printing operation (also one that saves the job), as
// opposed to the PDF and EPS operations that make their data themselves.
- (BOOL) _usesPrintCore {
    return NS_EXTRA(NSPrintOperation, self)->_type == NSPrintOperationPrinter ||
           NS_EXTRA(NSPrintOperation, self)->_type == NSPrintOperationFile;
}

// The current transform of the open page: from the coordinates of the printed view to the page.
- (CGAffineTransform) _pageTransform {
    return NS_EXTRA(NSPrintOperation, self)->_pageTransform;
}

- (void) _setPageTransform: (CGAffineTransform) transform {
    NS_EXTRA(NSPrintOperation, self)->_pageTransform = transform;
}

// Whether AppKit divides the view into pages (the view does not do so itself, see -[NSView knowsPageRange:]).
- (BOOL) _isAutopaginated {
    return NS_EXTRA(NSPrintOperation, self)->_autopaginated;
}

- (CGFloat) _autopaginatedScale {
    CGFloat scale = NS_EXTRA(NSPrintOperation, self)->_autopaginatedScale;
    if (scale > 0)
        return scale;
    scale = [NS_EXTRA(NSPrintOperation, self)->_printInfo scalingFactor];
    return scale > 0 ? scale : 1;
}

// Whether a page of the PrintCore session is open: the page and its graphics context are PrintCore's, and the
// view must not begin or end a page of the context itself (NSView's page methods ask).
- (BOOL) _printCorePageIsOpen {
    return NS_EXTRA(NSPrintOperation, self)->_printCorePageOpen;
}

// The job in a PrintCore session, as the print settings of the print info have it: a PDF file, the destination
// of the settings. There is no print queue to take the job otherwise.
- (BOOL) _beginPrintCoreDocument {
    NSPrintInfo *printInfo = NS_EXTRA(NSPrintOperation, self)->_printInfo;
    PMPrintSession session = [printInfo PMPrintSession];
    PMPrintSettings settings = [printInfo PMPrintSettings];
    PMPageFormat format = [printInfo PMPageFormat];
    NSString *title = [self _documentTitle];

    if (title != nil)
        PMPrintSettingsSetJobName(settings, (CFStringRef) title);
    return PMSessionBeginCGDocumentNoDialog(session, settings, format) == noErr;
}

// A page of the job: for a PrintCore job the page is begun in the session, whose graphics context is then the
// current one, and the view sets itself up in it.
- (void) _beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    if ([self _usesPrintCore]) {
        NSPrintInfo *printInfo = NS_EXTRA(NSPrintOperation, self)->_printInfo;
        PMPrintSession session = [printInfo PMPrintSession];
        CGContextRef port = NULL;

        if (PMSessionBeginPageNoDialog(session, [printInfo PMPageFormat], NULL) == noErr &&
            PMSessionGetCGGraphicsContext(session, &port) == noErr && port != NULL) {
            NS_EXTRA(NSPrintOperation, self)->_printCorePageOpen = YES;
            [NS_EXTRA(NSPrintOperation, self)->_context release];
            NS_EXTRA(NSPrintOperation, self)->_context = [[NSGraphicsContext graphicsContextWithGraphicsPort: port
                                                                                                    flipped: NO] retain];
            [NSGraphicsContext setCurrentContext: NS_EXTRA(NSPrintOperation, self)->_context];
        }
    }
    [NS_EXTRA(NSPrintOperation, self)->_view beginPageInRect: rect atPlacement: placement];
    NS_EXTRA(NSPrintOperation, self)->_viewPageOpen = YES;
}

- (void) _endPage {
    if (NS_EXTRA(NSPrintOperation, self)->_viewPageOpen) {
        NS_EXTRA(NSPrintOperation, self)->_viewPageOpen = NO;
        [NS_EXTRA(NSPrintOperation, self)->_view endPage];
    }
    if (NS_EXTRA(NSPrintOperation, self)->_printCorePageOpen) {
        PMSessionEndPageNoDialog([NS_EXTRA(NSPrintOperation, self)->_printInfo PMPrintSession]);
        NS_EXTRA(NSPrintOperation, self)->_printCorePageOpen = NO;
    }
}

// Shows the print panel when the operation does. NO when the user cancelled it.
- (BOOL) _confirmedByPrintPanel {
    if (!NS_EXTRA(NSPrintOperation, self)->_showsPrintPanel)
        return YES;

    NSPrintPanel *printPanel = [self printPanel];
    int panelResult;

    // We can't assume that there are valid titles on every window
    NSString *title = [[NS_EXTRA(NSPrintOperation, self)->_view window] title];
    if (title == nil) {
        title = @"Printing View";
    }

    [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] setObject: NS_EXTRA(NSPrintOperation, self)->_view forKey: @"_NSView"];
    [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] setObject: title forKey: @"_title"];
    // the panel asks the view for its pages, and a view may raise there
    @try {
        panelResult = [printPanel runModal];
    } @finally {
        [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] removeObjectForKey: @"_NSView"];
        [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] removeObjectForKey: @"_title"];
    }
    return panelResult == NSOKButton;
}

// The graphics context of the PDF operations, which make their data without PrintCore (an EPS operation has none).
// A PrintCore job has a context for each page, see -_beginPageInRect:atPlacement:.
- (NSGraphicsContext *) createContext {
    CGContextRef context;
    NSDictionary *auxiliaryInfo = [self _documentInfo];
    CGDataConsumerRef consumer =
            CGDataConsumerCreateWithCFData((CFMutableDataRef) NS_EXTRA(NSPrintOperation, self)->_mutableData);

    if (NS_EXTRA(NSPrintOperation, self)->_type != NSPrintOperationPDFInRect || consumer == NULL) {
        CGDataConsumerRelease(consumer);
        return nil;
    }
    context = CGPDFContextCreate(consumer, &NS_EXTRA(NSPrintOperation, self)->_insideRect,
                                 (CFDictionaryRef) auxiliaryInfo);
    [(id) context autorelease];

    CGDataConsumerRelease(consumer);
    return [NSGraphicsContext graphicsContextWithGraphicsPort: context
                                                      flipped: NO];
}

- (void) destroyContext {
    [NS_EXTRA(NSPrintOperation, self)->_context release];
    NS_EXTRA(NSPrintOperation, self)->_context = nil;
}

- (NSGraphicsContext *) context {
    return NS_EXTRA(NSPrintOperation, self)->_context;
}

- (NSPrintingPageOrder) pageOrder {
    return NS_EXTRA(NSPrintOperation, self)->_pageOrder;
}

- (void) setPageOrder: (NSPrintingPageOrder) order {
    NS_EXTRA(NSPrintOperation, self)->_pageOrder = order;
}

// The pages of the view, also with a selection. The view is asked each time until a run has set them.
- (NSRange) pageRange {
    NSRange range = NS_EXTRA(NSPrintOperation, self)->_pageRange;

    return range.length != 0 ? range : [self _viewPages: NULL];
}

- (BOOL) canSpawnSeparateThread {
    return NS_EXTRA(NSPrintOperation, self)->_canSpawnSeparateThread;
}

- (void) setCanSpawnSeparateThread: (BOOL) flag {
    NS_EXTRA(NSPrintOperation, self)->_canSpawnSeparateThread = flag;
}

- (NSPrintRenderingQuality) preferredRenderingQuality {
    return NSPrintRenderingQualityBest;
}

- (BOOL) deliverResult {
    if (!NS_EXTRA(NSPrintOperation, self)->_resultReady)
        return NO;
    NS_EXTRA(NSPrintOperation, self)->_resultReady = NO;

    if ([self _usesPrintCore]) {
        NS_EXTRA(NSPrintOperation, self)->_documentOpen = NO;
        return PMSessionEndDocumentNoDialog([NS_EXTRA(NSPrintOperation, self)->_printInfo PMPrintSession]) == noErr;
    }
    if (NS_EXTRA(NSPrintOperation, self)->_path != nil)
        return [NS_EXTRA(NSPrintOperation, self)->_mutableData writeToFile: NS_EXTRA(NSPrintOperation, self)->_path
                                                               atomically: YES];
    // the data of a ...toData: operation is filled when its context is closed
    return YES;
}

- (void) cleanUpOperation {
    if ([NSPrintOperation currentOperation] == self)
        [NSPrintOperation setCurrentOperation: nil];
}

- (BOOL) runOperation {
    // a second run from inside the first would take its context and page range
    if (NS_EXTRA(NSPrintOperation, self)->_running)
        return NO;

    BOOL success = NO;
    // The operation this one runs inside of, when a view prints or makes PDF data while being printed. One
    // that is only set as current is not running and is not put back.
    NSPrintOperation *current = [NSPrintOperation currentOperation];
    BOOL nested = current != nil && NS_EXTRA(NSPrintOperation, current)->_running;
    NSPrintOperation *outer = nested ? [current retain] : nil;
    NSView *outerView = outer != nil ? [NSView _viewBeingPrinted] : nil;

    NS_EXTRA(NSPrintOperation, self)->_running = YES;
    [NSPrintOperation setCurrentOperation: self];
    NS_EXTRA(NSPrintOperation, self)->_pageRange = NSMakeRange(0, 0);
    // a view may raise at any point of the job
    @try {
        success = [self _performOperation];
    } @finally {
        NS_EXTRA(NSPrintOperation, self)->_running = NO;
        [self cleanUpOperation];
        if (outer != nil) {
            [NSPrintOperation setCurrentOperation: outer];
            [NSView _setViewBeingPrinted: outerView];
            [outer release];
        }
    }
    return success;
}

// The job, from the page range of the view to the delivery of the result
- (BOOL) _performOperation {
    BOOL printCore = [self _usesPrintCore];
    BOOL onePage = NS_EXTRA(NSPrintOperation, self)->_type == NSPrintOperationPDFInRect;
    CGContextRef cgContext = NULL;
    NSView *view = NS_EXTRA(NSPrintOperation, self)->_view;

    // The print panel may be cancelled by the user.
    if (printCore && ![self _confirmedByPrintPanel])
        return NO;

    // before the document is open, as a view may raise here too
    NSArray *rects = nil;
    if (!onePage)
        NS_EXTRA(NSPrintOperation, self)->_pageRange = [self _viewPages: &rects];

    if (printCore) {
        if (![self _beginPrintCoreDocument])
            return NO;
        NS_EXTRA(NSPrintOperation, self)->_documentOpen = YES;
    } else {
        NS_EXTRA(NSPrintOperation, self)->_context = [[self createContext] retain];
        if (NS_EXTRA(NSPrintOperation, self)->_context == nil)
            return NO;
        cgContext = [NS_EXTRA(NSPrintOperation, self)->_context graphicsPort];
    }

    [NS_EXTRA(NSPrintOperation, self)->_printInfo setUpPrintOperationDefaultValues];

    NSGraphicsContext *previousContext = [[NSGraphicsContext currentContext] retain];
    NSUInteger savedStates = [NSGraphicsContext _savedGraphicsStateCount];
    [NSGraphicsContext saveGraphicsState];
    NSUInteger jobStates = [NSGraphicsContext _savedGraphicsStateCount];
    BOOL documentBegun = NO;
    BOOL delivered = NO;
    @try {
        if (NS_EXTRA(NSPrintOperation, self)->_context != nil)
            [NSGraphicsContext setCurrentContext: NS_EXTRA(NSPrintOperation, self)->_context];
        // set first: -endDocument is also due when an override raises after super
        documentBegun = YES;
        [view beginDocument];

        if (onePage) {
            [self _beginPageInRect: NS_EXTRA(NSPrintOperation, self)->_insideRect atPlacement: NSMakePoint(0, 0)];
            [view displayRectIgnoringOpacity: NS_EXTRA(NSPrintOperation, self)->_insideRect];
            [self _endPage];
        } else {
            NSRange range = NS_EXTRA(NSPrintOperation, self)->_pageRange;
            NSDictionary *dict = [NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary];
            DarlingPageSpan pages = DarlingPrintedPages((DarlingPageSpan){range.location, range.length}, [self _printsAllPages],
                                                        [[dict objectForKey: NSPrintFirstPage] integerValue],
                                                        [self _selectedLastPage]);
            long drawn = [self _drawPages: pages rects: rects];
            // with a selection the count is a guess: up to the last page printed
            if (range.length == NSIntegerMax && drawn > 0)
                NS_EXTRA(NSPrintOperation, self)->_pageRange.length = pages.first + drawn - range.location;
        }

        documentBegun = NO;
        [view endDocument];
        if (!printCore)
            CGPDFContextClose(cgContext);
        NS_EXTRA(NSPrintOperation, self)->_resultReady = YES;
        delivered = [self deliverResult];
    } @finally {
        // after an exception, and for a subclass that delivers without calling super. A view that raised may
        // have left focus locked or another context current.
        restoreGraphicsStatesDownTo(jobStates);
        if (NS_EXTRA(NSPrintOperation, self)->_context != nil)
            [NSGraphicsContext setCurrentContext: NS_EXTRA(NSPrintOperation, self)->_context];
        [self _endPage];
        if (documentBegun)
            [view endDocument];
        if (NS_EXTRA(NSPrintOperation, self)->_documentOpen) {
            PMSessionEndDocumentNoDialog([NS_EXTRA(NSPrintOperation, self)->_printInfo PMPrintSession]);
            NS_EXTRA(NSPrintOperation, self)->_documentOpen = NO;
        }
        NS_EXTRA(NSPrintOperation, self)->_resultReady = NO;
        restoreGraphicsStatesDownTo(savedStates);
        [NSGraphicsContext setCurrentContext: previousContext];
        [previousContext release];
        [self destroyContext];
    }
    return delivered;
}

+ (NSPrintOperation *) EPSOperationWithView: (NSView *) view insideRect: (NSRect) rect
                                    toPath: (NSString *) path printInfo: (NSPrintInfo *) printInfo {
    NSPrintOperation *operation = [self EPSOperationWithView: view insideRect: rect
                                                   toData: [NSMutableData data] printInfo: printInfo];
    // EPS currently fails at context creation, before deliverResult touches the path.
    NS_EXTRA(NSPrintOperation, operation)->_path = [path copy];
    return operation;
}

- (NSData *) _documentPDFData {
    if (NS_EXTRA(NSPrintOperation, self)->_type != NSPrintOperationPDFInRect ||
        NS_EXTRA(NSPrintOperation, self)->_path != nil)
        return nil;
    return NS_EXTRA(NSPrintOperation, self)->_mutableData;
}

- (NSView *) accessoryView {
    return NS_EXTRA(NSPrintOperation, self)->_accessoryView;
}

- (void) setPrintInfo: (NSPrintInfo *) printInfo {
    // The object itself, as on macOS (10.14.4, 26.7.3, 27.3).
    [printInfo retain];
    [NS_EXTRA(NSPrintOperation, self)->_printInfo release];
    NS_EXTRA(NSPrintOperation, self)->_printInfo = printInfo;
}

- (void) setPrintPanel: (NSPrintPanel *) panel {
    [panel retain];
    [NS_EXTRA(NSPrintOperation, self)->_printPanel release];
    NS_EXTRA(NSPrintOperation, self)->_printPanel = panel;
}

- (NSPDFPanel *) PDFPanel {
    NSPDFPanel *panel = objc_getAssociatedObject(self, @selector(PDFPanel));
    if (panel == nil) {
        panel = [NSPDFPanel panel];
        [self setPDFPanel: panel];
    }
    return panel;
}

- (void) setPDFPanel: (NSPDFPanel *) panel {
    // Explicit PDF exports currently use their supplied output URL or data.
    objc_setAssociatedObject(self, @selector(PDFPanel), panel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSPrintPanelJobStyleHint) jobStyleHint {
    return objc_getAssociatedObject(self, @selector(jobStyleHint));
}

- (void) setJobStyleHint: (NSPrintPanelJobStyleHint) value {
    objc_setAssociatedObject(self, @selector(jobStyleHint), value, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

@end

@implementation NSPrintOperation (NSJobTitle)

- (NSString *) jobTitle {
    return NS_EXTRA(NSPrintOperation, self)->_jobTitle;
}

- (void) setJobTitle: (NSString *) title {
    title = [title copy];
    [NS_EXTRA(NSPrintOperation, self)->_jobTitle release];
    NS_EXTRA(NSPrintOperation, self)->_jobTitle = title;
}

@end

@implementation NSPrintOperation (NSPrintOperationModal)

- (void) setShowPanels: (BOOL) flag {
    [self setShowsPrintPanel: flag];
    [self setShowsProgressPanel: flag];
}

- (BOOL) showPanels {
    return [self showsPrintPanel];
}

- (void) runOperationModalForWindow: (NSWindow *) docWindow
                           delegate: (id) delegate
                     didRunSelector: (SEL) didRunSelector
                        contextInfo: (void *) contextInfo
{
    BOOL success = [self runOperation];
    if (delegate != nil && didRunSelector != NULL)
        ((void (*)(id, SEL, NSPrintOperation *, BOOL, void *)) objc_msgSend)(
                delegate, didRunSelector, self, success, contextInfo);
}

@end
