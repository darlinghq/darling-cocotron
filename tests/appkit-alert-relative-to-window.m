/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */

// NSRun*AlertPanelRelativeToWindow run the alert modally, positioned relative to the given
// document window (AppKit Functions reference), and return the code the modal session ends with.
// The panel is found through -[NSApplication modalWindow] from a timer in the modal run-loop
// mode, checked and ended with -stopModalWithCode:. Run it with DARLING_APPKIT_BACKEND=x11 and
// =wayland.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(condition, description) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL: %s\n", description); \
        failures++; \
    } \
} while (0)

@interface Finisher : NSObject {
@public
    NSWindow *document;
    BOOL sawPanel;
    BOOL centred;
    NSRect documentFrame;
    NSRect panelFrame;
}
- (void)finish:(NSTimer *)timer;
@end

@implementation Finisher
- (void)finish:(NSTimer *)timer
{
    NSWindow *panel = [NSApp modalWindow];
    sawPanel = panel != nil;
    centred = NO;
    if (panel != nil && document != nil) {
        documentFrame = [document frame];
        panelFrame = [panel frame];
        centred = fabs(NSMidX(documentFrame) - NSMidX(panelFrame)) <= 1 &&
                  fabs(NSMidY(documentFrame) - NSMidY(panelFrame)) <= 1;
    }
    [NSApp stopModalWithCode:42];
}
@end

static void schedule(Finisher *finisher)
{
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 target:finisher
                                           selector:@selector(finish:) userInfo:nil repeats:NO];
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *document = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 400, 500, 260)
                                                         styleMask:NSWindowStyleMaskTitled
                                                           backing:NSBackingStoreBuffered
                                                             defer:NO];
        [document orderFront:nil];

        Finisher *finisher = [[Finisher alloc] init];
        finisher->document = document;

        schedule(finisher);
        NSInteger code = NSRunAlertPanelRelativeToWindow(@"Title", @"Value %d", @"OK", @"Cancel", nil,
                                                         document, 7);
        CHECK(code == 42, "NSRunAlertPanelRelativeToWindow returns the modal session's code");
        CHECK(finisher->sawPanel, "the alert is the modal window");
        CHECK(finisher->centred, "the alert is centred on the document window");
        if (!finisher->centred)
            fprintf(stderr, "document %s, panel %s\n", NSStringFromRect(finisher->documentFrame).UTF8String,
                    NSStringFromRect(finisher->panelFrame).UTF8String);

        schedule(finisher);
        code = NSRunInformationalAlertPanelRelativeToWindow(@"Title", @"Text", @"OK", nil, nil, document);
        CHECK(code == 42, "NSRunInformationalAlertPanelRelativeToWindow returns the modal code");
        CHECK(finisher->sawPanel && finisher->centred, "the informational alert is centred on the window");

        schedule(finisher);
        code = NSRunCriticalAlertPanelRelativeToWindow(@"Title", @"Text", @"OK", nil, nil, document);
        CHECK(code == 42, "NSRunCriticalAlertPanelRelativeToWindow returns the modal code");
        CHECK(finisher->sawPanel && finisher->centred, "the critical alert is centred on the window");

        // A nil document window gives an ordinary modal alert.
        finisher->document = nil;
        schedule(finisher);
        code = NSRunAlertPanelRelativeToWindow(@"Title", @"Text", @"OK", nil, nil, nil);
        CHECK(code == 42, "a nil document window still runs the alert modally");
        CHECK(finisher->sawPanel, "the alert without a document window is the modal window");
    }

    if (failures == 0)
        puts("PASS: alert panels relative to a window");
    return failures != 0;
}
