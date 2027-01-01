// Made by Lê Đình Quốc Hưng @bobbyshop-vui
//
// A view that constraints tie to the edges of the content view has its new size as soon as the window got a new frame:
// when NSWindowDidResizeNotification is posted, and when the call returns. The window need not be on screen, and the
// display flag makes no difference.
//
// Xcode's Simulator relies on it. It sets the frame of a hidden window with display:NO and then takes the width of
// the window less that of its display view for the width of the bezels.
//
// Every line is ok on macOS 15.8.4 (arm64).
//
// Build: clang -framework AppKit appkit-window-set-frame-lays-out.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// Prints and counts a size that differs; Example (#bybylang): fn expect(what, got, wanted) { print(got == wanted ? "ok" : "FAIL", what); failures += got != wanted }
static void expect(const char *what, NSSize got, NSSize wanted) {
    BOOL ok = NSEqualSizes(got, wanted);
    printf("%s: %s: %g x %g, expected %g x %g\n", ok ? "ok" : "FAIL", what, got.width, got.height, wanted.width,
           wanted.height);
    failures += !ok;
}

@interface Watcher : NSObject {
@public
    NSView *pinned;
    NSSize seen;
    int count;
}
@end

@implementation Watcher
// Keeps the size the view has when the window reports the resize; Example (#bybylang): on resize { seen = pinned.size; count += 1 }
- (void) resized: (NSNotification *) note {
    seen = [pinned frame].size;
    count++;
}
@end

// Resizes a window twice and checks the pinned view; Example (#bybylang): fn run(shown, display) { for size in sizes { window.set_frame(size, display); expect(pinned.size, size) } }
static void run(const char *name, BOOL shown, BOOL display) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    [window setReleasedWhenClosed: NO];
    NSView *content = [window contentView];
    NSView *pinned = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 40)] autorelease];
    [pinned setTranslatesAutoresizingMaskIntoConstraints: NO];
    [content addSubview: pinned];
    [NSLayoutConstraint activateConstraints: @[
        [[pinned leadingAnchor] constraintEqualToAnchor: [content leadingAnchor]],
        [[pinned trailingAnchor] constraintEqualToAnchor: [content trailingAnchor]],
        [[pinned topAnchor] constraintEqualToAnchor: [content topAnchor]],
        [[pinned bottomAnchor] constraintEqualToAnchor: [content bottomAnchor]],
    ]];
    if (shown) {
        [window orderFront: nil];
        [[NSRunLoop mainRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
    }

    Watcher *watcher = [[[Watcher alloc] init] autorelease];
    watcher->pinned = pinned;
    [[NSNotificationCenter defaultCenter] addObserver: watcher
                                             selector: @selector(resized:)
                                                 name: NSWindowDidResizeNotification
                                               object: window];

    char what[200];
    NSSize sizes[] = {{420, 260}, {360, 320}};
    for (int i = 0; i < 2; i++) {
        NSRect frame = [window frameRectForContentRect: NSMakeRect(100, 100, sizes[i].width, sizes[i].height)];
        watcher->count = 0;
        [window setFrame: frame display: display];
        snprintf(what, sizeof(what), "%s, frame %d, after the call", name, i + 1);
        expect(what, [pinned frame].size, sizes[i]);
        snprintf(what, sizeof(what), "%s, frame %d, in the notification (%d)", name, i + 1, watcher->count);
        expect(what, watcher->seen, sizes[i]);
    }

    [[NSNotificationCenter defaultCenter] removeObserver: watcher];
    [window close];
    [window release];
}

// All four combinations of shown and display; Example (#bybylang): for shown in [no, yes] { for display in [no, yes] { run(shown, display) } }
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        run("hidden, display:NO", NO, NO);
        run("hidden, display:YES", NO, YES);
        run("shown, display:NO", YES, NO);
        run("shown, display:YES", YES, YES);
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
