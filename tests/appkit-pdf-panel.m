// CFLAGS: -DDARLING=1 -framework Foundation -framework AppKit
// NSPDFPanel's members and the save panel it shows: confirmed and cancelled, without a window and as a sheet, and
// with NSPDFPanelRequestsParentDirectory. The panel is confirmed with -ok: and -cancel:, without user interaction.
// What Apple's documentation does not say is marked GUESS. Needs a display, and the desktop file chooser must be
// off (DesktopFileChooser unset). No ARC.
// The checks under DARLING need the save panel's contents or confirm it: on macOS 26.7.3 the former failed and
// the confirmed panel timed out.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

static BOOL controllerDeallocated;

@interface Accessory : NSViewController
@end
@implementation Accessory
- (void) dealloc {
    controllerDeallocated = YES;
    [super dealloc];
}
@end

// Presses a button of the save panel once it is up.
@interface Presser : NSObject {
  @public
    NSWindow *_window;
    SEL _button;
    NSString *_name;
    BOOL _accessoryShown;
    NSView *_accessory;
    NSTextField *_typeInto;
    NSViewController *_controller;
    id _represented;
}
@end
@implementation Presser
- (void) press {
    NSSavePanel *panel = (NSSavePanel *) (_window != nil ? [_window attachedSheet] : [NSApp modalWindow]);
    if (![panel isKindOfClass: [NSSavePanel class]]) {
        printf("FAIL: no save panel is shown\n");
        exit(1);
    }
    if (![panel isKindOfClass: [NSOpenPanel class]])
        _name = [[panel nameFieldStringValue] copy];
    _accessoryShown = _accessory != nil && [_accessory window] == panel;
    _represented = [_controller representedObject];
    if (_typeInto != nil) {
        // leaves the field in editing
        [panel makeFirstResponder: _typeInto];
        CHECK([_typeInto currentEditor] != nil, "the accessory field is being edited");
        [(NSTextView *) [_typeInto currentEditor] insertText: @"typed"];
    }
    [panel performSelector: _button withObject: nil];
}
@end

// Runs the event loop until the handler has been called, and a little longer for a second call.
static void waitFor(const int *calls) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
    NSDate *settle = nil;
    while ([limit timeIntervalSinceNow] > 0 && (settle == nil || [settle timeIntervalSinceNow] > 0)) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        if (*calls > 0 && settle == nil)
            settle = [NSDate dateWithTimeIntervalSinceNow: 0.5];
    }
}

// Shows the PDF panel, presses the button and returns the result; the handler must run exactly once.
static NSInteger show(NSPDFPanel *panel, NSPDFInfo *info, Presser *presser) {
    __block int calls = 0;
    __block NSInteger result = -1;
#ifdef DARLING
    __block BOOL detached = NO;
    NSView *accessory = presser->_accessory;
#endif

    [presser performSelector: @selector(press) withObject: nil afterDelay: 0.5
                     inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
    [panel beginSheetWithPDFInfo: info modalForWindow: presser->_window completionHandler: ^(NSInteger response) {
        calls++;
        result = response;
#ifdef DARLING
        detached = [accessory superview] == nil;
#endif
    }];
    waitFor(&calls);
    CHECK(calls == 1, "the completion handler is called exactly once");
#ifdef DARLING
    CHECK(detached, "the accessory view is out of the panel when the handler runs");
#endif
    return result;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(60); // a modal panel that is never dismissed must not hang the run
    @autoreleasepool {
        [NSApplication sharedApplication];
        // by name, so that a build without the class prints a FAIL line instead of failing to link
        Class panelClass = NSClassFromString(@"NSPDFPanel"), infoClass = NSClassFromString(@"NSPDFInfo");
        if (panelClass == Nil || infoClass == Nil) {
            printf("FAIL: NSPDFPanel and NSPDFInfo exist\n");
            return 1;
        }
        NSPDFPanel *panel = [panelClass panel];
        CHECK(panel.accessoryController == nil && [panel.defaultFileName isEqual: @"Untitled"],
              "no accessory controller, and \"Untitled\" (documented)");
        CHECK(panel.options == 0, "GUESS: no options are set");
        CHECK(NSPDFPanelShowsPaperSize == 1 << 2 && NSPDFPanelShowsOrientation == 1 << 3 &&
              NSPDFPanelRequestsParentDirectory == 1 << 24, "option values");

        NSViewController *accessory = [[NSViewController alloc] init];
        accessory.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)] autorelease];
        panel.accessoryController = accessory;
        panel.defaultFileName = @"Report";

        NSPDFInfo *info = [[infoClass alloc] init];
        info.tagNames = @[ @"red" ];
        info.fileExtensionHidden = YES;

        Presser *presser = [[Presser alloc] init];
        presser->_accessory = accessory.view;
        presser->_controller = accessory;
        presser->_button = @selector(cancel:);
        CHECK(show(panel, info, presser) == NSModalResponseCancel, "GUESS: cancelled");
        CHECK(info.URL == nil, "a cancelled panel leaves the URL alone");
        CHECK(accessory.representedObject != info, "QUIRK: the info is not the represented object afterwards");
#ifdef DARLING
        CHECK([presser->_name isEqual: @"Report.pdf"], "the name field offers the default name");
        CHECK(presser->_accessoryShown, "the accessory view is in the panel");
        CHECK(presser->_represented == info, "GUESS: the controller represents the info while the panel is up");

        presser->_button = @selector(ok:);
        CHECK(show(panel, info, presser) == NSModalResponseOK, "GUESS: saved");
        CHECK([[info.URL lastPathComponent] isEqual: @"Report.pdf"], "the URL is written to the info");
        CHECK(info.fileExtensionHidden && [info.tagNames isEqual: (@[ @"red" ])],
              "what the panel cannot edit stays");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 500)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        presser->_window = window;
        info.URL = nil;
        CHECK(show(panel, info, presser) == NSModalResponseOK &&
              [[info.URL lastPathComponent] isEqual: @"Report.pdf"], "saved from a sheet");

        panel.defaultFileName = @"Re: 12/22";
        info.URL = nil;
        CHECK(show(panel, info, presser) == NSModalResponseOK &&
              [presser->_name isEqual: @"Re: 12-22.pdf"] && [[info.URL lastPathComponent] isEqual: @"Re: 12-22.pdf"],
              "GUESS: a slash in the default name is a dash in the panel");
        CHECK([panel.defaultFileName isEqual: @"Re: 12/22"], "the property stays as set");

        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 100, 22)];
        [accessory.view addSubview: field];
        presser->_typeInto = field;
        CHECK(show(panel, info, presser) == NSModalResponseOK && [[field stringValue] isEqual: @"typed"],
              "text still being edited in the accessory view is kept");
        presser->_typeInto = nil;

        // the handler shows the panel again as a sheet, with a second info
        NSPDFInfo *second = [[infoClass alloc] init];
        NSString *original = @"original";
        accessory.representedObject = original;
        presser->_button = @selector(cancel:);
        __block int firstCalls = 0, secondCalls = 0;
        [presser performSelector: @selector(press) withObject: nil afterDelay: 0.5
                         inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
        [panel beginSheetWithPDFInfo: info modalForWindow: window completionHandler: ^(NSInteger response) {
            firstCalls++;
            [presser performSelector: @selector(press) withObject: nil afterDelay: 0.5
                             inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
            [panel beginSheetWithPDFInfo: second modalForWindow: window completionHandler: ^(NSInteger again) {
                secondCalls++;
            }];
        }];
        waitFor(&secondCalls);
        CHECK(firstCalls == 1 && secondCalls == 1, "a handler can show the panel again");
        CHECK(presser->_represented == second, "the second info is the represented object while its sheet is up");
        CHECK(accessory.representedObject == original, "the original represented object comes back");
        presser->_button = @selector(ok:);

        panel.options = NSPDFPanelRequestsParentDirectory;
        info.URL = nil;
        CHECK(show(panel, info, presser) == NSModalResponseOK, "a directory is chosen");
        BOOL isDirectory = NO;
        CHECK(info.URL != nil && [[NSFileManager defaultManager] fileExistsAtPath: [info.URL path]
                                                                      isDirectory: &isDirectory] && isDirectory,
              "with NSPDFPanelRequestsParentDirectory the URL is a directory");

        // the application drops the PDF panel and the controller while the sheet is up
        __block int calls = 0;
        @autoreleasepool {
            NSPDFPanel *dropped = [[panelClass alloc] init];
            Accessory *controller = [[Accessory alloc] init];
            controller.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)] autorelease];
            dropped.accessoryController = controller;
            [controller release];
            [dropped beginSheetWithPDFInfo: info modalForWindow: window completionHandler: ^(NSInteger response) {
                calls++;
            }];
            [dropped release];
        }
        CHECK(!controllerDeallocated, "the accessory controller lives while the sheet is up");
        presser->_accessory = nil;
        presser->_button = @selector(cancel:);
        [presser performSelector: @selector(press) withObject: nil afterDelay: 0.5
                         inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
        @autoreleasepool {
            waitFor(&calls);
        }
        CHECK(calls == 1, "the sheet of a dropped panel still reports");
        CHECK(controllerDeallocated, "the accessory controller is released after the handler");

        // no handler
        [presser performSelector: @selector(press) withObject: nil afterDelay: 0.5
                         inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
        presser->_window = nil;
        void (^none)(NSInteger) = nil;
        [panel beginSheetWithPDFInfo: info modalForWindow: nil completionHandler: none];
#endif
    }
    if (failures == 0)
        printf("PASS: NSPDFPanel\n");
    return failures != 0;
}
