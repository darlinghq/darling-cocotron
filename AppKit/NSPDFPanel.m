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

#import <AppKit/NSOpenPanel.h>
#import <AppKit/NSPDFPanel.h>
#import <AppKit/NSViewController.h>

@implementation NSPDFPanel

@synthesize accessoryController = _accessoryController;
@synthesize options = _options;
@synthesize defaultFileName = _defaultFileName;

+ (NSPDFPanel *) panel {
    return [[[self alloc] init] autorelease];
}

// GUESS: the documentation gives no initial options; none are set.
- (instancetype) init {
    if ((self = [super init])) {
        _defaultFileName = [NSLocalizedStringFromTableInBundle(
                @"Untitled", nil, [NSBundle bundleForClass: [NSPDFPanel class]],
                @"The default file name of a PDF panel") copy];
    }
    return self;
}

- (void) dealloc {
    [_accessoryController release];
    [_defaultFileName release];
    [super dealloc];
}

#if __BLOCKS__
// GUESS: the handler gets NSModalResponseOK or NSModalResponseCancel, and without a window the panel runs modally.
- (void) beginSheetWithPDFInfo: (NSPDFInfo *) pdfInfo
                modalForWindow: (NSWindow *) docWindow
             completionHandler: (void (^)(NSInteger result)) completionHandler {
    NSSavePanel *panel;
    // The application may drop this panel while the sheet is up. The controls of the accessory view do not retain
    // their target, so the handler's block holds the controller.
    NSViewController *controller = [[_accessoryController retain] autorelease];
    id represented = [[[controller representedObject] retain] autorelease];

    if (_options & NSPDFPanelRequestsParentDirectory) {
        // The URL is the directory; the application appends the file names.
        NSOpenPanel *directoryPanel = [NSOpenPanel openPanel];

        [directoryPanel setCanChooseFiles: NO];
        [directoryPanel setCanChooseDirectories: YES];
        [directoryPanel setCanCreateDirectories: YES];
        [directoryPanel setAccessoryViewDisclosed: YES];
        panel = directoryPanel;
    } else {
        panel = [NSSavePanel savePanel];
        [panel setAllowedFileTypes: [NSArray arrayWithObject: @"pdf"]];
        // GUESS: a slash would make the name a path, so it is shown as a dash.
        NSString *name = [_defaultFileName stringByReplacingOccurrencesOfString: @"/"
                                                                     withString: @"-"
                                                                        options: NSLiteralSearch
                                                                          range: NSMakeRange(0, [_defaultFileName length])];
        if ([name length] > 0)
            [panel setNameFieldStringValue: [name stringByAppendingPathExtension: @"pdf"]];
    }
    if (controller != nil) {
        // QUIRK: the info is the represented object only while the panel is up. The accessoryController page says
        // that the panel passes it to the controller, but on macOS 26.7.3 it was not the represented object after
        // a cancelled panel. Only that was measured, about half a second after the handler. GUESS: it is there while
        // the panel is up, and the earlier object is back when the handler runs, also after a confirmed panel.
        // Test: tests/appkit-pdf-panel.m.
        [controller setRepresentedObject: pdfInfo];
        [panel setAccessoryView: [controller view]];
    }
    [panel beginSheetModalForWindow: docWindow
                  completionHandler: ^(NSModalResponse response) {
                      if (response == NSModalResponseOK)
                          [pdfInfo setURL: [panel URL]];
                      // removing the view would drop text that is still being edited in it
                      [panel makeFirstResponder: nil];
                      // the panel is never released and would go on holding and observing the view
                      [panel setAccessoryView: nil];
                      // before the handler, which may show the panel again; this also keeps the controller until here
                      [controller setRepresentedObject: represented];
                      if (completionHandler != nil)
                          completionHandler(response);
                  }];
}
#endif /* __BLOCKS__ */

@end
