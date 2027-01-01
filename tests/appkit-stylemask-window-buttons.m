// CFLAGS: -framework Foundation -framework AppKit
//
// -[NSWindow setStyleMask:] places the standard buttons where the frame view has to show them and hides them where the
// window manager shows the title bar. The case: the title setters run first and leave the buttons to the window manager,
// then the mask gets NSWindowStyleMaskFullSizeContentView, and the frame view has to show them, whether or not the window
// is on screen. A button the application removed stays out. The checks read the view tree, so they do not depend on the
// window server backend, but need a display. Prints PASS/FAIL lines. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, what) do { BOOL ok = (c); printf("%s: %s\n", ok ? "PASS" : "FAIL", what); failures += !ok; } while (0)

static const NSUInteger closable = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
static const NSUInteger fullSize = NSWindowStyleMaskFullSizeContentView;

@interface Items : NSObject <NSToolbarDelegate> {
@public
    NSView *view;
}
@end
@implementation Items
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"item" ];
}
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"item" ];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
        itemForItemIdentifier: (NSString *) identifier
    willBeInsertedIntoToolbar: (BOOL) inserted {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    NSView *itemView = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 20)] autorelease];
    [item setView: itemView];
    if (inserted)
        view = itemView;
    return item;
}
@end

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static NSWindow *newWindow(NSUInteger mask, BOOL headerless) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: mask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    if (headerless) {
        [window setTitlebarAppearsTransparent: YES];
        [window setTitleVisibility: NSWindowTitleHidden];
    }
    return window;
}

static NSWindow *makeWindow(NSUInteger mask, BOOL headerless) {
    NSWindow *window = newWindow(mask, headerless);
    [window orderFront: nil];
    spin();
    return window;
}

static NSView *frameView(NSWindow *window) {
    return [[window contentView] superview];
}

// What a click 14 points from the left and 11 below the top of the window reaches: the close button's place.
static NSView *atClosePlace(NSWindow *window) {
    NSPoint point = NSMakePoint(14, NSHeight([window frame]) - 11);
    // The frame view is at the window's origin, so window coordinates are the ones -hitTest: takes.
    return [frameView(window) hitTest: point];
}

static BOOL takesClicks(NSButton *button) {
    NSRect r = [button convertRect: [button bounds] toView: nil];
    return [frameView([button window]) hitTest: NSMakePoint(NSMidX(r), NSMidY(r))] == button;
}

static void checkShown(NSWindow *window, const char *what) {
    NSButton *button = [window standardWindowButton: NSWindowCloseButton];
    NSRect r = [button convertRect: [button bounds] toView: nil];
    printf("-- %s\n", what);
    CHECK(button != nil && ![button isHiddenOrHasHiddenAncestor], "close button and its ancestors are not hidden");
    CHECK(NSContainsRect(NSMakeRect(0, 0, NSWidth([window frame]), NSHeight([window frame])), r),
          "close button is inside the window");
    CHECK(takesClicks(button), "close button takes the clicks at its place");
}

// The window manager shows the title bar, or there is none: no button of the window is to be seen.
static void checkNotShown(NSWindow *window, const char *what) {
    printf("-- %s\n", what);
    for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++) {
        NSButton *button = [window standardWindowButton: kind];
        CHECK(button == nil || [button isHiddenOrHasHiddenAncestor], "button is not shown");
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *about = makeWindow(closable, YES);
        checkNotShown(about, "headerless window without full-size content");
        [about setStyleMask: closable | fullSize];
        checkShown(about, "full-size content added after the window was shown");
        Class glassClass = NSClassFromString(@"NSGlassEffectView") ?: [NSView class];
        NSView *glass = [[[glassClass alloc] initWithFrame: [[about contentView] bounds]] autorelease];
        [[about contentView] addSubview: glass];
        spin();
        checkShown(about, "glass view filling the content");
        [about setStyleMask: closable];
        checkNotShown(about, "full-size content removed again");

        NSWindow *born = makeWindow(closable | fullSize, YES);
        checkShown(born, "shown with full-size content");
        [born setStyleMask: closable];
        checkNotShown(born, "full-size content removed");
        [born setStyleMask: closable | fullSize];
        checkShown(born, "full-size content back");
        [born setStyleMask: NSWindowStyleMaskBorderless];
        checkNotShown(born, "made borderless");

        NSWindow *unshown = newWindow(closable, YES);
        [unshown setStyleMask: closable | fullSize];
        checkShown(unshown, "full-size content added to a window that was not shown");

        NSWindow *removed = makeWindow(closable | fullSize, YES);
        NSButton *gone = [removed standardWindowButton: NSWindowZoomButton];
        [gone removeFromSuperview];
        [removed setStyleMask: closable];
        [removed setStyleMask: closable | fullSize];
        CHECK([gone superview] == nil, "a removed button stays out");
        checkShown(removed, "the close button beside a removed one");
        CHECK(takesClicks([removed standardWindowButton: NSWindowMiniaturizeButton]),
              "the miniaturize button beside a removed one");

        // No standardWindowButton: before the hit test: asking for a button places it.
        NSWindow *bare = makeWindow(NSWindowStyleMaskTitled | fullSize, YES);
        [bare setStyleMask: closable | fullSize];
        NSView *hit = atClosePlace(bare);
        CHECK([hit isKindOfClass: [NSButton class]] && hit == [bare standardWindowButton: NSWindowCloseButton],
              "closable added: the close button is there");

        NSWindow *borderless = makeWindow(NSWindowStyleMaskBorderless, YES);
        [borderless setStyleMask: NSWindowStyleMaskBorderless | fullSize];
        checkNotShown(borderless, "borderless window");
        CHECK(![atClosePlace(borderless) isKindOfClass: [NSButton class]], "borderless window has nothing to click");

        NSUInteger all = closable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        NSWindow *titled = makeWindow(closable, NO);
        [titled setStyleMask: all];
        checkNotShown(titled, "window with a title bar of the window manager");
        [titled setStyleMask: all | fullSize];
        checkNotShown(titled, "the same, opaque title bar over full-size content");
        NSButton *mini = [titled standardWindowButton: NSWindowMiniaturizeButton];
        NSButton *zoom = [titled standardWindowButton: NSWindowZoomButton];
        [titled setStyleMask: closable];
        CHECK(![mini isEnabled] && ![zoom isEnabled], "miniaturizable and resizable removed: buttons disabled");
        [titled setStyleMask: all];
        CHECK([mini isEnabled] && [zoom isEnabled], "miniaturizable and resizable added: buttons enabled");

        Items *items = [Items new];
        NSWindow *withToolbar = makeWindow(closable, YES);
        NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier: @"stylemask"] autorelease];
        [toolbar setDelegate: items];
        [withToolbar setToolbar: toolbar];
        spin();
        [withToolbar setStyleMask: closable | fullSize];
        checkShown(withToolbar, "full-size content added under a toolbar");
        NSButton *last = [withToolbar standardWindowButton: NSWindowZoomButton];
        CHECK(items->view != nil && NSMinX([items->view convertRect: [items->view bounds] toView: nil]) >=
                                             NSMaxX([last convertRect: [last bounds] toView: nil]),
              "toolbar item is beside the buttons");
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
