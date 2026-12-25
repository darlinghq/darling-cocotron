// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
//
// The first frame of a window reaches the screen, whatever the window system says while the window draws it. A view
// may ask for the state of the keys and buttons in -drawRect: (a menu view does, for the alternate items of the
// Option key); the question must not run the window's events, which would resize the window and replace its backing
// store in the middle of the drawing and leave a blank one on the screen.
//
// The window has an in-window menu (a main menu set before launch), which changes its frame right after it is
// ordered in, and a content view that is red all over and asks for the modifier flags in its first drawings and in
// one made just after the window asked to go fullscreen. The program prints READY once the window has settled and,
// some seconds later, PASS or FAIL for the notifications of the window seen from inside those questions, and exits.
//
// Usage: appkit-first-frame
// Run it from appkit-first-frame.sh, which also looks at the screen.
#import <AppKit/AppKit.h>
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int asking;
static int duringQuestions;

@interface FirstFrameView : NSView {
    int _draws;
}
- (void) askInNextDraw;
@end

@implementation FirstFrameView
- (void) askInNextDraw {
    _draws = 2;
}

- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill([self bounds]);
    if (_draws++ < 3) {
        asking = 1;
        for (int i = 0; i < 100; i++) {
            usleep(2000);
            (void) CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
        }
        asking = 0;
    }
}
@end

@interface FirstFrameDelegate : NSObject <NSApplicationDelegate> {
    NSWindow *_window;
    FirstFrameView *_view;
}
@end

@implementation FirstFrameDelegate
- (void) windowSaid: (NSNotification *) notification {
    if (asking) {
        duringQuestions++;
        printf("during a question: %s\n", [[notification name] UTF8String]);
    }
}

- (void) applicationDidFinishLaunching: (NSNotification *) notification {
    _window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
                                          styleMask: NSTitledWindowMask | NSClosableWindowMask
                                            backing: NSBackingStoreBuffered
                                              defer: NO];
    [_window setTitle: @"first-frame"];
    NSArray *names = @[
        NSWindowDidResizeNotification, NSWindowDidMoveNotification, NSWindowDidExposeNotification,
        NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification
    ];
    for (NSString *name in names)
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(windowSaid:)
                                                     name: name
                                                   object: _window];
    FirstFrameView *view = [[FirstFrameView alloc] initWithFrame: NSMakeRect(0, 0, 500, 300)];
    [_window setContentView: view];
    _view = view;
    [_window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    [self performSelector: @selector(ready) withObject: nil afterDelay: 2];
}

// The first frame is on the screen now, to be looked at.
- (void) ready {
    printf("READY\n");
    [self performSelector: @selector(askForFullScreenAndDraw) withObject: nil afterDelay: 3];
}

// The window goes fullscreen, which the window system answers with events of its own some time later, and draws at
// once, asking as it draws.
- (void) askForFullScreenAndDraw {
    [_window toggleFullScreen: nil];
    [_view askInNextDraw];
    [_view display];
    [self performSelector: @selector(quit) withObject: nil afterDelay: 1];
}

- (void) quit {
    printf("%s no window notification from inside a state query (%d)\n", duringQuestions == 0 ? "PASS" : "FAIL",
           duringQuestions);
    exit(duringQuestions == 0 ? 0 : 1);
}
@end

int main(void) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
        for (NSString *title in @[ @"App", @"File", @"Edit" ]) {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""];
            NSMenu *submenu = [[NSMenu alloc] initWithTitle: title];
            [submenu addItemWithTitle: title action: NULL keyEquivalent: @""];
            [item setSubmenu: submenu];
            [menu addItem: item];
        }
        [NSApp setMainMenu: menu];
        [NSApp setDelegate: [FirstFrameDelegate new]];
        [NSApp run];
    }
    return 0;
}
