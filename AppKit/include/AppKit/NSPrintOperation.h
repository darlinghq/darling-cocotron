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

#import <Foundation/Foundation.h>
#import <AppKit/NSPrintPanel.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSPrintInfo, NSPrintPanel, NSView, NSGraphicsContext;
@class NSPDFPanel;

typedef NS_ENUM(NSInteger, NSPrintingPageOrder) {
    NSDescendingPageOrder = -1,
    NSSpecialPageOrder = 0,
    NSAscendingPageOrder = 1,
    NSUnknownPageOrder = 2,
};

typedef NS_ENUM(NSInteger, NSPrintRenderingQuality) {
    NSPrintRenderingQualityBest,
    NSPrintRenderingQualityResponsive,
};

#define _NS_SIDE_NSPrintOperation 0, 1,
@interface NSPrintOperation : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSPrintOperation)
    NSView *_view;
    NSPrintInfo *_printInfo;
    NSView *_accessoryView;
    NSPrintPanel *_printPanel;
    BOOL _showsPrintPanel;
    int _currentPage;
    NSGraphicsContext *_context;
    NSRect _insideRect;
    NSMutableData *_mutableData;
    NSString *_path;
    int _type;
    BOOL _showsPrintProgressPanel;
    NSString *_jobTitle;
    BOOL _printCorePageOpen;
    NSPrintingPageOrder _pageOrder;
    NSRange _pageRange;
    BOOL _canSpawnSeparateThread;
    BOOL _viewPageOpen;
    CGAffineTransform _pageTransform; // of the open page
    BOOL _autopaginated;
    CGFloat _autopaginatedScale;
    BOOL _documentOpen;
    BOOL _resultReady;
    BOOL _running;
    NS_SIDE_IVARS_END(NSPrintOperation)
}

// The operation running on the calling thread.
@property(class, retain) NSPrintOperation *currentOperation;

+ (NSPrintOperation *) printOperationWithView: (NSView *) view;
+ (NSPrintOperation *) printOperationWithView: (NSView *) view
                                    printInfo: (NSPrintInfo *) printInfo;
+ (NSPrintOperation *) PDFOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data;
+ (NSPrintOperation *) PDFOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data
                                  printInfo: (NSPrintInfo *) printInfo;
+ (NSPrintOperation *) PDFOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toPath: (NSString *) path
                                  printInfo: (NSPrintInfo *) printInfo;
+ (NSPrintOperation *) EPSOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data;
+ (NSPrintOperation *) EPSOperationWithView: (NSView *) view
                                 insideRect: (NSRect) rect
                                     toData: (NSMutableData *) data
                                  printInfo: (NSPrintInfo *) printInfo;

- (BOOL) isCopyingOperation;

- (void) setAccessoryView: (NSView *) view;

- (NSView *) view;
- (NSPrintInfo *) printInfo;
- (NSPrintPanel *) printPanel;
- (BOOL) showsPrintPanel;
- (void) setShowsPrintPanel: (BOOL) flag;

- (BOOL) showsProgressPanel;
- (void) setShowsProgressPanel: (BOOL) flag;

- (int) currentPage;

- (NSGraphicsContext *) createContext;
- (void) destroyContext;
- (NSGraphicsContext *) context;

- (BOOL) runOperation;

// NSDescendingPageOrder produces the pages from the last to the first; every other order produces them
// from the first to the last. Initially NSAscendingPageOrder, as on macOS 26.7.3.
@property NSPrintingPageOrder pageOrder;

// The page numbers of the view, whatever part of them is selected; before a run the view is asked for them. A view
// that does not count its pages has NSIntegerMax of them until they are printed (as on macOS 26.7.3).
@property(readonly) NSRange pageRange;

// Permission to run on another thread. Darling does not use it: the operation always runs on the calling
// thread. Initially NO, as on macOS 26.7.3.
@property BOOL canSpawnSeparateThread;

// Always NSPrintRenderingQualityBest: every page is drawn once, for the output.
@property(readonly) NSPrintRenderingQuality preferredRenderingQuality;

// Called by -runOperation once the pages are made: finishes a PrintCore job or writes the file of a
// ...toPath: operation. NO when that fails, or when there is nothing to deliver.
- (BOOL) deliverResult;

// Called by -runOperation once, however it ends: the operation stops being the current one.
- (void) cleanUpOperation;

+ (NSPrintOperation *) EPSOperationWithView: (NSView *) view insideRect: (NSRect) rect
                                    toPath: (NSString *) path printInfo: (NSPrintInfo *) printInfo;
- (nullable NSView *) accessoryView;
- (void) setPrintInfo: (NSPrintInfo *) printInfo;
- (void) setPrintPanel: (NSPrintPanel *) panel;
@property(null_resettable, retain) NSPDFPanel *PDFPanel;
@property(nullable, copy) NSPrintPanelJobStyleHint jobStyleHint;
@end

@interface NSPrintOperation (NSJobTitle)
// Title of the print job (stored; the printing backend doesn't use it).
- (NSString *) jobTitle;
- (void) setJobTitle: (NSString *) title;
@end

@class NSWindow;

@interface NSPrintOperation (NSPrintOperationModal)
// Deprecated: sets both showsPrintPanel and showsProgressPanel.
- (void) setShowPanels: (BOOL) flag;
- (BOOL) showPanels;
// Runs the operation modally (not as a sheet), then sends didRunSelector
// (printOperationDidRun:success:contextInfo:) to the delegate.
- (void) runOperationModalForWindow: (NSWindow *) docWindow
                           delegate: (id) delegate
                     didRunSelector: (SEL) didRunSelector
                        contextInfo: (void *) contextInfo;
@end
