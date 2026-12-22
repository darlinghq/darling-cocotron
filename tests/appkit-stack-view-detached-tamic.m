/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A stack view that Auto Layout places turns off the autoresizing translation of its arranged views, including one
// that is hidden and so detached. Black-box Mac probe X43 p09 (macOS 26.1), mode 2: a header and a hidden view in a
// vertical stack view pinned top and leading; the stack view is the header's size and the hidden view reads
// translatesAutoresizingMaskIntoConstraints NO (p09-out:15). Fixed-size stand-in views, never-shown window.
// Build: clang -framework AppKit appkit-stack-view-detached-tamic.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { int ok_ = (c); printf("%s line %d: %s\n", ok_ ? "ok  " : "FAIL", __LINE__, #c); fflush(stdout); if (!ok_) failures++; } while (0)

@interface FixedSizeView : NSView {
    NSSize _size;
}
- (instancetype) initWithSize: (NSSize) size;
@end
@implementation FixedSizeView
- (instancetype) initWithSize: (NSSize) size {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, size.width, size.height)]))
        _size = size;
    return self;
}
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(44.5, 16)] autorelease];
        NSView *body = [[[FixedSizeView alloc] initWithSize: NSMakeSize(86, 56)] autorelease];
        NSStackView *stack = [NSStackView stackViewWithViews: [NSArray arrayWithObjects: header, body, nil]];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                          backing: NSBackingStoreBuffered defer: YES] autorelease];
        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];

        [stack setOrientation: NSUserInterfaceLayoutOrientationVertical];
        [stack setDetachesHiddenViews: YES];
        [body setHidden: YES];
        [window setContentView: root];
        [stack setTranslatesAutoresizingMaskIntoConstraints: NO];
        [root addSubview: stack];
        [[[stack topAnchor] constraintEqualToAnchor: [root topAnchor]] setActive: YES];
        [[[stack leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]] setActive: YES];
        [root layoutSubtreeIfNeeded];

        CHECK([[stack detachedViews] containsObject: body]);
        // The header's size, 44.5 wide at a backing scale of 2 (macOS 26.1); macOS 10.14.4 at a backing scale of 1
        // aligns the width to whole pixels, 45 (black-box run of this test).
        printf("stack frame %s\n", [NSStringFromRect([stack frame]) UTF8String]);
        CHECK([stack frame].origin.x == 0 && [stack frame].origin.y == 284 && NSHeight([stack frame]) == 16 &&
              fabs(NSWidth([stack frame]) - 44.5) <= 0.5);
        CHECK(![header translatesAutoresizingMaskIntoConstraints]);
        CHECK(![body translatesAutoresizingMaskIntoConstraints]);
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures != 0);
    return failures != 0;
}
