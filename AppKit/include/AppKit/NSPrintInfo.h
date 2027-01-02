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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSGeometry.h>
#import <Foundation/NSObject.h>
// The printing headers of AppKit on macOS include the CUPS headers, which bring in <sys/time.h>; applications
// that import only <Cocoa/Cocoa.h> use gettimeofday() and struct timeval.
#include <sys/time.h>

@class NSDictionary, NSMutableDictionary, NSPDFInfo, NSPrinter;

typedef enum NSPrintingPaginationMode : int {
    NSPrintingPaginationModeAutomatic,
    NSPrintingPaginationModeFit,
    NSPrintingPaginationModeClip,
} NSPrintingPaginationMode;

static const NSPrintingPaginationMode NSFitPagination = NSPrintingPaginationModeFit;
static const NSPrintingPaginationMode NSAutoPagination = NSPrintingPaginationModeAutomatic;
static const NSPrintingPaginationMode NSClipPagination = NSPrintingPaginationModeClip;

typedef NS_ENUM(NSUInteger, NSPrintingOrientation) {
    NSPortraitOrientation,
    NSLandscapeOrientation,
};

typedef NSString *NSPrintInfoAttributeKey NS_STRING_ENUM;

/* Page Setup */
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintPaperName;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintPaperSize;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintOrientation;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintScalingFactor;

/* Pagination */
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintLeftMargin;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintRightMargin;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintTopMargin;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintBottomMargin;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintHorizontallyCentered;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintVerticallyCentered;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintHorizontalPagination;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintVerticalPagination;

/* Other */
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintAllPages;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintCopies;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintDetailedErrorReporting;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintFirstPage;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintHeaderAndFooter;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintJobDisposition;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintJobSavingURL;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintLastPage;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintMustCollate;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintPrinter;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintPrinterName;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintSelectionOnly;

typedef NSString *NSPrintJobDispositionValue NS_STRING_ENUM;

APPKIT_EXPORT NSPrintJobDispositionValue const NSPrintSpoolJob;
APPKIT_EXPORT NSPrintJobDispositionValue const NSPrintPreviewJob;
APPKIT_EXPORT NSPrintJobDispositionValue const NSPrintSaveJob;
APPKIT_EXPORT NSPrintJobDispositionValue const NSPrintCancelJob;

APPKIT_EXPORT NSString *const NSPrintSavePath;

typedef NS_ENUM(NSInteger, NSPaperOrientation) {
    NSPaperOrientationPortrait = 0,
    NSPaperOrientationLandscape = 1,
};

// Legacy ObjC ABI (i386): instance size must stay 0xc, Apple's; an
// application's subclass is laid out right after it. New state goes to a
// side structure, never to a larger ivar block.
@interface NSPrintInfo : NSObject <NSCopying, NSCoding> {
    NSMutableDictionary *_attributes;
    NS_LEGACY_IVAR_PAD(_NSPrintInfoReserved1, 4)
}

+ (NSPrintInfo *) sharedPrintInfo;
// Like +sharedPrintInfo, per thread; nil goes back to a default print info.
+ (void) setSharedPrintInfo: (NSPrintInfo *) printInfo;
+ (NSPrinter *) defaultPrinter;

- initWithDictionary: (NSDictionary *) dictionary;

- (NSMutableDictionary *) dictionary;

// The settings of Core Printing by their keys, for reading and changing
- (NSMutableDictionary *) printSettings;

- (NSPrinter *) printer;
- (NSString *) jobDisposition;

- (NSString *) paperName;
- (NSSize) paperSize;
- (NSPrintingOrientation) orientation;

- (NSPrintingPaginationMode) horizontalPagination;
- (NSPrintingPaginationMode) verticalPagination;

- (CGFloat) topMargin;
- (CGFloat) bottomMargin;
- (CGFloat) leftMargin;
- (CGFloat) rightMargin;

- (BOOL) isHorizontallyCentered;
- (BOOL) isVerticallyCentered;

- (NSString *) localizedPaperName;
- (NSRect) imageablePageBounds;

- (void) setPrinter: (NSPrinter *) printer;
- (void) setJobDisposition: (NSString *) value;

- (void) setPaperName: (NSString *) value;
- (void) setPaperSize: (NSSize) value;
- (void) setOrientation: (NSPrintingOrientation) value;

- (void) setHorizontalPagination: (NSPrintingPaginationMode) value;
- (void) setVerticalPagination: (NSPrintingPaginationMode) value;

- (void) setTopMargin: (CGFloat) value;
- (void) setBottomMargin: (CGFloat) value;
- (void) setLeftMargin: (CGFloat) value;
- (void) setRightMargin: (CGFloat) value;

- (void) setHorizontallyCentered: (BOOL) value;
- (void) setVerticallyCentered: (BOOL) value;

@property CGFloat scalingFactor;

- (void *) PMPrintSession;
- (void *) PMPageFormat;
- (void *) PMPrintSettings;

- (void) updateFromPMPageFormat;
- (void) updateFromPMPrintSettings;

- (void) setUpPrintOperationDefaultValues;

- (void) takeSettingsFromPDFInfo: (NSPDFInfo *) pdfInfo;

+ (void) setDefaultPrinter: (nullable NSPrinter *) printer;
+ (NSSize) sizeForPaperName: (NSString *) name;
- (instancetype) initWithCoder: (NSCoder *) coder;
@property(getter=isSelectionOnly) BOOL selectionOnly;
@end

APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintReversePageOrder;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintPagesAcross;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintPagesDown;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintTime;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintFaxNumber;
APPKIT_EXPORT NSPrintInfoAttributeKey const NSPrintJobSavingFileNameExtensionHidden;
APPKIT_EXPORT NSString * const NSPrintFormName;
APPKIT_EXPORT NSString * const NSPrintJobFeatures;
APPKIT_EXPORT NSString * const NSPrintManualFeed;
APPKIT_EXPORT NSString * const NSPrintPagesPerSheet;
APPKIT_EXPORT NSString * const NSPrintPaperFeed;
