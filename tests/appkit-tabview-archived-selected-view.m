// Copyright (C) 2026 Lubos Dolezel
//
// The selected view of a tab view from a keyed archive (a nib) resizes with the tab view once it is shown, whatever
// its archived autoresizing mask is, and the preferred content size of its view controller reaches the window.
// Expected values: black-box observation on macOS 26.7.3. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// These stand in for the views and the item in the archive and write the keys a nib has.
@interface ViewStandIn : NSObject <NSCoding> {
@public
    NSSize size;
    int flags; // the low bits are the autoresizing mask, 0x100 is autoresizesSubviews
    id superview;
}
@end
@implementation ViewStandIn
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeSize: size forKey: @"NSFrameSize"];
    [coder encodeInt: flags forKey: @"NSvFlags"];
    if (superview != nil) {
        [coder encodeConditionalObject: superview forKey: @"NSSuperview"];
        [coder encodeConditionalObject: superview forKey: @"NSNextResponder"];
    }
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

@interface ItemStandIn : NSObject <NSCoding> {
@public
    id view, tabView;
}
@end
@implementation ItemStandIn
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: @"one" forKey: @"NSIdentifier"];
    [coder encodeObject: @"One" forKey: @"NSLabel"];
    [coder encodeObject: view forKey: @"NSView"];
    [coder encodeConditionalObject: tabView forKey: @"NSTabView"];
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

@interface TabViewStandIn : ViewStandIn {
@public
    ItemStandIn *item;
}
@end
@implementation TabViewStandIn
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    // Mutable as in a nib: the tab view of macOS changes the decoded array.
    [coder encodeObject: [NSMutableArray arrayWithObject: item->view] forKey: @"NSSubviews"];
    [coder encodeObject: [NSMutableArray arrayWithObject: item] forKey: @"NSTabViewItems"];
    [coder encodeObject: item forKey: @"NSSelectedTabViewItem"];
    [coder encodeInt: NSNoTabsNoBorder forKey: @"NSTvFlags"];
}
@end

static NSTabView *decodedTabView(void) {
    ViewStandIn *view = [[[ViewStandIn alloc] init] autorelease];
    ItemStandIn *item = [[[ItemStandIn alloc] init] autorelease];
    TabViewStandIn *tabView = [[[TabViewStandIn alloc] init] autorelease];
    view->size = tabView->size = NSMakeSize(400, 300);
    view->flags = 0x100;
    view->superview = item->tabView = tabView;
    item->view = view;
    tabView->flags = 0x100 | NSViewWidthSizable | NSViewHeightSizable;
    tabView->item = item;

    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSView" forClass: [ViewStandIn class]];
    [archiver setClassName: @"NSTabViewItem" forClass: [ItemStandIn class]];
    [archiver setClassName: @"NSTabView" forClass: [TabViewStandIn class]];
    [archiver encodeObject: tabView forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    return [unarchiver decodeObjectForKey: @"root"];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTabView *tabView = decodedTabView();
        NSView *view = [[tabView selectedTabViewItem] view];
        CHECK([tabView isKindOfClass: [NSTabView class]] && [tabView numberOfTabViewItems] == 1);
        CHECK(view != nil && [view superview] == tabView);
        CHECK([view autoresizingMask] == NSViewNotSizable);

        NSViewController *controller = [[[NSViewController alloc] init] autorelease];
        [controller setView: view];
        [controller setPreferredContentSize: NSMakeSize(250, 150)];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 300, 400, 300)
                styleMask: NSTitledWindowMask | NSResizableWindowMask backing: NSBackingStoreBuffered defer: YES];
        [window setReleasedWhenClosed: NO];
        [window setContentView: tabView];
        [window orderFront: nil];
        for (int i = 0; i < 30 && !NSEqualSizes([[window contentView] frame].size, NSMakeSize(250, 150)); i++)
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
        CHECK([view autoresizingMask] == (NSViewWidthSizable | NSViewHeightSizable));
        CHECK(NSEqualSizes([[window contentView] frame].size, NSMakeSize(250, 150)));
        CHECK(NSEqualSizes([view frame].size, NSMakeSize(250, 150)));
        fprintf(stderr, "content %s view %s mask %lu\n", [NSStringFromSize([[window contentView] frame].size) UTF8String],
                [NSStringFromSize([view frame].size) UTF8String], (unsigned long) [view autoresizingMask]);
        [window orderOut: nil];
        [window release];
    }
    if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
    printf("PASS\n");
    return 0;
}
