/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSWindowTabGroup (macOS 10.13): an ordered list of windows and a selected
 * window, both key-value observing compliant. Uses only the public API, so the
 * program builds and runs on macOS too. Cases marked "guess" pin choices the
 * documentation does not settle.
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

static NSWindow *makeWindow(void)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTabbingIdentifier:@"Documents"];
    return window;
}

// Counts the change notifications a group sends for its two observed keys.
@interface GroupObserver : NSObject
@property NSUInteger windowsChanges;
@property NSUInteger selectedChanges;
@property(copy) NSArray *windowsAtLastChange;
@end

@implementation GroupObserver
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    if ([keyPath isEqualToString:@"windows"]) {
        self.windowsChanges++;
        self.windowsAtLastChange = [object windows];
    } else if ([keyPath isEqualToString:@"selectedWindow"]) {
        self.selectedChanges++;
    }
}
@end

// Counts the notifications of one key.
@interface CountObserver : NSObject
@property NSUInteger changes;
@end

@implementation CountObserver
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    self.changes++;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *a = makeWindow(), *b = makeWindow(), *c = makeWindow();
        NSWindowTabGroup *group = [a tabGroup];
        GroupObserver *observer = [[GroupObserver alloc] init];
        [group addObserver:observer forKeyPath:@"windows" options:NSKeyValueObservingOptionNew context:NULL];
        [group addObserver:observer forKeyPath:@"selectedWindow" options:NSKeyValueObservingOptionNew context:NULL];

        [group addWindow:b];
        expect([[group windows] isEqualToArray:(@[ a, b ])], "addWindow: appends");
        expect([observer windowsChanges] == 1, "addWindow: sends one windows notification");
        expect([[observer windowsAtLastChange] isEqualToArray:(@[ a, b ])],
               "the windows notification arrives with the new list in place");
        expect([b tabGroup] == group, "a window added to a group reports that group");
        expect([group selectedWindow] == a, "guess: adding a window does not change the selection");
        expect([observer selectedChanges] == 0, "no selectedWindow notification when the selection stays");

        [group insertWindow:c atIndex:1];
        expect([[group windows] isEqualToArray:(@[ a, c, b ])], "insertWindow:atIndex: inserts at the index");
        expect([observer windowsChanges] == 2, "insertWindow:atIndex: sends one windows notification");

        [group addWindow:a];
        expect([[group windows] isEqualToArray:(@[ c, b, a ])], "guess: adding a window already in the group moves it to the end");
        expect([observer windowsChanges] == 3, "a move is one windows notification");
        [group insertWindow:a atIndex:0];
        expect([[group windows] isEqualToArray:(@[ a, c, b ])], "guess: inserting a member moves it, index counted without it");

        NSArray *snapshot = [group windows];
        [group addWindow:makeWindow()];
        expect([snapshot count] == 3, "-windows returns a copy that later changes do not touch");
        [group removeWindow:[[group windows] lastObject]];

        [group setSelectedWindow:b];
        expect([group selectedWindow] == b, "setSelectedWindow: selects a window of the group");
        expect([observer selectedChanges] == 1, "setSelectedWindow: sends one selectedWindow notification");
        [group setSelectedWindow:b];
        expect([observer selectedChanges] == 1, "selecting the selected window again sends nothing");
        NSWindow *outsider = makeWindow();
        [group setSelectedWindow:outsider];
        expect([group selectedWindow] == b && [observer selectedChanges] == 1,
               "setSelectedWindow: ignores a window that is not in the group");

        NSUInteger windowsBefore = [observer windowsChanges];
        [group removeWindow:c];
        expect([[group windows] isEqualToArray:(@[ a, b ])], "removeWindow: removes the window");
        expect([observer windowsChanges] == windowsBefore + 1, "removeWindow: sends one windows notification");
        expect([c tabGroup] != group && [[[c tabGroup] windows] isEqualToArray:@[ c ]],
               "a removed window goes back to a group of its own");
        expect([[c tabGroup] selectedWindow] == c, "the window is the selected one of its own group");
        expect([group selectedWindow] == b && [observer selectedChanges] == 1,
               "removing an unselected window keeps the selection and sends no selectedWindow notification");

        [group removeWindow:outsider];
        expect([observer windowsChanges] == windowsBefore + 1, "removeWindow: of a window not in the group does nothing");

        [group removeWindow:b];
        expect([group selectedWindow] == a, "removing the selected window selects the neighbour");
        expect([observer selectedChanges] == 2, "that is one selectedWindow notification");
        [group removeObserver:observer forKeyPath:@"windows"];
        [group removeObserver:observer forKeyPath:@"selectedWindow"];

        // A window belongs to exactly one group.
        NSWindow *d = makeWindow(), *e = makeWindow();
        NSWindowTabGroup *other = [d tabGroup];
        [other addWindow:e];
        [group addWindow:e];
        expect([[group windows] containsObject:e] && ![[other windows] containsObject:e],
               "adding a window to a group takes it out of its old group");
        expect([e tabGroup] == group, "the window reports the new group");
        expect([[other windows] isEqualToArray:@[ d ]] && [other selectedWindow] == d,
               "the old group is left with its other window selected");

        // A group with no window left takes the first one added as its selection.
        NSWindow *lone = makeWindow(), *late = makeWindow();
        NSWindowTabGroup *emptied = [lone tabGroup];
        [emptied removeWindow:lone];
        expect([[emptied windows] count] == 0 && [emptied selectedWindow] == nil, "removing the only window empties the group");
        [emptied addWindow:late];
        expect([emptied selectedWindow] == late, "the first window added to an empty group is selected");

        BOOL raised = NO;
        @try {
            [emptied insertWindow:makeWindow() atIndex:5];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqualToString:NSRangeException];
        }
        expect(raised, "guess: insertWindow:atIndex: raises NSRangeException for an index past the end");

        // Of a group whose windows are shown, only the selected one stays shown.
        NSWindow *shown = makeWindow(), *hidden = makeWindow();
        NSWindowTabGroup *visibleGroup = [shown tabGroup];
        [shown orderFront:nil];
        [visibleGroup addWindow:hidden];
        expect([hidden isVisible] == NO, "a tab added to a group with a shown window is not shown");
        [visibleGroup setSelectedWindow:hidden];
        expect(![shown isVisible] && [hidden isVisible], "selecting a tab shows it and hides the others");
        [shown orderOut:nil];
        [hidden orderOut:nil];

        // Ordering a tab in selects it.
        NSWindow *front = makeWindow(), *back = makeWindow();
        NSWindowTabGroup *orderGroup = [front tabGroup];
        [orderGroup addWindow:back];
        [front orderFront:nil];
        [back makeKeyAndOrderFront:nil];
        expect([orderGroup selectedWindow] == back, "ordering a tab front makes it the selected tab");
        expect(![front isVisible] && [back isVisible], "and the tab that was shown is hidden");
        [back orderOut:nil];

        NSWindow *x = makeWindow(), *y = makeWindow();
        [[x tabGroup] addWindow:y];
        [y orderBack:nil];
        expect([[x tabGroup] selectedWindow] == x, "ordering a tab back does not select it");
        [y orderOut:nil];

        // Closing a tab takes it out of its group and shows the neighbour.
        NSWindow *closing = makeWindow(), *neighbour = makeWindow();
        NSWindowTabGroup *closeGroup = [closing tabGroup];
        [closeGroup addWindow:neighbour];
        [closing orderFront:nil];
        [closing close];
        expect([[closeGroup windows] isEqualToArray:@[ neighbour ]], "closing a tab removes it from its group");
        expect([closeGroup selectedWindow] == neighbour && [neighbour isVisible], "and the neighbour is selected and shown");
        expect([closing tabbedWindows] == nil, "the closed window is on its own");
        [neighbour orderOut:nil];

        // guess: a tab that leaves a shown group through addWindow: also leaves the remaining tab shown.
        NSWindow *stay = makeWindow(), *leave = makeWindow(), *target = makeWindow();
        NSWindowTabGroup *leaveGroup = [stay tabGroup];
        [leaveGroup addWindow:leave];
        [leave orderFront:nil];
        [[target tabGroup] addWindow:leave];
        expect([leaveGroup selectedWindow] == stay && [stay isVisible], "guess: the tab left in a shown group is shown when another leaves it");
        [stay orderOut:nil];
        [leave orderOut:nil];

        // A group that was not shown shows nothing when it loses a tab.
        NSWindow *quiet = makeWindow(), *quietOther = makeWindow();
        [[quiet tabGroup] addWindow:quietOther];
        [quiet close];
        expect(![quietOther isVisible], "a hidden group shows nothing when it loses a tab");

        // A window announces that its tab group changed.
        NSWindow *watched = makeWindow(), *host = makeWindow();
        CountObserver *tabGroupObserver = [[CountObserver alloc] init];
        [watched addObserver:tabGroupObserver forKeyPath:@"tabGroup" options:0 context:NULL];
        [[host tabGroup] addWindow:watched];
        expect([tabGroupObserver changes] == 1, "a window sends one tabGroup notification when it joins another group");
        [watched removeObserver:tabGroupObserver forKeyPath:@"tabGroup"];

        // Making the group on first use is no change; asking for the old value must not recurse.
        NSWindow *fresh = makeWindow();
        CountObserver *freshObserver = [[CountObserver alloc] init];
        [fresh addObserver:freshObserver forKeyPath:@"tabGroup" options:NSKeyValueObservingOptionOld context:NULL];
        expect([fresh tabGroup] != nil && [freshObserver changes] == 0, "the first -tabGroup of a window sends no notification");
        [fresh removeObserver:freshObserver forKeyPath:@"tabGroup"];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
