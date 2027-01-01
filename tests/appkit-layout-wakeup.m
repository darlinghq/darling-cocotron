// Copyright (C) 2026 Lubos Dolezel
// A layout requested while a layout/display cycle runs must get a cycle of its own, without an event. The window's
// wakeup is only queued on the NO to YES change of viewsNeedDisplay; a request made during the cycle used to find the flag
// already YES and the end of the cycle then cleared it, and an exception in the cycle left it YES for good. The flag is now
// cleared before the cycle, so requests queue the next one. A view that asks for a layout in every -layout would then
// cost a cycle per run-loop turn; the cycles in a row are capped at one chained cycle per outside request, as on macOS 26.1 (Mac probe X37).
// macOS gives 1 draw for setNeedsDisplay: on itself inside drawRect:; ours gives 1 as well, pinned in
// tests/appkit-window-display-request-in-pass.m (not asserted here). Checks that detect the bug (fail on master): (a1), (a2), (b), (d), (e2), (h). Checks that pass on master and only guard
// the cap: (c), (f), (g), and (e1) (setNeedsUpdateConstraints: from a pass; it passes on master). (j) fails on master too. (i): its first check (displayIfNeeded lays out) fails on master, whose displayIfNeeded never laid out; "not lost afterwards" passes there. (b2) guards the !completed recovery; (k) guards the post-layout visibility check before draw.
// Not run on macOS: (b) drives the private -_displayAllWindowsIfNeeded, which may not exist there (the "threw" check would
// then pass on an unrecognized selector). The checks state what Darling must do, not a verified macOS observation.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSApplication (Test)
- (void)_displayAllWindowsIfNeeded;
@end

static int failures;
#define CHECK(name, cond) do { if (cond) printf("PASS %s\n", name); else { printf("FAIL %s\n", name); ++failures; } fflush(stdout); } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

@interface Counting : NSView {
    int _layoutCalls, _updateCalls, _drawCalls;
}
@property int layoutCalls, updateCalls, drawCalls;
@end
@implementation Counting
@synthesize layoutCalls = _layoutCalls, updateCalls = _updateCalls, drawCalls = _drawCalls;
- (void)layout { self.layoutCalls++; [super layout]; }
- (void)updateConstraints { self.updateCalls++; [super updateConstraints]; }
- (void)drawRect:(NSRect)rect { self.drawCalls++; }
@end

// Makes one kind of request on `target` from inside the pass, once: from -layout (a view laid out after the target).
@interface Requester : NSView {
    Counting *_target;
    int _kind;
}
@property (assign) Counting *target;
@property int kind;   // 1 updateConstraints (from -layout), 3 display (from drawRect:)
@end
@implementation Requester
@synthesize target = _target, kind = _kind;
- (void)layout {
    [super layout];
    if (self.kind == 1) { self.kind = 0; [self.target setNeedsUpdateConstraints:YES]; }
}
- (void)drawRect:(NSRect)rect {
    if (self.kind == 3) { self.kind = 0; [self.target setNeedsDisplay:YES]; }
}
@end

// Asks a layout of `target` from its drawRect:, once.
@interface Drawer : NSView {
    NSView *_target;
    BOOL _armed;
}
@property (assign) NSView *target;
@property BOOL armed;
@end
@implementation Drawer
@synthesize target = _target, armed = _armed;
- (void)drawRect:(NSRect)rect {
    if (self.armed) { self.armed = NO; [self.target setNeedsLayout:YES]; }
}
@end

// Asks a layout of `target` (laid out earlier in the same pass) from its -layout, once; or throws once.
@interface Sibling : NSView {
    NSView *_target;
    BOOL _armed, _throwOnce, _throwAlways;
}
@property (assign) NSView *target;
@property BOOL armed, throwOnce, throwAlways;
@end
@implementation Sibling
@synthesize target = _target, armed = _armed, throwOnce = _throwOnce, throwAlways = _throwAlways;
- (void)layout {
    [super layout];
    if (self.throwAlways) [self setNeedsLayout:YES];   // in-cycle, so the next cycle is a chained one
    if (self.throwAlways) @throw [NSException exceptionWithName:@"LayoutTest" reason:@"always" userInfo:nil];
    if (self.throwOnce) { self.throwOnce = NO; @throw [NSException exceptionWithName:@"LayoutTest" reason:@"once" userInfo:nil]; }
    if (self.armed) { self.armed = NO; [self.target setNeedsLayout:YES]; }
}
@end

// Asks a layout of itself in every -layout.
@interface Forever : NSView {
    int _layoutCalls;
    BOOL _stop;
}
@property int layoutCalls;
@property BOOL stop;
@end
@implementation Forever
@synthesize layoutCalls = _layoutCalls, stop = _stop;
- (void)layout { self.layoutCalls++; [super layout]; if (!self.stop) [self setNeedsLayout:YES]; }
@end

// Orders its window out from -layout once, to check that drawing is skipped afterwards.
@interface Hider : NSView {
    BOOL _armed;
}
@property BOOL armed;
@end
@implementation Hider
@synthesize armed = _armed;
- (void)layout { [super layout]; if (self.armed) { self.armed = NO; [self.window orderOut:nil]; } }
@end

// A window on screen and laid out, then a Forever view added to it: its own window, so no cycle count of an earlier check
// carries over.
static Forever *foreverInFreshWindow(NSWindow **windowOut, CGFloat x) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, 300, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                 backing:NSBackingStoreBuffered defer:NO];
    NSView *c = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    [w setContentView:c];
    [w orderFront:nil];
    spin(0.5);
    Forever *f = [[Forever alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    [c addSubview:f];
    *windowOut = w;
    return f;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                          backing:NSBackingStoreBuffered defer:NO];
        NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        Counting *target = [[Counting alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        Drawer *drawer = [[Drawer alloc] initWithFrame:NSMakeRect(100, 0, 100, 100)];
        Sibling *sibling = [[Sibling alloc] initWithFrame:NSMakeRect(200, 0, 50, 50)];
        drawer.target = target; sibling.target = target;
        // the sibling comes after the target, so its request reaches a view the pass has already laid out
        [content addSubview:target]; [content addSubview:drawer]; [content addSubview:sibling];
        [window setContentView:content];
        [window orderFront:nil];
        spin(1.0);
        CHECK("window visible", [window isVisible]);
        CHECK("initial pass laid the target out", target.layoutCalls >= 1 && ![target needsLayout]);

        // (a1) a request made from drawRect:
        int before = target.layoutCalls;
        drawer.armed = YES;
        [drawer setNeedsDisplay:YES];
        spin(2.0);
        CHECK("drawRect: was called", !drawer.armed);
        CHECK("layout requested from drawRect: gets a pass without an event", target.layoutCalls > before && ![target needsLayout]);

        // (a2) a request made from a later sibling's -layout in the same pass
        before = target.layoutCalls;
        sibling.armed = YES;
        [sibling setNeedsLayout:YES];
        spin(2.0);
        CHECK("sibling -layout ran", !sibling.armed);
        CHECK("layout requested from a sibling -layout gets a pass without an event", target.layoutCalls > before && ![target needsLayout]);

        // (b) an exception in the pass must not leave the window unable to queue a pass. The performer that
        // the run loop would have fired is taken out and the pass is run by hand under @try.
        before = target.layoutCalls;
        sibling.throwOnce = YES;
        [sibling setNeedsLayout:YES];
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
        BOOL threw = NO;
        @try { [NSApp _displayAllWindowsIfNeeded]; } @catch (NSException *e) { threw = YES; }
        CHECK("the pass threw", threw);
        [target setNeedsLayout:YES];
        spin(2.0);
        CHECK("layout requested after a failed pass gets a pass", target.layoutCalls > before && ![target needsLayout]);

        // (b2) an unvisited sibling dirtied before a failed pass gets a pass without any new request (guards !completed recovery)
        Counting *unvisited = [[Counting alloc] initWithFrame:NSMakeRect(250, 0, 40, 40)];
        [content addSubview:unvisited];
        spin(0.5);
        int beforeUnvisited = unvisited.layoutCalls;
        sibling.throwOnce = YES;
        [sibling setNeedsLayout:YES];
        [unvisited setNeedsLayout:YES];
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
        BOOL threwUnvisited = NO;
        @try { [NSApp _displayAllWindowsIfNeeded]; } @catch (NSException *e) { threwUnvisited = YES; }
        CHECK("the pass threw before the unvisited sibling", threwUnvisited && unvisited.layoutCalls == beforeUnvisited);
        spin(2.0);
        CHECK("unvisited sibling dirtied before a failed pass gets a pass without a new request", unvisited.layoutCalls > beforeUnvisited && ![unvisited needsLayout]);
        [unvisited removeFromSuperview];

        // (c) a view that asks for a layout in every -layout is laid out twice in all and then not again, as on macOS 26.1 (X37)
        NSWindow *wc;
        Forever *fc = foreverInFreshWindow(&wc, 400);
        spin(2.0);
        CHECK("layout feedback loop is laid out twice", fc.layoutCalls == 2);
        [wc orderOut:nil];

        // (e1, e2) other requests made during the cycle: a constraint update, and a redisplay of a view already drawn in the cycle
        Requester *req = [[Requester alloc] initWithFrame:NSMakeRect(200, 150, 40, 40)];
        req.target = target;
        [content addSubview:req];
        spin(0.5);
        int updates = target.updateCalls;
        req.kind = 1;
        [req setNeedsLayout:YES];
        spin(2.0);
        CHECK("setNeedsUpdateConstraints: from a pass gets a pass", req.kind == 0 && target.updateCalls > updates);
        int draws = target.drawCalls;
        [target setNeedsDisplay:YES];
        req.kind = 3;
        [req setNeedsDisplay:YES];
        spin(2.0);
        CHECK("setNeedsDisplay: of a drawn view from a pass is drawn", req.kind == 0 && target.drawCalls > draws + 1);
        [req removeFromSuperview];

        // (f) the same under a real event loop (passes on master too)
        NSWindow *wf;
        Forever *ff = foreverInFreshWindow(&wf, 600);
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:2.0]
                                               inMode:NSDefaultRunLoopMode dequeue:YES];
        (void)event;
        printf("forever passes in 2 s under nextEventMatchingMask: %d\n", ff.layoutCalls);
        CHECK("layout feedback loop under nextEventMatchingMask: is laid out twice", ff.layoutCalls == 2);
        [wf orderOut:nil];

        // (g) the same woken by a 10 ms timer and no events: the cap must hold across wakeups, not restart at each one
        NSWindow *wg;
        Forever *fg = foreverInFreshWindow(&wg, 800);
        __block int fires = 0;
        NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:YES block:^(NSTimer *t) { ++fires; }];
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:1.0];
        while ([until timeIntervalSinceNow] > 0)
            [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
        [timer invalidate];
        printf("forever passes in 1 s with a 10 ms timer: %d, timer fires: %d\n", fg.layoutCalls, fires);
        // X37 gives 2 and then none; a cap that restarts at each wakeup, or a layout at each wakeup, costs about 5 per fire
        CHECK("layout feedback loop is bounded across timer wakeups", fg.layoutCalls >= 1 && fg.layoutCalls <= 4);
        [wg orderOut:nil];

        // (h) a window held at the cap by an always-dirty view still serves requests from outside any cycle, and those requests'
        // own in-cycle requests, with no event: the count of chained cycles starts over at an outside request
        NSWindow *wh;
        Forever *fh = foreverInFreshWindow(&wh, 1000);
        spin(1.0);
        CHECK("forever view reached the cap", fh.layoutCalls == 2);
        fh.stop = YES;
        spin(0.5);
        NSView *content3 = [wh contentView];
        Counting *other = [[Counting alloc] initWithFrame:NSMakeRect(0, 50, 50, 50)];
        Sibling *sibling3 = [[Sibling alloc] initWithFrame:NSMakeRect(60, 50, 50, 50)];
        sibling3.target = other;
        [content3 addSubview:other]; [content3 addSubview:sibling3];
        spin(1.0);
        int beforeOther = other.layoutCalls;
        [other setNeedsLayout:YES];
        spin(1.0);
        CHECK("outside request in a window held at the cap gets a pass", other.layoutCalls > beforeOther && ![other needsLayout]);
        beforeOther = other.layoutCalls;
        sibling3.armed = YES;
        [sibling3 setNeedsLayout:YES];
        spin(1.0);
        CHECK("sibling -layout ran in a window held at the cap", !sibling3.armed);
        CHECK("its in-cycle request gets a pass", other.layoutCalls > beforeOther && ![other needsLayout]);
        [wh orderOut:nil];

        // (i) a display called directly, before any run-loop turn, lays out before it draws (macOS 26.1, Mac probe X38)
        before = target.layoutCalls;
        [target setNeedsLayout:YES];
        [window displayIfNeeded];
        CHECK("displayIfNeeded lays the window out", target.layoutCalls > before && ![target needsLayout]);
        spin(0.5);
        CHECK("and the layout is not lost afterwards", target.layoutCalls > before && ![target needsLayout]);

        // (j) -display lays out too (macOS 26.1, Mac probe X38: -layout runs inside it); fails without the layout in -display
        before = target.layoutCalls;
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
        [target setNeedsLayout:YES];
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
        [window display];
        CHECK("display lays the window out before it returns", target.layoutCalls > before && ![target needsLayout]);

        // (k) a -layout that orders the window out must not be followed by drawing in displayIfNeeded or display
        NSWindow *wk = [[NSWindow alloc] initWithContentRect:NSMakeRect(600, 300, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
        NSView *ck = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        Hider *hider = [[Hider alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        Counting *ckDraw = [[Counting alloc] initWithFrame:NSMakeRect(60, 0, 50, 50)];
        [ck addSubview:hider]; [ck addSubview:ckDraw];
        [wk setContentView:ck];
        [wk orderFront:nil];
        spin(0.5);
        int beforeKDraw = ckDraw.drawCalls;
        hider.armed = YES;
        [hider setNeedsLayout:YES];
        [ckDraw setNeedsDisplay:YES];
        [wk displayIfNeeded];
        CHECK("displayIfNeeded skips drawing when -layout orders the window out", ![wk isVisible] && ckDraw.drawCalls == beforeKDraw);
        [wk orderFront:nil];
        spin(0.5);
        CHECK("deferred draw after orderOut in -layout runs once the window is shown again", ckDraw.drawCalls > beforeKDraw);
        beforeKDraw = ckDraw.drawCalls;
        hider.armed = YES;
        [hider setNeedsLayout:YES];
        [ckDraw setNeedsDisplay:YES];
        [wk display];
        CHECK("display skips drawing when -layout orders the window out", ![wk isVisible] && ckDraw.drawCalls == beforeKDraw);
        [wk orderFront:nil];
        spin(0.5);
        CHECK("deferred draw after orderOut in -display runs once the window is shown again", ckDraw.drawCalls > beforeKDraw);
        [wk orderOut:nil];

        // (j2) drawRect: inside an explicit [window display] requesting layout wakes up a follow-up pass without an event
        before = target.layoutCalls;
        drawer.armed = YES;
        [window display];
        spin(1.0);
        CHECK("layout requested from drawRect: inside -display gets a pass without an event", target.layoutCalls > before && ![target needsLayout]);

        // (d) after a pass that throws every time and the cap on chained cycles is reached, a new request still gets a pass. Its own window,
        // so its cycle count starts at 0. The passes are run by hand (the run loop performer is cancelled each time), 2 of
        // them: one chained cycle, then the capped one.
        NSWindow *window2 = [[NSWindow alloc] initWithContentRect:NSMakeRect(400, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                           backing:NSBackingStoreBuffered defer:NO];
        NSView *content2 = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        Counting *target2 = [[Counting alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        Sibling *sibling2 = [[Sibling alloc] initWithFrame:NSMakeRect(200, 0, 50, 50)];
        [content2 addSubview:target2]; [content2 addSubview:sibling2];
        [window2 setContentView:content2];
        [window2 orderFront:nil];
        spin(1.0);
        before = target2.layoutCalls;
        sibling2.throwAlways = YES;
        // The first call follows an outside request and is the chained one; the sibling asks for its own layout again from
        // inside it, so the second call needs no outside request and is the capped one: it must end with the flag clear.
        [sibling2 setNeedsLayout:YES];
        for (int i = 0; i < 2; ++i) {
            [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
            @try { [NSApp _displayAllWindowsIfNeeded]; } @catch (NSException *e) {}
        }
        sibling2.throwAlways = NO;
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
        [sibling2 setNeedsLayout:NO];
        [target2 setNeedsLayout:YES];
        spin(2.0);
        CHECK("a new request after the cap was reached gets a pass", target2.layoutCalls > before && ![target2 needsLayout]);
    }
    printf(failures ? "FAILED\n" : "ALL-PASS\n");
    return failures ? 1 : 0;
}
