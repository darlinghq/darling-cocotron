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
#import <AppKit/AppKitIvarLayout.h>

@class NSPrintInfo, NSWindow;
@class NSView, NSViewController;

typedef NS_ENUM(NSInteger, NSPageLayoutResult) {
    NSPageLayoutResultCancelled = 0,
    NSPageLayoutResultChanged,
};

@interface NSPageLayout : NSObject {
    NS_LEGACY_IVAR_PAD(_NSPageLayoutReserved, 184)
}

+ (NSPageLayout *) pageLayout;

- (int) runModalWithPrintInfo: (NSPrintInfo *) printInfo;
- (int) runModal;
// Runs the panel modally (not as a sheet), then sends didEndSelector
// (pageLayoutDidEnd:returnCode:contextInfo:) to the delegate.
- (void) beginSheetWithPrintInfo: (NSPrintInfo *) printInfo
                  modalForWindow: (NSWindow *) docWindow
                        delegate: (id) delegate
                  didEndSelector: (SEL) didEndSelector
                     contextInfo: (void *) contextInfo;

@property(nullable, retain) NSView *accessoryView;
@property(readonly, retain) NSPrintInfo *printInfo;
#if __BLOCKS__
- (void) beginSheetUsingPrintInfo: (NSPrintInfo *) printInfo onWindow: (NSWindow *) parentWindow
              completionHandler: (nullable void (^)(NSInteger result)) completionHandler API_AVAILABLE(macos(10.9));
#endif

@property(readonly, copy) NSArray<NSViewController *> *accessoryControllers;
- (void) addAccessoryController: (NSViewController *) controller;
- (void) removeAccessoryController: (NSViewController *) controller;
- (void) readPrintInfo;
- (void) writePrintInfo;
@end
