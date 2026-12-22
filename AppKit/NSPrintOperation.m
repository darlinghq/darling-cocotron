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
    NS_EXTRA(NSPrintOperation, self)->_pageOrder = NSUnknownPageOrder;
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

// The rectangles of the pages of a view that does not give them itself, in the order of the page numbers.
- (NSArray *) _autopaginatedPageRects
{
    NSMutableArray *rects = [NSMutableArray array];
    NSRect bounds = [NS_EXTRA(NSPrintOperation, self)->_view bounds];
    CGFloat scale = [NS_EXTRA(NSPrintOperation, self)->_printInfo scalingFactor];
    // The part of the view that fits a page: the printable area of the page, as large as the scaling factor lets
    // it be in the view
    NSRect imageableRect = [NS_EXTRA(NSPrintOperation, self)->_printInfo _printableArea];
    BOOL isFlipped = [NS_EXTRA(NSPrintOperation, self)->_view isFlipped];
    CGFloat top = isFlipped ? NSMinY(bounds) : NSMaxY(bounds);
    NSPrintingOrientation orientation = [NS_EXTRA(NSPrintOperation, self)->_printInfo orientation];

    if (scale <= 0)
        scale = 1;
    imageableRect.size.width /= scale;
    imageableRect.size.height /= scale;

    while (YES) {
        CGFloat heightAdjustLimit = [NS_EXTRA(NSPrintOperation, self)->_view heightAdjustLimit];
        CGFloat widthAdjustLimit = [NS_EXTRA(NSPrintOperation, self)->_view widthAdjustLimit];
        CGFloat left = NSMinX(bounds);
        CGFloat right = left + imageableRect.size.width;
        CGFloat rightLimit = left + imageableRect.size.width * widthAdjustLimit;
        CGFloat bottom = isFlipped ? top + imageableRect.size.height
                                   : top - imageableRect.size.height;
        CGFloat bottomLimit =
                isFlipped ? top + imageableRect.size.height * heightAdjustLimit
                          : top - imageableRect.size.height * heightAdjustLimit;

        if (orientation == NSLandscapeOrientation) {
            // FIX
        }

        if (isFlipped) {
            if (bottom > NSMaxY(bounds))
                bottom = NSMaxY(bounds);
        } else {
            if (bottom < NSMinY(bounds))
                bottom = NSMinY(bounds);
        }

        // a view narrower than the page is a page as wide as the view
        if (right > NSMaxX(bounds))
            right = NSMaxX(bounds);

        [NS_EXTRA(NSPrintOperation, self)->_view adjustPageWidthNew: &right
                             left: left
                            right: right
                            limit: rightLimit];
        [NS_EXTRA(NSPrintOperation, self)->_view adjustPageHeightNew: &bottom
                               top: top
                            bottom: bottom
                             limit: bottomLimit];

        // the rectangle of the page, whichever way the view runs
        [rects addObject: [NSValue valueWithRect: NSMakeRect(left, MIN(top, bottom), right - left, fabs(bottom - top))]];

        top = bottom;

        if (isFlipped) {
            if (top >= NSMaxY(bounds))
                break;
        } else {
            if (top <= NSMinY(bounds))
                break;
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

// The pages of the view that the print info selects
- (DarlingPageSpan) _printedPagesOf: (DarlingPageSpan) viewPages {
    NSDictionary *dict = [NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary];

    return DarlingPrintedPages(viewPages, [self _printsAllPages],
                               [[dict objectForKey: NSPrintFirstPage] integerValue], [self _selectedLastPage]);
}

- (void) _setPageSpan: (DarlingPageSpan) span {
    NS_EXTRA(NSPrintOperation, self)->_pageRange = NSMakeRange(span.first, span.count);
}

// Draws the selected pages in the page order. rects holds the pages found by pagination, and is nil when the
// view gives the rectangle of each page itself.
- (void) _drawPages: (DarlingPageSpan) span rects: (NSArray *) rects
{
    NSView *view = NS_EXTRA(NSPrintOperation, self)->_view;
    BOOL descending = NS_EXTRA(NSPrintOperation, self)->_pageOrder == NSDescendingPageOrder;
    NSPrintProgressPanelController *printProgressPanelController = nil;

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
        for (long i = 0; i < span.count; i++) {
            long page = DarlingPageAtIndex(span, i, descending);

            NS_EXTRA(NSPrintOperation, self)->_currentPage = page;

            NSRect rect = rects != nil ? [[rects objectAtIndex: page - 1] rectValue] : [view rectForPage: page];
            NSPoint location = [view locationOfPrintRect: rect];

            [self _beginPageInRect: rect atPlacement: location];
            [view drawRect: rect];
            [self _endPage];
            [printProgressPanelController setCurrentPage: i];
        }
    } @finally {
        [printProgressPanelController hidePanel];
    }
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
    panelResult = [printPanel runModal];
    [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] removeObjectForKey: @"_NSView"];
    [[NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary] removeObjectForKey: @"_title"];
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

- (NSRange) pageRange {
    return NS_EXTRA(NSPrintOperation, self)->_pageRange;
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
    NSRange viewRange = NSMakeRange(NSNotFound, NSNotFound);
    BOOL knowsPageRange;
    BOOL printCore = [self _usesPrintCore];
    BOOL onePage = NS_EXTRA(NSPrintOperation, self)->_type == NSPrintOperationPDFInRect;
    CGContextRef cgContext = NULL;
    NSView *view = NS_EXTRA(NSPrintOperation, self)->_view;
    NSMutableDictionary *dict = [NS_EXTRA(NSPrintOperation, self)->_printInfo dictionary];

    // Set the page range if not set yet
    knowsPageRange = [view knowsPageRange: &viewRange];

    if ([dict objectForKey: NSPrintFirstPage] == nil) {
        [dict setObject: [NSNumber numberWithInteger: knowsPageRange ? viewRange.location : 1]
                 forKey: NSPrintFirstPage];
    }
    // A selection whose last page is not known stays without one. Otherwise the print panel shows 1.
    BOOL countKnown = knowsPageRange && viewRange.length != NSIntegerMax;
    if ([dict objectForKey: NSPrintLastPage] == nil && DarlingFillsLastPage(countKnown, [self _printsAllPages])) {
        [dict setObject: [NSNumber numberWithInteger: countKnown ? NSMaxRange(viewRange) - 1 : 1]
                 forKey: NSPrintLastPage];
    }

    if (printCore) {
        // The print panel may be cancelled by the user.
        if (![self _confirmedByPrintPanel] || ![self _beginPrintCoreDocument])
            return NO;
        NS_EXTRA(NSPrintOperation, self)->_documentOpen = YES;
    } else {
        NS_EXTRA(NSPrintOperation, self)->_context = [[self createContext] retain];
        if (NS_EXTRA(NSPrintOperation, self)->_context == nil)
            return NO;
        cgContext = [NS_EXTRA(NSPrintOperation, self)->_context graphicsPort];
    }

    [NS_EXTRA(NSPrintOperation, self)->_printInfo setUpPrintOperationDefaultValues];

    DarlingPageSpan viewPages = {1, LONG_MAX};
    DarlingPageSpan pages = {1, 1};
    if (knowsPageRange) {
        viewPages.first = viewRange.location;
        viewPages.count = viewRange.length;
    }
    if (!onePage)
        pages = [self _printedPagesOf: viewPages];
    [self _setPageSpan: pages];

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
            NS_EXTRA(NSPrintOperation, self)->_currentPage = 1;
            [self _beginPageInRect: NS_EXTRA(NSPrintOperation, self)->_insideRect atPlacement: NSMakePoint(0, 0)];
            [view displayRect: NS_EXTRA(NSPrintOperation, self)->_insideRect];
            [self _endPage];
        } else {
            NSArray *rects = nil;
            if (knowsPageRange && !countKnown) {
                viewPages = DarlingCountedPages(viewPages.first, [self _selectedLastPage], viewHasPage, view);
                pages = [self _printedPagesOf: viewPages];
                [self _setPageSpan: pages];
            } else if (!knowsPageRange) {
                rects = [self _autopaginatedPageRects];
                viewPages.count = [rects count];
                pages = [self _printedPagesOf: viewPages];
                [self _setPageSpan: pages];
            }
            [self _drawPages: pages rects: rects];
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
