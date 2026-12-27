/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The window tabbing API of NSWindow (macOS 10.12, 10.13): -addTabbedWindow:ordered:,
 * -tabbedWindows, -selectNextTab:, -selectPreviousTab:, -moveTabToNewWindow:,
 * -mergeAllWindows: and -toggleTabOverview:, and -tab (10.13). Only the public API is used, so the
 * program builds and runs on macOS too. No tab bar is drawn here. Evidence:
 * black-box observation on macOS 26.1 (tier 2); each case names the probe output
 * line it pins (T1 = tabs-01-baseline-out.txt, T2 = tabs-02-add-out.txt, T3 = tabs-03-twice-out.txt, T5 =
 * tabs-05-select-out.txt), or the case of the macOS 15.8.3 probes (T6-T8).
 * addTabbedWindow:nil is not called: macOS raises, then aborts on the next
 * tabbedWindows read (T2:36-45).
 */
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// Handles events for a moment, so that the window system catches up.
static void spin(void)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:0.7];
    while ([end timeIntervalSinceNow] > 0) {
        // Nothing autoreleased here may keep a released window alive.
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event != nil)
                [NSApp sendEvent:event];
        }
    }
}

// Place among the windows on screen, front first; NSNotFound when not on screen.
static NSUInteger place(NSWindow *window)
{
    return [[NSWindow windowNumbersWithOptions:0] indexOfObject:@([window windowNumber])];
}

static BOOL onScreen(NSWindow *window)
{
    return place(window) != NSNotFound;
}

// Adds moved to target as soon as the observed group changes.
@interface Mover : NSObject {
@public
    NSWindow *_moved; // not retained
    NSWindowTabGroup *_target;
}
@end

@implementation Mover
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    NSWindow *moved = _moved;
    _moved = nil;
    if (moved != nil)
        [_target addWindow:moved];
}
@end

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

        // Selecting: only the key window switches tabs, and none of these is (T5:5-30).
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
        // The application lets go of a released window between events, once the
        // window's delayed updates, which retain it, have run.
        for (int pass = 0; pass < 10 && !teardownAsked; pass++) {
            @autoreleasepool {
                [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05] inMode:NSDefaultRunLoopMode dequeue:YES];
            }
        }
        expect(teardownAsked, "a released window is deallocated within a few events");
        expect(teardownAsked && teardownGroup == nil, "guess: -tabGroup is nil while the window is deallocated");

        // Showing and selecting tabs (macOS 15.8.3, T6).
        NSWindow *p = makeWindow(@"Order"), *q = makeWindow(@"Order"), *s = makeWindow(@"Order");
        [q setFrame:NSMakeRect(160, 140, 320, 240) display:NO];
        [p orderFront:nil];
        [p addTabbedWindow:q ordered:NSWindowAbove];
        [p addTabbedWindow:s ordered:NSWindowAbove];
        expect([p isVisible] && ![q isVisible] && ![s isVisible] && [[p tabGroup] selectedWindow] == p,
               "an added tab is neither selected nor visible");
        expect(NSEqualRects([q frame], [p frame]), "an added tab takes the receiver's frame");
        [p setFrameOrigin:NSMakePoint(130, 120)];
        [[p tabGroup] setSelectedWindow:q];
        expect([q isVisible] && NSEqualRects([q frame], [p frame]), "setSelectedWindow: shows the tab, in the same frame");
        expect([p isVisible], "a tab that was selected once stays visible");
        [s orderFront:nil];
        expect([[p tabGroup] selectedWindow] == s && [s isVisible], "orderFront: on a tab selects it");
        [q makeKeyAndOrderFront:nil];
        expect([[p tabGroup] selectedWindow] == q, "makeKeyAndOrderFront: on a tab selects it");
        [p orderBack:nil];
        expect([[p tabGroup] selectedWindow] == q && [p isVisible], "orderBack: of an unselected tab changes nothing");
        NSWindow *t = makeWindow(@"Order"), *u = makeWindow(@"Order");
        [t addTabbedWindow:u ordered:NSWindowAbove];
        [u orderFront:nil];
        expect([u isVisible] && ![t isVisible] && [[t tabGroup] selectedWindow] == u,
               "orderFront: on a hidden group shows only that tab");

        // What is on screen. guess: the order of the windows, key status and the
        // emptied group were not measured.
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        [NSApp activateIgnoringOtherApps:YES];
        NSWindow *h = makeWindow(@"Screen"), *i = makeWindow(@"Screen"), *j = makeWindow(@"Screen"),
                 *over = makeWindow(@"Over");
        [h orderFront:nil];
        [h addTabbedWindow:i ordered:NSWindowAbove];
        [h addTabbedWindow:j ordered:NSWindowAbove];
        [over orderFront:nil];
        spin();
        [i orderFront:nil];
        spin();
        expect(onScreen(i) && !onScreen(h), "only the selected tab of a group is on screen");
        expect(place(i) < place(over), "guess: orderFront: of a tab brings the group to the front");
        [over orderFront:nil];
        spin();
        [[h tabGroup] setSelectedWindow:j];
        spin();
        expect(onScreen(j) && !onScreen(i) && place(over) < place(j),
               "guess: selecting a tab never shown keeps the group's place in the window order");

        NSWindow *keyed = makeWindow(@"Screen");
        [keyed makeKeyAndOrderFront:nil];
        spin();
        [keyed becomeKeyWindow];
        [j addTabbedWindow:keyed ordered:NSWindowAbove];
        spin();
        expect([j isKeyWindow] && !onScreen(keyed), "guess: the key window added as a tab hands key status to the selected one");

        NSWindowTabGroup *emptied = [makeWindow(@"Screen") tabGroup];
        CFRetain((__bridge CFTypeRef)emptied);
        [emptied removeWindow:[[emptied windows] objectAtIndex:0]];
        [emptied addWindow:h];
        spin();
        expect(onScreen(h), "guess: a hidden tab added to an emptied group comes on screen");
        CFRelease((__bridge CFTypeRef)emptied);

        // Leaving a group (macOS 15.8.3, T6). l holds four shown tabs in the order l, m, n, o.
        NSWindow *l = makeWindow(@"Leave"), *m = makeWindow(@"Leave"), *n = makeWindow(@"Leave"), *o = makeWindow(@"Leave");
        [l orderFront:nil];
        [l addTabbedWindow:o ordered:NSWindowAbove];
        [l addTabbedWindow:n ordered:NSWindowAbove];
        [l addTabbedWindow:m ordered:NSWindowAbove];
        [[l tabGroup] setSelectedWindow:m];
        [m orderOut:nil];
        expect(![m isVisible] && [[l tabGroup] selectedWindow] == n && [n isVisible] && [m tabbedWindows] == nil,
               "orderOut: of the selected tab takes it out and shows the next one");
        [m orderFront:nil];
        expect([m isVisible] && [m tabbedWindows] == nil && [[l tabbedWindows] count] == 3,
               "ordering it front again does not bring it back");
        [[l tabGroup] setSelectedWindow:o];
        [o close];
        expect([[l tabGroup] selectedWindow] == n && [n isVisible],
               "closing the selected last tab shows the one before it");
        [[l tabGroup] removeWindow:n];
        expect([[l tabGroup] selectedWindow] == l && [l isVisible] && [n isVisible] && [l tabbedWindows] == nil,
               "after removeWindow: of the selected tab the next is shown and the removed one stays shown");
        NSWindow *v = makeWindow(@"Leave");
        [l addTabbedWindow:v ordered:NSWindowAbove];
        [v orderOut:nil];
        expect([[l tabGroup] selectedWindow] == l && [l tabbedWindows] == nil, "an unselected tab just leaves");

        // guess: a selected tab released without being closed, and an observer that
        // moves a window as it is removed, were not measured.
        NSWindow *stays = makeWindow(@"Dropped");
        @autoreleasepool {
            NSWindow *dropped = makeWindow(@"Dropped");
            [dropped orderFront:nil];
            [dropped addTabbedWindow:stays ordered:NSWindowAbove];
            spin();
            [dropped release];
        }
        spin();
        expect([stays tabbedWindows] == nil && onScreen(stays), "guess: the tab left by a released window comes on screen");

        NSWindow *giver = makeWindow(@"Taken"), *taken = makeWindow(@"Taken"), *host = makeWindow(@"Host");
        [giver orderFront:nil];
        [giver addTabbedWindow:taken ordered:NSWindowAbove];
        [taken orderFront:nil];
        [giver orderFront:nil];
        [host orderFront:nil];
        NSWindowTabGroup *from = [giver tabGroup];
        Mover *mover = [[Mover alloc] init];
        mover->_moved = taken;
        mover->_target = [host tabGroup];
        [from addObserver:mover forKeyPath:@"windows" options:0 context:NULL];
        [from removeWindow:taken];
        [from removeObserver:mover forKeyPath:@"windows"];
        spin();
        expect([taken tabGroup] == [host tabGroup] && !onScreen(taken),
               "guess: a removed window that an observer makes an unselected tab elsewhere stays off screen");

        // Merging (macOS 15.8.3, T7).
        expect([NSWindow allowsAutomaticWindowTabbing], "guess: automatic window tabbing is allowed by default");
        NSWindow *r = makeWindow(@"Merge"), *s1 = makeWindow(@"Merge"), *hidden = makeWindow(@"Merge"),
                 *different = makeWindow(@"Different"), *refuses = makeWindow(@"Merge"), *s2 = makeWindow(@"Merge"),
                 *s3 = makeWindow(@"Merge");
        [refuses setTabbingMode:NSWindowTabbingModeDisallowed];
        [s2 addTabbedWindow:s3 ordered:NSWindowAbove];
        for (NSWindow *window in @[ r, different, refuses, s2, s1 ])
            [window orderFront:nil];
        spin();
        [NSWindow setAllowsAutomaticWindowTabbing:NO];
        [r mergeAllWindows:nil];
        expect([r tabbedWindows] == nil, "mergeAllWindows: does nothing when automatic tabbing is not allowed");
        [NSWindow setAllowsAutomaticWindowTabbing:YES];
        [r mergeAllWindows:nil];
        expect([[r tabbedWindows] isEqualToArray:(@[ s1, r, s2, s3 ])] && [[r tabGroup] selectedWindow] == s1,
               "guess: a lone receiver comes after the frontmost window, which is selected, and a never shown tab of a shown group joins");
        spin();
        expect(place(s1) < place(different), "guess: the merged group is where the frontmost window was");
        expect(![[r tabbedWindows] containsObject:hidden] && ![[r tabbedWindows] containsObject:different] &&
                   ![[r tabbedWindows] containsObject:refuses],
               "hidden windows, other identifiers and windows that disallow tabbing are left");
        NSWindow *first = makeWindow(@"Again"), *second = makeWindow(@"Again"), *third = makeWindow(@"Again");
        [first setTabbingMode:NSWindowTabbingModeDisallowed];
        [first addTabbedWindow:second ordered:NSWindowAbove];
        [first orderFront:nil];
        [third orderFront:nil];
        [first mergeAllWindows:nil];
        expect([[first tabbedWindows] isEqualToArray:(@[ first, second, third ])] && [[first tabGroup] selectedWindow] == first,
               "a receiver with tabs keeps them first and selected, even if it disallows tabbing");

        // Moving a tab to a window of its own (macOS 15.8.3, T6).
        NSWindow *w1 = makeWindow(@"Move"), *w2 = makeWindow(@"Move"), *w3 = makeWindow(@"Move");
        [w1 orderFront:nil];
        [w1 addTabbedWindow:w2 ordered:NSWindowAbove];
        [w1 addTabbedWindow:w3 ordered:NSWindowAbove];
        NSRect shared = [w1 frame];
        [w2 moveTabToNewWindow:nil];
        expect([w2 isVisible] && [w2 tabbedWindows] == nil && !NSEqualRects([w2 frame], shared) &&
                   [[w1 tabGroup] selectedWindow] == w1,
               "moveTabToNewWindow: shows the window elsewhere, in a group of its own");
        [w1 moveTabToNewWindow:nil];
        expect([[w3 tabGroup] selectedWindow] == w3 && [w3 isVisible] && [w1 isVisible] && [w3 tabbedWindows] == nil,
               "of the selected tab, the next one is shown");

        // guess: arranging the windows in front keeps each group's selected tab.
        // The command walks the Windows menu, which lists windows that have a title.
        NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@""], *windowsMenu = [[NSMenu alloc] initWithTitle:@"Window"];
        NSMenuItem *windowsItem = [mainMenu addItemWithTitle:@"Window" action:NULL keyEquivalent:@""];
        [windowsItem setSubmenu:windowsMenu];
        [NSApp setMainMenu:mainMenu];
        [NSApp setWindowsMenu:windowsMenu];
        NSWindow *f1 = makeWindow(@"Front"), *f2 = makeWindow(@"Front");
        [f1 setTitle:@"F1"];
        [f2 setTitle:@"F2"];
        [f1 orderFront:nil];
        [f1 addTabbedWindow:f2 ordered:NSWindowAbove];
        [f2 orderFront:nil];
        [f1 orderFront:nil];
        expect([windowsMenu indexOfItemWithTarget:f1 andAction:@selector(makeKeyAndOrderFront:)] >= 0 &&
                   [windowsMenu indexOfItemWithTarget:f2 andAction:@selector(makeKeyAndOrderFront:)] >
                       [windowsMenu indexOfItemWithTarget:f1 andAction:@selector(makeKeyAndOrderFront:)],
               "both tabs are in the Windows menu, the unselected one last");
        [NSApp arrangeInFront:nil];
        expect([[f1 tabGroup] selectedWindow] == f1, "guess: arrangeInFront: does not change the selected tab");

        // Tab objects (macOS 15.8.3, tabs-09). The toolTip following a custom title, the nil
        // resets and the autoresizing flag are from the public header NSWindowTab.h instead.
        NSWindow *named = makeWindow(@"Tab");
        [named setTitle:@"X"];
        NSWindowTab *tab = [named tab];
        expect([[tab title] isEqual:@"X"] && [[tab toolTip] isEqual:@"X"] && [tab attributedTitle] == nil && [tab accessoryView] == nil,
               "a lone window has a tab: its title as title and toolTip, no attributed title or accessory view");
        [named setTitle:@"X renamed"];
        expect([[tab title] isEqual:@"X renamed"], "the tab title follows the window's");
        [tab setTitle:@"Tab title set"];
        expect([[tab title] isEqual:@"Tab title set"] && [[named title] isEqual:@"X renamed"] && [[tab toolTip] isEqual:@"Tab title set"],
               "a title set on the tab is its own, and the toolTip follows it");
        [tab setTitle:nil];
        expect([[tab title] isEqual:@"X renamed"], "a nil tab title follows the window's again");
        [tab setToolTip:@"tip"];
        expect([[tab toolTip] isEqual:@"tip"] && [[tab title] isEqual:@"X renamed"], "the toolTip can be set");
        [tab setToolTip:nil];
        expect([[tab toolTip] isEqual:@"X renamed"], "a nil toolTip follows the tab title again");
        NSView *accessory = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 16, 16)] autorelease];
        [tab setAccessoryView:accessory];
        expect([tab accessoryView] == accessory && ![accessory translatesAutoresizingMaskIntoConstraints],
               "setting the accessory view turns its autoresizing mask translation off");
        // guess: not measured, only that a tab kept past its window can be read.
        NSWindowTab *orphan;
        @autoreleasepool {
            NSWindow *gone = makeWindow(@"Gone");
            orphan = [[gone tab] retain];
            [gone release];
        }
        spin();
        expect([orphan title] != nil && [orphan toolTip] != nil, "guess: a tab outliving its window can be read");
        [orphan release];

        // Occlusion changes of tabs (macOS 15.8.3, tabs-09), on windows nothing covers.
        NSWindow *oa = makeWindow(@"Occlusion"), *ob = makeWindow(@"Occlusion"), *oc = makeWindow(@"Occlusion");
        [oa setFrameOrigin:NSMakePoint(500, 400)];
        [oa orderFront:nil];
        [oa addTabbedWindow:ob ordered:NSWindowAbove];
        [oa addTabbedWindow:oc ordered:NSWindowAbove];
        spin();
        NSMutableArray *seen = [NSMutableArray array];
        for (NSNotificationName name in @[ NSWindowDidChangeOcclusionStateNotification, NSWindowWillCloseNotification ]) {
            [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                if ([@[ oa, ob, oc ] containsObject:[note object]])
                    [seen addObject:@[ [note name], [note object] ]];
            }];
        }
        NSString *occlusion = NSWindowDidChangeOcclusionStateNotification;
        [[oa tabGroup] setSelectedWindow:ob];
        spin();
        expect([seen isEqualToArray:(@[ @[ occlusion, oa ], @[ occlusion, ob ] ])], "selecting a tab reports the one leaving, then the one shown");
        [oc makeKeyAndOrderFront:nil];
        spin();
        [seen removeAllObjects];
        [oc close];
        spin();
        expect([seen isEqualToArray:(@[ @[ NSWindowWillCloseNotification, oc ], @[ occlusion, oc ], @[ occlusion, ob ] ])],
               "closing the selected tab: will close, its occlusion, then the next one's");
        // guess: removeWindow: of an unselected tab was not measured. oa was shown before.
        BOOL covered = !([oa occlusionState] & NSWindowOcclusionStateVisible);
        [seen removeAllObjects];
        [[ob tabGroup] removeWindow:oa];
        spin();
        expect(covered && [seen isEqualToArray:(@[ @[ occlusion, oa ] ])], "guess: a removed unselected tab reports visible again");

        // The overview has no UI, the flag flips (T8).
        expect(![group isOverviewVisible], "the tab overview starts hidden");
        [a toggleTabOverview:nil];
        expect([[a tabGroup] isOverviewVisible], "toggleTabOverview: shows the overview");
        [a toggleTabOverview:nil];
        expect(![[a tabGroup] isOverviewVisible], "toggleTabOverview: hides it again");

        // guess (not measured): the application stays visible as a selected tab closes.
        // Last, as it orders every window out; a tab shown in turn needs another pass.
        for (int pass = 0; pass < 10 && ([NSApp occlusionState] & NSApplicationOcclusionStateVisible); pass++) {
            for (NSWindow *window in [[[NSApp windows] copy] autorelease])
                [window orderOut:nil];
            spin();
        }
        BOOL wasHidden = !([NSApp occlusionState] & NSApplicationOcclusionStateVisible);
        NSWindow *only = makeWindow(@"Only"), *next = makeWindow(@"Only");
        [only orderFront:nil];
        [only addTabbedWindow:next ordered:NSWindowAbove];
        spin();
        BOOL wasVisible = ([NSApp occlusionState] & NSApplicationOcclusionStateVisible) != 0;
        __block int appChanges = 0;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidChangeOcclusionStateNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *note) {
            appChanges++;
        }];
        [only close];
        spin();
        expect(wasHidden && wasVisible && [next isVisible] && appChanges == 0, "guess: closing the only shown tab posts no application occlusion change");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
