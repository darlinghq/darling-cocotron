// Copyright (C) 2026 Lubos Dolezel
//
// guest test: the view of a toolbar item that allows a range of widths (maxSize wider than minSize) fills the
// item whatever its autoresizing mask is: in a wide window it is as wide as maxSize, in a narrow one it
// shrinks, never below minSize. An item with equal sizes keeps the width of those sizes.
// Darling lays item views out in its own item view class; macOS uses a private class and the checks are about
// the view's width in the window only.
//
// Build: clang -framework AppKit appkit-toolbar-flexible-item-view-width.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSView *flexibleView, *fixedView;

@interface Delegate : NSObject <NSToolbarDelegate>
@end
@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"fixed", @"flexible" ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    BOOL flexible = [identifier isEqual: @"flexible"];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, flexible ? 100 : 60, 22)] autorelease];

    // no NSViewWidthSizable: the item's sizes alone say that its width is flexible
    [view setAutoresizingMask: NSViewNotSizable];
    [item setView: view];
    [item setMinSize: NSMakeSize(flexible ? 100 : 60, 22)];
    [item setMaxSize: NSMakeSize(flexible ? 400 : 60, 22)];
    if (flexible)
        flexibleView = view;
    else
        fixedView = view;
    return item;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate alloc] init];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"flexible-width"];
        [toolbar setDisplayMode: NSToolbarDisplayModeIconOnly];
        [toolbar setDelegate: delegate];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 200)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setToolbar: toolbar];
        [window orderFront: nil];
        [window display];

        // wide window: the flexible view takes all its maximum
        CHECK(NSWidth([flexibleView frame]) >= 399 && NSWidth([flexibleView frame]) <= 400.5);
        CHECK(NSWidth([fixedView frame]) >= 59.5 && NSWidth([fixedView frame]) <= 60.5);

        // narrower: it shrinks with the window, and keeps at least its minimum
        [window setFrame: NSMakeRect(100, 100, 300, 200) display: YES];
        CHECK(NSWidth([flexibleView frame]) >= 99.5 && NSWidth([flexibleView frame]) < 399);
        CHECK(NSMaxX([flexibleView convertRect: [flexibleView bounds] toView: nil]) <= 300);

        [window setFrame: NSMakeRect(100, 100, 900, 200) display: YES];
        CHECK(NSWidth([flexibleView frame]) >= 399 && NSWidth([flexibleView frame]) <= 400.5);
        [window close];
    }
    if (failures == 0)
        printf("PASS appkit-toolbar-flexible-item-view-width\n");
    return failures != 0;
}
