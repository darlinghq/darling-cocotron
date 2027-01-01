// CFLAGS: -framework Foundation -framework AppKit
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// The views of the color pickers fit into the shared NSColorPanel: at its initial size, at its minimum size and at a
// larger one, after switching between the pickers, and with an accessory view. It looks into the views of our own
// panel and pickers, so it is not a test of what macOS does.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(condition, ...)                                                                                          \
    do {                                                                                                               \
        if (!(condition)) {                                                                                            \
            failures++;                                                                                                \
            printf("FAIL: " __VA_ARGS__);                                                                              \
            printf("\n");                                                                                              \
        }                                                                                                              \
    } while (0)

static NSView *findView(NSView *root, Class class) {
    if ([root isKindOfClass: class])
        return root;
    for (NSView *subview in [root subviews]) {
        NSView *found = findView(subview, class);

        if (found != nil)
            return found;
    }
    return nil;
}

// The whole view can be seen: no view above it cuts off a part of it
static void checkVisible(NSView *view, const char *what, const char *where) {
    NSRect bounds = [view bounds];
    NSRect visible = [view visibleRect];

    CHECK(view != nil && NSContainsRect(NSInsetRect(visible, -0.5, -0.5), bounds),
          "%s, %s: %s of %s shows %s", where, [NSStringFromClass([view class]) UTF8String], what,
          [NSStringFromRect(bounds) UTF8String], [NSStringFromRect(visible) UTF8String]);
}

// The view's frame is inside the content view of the window, also when no clipping would hide the rest
static void checkInWindow(NSView *view, const char *what, const char *where) {
    NSView *content = [[view window] contentView];
    NSRect frame = [view convertRect: [view bounds] toView: content];

    CHECK(NSContainsRect(NSInsetRect([content bounds], -0.5, -0.5), frame), "%s: %s at %s leaves the content %s", where,
          what, [NSStringFromRect(frame) UTF8String], [NSStringFromSize([content bounds].size) UTF8String]);
}

// Every control of the view's subtree can be seen whole; what a scroll view holds can be scrolled into sight
static void checkControls(NSView *view, const char *where) {
    if ([view isHidden] || [view isKindOfClass: [NSScrollView class]])
        return;
    if ([view isKindOfClass: [NSControl class]])
        checkVisible(view, "a control", where);
    for (NSView *subview in [view subviews])
        checkControls(subview, where);
}

// The pickers go down to the bottom of the panel (or the accessory view), except for the opacity controls
static void checkOpacityRow(NSColorPanel *panel, NSView *slider, NSView *accessory, const char *where) {
    NSView *content = [panel contentView];
    NSRect bottom = [slider convertRect: [slider bounds] toView: content];

    if ([panel showsAlpha]) {
        for (NSView *view in [content subviews]) {
            if ([view isKindOfClass: [NSSlider class]] && ![view isHidden])
                CHECK(!NSIntersectsRect([view frame], bottom), "%s: the brightness slider covers the opacity slider",
                      where);
        }
    } else {
        CGFloat gap = NSMinY(bottom) - NSHeight([accessory frame]);

        CHECK(gap < 25, "%s: %g points of empty space below the picker", where, gap);
    }
}

static void checkPickers(NSColorPanel *panel, NSMatrix *matrix, NSView *accessory, const char *size) {
    for (NSInteger mode = 0; mode < [matrix numberOfColumns]; mode++) {
        char where[64];

        [matrix selectCellAtRow: 0 column: mode];
        [matrix sendAction];
        snprintf(where, sizeof(where), "%s size, picker %ld", size, (long) mode);

        if (mode == 0) {
            NSView *wheel = findView([panel contentView], NSClassFromString(@"NSColorPickerWheelView"));

            CHECK(wheel != nil, "%s: no color wheel", where);
            CHECK(NSWidth([wheel bounds]) > 50 && NSHeight([wheel bounds]) > 50, "%s: the wheel is %s", where,
                  [NSStringFromRect([wheel bounds]) UTF8String]);
            checkVisible(wheel, "the wheel", where);
            checkInWindow(wheel, "the wheel", where);
            NSView *slider = findView([wheel superview], [NSSlider class]);
            checkVisible(slider, "the brightness slider", where);
            checkOpacityRow(panel, slider, accessory, where);
        } else {
            NSView *popup = findView([panel contentView], [NSPopUpButton class]);

            CHECK(popup != nil, "%s: no pop-up button", where);
            checkVisible(popup, "the pop-up button", where);
            checkInWindow(popup, "the pop-up button", where);
        }
        checkControls([panel contentView], where);

        // the pop-up button of the sliders picks the color space
        NSPopUpButton *popup = (NSPopUpButton *) findView([panel contentView], [NSPopUpButton class]);
        for (NSInteger item = 0; mode == 1 && item < [popup numberOfItems]; item++) {
            char type[96];

            [popup selectItemAtIndex: item];
            [NSApp sendAction: [popup action] to: [popup target] from: popup];
            snprintf(type, sizeof(type), "%s, sliders %ld", where, (long) item);
            checkControls([panel contentView], type);
        }
        if (mode == 1) {
            [popup selectItemAtIndex: 0];
            [NSApp sendAction: [popup action] to: [popup target] from: popup];
        }
        if (accessory != nil) {
            checkVisible(accessory, "the accessory view", where);
            checkInWindow(accessory, "the accessory view", where);
        }
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // a position saved by an earlier run would make the size depend on it
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"NSWindow Frame NSColorPanel"];

        NSColorPanel *panel = [NSColorPanel sharedColorPanel];
        [panel orderFront: nil];

        NSMatrix *matrix = (NSMatrix *) findView([panel contentView], [NSMatrix class]);
        NSSize initial = [[panel contentView] frame].size;
        NSSize minimum = [panel contentMinSize];
        NSSize larger = NSMakeSize(360, 480);

        CHECK([matrix numberOfColumns] >= 3, "%ld pickers", (long) [matrix numberOfColumns]);
        checkPickers(panel, matrix, nil, "initial");
        [panel setContentSize: minimum];
        checkPickers(panel, matrix, nil, "minimum");
        [panel setContentSize: larger];
        checkPickers(panel, matrix, nil, "large");
        [panel setContentSize: initial];
        checkPickers(panel, matrix, nil, "restored");

        [panel setShowsAlpha: YES];
        checkPickers(panel, matrix, nil, "opacity initial");
        [panel setContentSize: minimum];
        checkPickers(panel, matrix, nil, "opacity minimum");
        [panel setShowsAlpha: NO];
        [panel setContentSize: initial];

        NSView *accessory = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 220, 40)] autorelease];
        [panel setAccessoryView: accessory];
        checkPickers(panel, matrix, accessory, "accessory initial");
        NSSize withAccessory = [panel contentMinSize];
        CHECK(withAccessory.width >= 220 && withAccessory.height >= minimum.height + 40,
              "the minimum size with the accessory view is %s", [NSStringFromSize(withAccessory) UTF8String]);
        [panel setContentSize: withAccessory];
        checkPickers(panel, matrix, accessory, "accessory minimum");
        [panel setShowsAlpha: YES];
        checkPickers(panel, matrix, accessory, "accessory opacity minimum");
        [panel setShowsAlpha: NO];

        [panel setAccessoryView: nil];
        NSSize after = [panel contentMinSize];
        CHECK(NSEqualSizes(after, minimum), "the minimum size after the accessory view went is %s, was %s",
              [NSStringFromSize(after) UTF8String], [NSStringFromSize(minimum) UTF8String]);
        [panel orderOut: nil];
    }
    printf(failures ? "%d failures\n" : "PASS\n", failures);
    return failures != 0;
}
