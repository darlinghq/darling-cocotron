// Copyright (C) 2026 Lubos Dolezel
//
// Resizing an NSView via -setFrameSize: invokes -setNeedsLayout:YES (so subclasses
// overriding -setNeedsLayout: are notified), and -layoutSubtreeIfNeeded visits any
// descendant with needsLayout=YES even when its ancestor's needsLayout is NO.
//
// Build: clang -framework AppKit appkit-view-resize-calls-set-needs-layout.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
            failures++; \
        } \
    } while (0)

@interface LayoutSpyView : NSView {
@public
    int _setNeedsLayoutYesCalls;
    int _setNeedsLayoutNoCalls;
    int _layoutCalls;
    NSSize _frameSizeInSetNeedsLayout;
    NSView *_managedChild;
}
- (void) resetCounters;
@end

@implementation LayoutSpyView
- (void) resetCounters {
    _setNeedsLayoutYesCalls = 0;
    _setNeedsLayoutNoCalls = 0;
    _layoutCalls = 0;
    _frameSizeInSetNeedsLayout = NSZeroSize;
}
- (void) setNeedsLayout: (BOOL) flag {
    if (flag) {
        _setNeedsLayoutYesCalls++;
        _frameSizeInSetNeedsLayout = [self frame].size;
    } else
        _setNeedsLayoutNoCalls++;
    [super setNeedsLayout: flag];
}
- (void) layout {
    _layoutCalls++;
    [super layout];
    if (_managedChild != nil)
        [_managedChild setFrame: [self bounds]];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    // Case 1: window resize resizes autoresizing LayoutSpyView via setFrameSize:,
    // which must call -setNeedsLayout:YES and then run -layout to size its arm=0 child.
    {
        NSWindow *window = [[[NSWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 200, 150)
                          styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        NSView *contentView = [window contentView];
        LayoutSpyView *spy = [[[LayoutSpyView alloc] initWithFrame: [contentView bounds]] autorelease];
        [spy setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        NSView *child = [[[NSView alloc] initWithFrame: [spy bounds]] autorelease];
        [child setAutoresizingMask: NSViewNotSizable];
        spy->_managedChild = child;
        [spy addSubview: child];
        [contentView addSubview: spy];

        [window layoutIfNeeded];
        [spy resetCounters];

        NSRect frame = [window frameRectForContentRect: NSMakeRect(0, 0, 500, 400)];
        [window setFrame: frame display: NO];
        CHECK(spy->_setNeedsLayoutYesCalls >= 1);
        CHECK(NSEqualSizes(spy->_frameSizeInSetNeedsLayout, NSMakeSize(500, 400)));

        [window layoutIfNeeded];
        CHECK(spy->_layoutCalls == 1);
        CHECK(NSEqualSizes([child frame].size, NSMakeSize(500, 400)));

        // Idle pass must not loop.
        [window layoutIfNeeded];
        CHECK(spy->_layoutCalls == 1);
    }

    // Case 2: descendant resized off-window and added to a settled superview still
    // runs -layout during -layoutIfNeeded.
    {
        NSWindow *window = [[[NSWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 400, 300)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        [window layoutIfNeeded];

        LayoutSpyView *spy = [[[LayoutSpyView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [child setAutoresizingMask: NSViewNotSizable];
        spy->_managedChild = child;
        [spy addSubview: child];

        [spy resetCounters];
        [spy setFrameSize: NSMakeSize(300, 250)];
        CHECK(spy->_setNeedsLayoutYesCalls >= 1);
        CHECK([spy needsLayout]);

        [[window contentView] addSubview: spy];
        [window layoutIfNeeded];
        CHECK(spy->_layoutCalls == 1);
        CHECK(NSEqualSizes([child frame].size, NSMakeSize(300, 250)));

        // Subsequent direct setNeedsLayout:YES on a child when parent needsLayout is NO.
        [spy resetCounters];
        [spy setFrameSize: NSMakeSize(320, 260)];
        CHECK(spy->_setNeedsLayoutYesCalls >= 1);
        [window layoutIfNeeded];
        CHECK(spy->_layoutCalls == 1);
        CHECK(NSEqualSizes([child frame].size, NSMakeSize(320, 260)));

        // Isolated off-window layoutSubtreeIfNeeded on a settled parent when only a descendant
        // has needsLayout=YES (no addSubview: or window generation bump).
        NSView *offParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
        LayoutSpyView *offChild = [[[LayoutSpyView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [offParent addSubview: offChild];
        [offParent layoutSubtreeIfNeeded];
        [offChild resetCounters];
        [offChild setNeedsLayout: YES];
        CHECK(![offParent needsLayout]);
        [offParent layoutSubtreeIfNeeded];
        CHECK(offChild->_layoutCalls == 1);
    }

    // Case 3: constraint-sized (tamic=NO) view settles without re-solving on idle pass.
    {
        NSWindow *window = [[[NSWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 500, 400)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        NSView *contentView = [window contentView];
        LayoutSpyView *spy = [[[LayoutSpyView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [spy setTranslatesAutoresizingMaskIntoConstraints: NO];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [child setAutoresizingMask: NSViewNotSizable];
        spy->_managedChild = child;
        [spy addSubview: child];
        [contentView addSubview: spy];
        [NSLayoutConstraint activateConstraints: @[
            [[spy leadingAnchor] constraintEqualToAnchor: [contentView leadingAnchor]],
            [[spy topAnchor] constraintEqualToAnchor: [contentView topAnchor]],
            [[spy widthAnchor] constraintEqualToConstant: 400],
            [[spy heightAnchor] constraintEqualToConstant: 300],
        ]];

        [window layoutIfNeeded];
        CHECK(spy->_setNeedsLayoutYesCalls >= 1);
        CHECK(spy->_layoutCalls == 1);
        CHECK(NSEqualSizes([child frame].size, NSMakeSize(400, 300)));

        [window layoutIfNeeded];
        CHECK(spy->_layoutCalls == 1);
    }

    [pool drain];
    if (failures == 0)
        printf("PASS appkit-view-resize-calls-set-needs-layout\n");
    return failures != 0;
}
