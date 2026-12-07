/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The window tabbing API of NSWindow (macOS 10.12, 10.13): -addTabbedWindow:ordered:,
 * -tabbedWindows, -selectNextTab:, -selectPreviousTab:, -moveTabToNewWindow:,
 * -mergeAllWindows: and -toggleTabOverview:. Only the public API is used, so the
 * program builds and runs on macOS too. No tab bar is drawn here. Cases marked
 * "guess" pin choices the documentation does not settle.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSWindow *makeWindow(NSString *identifier)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTabbingIdentifier:identifier];
    return window;
}

@interface SelectionObserver : NSObject
@property NSUInteger changes;
@end

@implementation SelectionObserver
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    self.changes++;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *a = makeWindow(@"Documents"), *b = makeWindow(@"Documents"), *c = makeWindow(@"Documents");
        expect([a tabbedWindows] == nil, "a window alone has no tabbed windows");

        [a addTabbedWindow:b ordered:NSWindowAbove];
        expect([[a tabbedWindows] isEqualToArray:(@[ a, b ])], "addTabbedWindow:ordered: NSWindowAbove puts the window after the receiver");
        expect([[b tabbedWindows] isEqualToArray:(@[ a, b ])], "the added window sees the same tabbed windows");
        expect([[a tabGroup] selectedWindow] == a, "guess: the receiver stays the selected tab");
        [a addTabbedWindow:c ordered:NSWindowBelow];
        expect([[a tabbedWindows] isEqualToArray:(@[ c, a, b ])], "NSWindowBelow puts the window before the receiver");
        [a addTabbedWindow:c ordered:NSWindowAbove];
        expect([[a tabbedWindows] isEqualToArray:(@[ a, c, b ])], "adding a window already in the group reorders it");
        expect([a tabGroup] == [c tabGroup] && [a tabGroup] == [b tabGroup], "all tabbed windows share one tab group");

        BOOL raised = NO;
        @try {
            [a addTabbedWindow:a ordered:NSWindowAbove];
        } @catch (NSException *exception) {
            raised = YES;
        }
        expect(raised, "guess: a window cannot be added to itself");

        // A window without a tabbing identifier still gets a group to hold tabs.
        NSWindow *plain = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                      styleMask:NSWindowStyleMaskTitled
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
        NSWindow *plain2 = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [plain addTabbedWindow:plain2 ordered:NSWindowAbove];
        expect([[plain tabbedWindows] isEqualToArray:(@[ plain, plain2 ])], "guess: a window with no tabbing identifier of its own can take tabs");

        // Selecting.
        NSWindowTabGroup *group = [a tabGroup];
        SelectionObserver *observer = [[SelectionObserver alloc] init];
        [group addObserver:observer forKeyPath:@"selectedWindow" options:0 context:NULL];
        [a selectNextTab:nil];
        expect([group selectedWindow] == c, "selectNextTab: selects the next tab");
        [b selectNextTab:nil];
        expect([group selectedWindow] == b, "selectNextTab: from any window of the group moves the selection on");
        [a selectNextTab:nil];
        expect([group selectedWindow] == a, "selectNextTab: wraps around after the last tab");
        [a selectPreviousTab:nil];
        expect([group selectedWindow] == b, "selectPreviousTab: wraps around before the first tab");
        [a selectPreviousTab:nil];
        expect([group selectedWindow] == c, "selectPreviousTab: selects the previous tab");
        expect([observer changes] == 5, "each change of tab is one selectedWindow notification");
        [group removeObserver:observer forKeyPath:@"selectedWindow"];

        NSWindow *solo = makeWindow(@"Solo");
        [solo selectNextTab:nil];
        [solo selectPreviousTab:nil];
        expect([[solo tabGroup] selectedWindow] == solo, "a window alone stays selected when switching tabs");

        // Ordering a tab front selects it.
        NSWindow *p = makeWindow(@"Order"), *q = makeWindow(@"Order");
        [p addTabbedWindow:q ordered:NSWindowAbove];
        [p orderFront:nil];
        [q makeKeyAndOrderFront:nil];
        expect([[p tabGroup] selectedWindow] == q && ![p isVisible], "makeKeyAndOrderFront: on an added tab selects it and hides the other");

        // Moving a tab out.
        [group setSelectedWindow:c];
        [c moveTabToNewWindow:nil];
        expect([[a tabbedWindows] isEqualToArray:(@[ a, b ])], "moveTabToNewWindow: takes the window out of the group");
        expect([c tabbedWindows] == nil && [c tabGroup] != group, "the moved window has a tab group of its own");
        expect([group selectedWindow] == b, "the group selects the neighbour of the moved tab");
        [c moveTabToNewWindow:nil];
        expect([c tabbedWindows] == nil, "a window alone stays alone");

        // Merging: shown windows with the same tabbing identifier that allow tabbing.
        NSWindow *d = makeWindow(@"Documents"), *other = makeWindow(@"Other"), *off = makeWindow(@"Documents");
        NSWindow *notShown = makeWindow(@"Documents");
        [off setTabbingMode:NSWindowTabbingModeDisallowed];
        [a orderFront:nil];
        for (NSWindow *window in @[ c, d, other, off ])
            [window orderFront:nil];
        [a mergeAllWindows:nil];
        NSArray *merged = [a tabbedWindows];
        expect([merged containsObject:a] && [merged containsObject:b] && [merged containsObject:c] && [merged containsObject:d],
               "mergeAllWindows: merges the shown windows with the same tabbing identifier");
        expect(![merged containsObject:other], "mergeAllWindows: leaves windows with another tabbing identifier");
        expect(![merged containsObject:off], "guess: mergeAllWindows: leaves windows that disallow tabbing");
        expect(![merged containsObject:notShown], "guess: mergeAllWindows: leaves windows that are not shown");
        expect([[merged objectAtIndex:0] isEqual:a] && [[merged objectAtIndex:1] isEqual:b],
               "the receiver's tabs keep their order, merged windows come after");
        expect([[a tabGroup] selectedWindow] == a, "merging keeps the receiver's selected tab");

        // The overview has no UI, the flag flips.
        expect(![group isOverviewVisible], "the tab overview starts hidden");
        [a toggleTabOverview:nil];
        expect([[a tabGroup] isOverviewVisible], "toggleTabOverview: shows the overview");
        [a toggleTabOverview:nil];
        expect(![[a tabGroup] isOverviewVisible], "toggleTabOverview: hides it again");
        [a toggleTabBar:nil];
        expect(![[a tabGroup] isTabBarVisible], "no tab bar is drawn, toggleTabBar: leaves it hidden");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
