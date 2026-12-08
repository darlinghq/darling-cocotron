// Copyright (C) 2026 Lubos Dolezel
//
// guest test: NSToolbar centeredItemIdentifier and centeredItemIdentifiers. The toolbar is laid out as
// [A] flexible space [C] flexible space [B]. With C centered, the middle of C's view is the middle of the
// window; the flexible spaces take up the difference, so A and B stay where they were at the two ends. When a
// flexible space on the side that has to give up width is too narrow, or the other side has no flexible space,
// the layout is left alone (Darling's own rule, not documented). A flexible-width item (search field) on the
// giving side gives up the width it has taken before its own size. Setting the identifier of a toolbar that
// is on screen lays it out again.
// The centering follows the public NSToolbar documentation; macOS lays item views out through a private class,
// the checks are about their middles in the window only.
//
// Build: clang -framework AppKit appkit-toolbar-centered-item.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CGFloat widthA, widthB;
static NSArray *identifiers;

@interface Delegate : NSObject <NSToolbarDelegate>
@end
@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return identifiers;
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    CGFloat width = [identifier isEqual: @"A"] ? widthA : ([identifier isEqual: @"B"] ? widthB : 100);
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, 22)] autorelease];

    [item setView: view];
    [item setMinSize: NSMakeSize(width, 22)];
    // "S" is a flexible-width item (a search field): it takes up to 400 points
    [item setMaxSize: NSMakeSize([identifier isEqual: @"S"] ? 400 : width, 22)];
    return item;
}
@end

static NSWindow *makeWindow(NSToolbar **toolbar) {
    static Delegate *delegate;
    if (delegate == nil)
        delegate = [[Delegate alloc] init];
    static int serial;
    *toolbar = [[NSToolbar alloc] initWithIdentifier: [NSString stringWithFormat: @"centered-%d", serial++]];
    [*toolbar setDisplayMode: NSToolbarDisplayModeIconOnly];
    [*toolbar setDelegate: delegate];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 800, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setToolbar: *toolbar];
    [window orderFront: nil];
    [window display];
    return window;
}

static CGFloat middleX(NSToolbar *toolbar, NSString *identifier) {
    for (NSToolbarItem *item in [toolbar items]) {
        if ([[item itemIdentifier] isEqual: identifier]) {
            NSView *view = [item view];
            return NSMidX([view convertRect: [view bounds] toView: nil]);
        }
    }
    return -1000;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // A and B of different widths: without centering, C sits right of the middle.
        NSString *flex = NSToolbarFlexibleSpaceItemIdentifier;
        identifiers = @[ @"A", flex, @"C", flex, @"B" ];
        widthA = 200;
        widthB = 50;
        NSToolbar *toolbar;
        NSWindow *window = makeWindow(&toolbar);
        CGFloat windowMid = NSWidth([window frame]) / 2;
        CGFloat uncentered = middleX(toolbar, @"C");
        CGFloat aMid = middleX(toolbar, @"A"), bMid = middleX(toolbar, @"B");

        CHECK(uncentered > windowMid + 10);

        // Setting the identifier of a toolbar that is on screen moves C to the middle of the window.
        [toolbar setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(toolbar, @"C") - windowMid) <= 1);
        CHECK(fabs(middleX(toolbar, @"A") - aMid) <= 1);
        CHECK(fabs(middleX(toolbar, @"B") - bMid) <= 1);

        // Back to nothing centered: the old place.
        [toolbar setCenteredItemIdentifier: nil];
        CHECK(fabs(middleX(toolbar, @"C") - uncentered) <= 1);

        // The set of identifiers does the same.
        [toolbar setCenteredItemIdentifiers: [NSSet setWithObject: @"C"]];
        CHECK(fabs(middleX(toolbar, @"C") - windowMid) <= 1);
        [window close];

        // The mirror: C left of the middle moves right, the flexible space on its right gives up the width.
        widthA = 50;
        widthB = 200;
        NSToolbar *mirror;
        NSWindow *mirrorWindow = makeWindow(&mirror);
        CGFloat mirrorA = middleX(mirror, @"A"), mirrorB = middleX(mirror, @"B");
        CHECK(middleX(mirror, @"C") < windowMid - 10);
        [mirror setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(mirror, @"C") - windowMid) <= 1);
        CHECK(fabs(middleX(mirror, @"A") - mirrorA) <= 1);
        CHECK(fabs(middleX(mirror, @"B") - mirrorB) <= 1);
        [mirrorWindow close];

        // No flexible space on the side that would have to grow: nothing moves.
        widthA = 50;
        widthB = 50;
        identifiers = @[ @"A", flex, @"C", @"B" ];
        NSToolbar *oneSided;
        NSWindow *oneSidedWindow = makeWindow(&oneSided);
        CGFloat oneSidedC = middleX(oneSided, @"C"), oneSidedB = middleX(oneSided, @"B");
        CHECK(oneSidedC > windowMid + 10);
        [oneSided setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(oneSided, @"C") - oneSidedC) <= 1);
        CHECK(fabs(middleX(oneSided, @"B") - oneSidedB) <= 1);
        [oneSidedWindow close];

        // A flexible-width item on the giving side (an address bar and a search field): its extra width is given up.
        widthA = 200;
        widthB = 100;
        identifiers = @[ @"A", flex, @"C", flex, @"S" ];
        NSToolbar *search;
        NSWindow *searchWindow = makeWindow(&search);
        CHECK(middleX(search, @"C") < windowMid - 10);
        [search setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(search, @"C") - windowMid) <= 1);
        CHECK(fabs(middleX(search, @"A") - 105) <= 1);
        [searchWindow close];

        // The flexible-width item on the left, giving up its extra width.
        widthB = 50;
        identifiers = @[ @"S", flex, @"C", flex, @"B" ];
        NSToolbar *searchLeft;
        NSWindow *searchLeftWindow = makeWindow(&searchLeft);
        CGFloat searchLeftB = middleX(searchLeft, @"B");
        CHECK(middleX(searchLeft, @"C") > windowMid + 10);
        [searchLeft setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(searchLeft, @"C") - windowMid) <= 1);
        CHECK(fabs(middleX(searchLeft, @"B") - searchLeftB) <= 1);
        [searchLeftWindow close];

        // Two flexible spaces on the side that gives up, and two on the side that grows.
        widthA = 50;
        identifiers = @[ @"A", flex, flex, @"C", flex, @"B" ];
        NSToolbar *twoLeft;
        NSWindow *twoLeftWindow = makeWindow(&twoLeft);
        CGFloat twoLeftB = middleX(twoLeft, @"B");
        CHECK(middleX(twoLeft, @"C") > windowMid + 10);
        [twoLeft setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(twoLeft, @"C") - windowMid) <= 1);
        CHECK(fabs(middleX(twoLeft, @"B") - twoLeftB) <= 1);
        [twoLeftWindow close];
        widthA = 300;
        identifiers = @[ @"A", flex, @"C", flex, flex, @"B" ];
        NSToolbar *twoRight;
        NSWindow *twoRightWindow = makeWindow(&twoRight);
        CGFloat twoRightB = middleX(twoRight, @"B");
        CHECK(middleX(twoRight, @"C") > windowMid + 10);
        [twoRight setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(twoRight, @"C") - windowMid) <= 1);
        CHECK(fabs(middleX(twoRight, @"B") - twoRightB) <= 1);
        [twoRightWindow close];

        identifiers = @[ @"A", flex, @"C", flex, @"B" ];
        widthA = 200;
        widthB = 50;

        // Centered before the toolbar is on a window.
        NSToolbar *early = [[NSToolbar alloc] initWithIdentifier: @"centered-early"];
        [early setDisplayMode: NSToolbarDisplayModeIconOnly];
        [early setDelegate: [[Delegate alloc] init]];
        [early setCenteredItemIdentifier: @"C"];
        NSWindow *earlyWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 800, 200)
                                                            styleMask: NSWindowStyleMaskTitled
                                                              backing: NSBackingStoreBuffered
                                                                defer: NO];
        [earlyWindow setToolbar: early];
        [earlyWindow orderFront: nil];
        [earlyWindow display];
        CHECK(fabs(middleX(early, @"C") - windowMid) <= 1);
        [earlyWindow close];

        // A is so wide that C cannot get to the middle: the left flexible space is too narrow to give up
        // enough width, and the layout stays as it is.
        widthA = 500;
        widthB = 50;
        NSToolbar *crowded;
        NSWindow *crowdedWindow = makeWindow(&crowded);
        CGFloat crowdedBefore = middleX(crowded, @"C");
        [crowded setCenteredItemIdentifier: @"C"];
        CHECK(fabs(middleX(crowded, @"C") - crowdedBefore) <= 1);
        CHECK(crowdedBefore > windowMid + 10);
        [crowdedWindow close];
    }
    if (failures == 0)
        printf("PASS appkit-toolbar-centered-item\n");
    return failures != 0;
}
