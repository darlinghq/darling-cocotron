// Copyright (C) 2026 Lubos Dolezel
// A layout requested while a layout/display pass runs must get a pass of its own, without an event: the window's
// wakeup is only queued on the NO to YES change of viewsNeedDisplay, and a request made during the pass finds the flag
// already YES, and the end of displayIfNeeded then clears it. An exception in the pass leaves the flag YES for good.
// Wakeups requested from inside the pass are bounded: a view that asks for a layout in every -layout cannot spin forever.
// Not run on macOS: (b) drives the private -_displayAllWindowsIfNeeded, which may not exist there (the "threw" check would then
// pass on an unrecognized selector). The checks state what Darling must do, not a verified macOS observation.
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

@interface Counting : NSView
@property int layoutCalls, updateCalls, drawCalls;
@end
@implementation Counting
- (void)layout { self.layoutCalls++; [super layout]; }
- (void)updateConstraints { self.updateCalls++; [super updateConstraints]; }
- (void)drawRect:(NSRect)rect { self.drawCalls++; }
@end

// Makes one kind of request on `target` from inside the pass, once: from -layout (a view laid out after the target).
@interface Requester : NSView
@property (assign) Counting *target;
@property int kind;   // 1 updateConstraints (from -layout), 3 display (from drawRect:)
@end
@implementation Requester
- (void)layout {
    [super layout];
    if (self.kind == 1) { self.kind = 0; [self.target setNeedsUpdateConstraints:YES]; }
}
- (void)drawRect:(NSRect)rect {
    if (self.kind == 3) { self.kind = 0; [self.target setNeedsDisplay:YES]; }
}
@end

// Asks a layout of `target` from its drawRect:, once.
@interface Drawer : NSView
@property (assign) NSView *target;
@property BOOL armed;
@end
@implementation Drawer
- (void)drawRect:(NSRect)rect {
    if (self.armed) { self.armed = NO; [self.target setNeedsLayout:YES]; }
}
@end

// Asks a layout of `target` (laid out earlier in the same pass) from its -layout, once; or throws once.
@interface Sibling : NSView
@property (assign) NSView *target;
@property BOOL armed, throwOnce, throwAlways;
@end
@implementation Sibling
- (void)layout {
    [super layout];
    if (self.throwAlways) @throw [NSException exceptionWithName:@"LayoutTest" reason:@"always" userInfo:nil];
    if (self.throwOnce) { self.throwOnce = NO; @throw [NSException exceptionWithName:@"LayoutTest" reason:@"once" userInfo:nil]; }
    if (self.armed) { self.armed = NO; [self.target setNeedsLayout:YES]; }
}
@end

// Asks a layout of itself in every -layout.
@interface Forever : NSView
@property int layoutCalls;
@end
@implementation Forever
- (void)layout { self.layoutCalls++; [super layout]; [self setNeedsLayout:YES]; }
@end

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
        Forever *forever = [[Forever alloc] initWithFrame:NSMakeRect(200, 100, 50, 50)];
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

        // (c) a view that asks for a layout in every -layout is laid out a bounded number of times
        [content addSubview:forever];
        spin(2.0);
        // (c) only guards the bound: it passes on master too (master never re-arms).
        CHECK("layout feedback loop is bounded", forever.layoutCalls >= 1 && forever.layoutCalls <= 30);
        [forever removeFromSuperview];

        // (e) other requests made during the cycle: a constraint update, and a redisplay of a view already drawn in the cycle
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

        // (f) a view that asks for a layout in every -layout, under a real event loop: bounded passes, not one per turn
        [content addSubview:forever];
        forever.layoutCalls = 0;
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:2.0]
                                               inMode:NSDefaultRunLoopMode dequeue:YES];
        (void)event;
        printf("forever passes in 2 s: %d\n", forever.layoutCalls);
        CHECK("layout feedback loop under nextEventMatchingMask: is bounded", forever.layoutCalls >= 1 && forever.layoutCalls <= 30);
        [forever removeFromSuperview];

        // (d) after a pass that throws every time and the wakeups give up, a new request still gets a pass. Its own window,
        // so the re-arm counter starts at 0 whatever (c) left. The passes are run by hand (the run loop performer is
        // cancelled each time), 9 of them, the bound of the wakeups.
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
        // 8 re-arms, then the 9th failed pass gives up; the last call must be that one.
        for (int i = 0; i < 9; ++i) {
            [sibling2 setNeedsLayout:YES];
            [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
            @try { [NSApp _displayAllWindowsIfNeeded]; } @catch (NSException *e) {}
        }
        sibling2.throwAlways = NO;
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(_displayAllWindowsIfNeeded) target:NSApp argument:nil];
        [sibling2 setNeedsLayout:NO];
        [target2 setNeedsLayout:YES];
        spin(2.0);
        CHECK("a new request after the wakeups gave up gets a pass", target2.layoutCalls > before && ![target2 needsLayout]);
    }
    printf(failures ? "FAILED\n" : "ALL-PASS\n");
    return failures ? 1 : 0;
}
