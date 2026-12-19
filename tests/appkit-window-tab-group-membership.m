/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSWindowTabGroup (macOS 10.13): the ordered list of windows, the selected
 * window and their key-value observing notifications. Evidence: black-box
 * observation on macOS 26.1 (tier 2). Each case names the probe output line it
 * pins: T4 = tabs-04-group-api-out.txt, T3 = tabs-03-twice-out.txt, T2 =
 * tabs-02-add-out.txt. Windows are never shown. Not called, because macOS
 * leaves the group broken and then aborts (T4 modes 4 and 5, T2): addWindow:nil
 * and insertWindow:nil. Uses only the public API, so the program builds and
 * runs on macOS too.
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

static NSWindow *makeWindow(NSString *title)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTitle:title];
    [window setTabbingIdentifier:@"Docs"];
    return window;
}

// Records "key prior" and "key post" for every notification, in order.
@interface Log : NSObject {
    NSMutableArray *_events;
}
@end

@implementation Log
- (instancetype)init
{
    if ((self = [super init]))
        _events = [[NSMutableArray alloc] init];
    return self;
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    BOOL prior = [[change objectForKey:NSKeyValueChangeNotificationIsPriorKey] boolValue];
    [_events addObject:[NSString stringWithFormat:@"%@ %@", keyPath, prior ? @"prior" : @"post"]];
}
- (NSArray *)take
{
    NSArray *events = [NSArray arrayWithArray:_events];
    [_events removeAllObjects];
    return events;
}
@end

static NSString *names(NSArray *windows)
{
    NSMutableArray *titles = [NSMutableArray array];
    for (NSWindow *window in windows)
        [titles addObject:[window title]];
    return [titles componentsJoinedByString:@""];
}

static BOOL state(NSWindowTabGroup *group, NSString *order, NSWindow *selected)
{
    return [names([group windows]) isEqualToString:order] && [group selectedWindow] == selected;
}

static BOOL raises(NSString *name, void (^block)(void))
{
    @try {
        block();
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString:name];
    }
    return NO;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSOperatingSystemVersion os = [[NSProcessInfo processInfo] operatingSystemVersion];
        printf("macOS %ld.%ld\n", (long)os.majorVersion, (long)os.minorVersion);

        NSWindow *a = makeWindow(@"A"), *b = makeWindow(@"B"), *c = makeWindow(@"C"), *d = makeWindow(@"D"),
                 *e = makeWindow(@"E");
        NSWindowTabGroup *g = [a tabGroup];
        Log *log = [[Log alloc] init];
        NSKeyValueObservingOptions prior = NSKeyValueObservingOptionPrior;
        [g addObserver:log forKeyPath:@"windows" options:prior context:NULL];
        [g addObserver:log forKeyPath:@"selectedWindow" options:prior context:NULL];
        [b addObserver:log forKeyPath:@"tabGroup" options:prior context:NULL];
        expect(state(g, @"A", a), "a lone window's group holds it, selected (T4:4)");

        // Adding and inserting (T4:5-22).
        [g addWindow:b];
        expect(state(g, @"AB", a), "addWindow: appends and keeps the selection (T4:10)");
        expect([[b tabGroup] isEqual:g] && [[b tabbedWindows] isEqualToArray:(@[ a, b ])],
               "the added window reports the group (T4:8, T2:30-31)");
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"tabGroup prior", @"tabGroup post", @"windows post" ])],
               "an add notifies windows around the window's tabGroup (T4:6-9)");
        [g insertWindow:c atIndex:1];
        expect(state(g, @"ACB", a), "insertWindow:atIndex: inserts at the index (T4:16)");
        [g insertWindow:d atIndex:3];
        expect(state(g, @"ACBD", a), "an index equal to the count appends (T4:22)");
        [log take];

        // A member moves (T4:23-40). The selection stays at its position.
        [g addWindow:a];
        expect(state(g, @"CBDA", c), "addWindow: of the selected member moves it to the end; its old position selects C (T4:28)");
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"selectedWindow prior", @"selectedWindow post", @"windows post" ])],
               "a move notifies windows once, with the selection change inside");
        [g insertWindow:a atIndex:0];
        expect(state(g, @"ACBD", a), "insertWindow: of a member to 0 moves it; the position kept selects it (T4:34)");
        [g insertWindow:c atIndex:3];
        expect(state(g, @"ABDC", a), "a member's index is the position it ends at (T4:40)");
        [g insertWindow:c atIndex:4];
        expect(state(g, @"ABDC", a), "an index equal to the count keeps a last member last (T4:347)");
        [log take];

        // Own-group adds and moves of an unselected window (T3).
        NSWindow *p = makeWindow(@"P"), *q = makeWindow(@"Q");
        NSWindowTabGroup *pq = [p tabGroup];
        [pq addWindow:q];
        [pq addWindow:q];
        expect(state(pq, @"PQ", p), "adding the last member again changes nothing (T3:112-116)");
        [pq insertWindow:q atIndex:0];
        expect(state(pq, @"QP", q), "moving an unselected member to 0 selects the window now at the selected position (T3:122-123)");
        [pq addWindow:q];
        expect(state(pq, @"PQ", p), "moving it back selects P again");
        [pq addWindow:p];
        expect(state(pq, @"QP", q), "the selected first member moved to the end selects the new first (T3:140-141)");

        // Adding a new window before the selected one keeps the selection on its window (T2:32-35).
        NSWindow *x = makeWindow(@"X"), *y = makeWindow(@"Y"), *z = makeWindow(@"Z");
        NSWindowTabGroup *xg = [x tabGroup];
        [xg addWindow:y];
        [xg insertWindow:z atIndex:0];
        expect(state(xg, @"ZXY", x), "a window inserted before the selected one does not change the selection (T2:35)");

        // Selecting (T4:44-59, :284-289, :304-307).
        [g setSelectedWindow:b];
        expect(state(g, @"ABDC", b), "setSelectedWindow: selects a member (T4:49)");
        expect([[log take] isEqualToArray:(@[ @"selectedWindow prior", @"selectedWindow prior", @"selectedWindow post",
                                              @"selectedWindow post" ])],
               "a change of selection notifies twice (T4:45-48)");
        [g setSelectedWindow:b];
        expect([[log take] isEqualToArray:(@[ @"selectedWindow prior", @"selectedWindow post" ])],
               "selecting the selected window notifies once (T4:51-52)");
        [g setSelectedWindow:nil];
        expect(state(g, @"ABDC", b), "setSelectedWindow:nil changes nothing (T4:307)");
        expect([[log take] isEqualToArray:(@[ @"selectedWindow prior", @"selectedWindow post" ])],
               "and notifies once (T4:305-306)");
        NSWindow *outsider = makeWindow(@"O");
        expect(raises(NSInternalInconsistencyException, ^{ [g setSelectedWindow:outsider]; }),
               "selecting a window outside the group raises NSInternalInconsistencyException (T4:286)");
        expect(state(g, @"ABDC", b), "and changes nothing (T4:287)");
        [log take];

        // Range errors change nothing (T4:151, :170, :189, :266).
        NSWindow *f = makeWindow(@"F");
        expect(raises(NSInternalInconsistencyException, ^{ [g insertWindow:f atIndex:5]; }),
               "an index past the count raises NSInternalInconsistencyException (T4:170)");
        expect(raises(NSInternalInconsistencyException, ^{ [g insertWindow:f atIndex:-1]; }),
               "a negative index raises (T4:189)");
        expect(raises(NSInternalInconsistencyException, ^{ [g insertWindow:a atIndex:5]; }),
               "a member's index past the count raises (T4:266)");
        expect(state(g, @"ABDC", b) && [[log take] count] == 0, "a rejected insert changes and notifies nothing (T4:171)");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
