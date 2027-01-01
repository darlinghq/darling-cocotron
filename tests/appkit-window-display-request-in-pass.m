// Copyright (C) 2026 Lubos Dolezel
// A display request that a view's -drawRect: makes on ANOTHER view during the window's display pass is served in the
// same pass (macOS 26.1, owner's Mac, probe P58): N sibling views where view i's drawRect: calls setNeedsDisplay:YES on one
// neighbour once, all draw exactly once, in the same pass; a view that dirties only itself draws once; two views that dirty
// each other keep redrawing and AppKit never breaks the loop (no rate is asserted here, and the test bounds the loop itself).
// Checks that detect the bug (fail on master, by reasoning from the code, not yet run there): (a2), (a4), (a5), because the
// dirtied view lies earlier in the subview walk, which a window pass has already left, and (c), where master draws only
// 2 views in the first pass. (a1), (a3), (b) guard the forward order and the self request and are expected to pass on master.
// (a5) uses opaque views, so a request does not also dirty the window's background view: only the descendant flag of the
// ancestors tells the pass that something is left. (c2) checks the bound on the settling loop: visible windows are
// unobserved on macOS (P59), so a pass must return; the bound constant is not asserted, only a generous limit.
// Public API only, no private API. Run with a window on screen.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(name, cond) do { if (cond) printf("PASS %s\n", name); else { printf("FAIL %s\n", name); ++failures; } fflush(stdout); } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// kind 0: dirties `target` once, on its first armed draw. kind 1: dirties itself in every armed draw. kind 2: dirties
// `target` in every armed draw until `*budget` runs out (the test's own bound for the mutual loop).
@interface Probe : NSView {
    int _draws, _kind;
    BOOL _armed;
    __unsafe_unretained NSView *_target;
    int *_budget;
}
@property int draws, kind;
@property BOOL armed;
@property (assign) NSView *target;
@property (assign) int *budget;
@end
@implementation Probe
@synthesize draws = _draws, kind = _kind, armed = _armed, target = _target, budget = _budget;
- (void)drawRect:(NSRect)rect {
    self.draws++;
    if (!self.armed) return;
    if (self.kind == 0) { self.armed = NO; [self.target setNeedsDisplay:YES]; }
    else if (self.kind == 1) { if (self.draws < 50) [self setNeedsDisplay:YES]; }   // 50: only a stop for a failing run
    else if (self.budget && (*self.budget)-- > 0) [self.target setNeedsDisplay:YES];
}
@end

@interface OpaqueProbe : Probe @end
@implementation OpaqueProbe
- (BOOL)isOpaque { return YES; }
@end

static NSWindow *windowWithProbes(NSMutableArray *probes, int n, Class cls) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 20 * n + 20) styleMask:NSWindowStyleMaskTitled
                                                 backing:NSBackingStoreBuffered defer:NO];
    NSView *c = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 20 * n + 20)];
    [w setContentView:c];
    for (int i = 0; i < n; ++i) {
        Probe *p = [[cls alloc] initWithFrame:NSMakeRect(0, 20 * i, 300, 20)];
        [probes addObject:p];
        [c addSubview:p];
    }
    [w orderFront:nil];
    spin(0.5);   // the first display, not counted
    return w;
}

// A chain of n views, one request each. forward: view i dirties view i+1 (later in the subview walk, trigger view 0);
// otherwise view i dirties view i-1 (earlier in the walk, trigger view n-1). Returns how many views drew exactly once
// within ONE -displayIfNeeded, and the total number of draws through `total`.
static int chainDrawsInOnePass(int n, BOOL forward, Class cls, int *total) {
    NSMutableArray *probes = [NSMutableArray array];
    NSWindow *w = windowWithProbes(probes, n, cls);
    for (int i = 0; i < n; ++i) {
        Probe *p = probes[i];
        p.draws = 0; p.kind = 0; p.armed = YES;
        int next = forward ? i + 1 : i - 1;
        p.target = (next >= 0 && next < n) ? probes[next] : nil;
        if (!p.target) p.armed = NO;
    }
    [probes[forward ? 0 : n - 1] setNeedsDisplay:YES];
    [w displayIfNeeded];
    int once = 0, sum = 0;
    for (Probe *p in probes) { sum += p.draws; if (p.draws == 1) ++once; }
    *total = sum;
    [w orderOut:nil];
    return once;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        int total;

        // (a) a chain of siblings draws every view exactly once in one pass, N=6 and N=12 (P58 case 1)
        CHECK("(a1) N=6 chain in walk order: all draw once in one displayIfNeeded", chainDrawsInOnePass(6, YES, [Probe class], &total) == 6 && total == 6);
        CHECK("(a2) N=6 chain against the walk order: all draw once in one displayIfNeeded", chainDrawsInOnePass(6, NO, [Probe class], &total) == 6 && total == 6);
        CHECK("(a3) N=12 chain in walk order: all draw once in one displayIfNeeded", chainDrawsInOnePass(12, YES, [Probe class], &total) == 12 && total == 12);
        CHECK("(a4) N=12 chain against the walk order: all draw once in one displayIfNeeded", chainDrawsInOnePass(12, NO, [Probe class], &total) == 12 && total == 12);

        CHECK("(a5) N=6 opaque chain against the walk order: all draw once in one displayIfNeeded", chainDrawsInOnePass(6, NO, [OpaqueProbe class], &total) == 6 && total == 6);

        // (b) a view that dirties only itself draws once (P58 case 3, X37), in the pass and after the run loop has run
        NSMutableArray *probes = [NSMutableArray array];
        NSWindow *w = windowWithProbes(probes, 1, [Probe class]);
        Probe *self1 = probes[0];
        self1.draws = 0; self1.kind = 1; self1.armed = YES;
        [self1 setNeedsDisplay:YES];
        [w displayIfNeeded];
        CHECK("(b1) self-dirtying view draws once in the pass", self1.draws == 1);
        spin(0.5);
        CHECK("(b2) and not again afterwards", self1.draws == 1);
        [w orderOut:nil];

        // (c) two views that dirty each other keep drawing after the first pass; the budget stops it so that the test ends
        probes = [NSMutableArray array];
        w = windowWithProbes(probes, 2, [Probe class]);
        Probe *a = probes[0], *b = probes[1];
        int budget = 1000;
        a.target = b; b.target = a; a.budget = &budget; b.budget = &budget;
        a.draws = b.draws = 0; a.kind = b.kind = 2; a.armed = b.armed = YES;
        [a setNeedsDisplay:YES];
        [w displayIfNeeded];
        CHECK("(c) mutually dirtying views are still drawing after one pass", a.draws + b.draws > 2);
        a.armed = b.armed = NO;
        [w orderOut:nil];

        // (c2) with a budget that would run for a long time, one pass still returns, with a finite number of draws, and a later
        // pass draws again (what is left dirty is kept for it)
        probes = [NSMutableArray array];
        w = windowWithProbes(probes, 2, [Probe class]);
        a = probes[0]; b = probes[1];
        budget = 1000000;
        a.target = b; b.target = a; a.budget = &budget; b.budget = &budget;
        a.draws = b.draws = 0; a.kind = b.kind = 2; a.armed = b.armed = YES;
        [a setNeedsDisplay:YES];
        [w displayIfNeeded];
        int firstPass = a.draws + b.draws;
        CHECK("(c2) one pass of mutual dirtying returns with a bounded number of draws", firstPass > 2 && firstPass <= 64 * 2 + 20);
        [w displayIfNeeded];
        CHECK("(c2) a later pass draws again", a.draws + b.draws > firstPass);
        a.armed = b.armed = NO;
        [w orderOut:nil];
    }
    printf(failures ? "FAILED\n" : "ALL-PASS\n");
    return failures ? 1 : 0;
}
