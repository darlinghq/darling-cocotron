// Copyright (C) 2027 Lubos Dolezel
//
// Each call of +openPanel and +savePanel returns an autoreleased panel: one that the caller does not retain is
// gone soon after the autorelease pool is drained, whether it was shown or not. A panel that the caller retained,
// or that is shown without running modally, stays until it is released or dismissed.
// Evidence: observed on macOS 10.14.4, i386 and x86_64, for panels that were made and that ran modally.

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int gone, failures;
static char key;

@interface PanelSentinel : NSObject
@end

@implementation PanelSentinel
- (void) dealloc {
    gone++;
    [super dealloc];
}
@end

@interface PanelCloser : NSObject
@end

@implementation PanelCloser
- (void) close: (NSSavePanel *) panel {
    [panel cancel: nil];
}
@end

static void check(const char *what, int got, int expected) {
    printf("%s: %s, %d of %d\n", got == expected ? "PASS" : "FAIL", what, got, expected);
    if (got != expected)
        failures++;
}

static NSSavePanel *makePanel(BOOL save) {
    NSSavePanel *panel = save ? [NSSavePanel savePanel] : [NSOpenPanel openPanel];
    PanelSentinel *sentinel = [[PanelSentinel alloc] init];

    objc_setAssociatedObject(panel, &key, sentinel, OBJC_ASSOCIATION_RETAIN);
    [sentinel release];
    return panel;
}

// Runs the event loop of the application: windows that nobody refers to may be let go of there.
static void spin(double seconds) {
    NSDate *end = [[NSDate alloc] initWithTimeIntervalSinceNow: seconds];

    while ([end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];

        if (event != nil)
            [NSApp sendEvent: event];
        [pool drain];
    }
    [end release];
}

int main(void) {
    NSAutoreleasePool *outer = [NSAutoreleasePool new];
    PanelCloser *closer = [[PanelCloser alloc] init];
    NSArray *modes = [NSArray arrayWithObjects: NSModalPanelRunLoopMode, NSDefaultRunLoopMode, nil];

    [NSApplication sharedApplication];
    for (int save = 0; save < 2; save++) {
        const char *kind = save ? "save" : "open";
        char what[80];

        gone = 0;
        for (int i = 0; i < 5; i++) {
            NSAutoreleasePool *pool = [NSAutoreleasePool new];

            makePanel(save);
            [pool drain];
            spin(0.1);
        }
        snprintf(what, sizeof(what), "%s panels not shown are gone", kind);
        check(what, gone, 5);

        gone = 0;
        for (int i = 0; i < 5; i++) {
            NSAutoreleasePool *pool = [NSAutoreleasePool new];
            NSSavePanel *panel = makePanel(save);

            [closer performSelector: @selector(close:) withObject: panel afterDelay: 0.3 inModes: modes];
            [panel runModal];
            [pool drain];
            spin(0.1);
        }
        snprintf(what, sizeof(what), "%s panels that ran modally are gone", kind);
        check(what, gone, 5);

        gone = 0;
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSSavePanel *kept = [makePanel(save) retain];

        [closer performSelector: @selector(close:) withObject: kept afterDelay: 0.3 inModes: modes];
        [kept runModal];
        [pool drain];
        spin(0.1);
        snprintf(what, sizeof(what), "a retained %s panel outlives its run", kind);
        check(what, gone, 0);
        pool = [NSAutoreleasePool new];
        [kept release];
        [pool drain];
        spin(0.1);
        snprintf(what, sizeof(what), "the retained %s panel is gone once released", kind);
        check(what, gone, 1);

#if __BLOCKS__
        gone = 0;
        __block int answered = 0;
        pool = [NSAutoreleasePool new];
        NSSavePanel *shown = makePanel(save);

        [shown beginWithCompletionHandler: ^(NSModalResponse response) {
            answered++;
        }];
        [pool drain];
        spin(0.3);
        snprintf(what, sizeof(what), "a %s panel shown modelessly stays", kind);
        check(what, gone, 0);
        if (gone == 0) {
            pool = [NSAutoreleasePool new];
            [shown cancel: nil];
            [pool drain];
        }
        spin(0.3);
        snprintf(what, sizeof(what), "the handler of the %s panel ran", kind);
        check(what, answered, 1);
        snprintf(what, sizeof(what), "the dismissed %s panel is gone", kind);
        check(what, gone, 1);

        gone = 0;
        answered = 0;
        NSWindow *parent = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 500)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [parent setReleasedWhenClosed: NO];
        [parent orderFront: nil];
        pool = [NSAutoreleasePool new];
        shown = makePanel(save);
        [shown beginSheetModalForWindow: parent completionHandler: ^(NSModalResponse response) {
            answered++;
        }];
        [pool drain];
        spin(0.5);
        snprintf(what, sizeof(what), "a %s panel shown as a sheet stays", kind);
        check(what, gone, 0);
        if (gone == 0) {
            pool = [NSAutoreleasePool new];
            [shown cancel: nil];
            [pool drain];
        }
        spin(0.5);
        snprintf(what, sizeof(what), "the handler of the %s sheet ran", kind);
        check(what, answered, 1);
        snprintf(what, sizeof(what), "the dismissed %s sheet is gone", kind);
        check(what, gone, 1);
        [parent close];
        [parent release];
#endif
    }
    [closer release];
    [outer drain];
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
