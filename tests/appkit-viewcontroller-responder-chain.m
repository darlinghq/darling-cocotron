// Copyright (C) 2026 Lubos Dolezel
//
// A view's view controller and a window's window controller are part of the responder chain (public AppKit
// contract since 10.10): view -> view controller -> superview -> ... -> window -> window controller. An action with
// no target, sent from a view that has no handler, therefore reaches the controller that manages the view or the
// window. Before the fix the chain ended at the controller's view (no controller, no window controller reachable).
// Black-box expectation: -[NSResponder tryToPerform:with:] walks -nextResponder. Every check below also holds on
// macOS 26.7.3 and Mac OS X 10.14.4 (built against the 10.14 SDK): the window controller puts itself in the chain
// (-[NSWindow setWindowController:] does not), it gets the keys of a window that is its own first responder, and
// -setView: with an unattached view leaves the controller's next responder as it was. Not observed: the last part,
// where -[NSWindowController setWindow:] puts the controller before a responder the application set after the window,
// and setWindow: nil takes it out again (our choice).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface PaneController : NSViewController {
@public
    int pings;
}
@end
@implementation PaneController
- (void) paneAction: (id) sender { pings++; }
@end

@interface DocController : NSWindowController {
@public
    int pings, keys;
}
@end
@implementation DocController
- (void) docAction: (id) sender { pings++; }
- (void) keyDown: (NSEvent *) event { keys++; }
@end

@interface Tag : NSResponder
@end
@implementation Tag
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES];
        NSView *content = [window contentView];
        NSView *host = [[NSView alloc] initWithFrame: [content bounds]];
        [content addSubview: host];

        // The controller's view is added to the hierarchy after the controller took it.
        PaneController *pane = [[PaneController alloc] init];
        NSView *paneView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        [pane setView: paneView];
        CHECK([paneView nextResponder] == pane, "the view's next responder is not its controller");
        CHECK([pane nextResponder] == nil, "an unattached view's controller has a next responder");
        [host addSubview: paneView];
        CHECK([paneView nextResponder] == pane, "adding the view replaced its controller as next responder");
        CHECK([pane nextResponder] == host, "the controller does not continue to the superview");
        NSView *leaf = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        [paneView addSubview: leaf];
        CHECK([leaf nextResponder] == paneView, "a subview continues to its superview");
        CHECK([leaf tryToPerform: @selector(paneAction:) with: nil], "an action did not reach the view controller");
        CHECK(pane->pings == 1, "the view controller handled the action %d times", pane->pings);

        // Moving the view moves the controller's tail, and a removed view ends at its controller.
        NSView *other = [[NSView alloc] initWithFrame: NSMakeRect(60, 0, 50, 50)];
        [content addSubview: other];
        [other addSubview: paneView];
        CHECK([paneView nextResponder] == pane && [pane nextResponder] == other, "moved view: controller not followed by the new superview");
        [paneView removeFromSuperview];
        CHECK([paneView nextResponder] == pane && [pane nextResponder] == nil, "removed view: controller keeps a next responder");

        // The controller takes its view first when the view already has a superview.
        PaneController *late = [[PaneController alloc] init];
        NSView *lateView = [[NSView alloc] initWithFrame: NSMakeRect(0, 50, 50, 50)];
        [host addSubview: lateView];
        [late setView: lateView];
        CHECK([lateView nextResponder] == late && [late nextResponder] == host, "setView: on an attached view: wrong chain");
        NSView *replacement = [[NSView alloc] initWithFrame: NSMakeRect(0, 50, 50, 50)];
        [late setView: replacement];
        CHECK([lateView nextResponder] == host, "the replaced view does not go back to its superview");
        CHECK([late nextResponder] == host && [replacement nextResponder] == late, "the new view's chain is wrong");

        // The window controller follows the window; an action from any view of the window reaches it.
        DocController *doc = [[DocController alloc] initWithWindow: window];
        CHECK([window nextResponder] == doc, "the window controller is not the window's next responder");
        CHECK([leaf tryToPerform: @selector(docAction:) with: nil] == NO, "a detached leaf reached the window controller");
        [host addSubview: leaf];
        CHECK([leaf tryToPerform: @selector(docAction:) with: nil], "an action did not reach the window controller");
        CHECK(doc->pings == 1, "the window controller handled the action %d times", doc->pings);

        // A window that is its own first responder passes a key it does not handle to the controller that follows it.
        [window makeFirstResponder: window];
        NSEvent *down = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                      windowNumber: [window windowNumber] context: nil characters: @"p"
                                charactersIgnoringModifiers: @"p" isARepeat: NO keyCode: 35];
        [window sendEvent: down];
        CHECK(doc->keys == 1, "the key reached the window controller %d times", doc->keys);

        // -[NSWindow setWindowController:] leaves the responder chain alone.
        Tag *tag = [[Tag alloc] init];
        [window setWindowController: nil];
        CHECK([window nextResponder] == doc, "setWindowController: nil changed the window's next responder");
        [window setNextResponder: tag];
        [window setWindowController: doc];
        CHECK([window nextResponder] == tag && [doc nextResponder] == nil, "setWindowController: changed the responder chain");
        [window setWindowController: nil];
        CHECK([window nextResponder] == tag, "setWindowController: nil changed the application responder");

        // The window controller puts itself after the window, before the application's own responder.
        DocController *second = [[DocController alloc] init];
        [second setWindow: window];
        CHECK([window nextResponder] == second && [second nextResponder] == tag, "setWindow: did not put the controller before the application responder");
        [second setWindow: nil];
        CHECK([window nextResponder] == tag, "setWindow: nil left the controller in the window's chain");
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
