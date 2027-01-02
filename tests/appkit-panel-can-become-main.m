// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// Unlike a plain NSPanel, standalone NSOpenPanel and NSSavePanel instances
// answer YES to -canBecomeMainWindow even before they are shown, transition
// through -makeMainWindow / -becomeMainWindow, and answer NO while marked as
// a doc-modal sheet or running under NSRunAllSheetsAsModalPanel.
// Evidence: black-box observation on macOS 26.1 (25B78), arm64 (probe W1).

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int didBecomeMainCount;

static void expectBool(const char *what, BOOL got, BOOL expected) {
    printf("%s: %s (got %d, expected %d)\n",
           got == expected ? "PASS" : "FAIL", what, got ? 1 : 0, expected ? 1 : 0);
    if (got != expected)
        failures++;
}

@interface SheetProbe : NSObject {
@public
    NSSavePanel *panel;
    BOOL sawSheetState;
    BOOL sheetEnded;
}
- (void) windowDidBecomeMain: (NSNotification *) note;
- (void) checkAndCancel: (NSTimer *) timer;
@end

@implementation SheetProbe
- (void) windowDidBecomeMain: (NSNotification *) note {
    (void)note;
    didBecomeMainCount++;
}

- (void) checkAndCancel: (NSTimer *) timer {
    (void)timer;
    sawSheetState = YES;
    expectBool("modal-panel sheet has isSheet NO", [panel isSheet], NO);
    expectBool("modal-panel sheet refuses canBecomeMainWindow", [panel canBecomeMainWindow], NO);
    expectBool("modal-panel sheet did not become mainWindow on show", [NSApp mainWindow] != panel, YES);
    int before = didBecomeMainCount;
    [panel makeMainWindow];
    expectBool("modal-panel sheet makeMainWindow does not set mainWindow", [NSApp mainWindow] != panel, YES);
    expectBool("modal-panel sheet posts no DidBecomeMain notification", didBecomeMainCount == before, YES);
    [panel cancel: nil];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SheetProbe *probe = [[SheetProbe alloc] init];
        [[NSNotificationCenter defaultCenter] addObserver: probe
                                                 selector: @selector(windowDidBecomeMain:)
                                                     name: NSWindowDidBecomeMainNotification
                                                   object: nil];

        NSPanel *plain = [[NSPanel alloc]
                initWithContentRect: NSMakeRect(100, 100, 240, 160)
                          styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing: NSBackingStoreBuffered
                              defer: YES];
        NSWindow *host = [[NSWindow alloc]
                initWithContentRect: NSMakeRect(100, 100, 320, 240)
                          styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing: NSBackingStoreBuffered
                              defer: YES];
        NSOpenPanel *open = [NSOpenPanel openPanel];
        NSSavePanel *save = [NSSavePanel savePanel];

        expectBool("plain NSPanel cannot become main window", [plain canBecomeMainWindow], NO);
        expectBool("new unshown NSOpenPanel can become main window", [open canBecomeMainWindow], YES);
        expectBool("new unshown NSSavePanel can become main window", [save canBecomeMainWindow], YES);

        int before = didBecomeMainCount;
        [plain makeMainWindow];
        expectBool("plain NSPanel makeMainWindow does not become main", [NSApp mainWindow] != plain, YES);
        expectBool("plain NSPanel posts no DidBecomeMain notification", didBecomeMainCount == before, YES);

        before = didBecomeMainCount;
        [open makeMainWindow];
        expectBool("NSOpenPanel becomes main window", [NSApp mainWindow] == open, YES);
        expectBool("NSOpenPanel posts DidBecomeMain notification", didBecomeMainCount == before + 1, YES);

        before = didBecomeMainCount;
        [save makeMainWindow];
        expectBool("NSSavePanel becomes main window", [NSApp mainWindow] == save, YES);
        expectBool("NSSavePanel posts DidBecomeMain notification", didBecomeMainCount == before + 1, YES);

        [host orderFront: nil];
        [host makeMainWindow];
        expectBool("host window becomes main before doc-modal NSOpenPanel check", [NSApp mainWindow] == host, YES);
        [open setStyleMask: [open styleMask] | NSWindowStyleMaskDocModalWindow];
        expectBool("doc-modal NSOpenPanel cannot become main window", [open canBecomeMainWindow], NO);
        before = didBecomeMainCount;
        [open makeMainWindow];
        expectBool("doc-modal NSOpenPanel makeMainWindow refused", [NSApp mainWindow] != open, YES);
        expectBool("doc-modal NSOpenPanel posts no DidBecomeMain notification", didBecomeMainCount == before, YES);
        [open setStyleMask: [open styleMask] & ~NSWindowStyleMaskDocModalWindow];
        expectBool("restored NSOpenPanel can become main window", [open canBecomeMainWindow], YES);

        [host makeMainWindow];
        expectBool("host window becomes main before doc-modal NSSavePanel check", [NSApp mainWindow] == host, YES);
        [save setStyleMask: [save styleMask] | NSWindowStyleMaskDocModalWindow];
        expectBool("doc-modal NSSavePanel cannot become main window", [save canBecomeMainWindow], NO);
        before = didBecomeMainCount;
        [save makeMainWindow];
        expectBool("doc-modal NSSavePanel makeMainWindow refused", [NSApp mainWindow] != save, YES);
        expectBool("doc-modal NSSavePanel posts no DidBecomeMain notification", didBecomeMainCount == before, YES);
        [save setStyleMask: [save styleMask] & ~NSWindowStyleMaskDocModalWindow];
        expectBool("restored NSSavePanel can become main window", [save canBecomeMainWindow], YES);

#if __BLOCKS__
        [[NSUserDefaults standardUserDefaults] setBool: YES forKey: @"NSRunAllSheetsAsModalPanel"];
        [host makeMainWindow];
        probe->panel = open;
        NSTimer *timer = [NSTimer timerWithTimeInterval: 0.0
                                                 target: probe
                                               selector: @selector(checkAndCancel:)
                                               userInfo: nil
                                                repeats: NO];
        [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
        [open beginSheetModalForWindow: host completionHandler: ^(NSModalResponse result) {
            (void)result;
            probe->sheetEnded = YES;
        }];
        expectBool("modal-panel sheet probe fired", probe->sawSheetState, YES);
        expectBool("modal-panel sheet completion handler fired", probe->sheetEnded, YES);
        expectBool("NSOpenPanel can become main again after sheet ends", [open canBecomeMainWindow], YES);
#endif /* __BLOCKS__ */

        [[NSNotificationCenter defaultCenter] removeObserver: probe];
        [probe release];
        [host release];
        [plain release];
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
