/* Copyright (c) 2026 Darling developers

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

#import <AppKit/NSPDFInfo.h>
#import <Foundation/Foundation.h>

@class NSViewController, NSWindow;

NS_ASSUME_NONNULL_BEGIN

// GUESS: the values are not in Apple's public documentation. They are those of GNUstep's public NSPDFPanel.h.
// NOT TO BE MERGED before the values of NSPDFPanelOptions are confirmed on macOS.
typedef NS_OPTIONS(NSInteger, NSPDFPanelOptions) {
    NSPDFPanelShowsPaperSize = 1 << 2,
    NSPDFPanelShowsOrientation = 1 << 3,
    NSPDFPanelRequestsParentDirectory = 1 << 24,
};

// An export panel made of NSSavePanel, or of NSOpenPanel with NSPDFPanelRequestsParentDirectory. It has no paper
// size menu and no orientation control: NSPDFPanelShowsPaperSize and NSPDFPanelShowsOrientation are stored only.
// It has no tag field and no hide-extension checkbox either, so those values of the NSPDFInfo stay.
@interface NSPDFPanel : NSObject {
    NSViewController *_accessoryController;
    NSPDFPanelOptions _options;
    NSString *_defaultFileName;
}

+ (NSPDFPanel *) panel;

@property(nullable, strong) NSViewController *accessoryController;
@property NSPDFPanelOptions options;
@property(copy) NSString *defaultFileName;

#if __BLOCKS__
- (void) beginSheetWithPDFInfo: (NSPDFInfo *) pdfInfo
                modalForWindow: (nullable NSWindow *) docWindow
             completionHandler: (void (^)(NSInteger result)) completionHandler;
#endif /* __BLOCKS__ */

@end

NS_ASSUME_NONNULL_END
