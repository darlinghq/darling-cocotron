// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: an NSTabViewItem that has neither a view nor a view controller has a plain empty view of its own, the same
// one on every call; a view controller that is given that view and then set on the item shows the same view; a view
// that is set is the one the item answers. Observed on macOS 26.7.3.
// Build: clang -fno-objc-arc -framework AppKit appkit-tabviewitem-default-view.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier: @"x"];
        NSView *view = [item view];
        CHECK(view != nil && [view isMemberOfClass: [NSView class]]);
        CHECK([item view] == view);

        NSViewController *controller = [[NSViewController alloc] init];
        [controller setView: view];
        [item setViewController: controller];
        CHECK([item view] == view && [controller view] == view);

        NSTabViewItem *explicit = [[NSTabViewItem alloc] initWithIdentifier: @"y"];
        NSView *custom = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 5, 5)];
        [explicit setView: custom];
        CHECK([explicit view] == custom);

        [item release];
        [explicit release];
        [controller release];
        [custom release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
