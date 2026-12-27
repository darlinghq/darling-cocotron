// Copyright (C) 2026 Darling Developers
// CFLAGS: -framework AppKit
//
// The content view of NSGlassEffectView and NSGlassEffectContainerView fills the glass after a layout, whatever frame
// it had, and the glass takes its fitting size from it. It makes no window. Exit status: the number of failed checks.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface SizedView : NSView
@end
@implementation SizedView
- (NSSize) intrinsicContentSize {
    return NSMakeSize(80, 30);
}
@end

static int failures;

static void expect(BOOL ok, const char *class, const char *what) {
    printf("%s %s: %s\n", ok ? "ok  " : "FAIL", class, what);
    if (!ok)
        failures++;
}

static BOOL fills(NSView *content, NSView *glass) {
    return [content isDescendantOf: glass] &&
           NSEqualRects([content convertRect: [content bounds] toView: glass], [glass bounds]);
}

static void checkContentOf(Class class) {
    const char *name = [NSStringFromClass(class) UTF8String];
    NSGlassEffectView *glass = [[[class alloc] initWithFrame: NSMakeRect(0, 0, 200, 110)] autorelease];
    NSView *content = [[[SizedView alloc] initWithFrame: NSZeroRect] autorelease];
    [glass setContentView: content];
    expect([glass contentView] == content && [content isDescendantOf: glass], name, "the content is in the glass");
    expect(NSEqualRects([content frame], NSZeroRect), name, "setting it does not lay it out yet");
    expect(![content translatesAutoresizingMaskIntoConstraints], name, "constraints place the content");
    [glass layoutSubtreeIfNeeded];
    expect(fills(content, glass), name, "content without a size fills the glass");
    expect(NSEqualSizes([glass fittingSize], NSMakeSize(80, 30)), name, "the content gives the fitting size");

    [glass setFrameSize: NSMakeSize(300, 150)];
    [glass layoutSubtreeIfNeeded];
    expect(fills(content, glass), name, "it follows the size of the glass");

    NSView *other = [[[NSView alloc] initWithFrame: NSMakeRect(5, 6, 30, 20)] autorelease];
    [glass setContentView: other];
    [glass layoutSubtreeIfNeeded];
    expect([content superview] == nil, name, "replaced content leaves the glass");
    expect(fills(other, glass), name, "content that had a frame fills the glass");

    [glass setContentView: nil];
    expect([glass contentView] == nil && [other superview] == nil, name, "nil takes the content out");
}

int main(void) {
    @autoreleasepool {
        checkContentOf([NSGlassEffectView class]);
        checkContentOf([NSGlassEffectContainerView class]);
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures;
}
