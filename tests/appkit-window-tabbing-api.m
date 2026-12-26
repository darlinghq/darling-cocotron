/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The window tabbing API of NSWindow (macOS 10.12, 10.13): -addTabbedWindow:ordered:,
 * -tabbedWindows, -selectNextTab:, -selectPreviousTab:, -moveTabToNewWindow:,
 * -mergeAllWindows: and -toggleTabOverview:. Only the public API is used, so the
 * program builds and runs on macOS too. No tab bar is drawn here. Evidence:
 * black-box observation on macOS 26.1 (tier 2); each case names the probe output
 * line it pins (T1 = tabs-01-baseline-out.txt, T2 = tabs-02-add-out.txt, T3 = tabs-03-twice-out.txt, T5 =
 * tabs-05-select-out.txt). Cases the probes do not cover are in the
 * block marked A2 at the end, for the NSWindow API work. addTabbedWindow:nil
 * is not called: macOS raises, then aborts on the next tabbedWindows read (T2:36-45). mergeAllWindows:, moveTabToNewWindow:
 * and ordering effects need shown windows and are not probed headless (T6-T9).
 */
// CFLAGS: -framework Foundation -framework AppKit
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

// Asks its window for the tab group while the window releases it.
@interface TeardownController : NSViewController {
@public
    NSWindow *_owner; // not retained
}
@end

static BOOL teardownAsked;
static id teardownGroup;

@implementation TeardownController
- (void)loadView
{
    [self setView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease]];
}
- (void)dealloc
{
    teardownGroup = [_owner tabGroup];
    teardownAsked = YES;
    [super dealloc];
}
@end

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
        expect([[a tabGroup] selectedWindow] == a, "the receiver stays the selected tab (T2:5)");
        [a addTabbedWindow:c ordered:NSWindowBelow];
        expect([[a tabbedWindows] isEqualToArray:(@[ c, a, b ])], "NSWindowBelow puts the window before the receiver (T2:8)");
        NSWindow *d = makeWindow(@"Documents");
        [a addTabbedWindow:d ordered:NSWindowOut];
        expect([[a tabbedWindows] isEqualToArray:(@[ c, d, a, b ])], "NSWindowOut puts the window before the receiver too (T2:12)");
        expect([a tabGroup] == [c tabGroup] && [a tabGroup] == [b tabGroup], "all tabbed windows share one tab group (T2:5-10)");

        NSWindow *r1 = makeWindow(@"Documents"), *r2 = makeWindow(@"Documents");
        [r1 addTabbedWindow:r2 ordered:NSWindowAbove];
        [r1 addTabbedWindow:r2 ordered:NSWindowBelow];
        expect([[r1 tabbedWindows] isEqualToArray:(@[ r2, r1 ])] && [[r1 tabGroup] selectedWindow] == r2,
               "adding a member again moves it, and the selected position then selects it (T3:26-31)");

        // Self-add in a group of four, with the receiver selected: it goes to the end and the
        // selected position keeps its index, so b is selected (t4c-out.txt:13).
        BOOL raised = NO;
        @try {
            [a addTabbedWindow:a ordered:NSWindowAbove];
        } @catch (NSException *exception) {
            raised = YES;
        }
        expect(!raised, "adding a window to itself raises nothing (T3:10-14)");
        expect([[a tabbedWindows] isEqualToArray:(@[ c, d, b, a ])] && [[a tabGroup] selectedWindow] == b,
               "adding a window to itself in a group of four moves it to the end (26.1, t4c-out.txt:13; one data point)");

        NSWindow *lone = makeWindow(@"Lone");
        raised = NO;
        @try {
            [lone addTabbedWindow:lone ordered:NSWindowAbove];
        } @catch (NSException *exception) {
            raised = YES;
        }
        expect(!raised && [lone tabbedWindows] == nil && [[lone tabGroup] selectedWindow] == lone,
               "adding a window alone to itself changes nothing (T3:10-14)");

        NSWindow *x = makeWindow(@"One"), *y = makeWindow(@"Two");
        [x addTabbedWindow:y ordered:NSWindowAbove];
        expect([[x tabbedWindows] isEqualToArray:(@[ x, y ])] && [[[x tabGroup] identifier] isEqual:@"One"],
               "windows with different tabbing identifiers join, the group keeps the receiver's (T2:23)");

        NSWindow *off = makeWindow(@"Off"), *off2 = makeWindow(@"Off");
        [off setTabbingMode:NSWindowTabbingModeDisallowed];
        expect([off tabGroup] == nil && [off tabbedWindows] == nil, "a window that disallows tabbing has no group and no tabbed windows (T1:17-19)");
        [off addTabbedWindow:off2 ordered:NSWindowAbove];
        expect([[off tabbedWindows] isEqualToArray:(@[ off, off2 ])], "a receiver that disallows tabbing can take tabs (T2:30-32)");
        NSWindow *on = makeWindow(@"On"), *off3 = makeWindow(@"On");
        [off3 setTabbingMode:NSWindowTabbingModeDisallowed];
        [on addTabbedWindow:off3 ordered:NSWindowAbove];
        expect([[on tabbedWindows] isEqualToArray:(@[ on, off3 ])], "an added window that disallows tabbing joins (T2:33-35)");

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
        expect([[plain tabbedWindows] isEqualToArray:(@[ plain, plain2 ])], "a window with no tabbing identifier of its own can take tabs (T2:24-26)");

        // Selecting: nothing changes in a plain program (T5:5-30).
        NSWindowTabGroup *group = [a tabGroup];
        SelectionObserver *observer = [[SelectionObserver alloc] init];
        [group addObserver:observer forKeyPath:@"selectedWindow" options:0 context:NULL];
        // The order before the calls is printed too: macOS ended with the order c,d,b,a and b selected
        // (T25), which the setup above may already give (the self-add of a in a group of four is not
        // probed there), so the check compares after with before, not with a literal order.
        NSArray *before = [group windows];
        NSWindow *selectedBefore = [group selectedWindow];
        printf("info: before the calls, positions of c,d,a,b: %lu %lu %lu %lu; selected position %lu\n",
               (unsigned long)[before indexOfObject:c], (unsigned long)[before indexOfObject:d],
               (unsigned long)[before indexOfObject:a], (unsigned long)[before indexOfObject:b],
               (unsigned long)[before indexOfObject:selectedBefore]);
        [a selectNextTab:nil];
        [b selectNextTab:nil];
        [a selectPreviousTab:nil];
        [c selectPreviousTab:nil];
        expect([group selectedWindow] == selectedBefore && [[group windows] isEqualToArray:before],
               "selectNextTab: and selectPreviousTab: leave the selection and the order as they were (T5:6-19)");
        expect([observer changes] == 0, "and send no selectedWindow notification (T25)");
        [group setSelectedWindow:c];
        [a selectNextTab:nil];
        [a selectPreviousTab:nil];
        expect([group selectedWindow] == c, "also from another selected tab (T5:24-30)");
        [group removeObserver:observer forKeyPath:@"selectedWindow"];
        [group setSelectedWindow:a];

        NSWindow *solo = makeWindow(@"Solo");
        [solo selectNextTab:nil];
        expect([[solo tabGroup] selectedWindow] == solo, "a window alone stays selected (T5:46-49)");

        // guess: a window on its way out has no tab group, and asking makes none.
        @autoreleasepool {
            NSWindow *dying = makeWindow(@"Dying");
            TeardownController *controller = [[TeardownController alloc] init];
            controller->_owner = dying;
            [dying setContentViewController:controller];
            [controller release];
            [dying tabGroup];
            [dying release];
        }
        // The application lets go of a released window between events.
        @autoreleasepool {
            [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate date] inMode:NSDefaultRunLoopMode dequeue:YES];
        }
        expect(teardownAsked && teardownGroup == nil, "guess: -tabGroup is nil while the window is deallocated");

#if 0 /* A2: not covered by the probes yet (ordering, moveTabToNewWindow:, mergeAllWindows:, the overview and the bar flag) */
        // Ordering a tab front selects it.
        NSWindow *p = makeWindow(@"Order"), *q = makeWindow(@"Order");
        [p addTabbedWindow:q ordered:NSWindowAbove];
        [p orderFront:nil];
        [q makeKeyAndOrderFront:nil];
        expect([[p tabGroup] selectedWindow] == q, "makeKeyAndOrderFront: on an added tab selects it");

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
#endif /* A2 */
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
