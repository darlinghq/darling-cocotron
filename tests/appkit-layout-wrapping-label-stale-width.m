// Copyright (C) 2026 Lubos Dolezel
//
// A label that wraps keeps, until the next layout pass, the frame width that fitted its old text. A window must not
// grow to the height the new text has wrapped at that width: it takes one line once the width follows the text.
// macOS 26.7.3 keeps a content view 100 high with changing texts (tests/appkit-layout-skip-equivalence.m).
// A width that a constraint forces does wrap the text, and the window grows to hold it. A label that gives up its
// width easily wraps at the width the window leaves it, and -fittingSize keeps that height, before layout too.
// In a view in no window -fittingSize has the unwrapped height until a layout gave the label its width.
//
// Build: clang -fobjc-arc -framework AppKit appkit-layout-wrapping-label-stale-width.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil)
            [NSApp sendEvent:event];
    }
}

// An empty label that must fit between its container's top and bottom; a width of 0 leaves it free, and a
// compression resistance above 0 also keeps it inside the right edge.
static NSTextField *makeLabel(NSView *content, CGFloat width, float compression)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [label setEditable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setTranslatesAutoresizingMaskIntoConstraints:NO];
    [content addSubview:label];
    [[[label leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:10] setActive:YES];
    [[[label topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10] setActive:YES];
    [[[label bottomAnchor] constraintLessThanOrEqualToAnchor:[content bottomAnchor] constant:-10] setActive:YES];
    if (width > 0)
        [[[label widthAnchor] constraintEqualToConstant:width] setActive:YES];
    if (compression > 0) {
        [label setContentCompressionResistancePriority:compression forOrientation:NSLayoutConstraintOrientationHorizontal];
        [[[label trailingAnchor] constraintLessThanOrEqualToAnchor:[content trailingAnchor] constant:-10] setActive:YES];
    }
    return label;
}

// Such a label in a shown window of 300 by 100.
static NSTextField *makeWindow(NSWindow **window, CGFloat width, float compression)
{
    *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 100)
                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                            backing:NSBackingStoreBuffered defer:NO];
    [*window setReleasedWhenClosed:NO];
    NSTextField *label = makeLabel([*window contentView], width, compression);
    [*window makeKeyAndOrderFront:nil];
    spin(0.3);
    return label;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *window;
        NSTextField *label = makeWindow(&window, 0, 0);
        CGFloat emptyWidth = NSWidth([label frame]);
        [label setStringValue:@"a longer text here"];
        spin(0.3);
        CHECK(emptyWidth < 20);
        CHECK([[window contentView] bounds].size.height == 100);
        CHECK(NSWidth([label frame]) >= [label intrinsicContentSize].width);
        CHECK(NSHeight([label frame]) == [label intrinsicContentSize].height);
        [window close];

        label = makeWindow(&window, 30, 0);
        [label setStringValue:@"a longer text here, long enough to need many lines at this width"];
        spin(0.3);
        CHECK(NSHeight([label frame]) > 80);
        CHECK([[window contentView] bounds].size.height == NSHeight([label frame]) + 20);
        [window close];

        label = makeWindow(&window, 0, 250);
        CGFloat line = NSHeight([label frame]);
        [label setStringValue:@"a longer text here, long enough to need many lines at this width"];
        NSSize before = [[window contentView] fittingSize];
        spin(0.3);
        CHECK([[window contentView] bounds].size.width == 300);
        CHECK([[window contentView] bounds].size.height == 100);
        CHECK(NSHeight([label frame]) > line);
        CHECK(before.width >= [label intrinsicContentSize].width + 20);
        CHECK(before.height == NSHeight([label frame]) + 20);
        CHECK(NSEqualSizes([[window contentView] fittingSize], before));
        [window close];

        NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        label = makeLabel(host, 0, NSLayoutPriorityDefaultHigh);
        [label setStringValue:@"a longer text here, long enough to need many lines at this width"];
        CGFloat oneLine = [label intrinsicContentSize].height;
        CHECK([host fittingSize].height == oneLine + 20);
        [host layoutSubtreeIfNeeded];
        CHECK([host fittingSize].height > oneLine + 20);
        CHECK([host fittingSize].height == NSHeight([label frame]) + 20);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
