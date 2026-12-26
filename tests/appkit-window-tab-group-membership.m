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

// Gives the window to another group as soon as the observed one changes.
@interface Thief : NSObject {
@public
    NSWindow *_window; // not retained
    NSWindowTabGroup *_target;
}
@end

@implementation Thief
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    NSWindow *window = _window;
    _window = nil;
    if (window != nil)
        [_target addWindow:window];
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

// YES when the block raises nothing.
static BOOL calm(void (^block)(void))
{
    @try {
        block();
    } @catch (NSException *exception) {
        return NO;
    }
    return YES;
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
        // Nothing retains a group once its last window leaves it (macOS released it: reading
        // it then crashed on 26.1, T23). Hold it so the empty group below can be read.
        CFRetain((__bridge CFTypeRef)g);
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
               "the added window reports the group (T4:8, T2:4-5)");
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
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"windows post" ])],
               "a move that changes the selection notifies windows once and selectedWindow not at all (T4:24-27)");
        [g insertWindow:a atIndex:0];
        expect(state(g, @"ACBD", a), "insertWindow: of a member to 0 moves it; the position kept selects it (T4:34)");
        [g insertWindow:c atIndex:3];
        expect(state(g, @"ABDC", a), "a member's index is the position it ends at (T4:40)");
        expect(calm(^{ [g insertWindow:c atIndex:4]; }) && state(g, @"ABDC", a),
               "an index equal to the count keeps a last member last, without raising (T4:342-347)");
        [log take];

        // Own-group adds and moves of an unselected window (T3).
        NSWindow *p = makeWindow(@"P"), *q = makeWindow(@"Q");
        NSWindowTabGroup *pq = [p tabGroup];
        [pq addWindow:q];
        [pq addWindow:q];
        expect(state(pq, @"PQ", p), "adding the last member again changes nothing (T3:35-41)");
        [pq insertWindow:q atIndex:0];
        expect(state(pq, @"QP", q), "moving an unselected member to 0 selects the window now at the selected position (T3:44-47)");
        [pq addWindow:q];
        expect(state(pq, @"PQ", p), "moving it back selects P again (the same position rule; not probed on its own, T3:44-47 and :62-65)");
        [pq addWindow:p];
        expect(state(pq, @"QP", q), "the selected first member moved to the end selects the new first (T3:62-65)");

        // Adding a new window before the selected one keeps the selection on its window (T2:7-10).
        NSWindow *x = makeWindow(@"X"), *y = makeWindow(@"Y"), *z = makeWindow(@"Z");
        NSWindowTabGroup *xg = [x tabGroup];
        [xg addWindow:y];
        [xg insertWindow:z atIndex:0];
        expect(state(xg, @"ZXY", x), "a window inserted before the selected one does not change the selection (T2:8)");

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

        // Removing (T4:60-103). The group is [A,B,D,C,E] with B selected.
        [g addWindow:e];
        expect(state(g, @"ABDCE", b), "setup: five windows");
        [d addObserver:log forKeyPath:@"tabGroup" options:prior context:NULL];
        [g setSelectedWindow:d];
        [log take];
        [g removeWindow:d];
        expect(state(g, @"ABCE", c), "removing the selected middle window selects the one that takes its place (T4:65-75)");
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"selectedWindow prior", @"selectedWindow post", @"tabGroup prior",
                                              @"tabGroup post", @"windows post" ])],
               "the notifications nest: windows, selectedWindow, the window's tabGroup (T4:69-74)");
        [d removeObserver:log forKeyPath:@"tabGroup"];
        expect([d tabbedWindows] == nil && [d tabGroup] != g && state([d tabGroup], @"D", d),
               "a removed window has a group of one, selected (T4:106, :113)");
        [g setSelectedWindow:e];
        [log take];
        [g removeWindow:e];
        expect(state(g, @"ABC", c), "removing the selected last window selects the one before it (T4:76-85)");
        [g setSelectedWindow:a];
        [g removeWindow:a];
        expect(state(g, @"BC", b), "removing the selected first window selects the next (T4:86-97)");
        [log take];
        [g removeWindow:c];
        expect(state(g, @"B", b), "removing an unselected window keeps the selection (T4:98-103)");
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"windows post" ])],
               "and sends no selectedWindow notification (T4:99-102)");
        expect(raises(NSInternalInconsistencyException, ^{ [g removeWindow:a]; }),
               "removing a window that is not in the group raises NSInternalInconsistencyException (T4:62)");
        expect(state(g, @"B", b) && [[log take] count] == 0, "and changes nothing (T4:63)");
        expect(calm(^{ [g removeWindow:nil]; }) && state(g, @"B", b) && [[log take] count] == 0,
               "removeWindow:nil is ignored (T4:324-327)");
        [g removeWindow:b];
        expect(state(g, @"", nil), "removing the last window leaves an empty group with no selection (T4:116-121)");
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"tabGroup prior", @"tabGroup post", @"windows post" ])],
               "and sends no selectedWindow notification (T4:117-120)");
        [g addWindow:f];
        expect(state(g, @"F", f), "the first window added to an empty group is selected (T4:122-125)");
        expect([[log take] isEqualToArray:(@[ @"windows prior", @"windows post" ])],
               "and sends no selectedWindow notification (T4:123-124)");

        // Taking a window out of another group (T4:126-135).
        NSWindow *h = makeWindow(@"H"), *i = makeWindow(@"I"), *j = makeWindow(@"J");
        NSWindowTabGroup *hg = [h tabGroup];
        [hg addWindow:i];
        [hg addWindow:j];
        [g addWindow:i];
        expect(state(g, @"FI", f) && state(hg, @"HJ", h) && [i tabGroup] == g,
               "adding a window of another group takes it out of that group (T4:129-130)");
        [g addWindow:h];
        expect(state(g, @"FIH", f) && state(hg, @"J", j),
               "taking the selected window selects the other in its old group (T4:134-135)");
        // guess: an observer of the old group that moves the window elsewhere wins.
        NSWindow *k = makeWindow(@"K"), *l = makeWindow(@"L"), *m = makeWindow(@"M"), *n = makeWindow(@"N");
        NSWindowTabGroup *kg = [k tabGroup], *mg = [m tabGroup], *ng = [n tabGroup];
        [kg addWindow:l];
        Thief *thief = [[Thief alloc] init];
        thief->_window = l;
        thief->_target = ng;
        [kg addObserver:thief forKeyPath:@"windows" options:0 context:NULL];
        [mg addWindow:l];
        [kg removeObserver:thief forKeyPath:@"windows"];
        expect(state(kg, @"K", k) && state(ng, @"NL", n) && state(mg, @"M", m) && [l tabGroup] == ng,
               "guess: a window an observer moves during an add ends in one group only");
        CFRelease((__bridge CFTypeRef)g);
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
