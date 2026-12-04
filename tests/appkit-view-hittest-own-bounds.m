// Copyright (C) 2026 Lubos Dolezel
// guest test: -[NSView hitTest:] tests the point against the view's own bounds, not against the part of the view
// that its ancestors leave visible. A superview that passes points on to its subviews (overriding -hitTest:)
// therefore reaches a subview that lies beyond the superview's own bounds.
// Observed on macOS 10.14.4 and 26.7.3: [child hitTest:] returns the child for a point inside its bounds
// although the child's parent clips it away entirely; a point outside the view's bounds returns nil.
// Build: clang -framework AppKit appkit-view-hittest-own-bounds.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface PassOnView : NSView
@end
@implementation PassOnView
- (NSView *) hitTest: (NSPoint) point {
    for (NSView *subview in [[self subviews] reverseObjectEnumerator]) {
        NSView *hit = [subview hitTest: point];
        if (hit != nil)
            return hit;
    }
    return nil;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        // The views are in a window: a view without one converts the point from the window's coordinates.
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *root = [window contentView];
        PassOnView *pass = [[[PassOnView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(150, 0, 100, 100)] autorelease];
        [root addSubview: pass];
        [pass addSubview: child];

        // Inside the child's own area, beyond the superview's bounds.
        CHECK([child hitTest: NSMakePoint(200, 50)] == child);
        CHECK([root hitTest: NSMakePoint(200, 50)] == child);
        // Outside the child's own area.
        CHECK([child hitTest: NSMakePoint(120, 50)] == nil);
        CHECK([child hitTest: NSMakePoint(300, 50)] == nil);
        // An ordinary view still finds the subview for a point inside both.
        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSView *inner = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 20, 20)] autorelease];
        [plain addSubview: inner];
        [root addSubview: plain];
        CHECK([plain hitTest: NSMakePoint(15, 15)] == inner);
        CHECK([plain hitTest: NSMakePoint(50, 50)] == plain);
        CHECK([plain hitTest: NSMakePoint(150, 50)] == nil);
        [window release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
