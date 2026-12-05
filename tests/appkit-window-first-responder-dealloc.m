// Copyright (C) 2026 Lubos Dolezel
//
// A window does not keep a view as its first responder once the view is gone. NSView's removeFromSuperview
// documentation says the receiver is unlinked from its superview and its window and "removes it from the
// responder chain" (https://developer.apple.com/documentation/appkit/nsview/removefromsuperview()), and NSWindow's
// makeFirstResponder: documentation says nil makes the window the first responder
// (https://developer.apple.com/documentation/appkit/nswindow/makefirstresponder(_:)). Each scenario below but the last ends
// with the first responder deallocated (it, or a view above it, removed or replaced, with the window still alive), and
// then checks that the window is its own first responder and that -firstResponder, -makeFirstResponder:,
// -makeKeyAndOrderFront: and -close still work:
//  - responder_refuses_to_resign: the first responder refuses -resignFirstResponder, as a text field does while its
//    field editor holds a value the formatter rejects, and the view it is in is removed anyway;
//  - responder_not_in_the_window: a view that never was in the window is made its first responder;
//  - responder_makes_itself_first_responder_in_dealloc: a responder that ends editing for itself (the field
//    editor of a text field is the first responder) and makes itself first responder from its own -dealloc; the
//    window must not abort on a responder that is deallocating.
// The last scenario, end_editing_leaves_the_window_as_first_responder, has no responder that is gone: with the field
// editor as first responder, -endEditingFor: nil leaves the window as its first responder (the window used to
// answer nil) and -makeFirstResponder: works afterwards.
// The other scenarios (removal of a container above the first responder, of the first responder itself, replacing
// the content view, moving the tree to a window-less view, moving it to another window) hold with and without the
// fix.
//
// The window's pointer is read without messaging it (TestWindow -rawFirstResponder) and compared with the address
// of the gone view, so a window that still holds it fails a check here instead of crashing the test. Run with
// MallocScribble=1, calling -firstResponder on such a window crashes.
// That the window itself is the first responder once its first responder is gone was observed on macOS 10.14.4 and
// 26.7.3 (x86_64, black box) for a responder that was never in the window, for one that refused to resign and was
// removed, and after -endEditingFor: nil (a separate probe: this file reads the window's instance variable, which
// the macOS SDK does not declare).
// Build: clang -framework AppKit appkit-window-first-responder-dealloc.m (no ARC, Darling's SDK headers)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int liveViews;
// The address the first responder had, to tell a window that still holds it after it is gone; NULL when none is gone.
static void *lastResponder;

@interface TestWindow : NSWindow
- (void *) rawFirstResponder;
@end
@implementation TestWindow
- (void *) rawFirstResponder { return _firstResponder; }
@end

// Accepts first responder status, counts its deallocations and can refuse to resign.
@interface FRView : NSView {
@public
    BOOL refusesResign;
}
@end
@implementation FRView
- (id) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]))
        liveViews++;
    return self;
}
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) resignFirstResponder { return !refusesResign; }
- (void) dealloc {
    liveViews--;
    [super dealloc];
}
@end

// Ends editing for itself and makes itself the first responder from its own -dealloc.
static TestWindow *dyingWindow;
@interface DyingView : FRView
@end
@implementation DyingView
- (void) dealloc {
    [dyingWindow endEditingFor: self];
    [dyingWindow makeFirstResponder: self];
    [super dealloc];
}
@end

static TestWindow *makeWindow(void) {
    TestWindow *window = [[TestWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

// The view tree container > mid > responder, added to the window, with the responder made first responder.
// The window and the views are owned by the caller through the out parameters.
static void build(TestWindow **window, NSView **container, FRView **responder) {
    *window = makeWindow();
    *container = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)];
    NSView *mid = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)];
    *responder = [[FRView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)];
    [mid addSubview: *responder];
    [*container addSubview: mid];
    [[*window contentView] addSubview: *container];
    [mid release];
    CHECK([*window makeFirstResponder: *responder]);
    CHECK([*window rawFirstResponder] == *responder);
    lastResponder = *responder;
}

// What must hold once the window has dropped its first responder, whatever the way it happened. Releases the window.
static void checkWindowUsable(TestWindow *window) {
    if (lastResponder != NULL && [window rawFirstResponder] == lastResponder) {
        fprintf(stderr, "FAIL: the window still holds the gone first responder %p\n", lastResponder);
        failures++;
        return;
    }
    CHECK([window firstResponder] == window);

    FRView *other = [[FRView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
    [[window contentView] addSubview: other];
    CHECK([window makeFirstResponder: other]);
    CHECK([window firstResponder] == other);
    [window makeFirstResponder: nil];
    CHECK([window firstResponder] == window);
    [other removeFromSuperview];
    [other release];

    [window makeKeyAndOrderFront: nil];
    [window close];
    [window release];
}

// Each scenario runs its view operations inside its own pool, so that the views removed autoreleased are gone when
// it returns, and hands back the window it used (owned by the caller).

static TestWindow *scenario_removed_and_released(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window;
    NSView *container;
    FRView *responder;
    build(&window, &container, &responder);
    [responder release];

    [container removeFromSuperview];
    [container release];
    [pool drain];
    return window;
}

// The first responder resists resigning, as a table view with an invalid cell edit does. The view is still taken
// out of the window and released later.
static TestWindow *scenario_responder_refuses_to_resign(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window;
    NSView *container;
    FRView *responder;
    build(&window, &container, &responder);
    responder->refusesResign = YES;
    [responder release];

    [container removeFromSuperview];
    [container release];
    [pool drain];
    return window;
}

// The first responder is the removed view itself, not a descendant.
static TestWindow *scenario_responder_is_the_removed_view(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window;
    NSView *container;
    FRView *responder;
    build(&window, &container, &responder);
    [responder removeFromSuperview];
    [responder release];
    [container release];
    [pool drain];
    return window;
}

// The window's content view is replaced while the first responder is in it.
static TestWindow *scenario_content_view_replaced(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window = makeWindow();
    FRView *content = [[FRView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [window setContentView: content];
    CHECK([window makeFirstResponder: content]);
    lastResponder = content;
    [content release];

    NSView *replacement = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [window setContentView: replacement];
    [replacement release];
    [pool drain];
    return window;
}

// The view tree moves to another tree that has no window and dies there.
static TestWindow *scenario_moved_to_a_windowless_tree(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window;
    NSView *container;
    FRView *responder;
    build(&window, &container, &responder);
    NSView *elsewhere = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)];
    [elsewhere addSubview: container];
    CHECK([container window] == nil);
    CHECK([window firstResponder] == window);
    [responder release];
    [container release];
    [elsewhere release];
    [pool drain];
    return window;
}

// A view that is not in the window is made its first responder, then released. Nothing removes it from the window
// afterwards because it never was in it.
static TestWindow *scenario_responder_not_in_the_window(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window = makeWindow();
    FRView *stray = [[FRView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)];
    CHECK([window makeFirstResponder: stray]);
    CHECK([window rawFirstResponder] == stray);
    lastResponder = stray;
    [stray release];
    [pool drain];
    return window;
}

// The view is the first responder of one window and is then added to another window.
static TestWindow *scenario_responder_moved_to_another_window(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window;
    NSView *container;
    FRView *responder;
    build(&window, &container, &responder);
    TestWindow *other = makeWindow();
    [[other contentView] addSubview: container];
    CHECK([window firstResponder] == window);
    [responder release];
    [container release];
    [[[other contentView] subviews] makeObjectsPerformSelector: @selector(removeFromSuperview)];
    [other release];
    [pool drain];
    return window;
}

// A responder that is deallocating is not recorded: the window falls back to itself instead of aborting.
static TestWindow *scenario_responder_makes_itself_first_responder_in_dealloc(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window = makeWindow();
    dyingWindow = window;
    // The field editor is the first responder, so -endEditingFor: in the view's -dealloc reaches the window's setter.
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
    [[window contentView] addSubview: field];
    CHECK([window makeFirstResponder: field]);
    CHECK([window firstResponder] == [field currentEditor]);
    [field release];
    DyingView *view = [[DyingView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)];
    lastResponder = view;
    [view release];
    dyingWindow = nil;
    [pool drain];
    return window;
}

// With the field editor as first responder, -endEditingFor: nil leaves the window as first responder.
static TestWindow *scenario_end_editing_leaves_the_window_as_first_responder(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    TestWindow *window = makeWindow();
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
    [[window contentView] addSubview: field];
    CHECK([window makeFirstResponder: field]);
    CHECK([field currentEditor] != nil);
    CHECK([window firstResponder] == [field currentEditor]);
    lastResponder = NULL;
    [window endEditingFor: nil];
    CHECK([window firstResponder] == window);
    [field removeFromSuperview];
    [field release];
    [pool drain];
    return window;
}

int main(void) {
    [NSApplication sharedApplication];
    struct {
        const char *name;
        TestWindow *(*scenario)(void);
    } tests[] = {
        {"removed_and_released", scenario_removed_and_released},
        {"responder_refuses_to_resign", scenario_responder_refuses_to_resign},
        {"responder_is_the_removed_view", scenario_responder_is_the_removed_view},
        {"content_view_replaced", scenario_content_view_replaced},
        {"moved_to_a_windowless_tree", scenario_moved_to_a_windowless_tree},
        {"responder_not_in_the_window", scenario_responder_not_in_the_window},
        {"responder_moved_to_another_window", scenario_responder_moved_to_another_window},
        {"responder_makes_itself_first_responder_in_dealloc",
         scenario_responder_makes_itself_first_responder_in_dealloc},
        {"end_editing_leaves_the_window_as_first_responder", scenario_end_editing_leaves_the_window_as_first_responder},
    };
    for (size_t i = 0; i < sizeof(tests) / sizeof(tests[0]); i++) {
        int before = failures;
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        TestWindow *window = tests[i].scenario();
        CHECK(liveViews == 0);
        checkWindowUsable(window);
        [pool drain];
        printf("%s %s\n", failures == before ? "ok  " : "FAIL", tests[i].name);
        fflush(stdout);
    }
    return failures ? 1 : 0;
}
