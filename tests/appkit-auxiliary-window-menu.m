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
//                                          N seconds, for real clicks and keys, and prints the state, what the two
//                                          text fields hold and every command (driven by
//                                          appkit-auxiliary-window-menu.sh)
//   appkit-auxiliary-window-menu other N   shows a window "Other" for N seconds, as another program
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// cocotron's strip view
@interface NSView (DarlingMenuStrip)
- (NSUInteger) itemIndexAtPoint: (NSPoint) point;
@end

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

static NSTextField *addField(NSWindow *window) {
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 20, 200, 24)];
    [[window contentView] addSubview: field];
    [window setInitialFirstResponder: field];
    return field;
}

// What the field holds, the text being edited included.
static const char *contents(NSTextField *field) {
    NSText *editor = [field currentEditor];
    return [(editor != nil ? [editor string] : [field stringValue]) UTF8String];
}

// Where the middle of the second menu title is in the window's strip, from the top left of what the window shows.
static void sayTitle(NSWindow *window) {
    NSView *strip = nil;
    for (NSView *view in [[[window contentView] superview] subviews])
        if ([view respondsToSelector: @selector(itemIndexAtPoint:)])
            strip = view;
    CGFloat first = -1, last = -1;
    for (CGFloat x = 0; x < [strip bounds].size.width; x++)
        if ([(id) strip itemIndexAtPoint: NSMakePoint(x, NSMidY([strip bounds]))] == 1) {
            if (first < 0)
                first = x;
            last = x;
        }
    printf("TITLE %d %d\n", (int) ((first + last) / 2), (int) ([strip bounds].size.height / 2));
    fflush(stdout);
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

        if (argc > 2 && strcmp(argv[1], "other") == 0) {
            [NSApp setMainMenu: nil];
            [makeWindow(@"Other", NSMakeRect(600, 80, 200, 120), [NSColor grayColor], "Other") makeKeyAndOrderFront: nil];
            puts("OTHER");
            fflush(stdout);
            spin(atof(argv[2]));
            return 0;
        }

        NSWindow *document = makeWindow(@"Document", NSMakeRect(60, 200, 420, 260),
                                        [NSColor colorWithCalibratedRed: 0.6 green: 0.7 blue: 1 alpha: 1], "Document");
        NSWindow *helper = makeWindow(@"Helper", NSMakeRect(560, 240, 320, 200),
                                      [NSColor colorWithCalibratedRed: 0.6 green: 1 blue: 0.6 alpha: 1], "Helper");
        [helper setCollectionBehavior: NSWindowCollectionBehaviorFullScreenAuxiliary];
        NSTextField *documentField = nil, *helperField = nil;
        if (click) {
            documentField = addField(document);
            helperField = addField(helper);
        }

        [document makeKeyAndOrderFront: nil];
        spin(1);

        if (click) {
            [helper makeKeyAndOrderFront: nil];
            spin(1);
            sayTitle(document);
            NSDate *end = [NSDate dateWithTimeIntervalSinceNow: atof(argv[2])];
            NSString *last = nil;
            while ([end timeIntervalSinceNow] > 0) {
                spin(0.2);
                NSString *state = [NSString stringWithFormat: @"STATE key=%s main=%s strip=%s active=%d Document=%s Helper=%s",
                                   title([NSApp keyWindow]), title([NSApp mainWindow]),
                                   carries(document) ? (carries(helper) ? "both" : "Document")
                                                     : (carries(helper) ? "Helper" : "none"),
                                   [NSApp isActive], contents(documentField), contents(helperField)];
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
