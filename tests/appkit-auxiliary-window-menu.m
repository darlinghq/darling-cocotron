/*
 Copyright (C) 2027 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// With the menu strip inside the application's main window, a window declared
// NSWindowCollectionBehaviorFullScreenAuxiliary does not take the strip from another window that can carry it.
// Apple documents the flag for full screen only; this use of it is Darling's own design decision, as macOS has no
// menu inside windows.
//
//   appkit-auxiliary-window-menu           checks which window carries the strip and where the menu commands go
//   appkit-auxiliary-window-menu click N   shows a document window "Document" and an auxiliary window "Helper" for
//                                          N seconds, for real clicks, and prints the state and every command
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void check(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    fflush(stdout);
    if (!ok)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

@interface Owner : NSObject <NSWindowDelegate> {
  @public
    const char *name;
}
@end

@implementation Owner
- (void) mark: (id) sender {
    printf("MARK %s\n", name);
    fflush(stdout);
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    return YES;
}
@end

static NSWindow *makeWindow(NSString *title, NSRect frame, NSColor *color, const char *name) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSTitledWindowMask | NSClosableWindowMask |
                                                              NSMiniaturizableWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setTitle: title];
    [window setReleasedWhenClosed: NO];
    [window setBackgroundColor: color];
    Owner *owner = [[Owner alloc] init];
    owner->name = name;
    [window setDelegate: owner];
    return window;
}

static BOOL carries(NSWindow *window) {
    return [(id) window hasMainMenu];
}

static void expect(NSWindow *carrier, NSWindow *a, NSWindow *b, const char *what) {
    spin(0.5);
    check(carries(a) == (a == carrier) && carries(b) == (b == carrier), what);
}

static const char *title(NSWindow *window) {
    return window != nil ? [[window title] UTF8String] : "none";
}

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL click = argc > 2 && strcmp(argv[1], "click") == 0;

        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSMenu *bar = [[NSMenu alloc] initWithTitle: @""];
        // The first item is the application menu, which the strip shows under the application's name.
        [[bar addItemWithTitle: @"" action: NULL keyEquivalent: @""] setSubmenu: [[NSMenu alloc] initWithTitle: @""]];
        NSMenuItem *top = [bar addItemWithTitle: @"Actions" action: NULL keyEquivalent: @""];
        NSMenu *actions = [[NSMenu alloc] initWithTitle: @"Actions"];
        NSMenuItem *mark = [actions addItemWithTitle: @"Mark the window" action: @selector(mark:) keyEquivalent: @"m"];
        [top setSubmenu: actions];
        [NSApp setMainMenu: bar];
        [NSApp finishLaunching];
        [NSApp activateIgnoringOtherApps: YES];

        NSWindow *document = makeWindow(@"Document", NSMakeRect(60, 200, 420, 260),
                                        [NSColor colorWithCalibratedRed: 0.6 green: 0.7 blue: 1 alpha: 1], "Document");
        NSWindow *helper = makeWindow(@"Helper", NSMakeRect(560, 240, 320, 200),
                                      [NSColor colorWithCalibratedRed: 0.6 green: 1 blue: 0.6 alpha: 1], "Helper");
        [helper setCollectionBehavior: NSWindowCollectionBehaviorFullScreenAuxiliary];

        [document makeKeyAndOrderFront: nil];
        spin(1);

        if (click) {
            [helper makeKeyAndOrderFront: nil];
            NSDate *end = [NSDate dateWithTimeIntervalSinceNow: atof(argv[2])];
            NSString *last = nil;
            while ([end timeIntervalSinceNow] > 0) {
                spin(0.2);
                NSString *state = [NSString stringWithFormat: @"STATE key=%s main=%s strip=%s", title([NSApp keyWindow]),
                                   title([NSApp mainWindow]),
                                   carries(document) ? (carries(helper) ? "both" : "Document")
                                                     : (carries(helper) ? "Helper" : "none")];
                if (![state isEqualToString: last]) {
                    puts([state UTF8String]);
                    fflush(stdout);
                    [last release];
                    last = [state retain];
                }
            }
            return 0;
        }

        expect(document, document, helper, "the document window has the strip");
        [helper makeKeyAndOrderFront: nil];
        spin(0.5);
        check([NSApp keyWindow] == helper && [NSApp mainWindow] == helper, "the auxiliary window is key and main");
        expect(document, document, helper, "the strip stays in the document window");
        [actions update];
        check([mark isEnabled], "the item is enabled");
        check([NSApp targetForAction: @selector(mark:)] == [helper delegate], "the command goes to the auxiliary window");

        [helper setCollectionBehavior: NSWindowCollectionBehaviorDefault];
        expect(helper, document, helper, "without the flag the main window takes the strip");
        [helper setCollectionBehavior: NSWindowCollectionBehaviorFullScreenAuxiliary];
        expect(document, document, helper, "with the flag set again it goes back");

        [document orderOut: nil];
        expect(helper, document, helper, "the auxiliary window has it while the document window is not shown");
        [document orderFront: nil];
        expect(document, document, helper, "it goes back when the document window is shown again");

        [document miniaturize: nil];
        spin(1);
        if ([document isMiniaturized]) {
            expect(helper, document, helper, "the auxiliary window has it while the document window is minimized");
            [document deminiaturize: nil];
            spin(1);
            [helper makeKeyAndOrderFront: nil];
            expect(document, document, helper, "it goes back when the document window is restored");
        } else {
            puts("skip minimize: the window system did not minimize the window");
        }

        [document close];
        expect(helper, document, helper, "the auxiliary window has it after the document window closed");

        // A window that was never main comes before the auxiliary window too.
        NSWindow *second = makeWindow(@"Second", NSMakeRect(60, 200, 420, 260), [NSColor whiteColor], "Second");
        [second orderFront: nil];
        [helper makeKeyAndOrderFront: nil];
        expect(second, second, helper, "a shown window that was never main has it");

        printf("%d failures\n", failures);
    }
    return failures != 0;
}
