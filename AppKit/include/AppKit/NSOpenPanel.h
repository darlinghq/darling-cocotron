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

#import <AppKit/NSSavePanel.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSOpenPanel : NSSavePanel {
    NSArray *_filenames;
    BOOL _allowsMultipleSelection;
    BOOL _canChooseDirectories;
    BOOL _canChooseFiles;
    BOOL _resolvesAliases;
}

+ (NSOpenPanel *) openPanel;

- (NSArray *) filenames;
- (NSArray<NSURL *> *) URLs;

- (NSInteger) runModalForDirectory: (nullable NSString *) directory
                              file: (nullable NSString *) file
                             types: (nullable NSArray *) types;
- (NSModalResponse) runModalForTypes: (nullable NSArray *) types;

@property(nonatomic) BOOL allowsMultipleSelection;
@property(nonatomic) BOOL canChooseDirectories;
@property(nonatomic) BOOL canChooseFiles;
@property(nonatomic) BOOL resolvesAliases;
// Whether the open panel shows its accessory view; NO until the user presses the panel's Options button or this is set.
@property(getter=isAccessoryViewDisclosed) BOOL accessoryViewDisclosed API_AVAILABLE(macos(10.11));


- (void) beginSheetForDirectory: (nullable NSString *) path
                           file: (nullable NSString *) name
                          types: (nullable NSArray *) fileTypes
                 modalForWindow: (nullable NSWindow *) docWindow
                  modalDelegate: (nullable id) modalDelegate
                 didEndSelector: (nullable SEL) didEndSelector
                    contextInfo: (nullable void *) contextInfo;

@property BOOL canDownloadUbiquitousContents API_AVAILABLE(macos(10.7));
@property BOOL canResolveUbiquitousConflicts API_AVAILABLE(macos(10.7));
- (void) beginForDirectory: (nullable NSString *) path
                     file: (nullable NSString *) name
                    types: (nullable NSArray<NSString *> *) fileTypes
         modelessDelegate: (nullable id) delegate
           didEndSelector: (nullable SEL) selector
              contextInfo: (nullable void *) contextInfo;
@end

NS_ASSUME_NONNULL_END
