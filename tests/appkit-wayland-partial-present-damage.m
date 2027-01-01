/*
 * Copyright (C) 2026 Darling Developers
 *
 * Verifies WaylandWindow + NSView partial dirty-rect tracking, no-op flush avoidance,
 * direct lockFocus/cgContext soundness, and client-side decoration redraw caching.
 *
 * Needs a Wayland compositor (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY).
 * No ARC.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <objc/runtime.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>

@interface NSObject (AppKitPartialPresentProbe)
+ (id) currentDisplay;
- (void) processPendingEvents;
- (id) platformWindow;
- (void) dirtyRect: (CGRect) rect;
- (void) drawDecorations;
@end

static int failures = 0;
static int gObservedPresentCount = 0;
static CGRect gLastPresentDamage = {{0, 0}, {0, 0}};
static CGRect gUnionPresentDamage = {{0, 0}, {0, 0}};
static size_t gLastPresentWidth = 0;
static size_t gLastPresentHeight = 0;
static id gWatchedCGSWindow = nil;
static id gWatchedPlatformWindow = nil;
static BOOL gInDrawDecorations = NO;
static BOOL gDrewInThisDecorationCall = NO;
static int gDecorationRedrawCount = 0;

static void check(const char *name, BOOL ok)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

static void on_alarm(int sig)
{
    (void) sig;
    printf("FAIL timed-out\n");
    fflush(stdout);
    _exit(1);
}

static double now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static void spinStep(id display, double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
    [display processPendingEvents];
}

@interface AppKitPresentSpyHook : NSObject
- (BOOL) spy_ak_presentBackingBytes: (const void *) bytes width: (size_t) width height: (size_t) height
                          bytesPerRow: (size_t) rowBytes damage: (CGRect) damage opaque: (BOOL) opaque owner: (id) owner;
- (void) spy_ak_drawDecorations;
- (void) spy_ak_bezierFill;
@end

@implementation AppKitPresentSpyHook
- (BOOL) spy_ak_presentBackingBytes: (const void *) bytes width: (size_t) width height: (size_t) height
                          bytesPerRow: (size_t) rowBytes damage: (CGRect) damage opaque: (BOOL) opaque owner: (id) owner
{
    if (self == gWatchedCGSWindow) {
        gObservedPresentCount++;
        gLastPresentDamage = damage;
        gLastPresentWidth = width;
        gLastPresentHeight = height;
        if (gObservedPresentCount == 1)
            gUnionPresentDamage = damage;
        else if (!CGRectIsNull(damage))
            gUnionPresentDamage = CGRectIsNull(gUnionPresentDamage) ? damage : CGRectUnion(gUnionPresentDamage, damage);
    }
    return [self spy_ak_presentBackingBytes: bytes width: width height: height
                                bytesPerRow: rowBytes damage: damage opaque: opaque owner: owner];
}

- (void) spy_ak_drawDecorations
{
    if (self == gWatchedPlatformWindow) {
        gInDrawDecorations = YES;
        gDrewInThisDecorationCall = NO;
        [self spy_ak_drawDecorations];
        if (gDrewInThisDecorationCall)
            gDecorationRedrawCount++;
        gInDrawDecorations = NO;
    } else {
        [self spy_ak_drawDecorations];
    }
}

- (void) spy_ak_bezierFill
{
    if (gInDrawDecorations)
        gDrewInThisDecorationCall = YES;
    [self spy_ak_bezierFill];
}
@end

static void resetSpy(id cgsWin, id platformWin)
{
    gWatchedCGSWindow = cgsWin;
    gWatchedPlatformWindow = platformWin;
    gObservedPresentCount = 0;
    gLastPresentDamage = CGRectNull;
    gUnionPresentDamage = CGRectNull;
    gLastPresentWidth = 0;
    gLastPresentHeight = 0;
    gDecorationRedrawCount = 0;
}

@interface AppKitPartialDrawView : NSView {
@public
    NSColor *fillColor;
    int drawCount;
}
@end

@implementation AppKitPartialDrawView
- (void) dealloc
{
    [fillColor release];
    [super dealloc];
}
- (void) drawRect: (NSRect) dirtyRect
{
    drawCount++;
    [(fillColor != nil ? fillColor : [NSColor blueColor]) set];
    NSRectFill(dirtyRect);
}
@end

@interface AppKitLayerLeafView : NSView {
@public
    int drawCount;
}
@end

@implementation AppKitLayerLeafView
- (void) drawRect: (NSRect) dirtyRect
{
    drawCount++;
    [[NSColor greenColor] set];
    NSRectFill(dirtyRect);
}
@end

static BOOL waitPlatformConfigured(id pw, id display, double timeoutSec)
{
    Ivar cfgIvar = pw != nil ? class_getInstanceVariable([pw class], "_configured") : NULL;
    if (cfgIvar == NULL)
        return NO;
    ptrdiff_t cfgOff = ivar_getOffset(cfgIvar);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeoutSec];
    while (!(*(BOOL *) ((uint8_t *) pw + cfgOff)) && [deadline timeIntervalSinceNow] > 0)
        spinStep(display, 0.01);
    return *(BOOL *) ((uint8_t *) pw + cfgOff);
}

static id cgsWindowOfPlatformWindow(id pw)
{
    Ivar cgIvar = pw != nil ? class_getInstanceVariable([pw class], "_cgsWindow") : NULL;
    return cgIvar != NULL ? *(id *) ((uint8_t *) pw + ivar_getOffset(cgIvar)) : nil;
}

static void swizzleMethod(Class targetCls, SEL origSel, Class hookCls, SEL spySel)
{
    Method origM = class_getInstanceMethod(targetCls, origSel);
    Method spyM = class_getInstanceMethod(hookCls, spySel);
    if (origM != NULL && spyM != NULL) {
        class_addMethod(targetCls, spySel, method_getImplementation(spyM), method_getTypeEncoding(spyM));
        method_exchangeImplementations(origM, class_getInstanceMethod(targetCls, spySel));
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    const char *backend = getenv("DARLING_APPKIT_BACKEND");
    if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
        printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
        [pool drain];
        return 0;
    }

    signal(SIGALRM, on_alarm);
    alarm(60);

    [NSApplication sharedApplication];
    id display = [NSClassFromString(@"NSDisplay") currentDisplay];
    check("wayland-display-active", [NSStringFromClass([display class]) isEqualToString: @"WaylandDisplay"]);

    Class cgsCls = NSClassFromString(@"CGSWindowWayland");
    Class wlWinCls = NSClassFromString(@"WaylandWindow");
    BOOL hooksOk = (cgsCls != Nil && wlWinCls != Nil);
    if (hooksOk) {
        swizzleMethod(cgsCls, @selector(presentBackingBytes:width:height:bytesPerRow:damage:opaque:owner:),
                      [AppKitPresentSpyHook class], @selector(spy_ak_presentBackingBytes:width:height:bytesPerRow:damage:opaque:owner:));
        swizzleMethod(wlWinCls, @selector(drawDecorations),
                      [AppKitPresentSpyHook class], @selector(spy_ak_drawDecorations));
        swizzleMethod([NSBezierPath class], @selector(fill),
                      [AppKitPresentSpyHook class], @selector(spy_ak_bezierFill));
    }
    check("appkit-spy-hooks-installed", hooksOk);

    // 1. Non-layer NSWindow partial redraws + no-op flush + soundness checks
    {
        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 1280, 720)
                                                  styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
        AppKitPartialDrawView *view = [[AppKitPartialDrawView alloc] initWithFrame: NSMakeRect(0, 0, 1280, 720)];
        view->fillColor = [[NSColor whiteColor] retain];
        [win setContentView: view];
        [win makeKeyAndOrderFront: nil];
        id pw = [win platformWindow];
        check("appkit-nonlayer-configured", waitPlatformConfigured(pw, display, 3.0));
        [win display];
        id cgsWin = cgsWindowOfPlatformWindow(pw);
        check("appkit-nonlayer-cgswindow-found", cgsWin != nil);
        spinStep(display, 0.05);

        resetSpy(cgsWin, pw);
        [win flushWindow];
        check("appkit-noop-flush-after-display-skips-present", gObservedPresentCount == 0);

        [view->fillColor release];
        view->fillColor = [[NSColor colorWithCalibratedRed: 0.2 green: 0.4 blue: 0.8 alpha: 1.0] retain];
        resetSpy(cgsWin, pw);
        double t0 = now_ms();
        for (int i = 0; i < 200; i++) {
            [view setNeedsDisplayInRect: NSMakeRect(40, 40, 64, 32)];
            [win displayIfNeeded];
        }
        double elapsed = now_ms() - t0;
        printf("BENCH appkit-partial-display-200-ms=%.3f presents=%d last_w=%.0f last_h=%.0f\n",
               elapsed, gObservedPresentCount, gLastPresentDamage.size.width, gLastPresentDamage.size.height);
        check("appkit-partial-display-presents-200", gObservedPresentCount == 200);
        check("appkit-partial-display-narrow-damage",
              gUnionPresentDamage.size.width > 0 &&
              gUnionPresentDamage.size.width < (CGFloat) gLastPresentWidth * 0.25 &&
              gUnionPresentDamage.size.height < (CGFloat) gLastPresentHeight * 0.25);

        NSView *sub = [[AppKitPartialDrawView alloc] initWithFrame: NSMakeRect(300, 200, 120, 80)];
        [view addSubview: sub];
        [win displayIfNeeded];
        resetSpy(cgsWin, pw);
        [sub lockFocus];
        [[NSColor redColor] set];
        NSRectFill(NSMakeRect(0, 0, 120, 80));
        [sub unlockFocus];
        [win flushWindow];
        check("appkit-direct-lockfocus-presents", gObservedPresentCount == 1);
        check("appkit-direct-lockfocus-covers-rect-narrowly",
              !CGRectIsNull(gLastPresentDamage) &&
              gLastPresentDamage.size.width >= 120 && gLastPresentDamage.size.height >= 80 &&
              gLastPresentDamage.size.width < (CGFloat) gLastPresentWidth * 0.5 &&
              gLastPresentDamage.size.height < (CGFloat) gLastPresentHeight * 0.5);

        resetSpy(cgsWin, pw);
        (void) [win cgContext];
        [win flushWindow];
        check("appkit-direct-cgcontext-forces-full-damage",
              gObservedPresentCount == 1 && gLastPresentDamage.size.width >= (CGFloat) gLastPresentWidth &&
              gLastPresentDamage.size.height >= (CGFloat) gLastPresentHeight);

        resetSpy(cgsWin, pw);
        [pw dirtyRect: CGRectNull];
        [pw dirtyRect: CGRectZero];
        [pw dirtyRect: CGRectMake(10, 10, 0, 20)];
        [pw dirtyRect: CGRectMake(50, 50, -20, 20)];
        [win flushWindow];
        check("appkit-empty-negative-dirtyrect-no-present", gObservedPresentCount == 0);
        [pw dirtyRect: CGRectMake(NAN, 0, 10, 10)];
        [win flushWindow];
        check("appkit-nan-dirtyrect-safe-full-present",
              gObservedPresentCount == 1 && gLastPresentDamage.size.width >= (CGFloat) gLastPresentWidth);

        [sub release];
        [view release];
        [win orderOut: nil];
        [win release];
    }

    // 2. Layer-backed NSWindow no-op flush avoidance
    {
        NSWindow *layerWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 1280, 720)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSView *content = [layerWin contentView];
        [content setWantsLayer: YES];
        AppKitLayerLeafView *leaf = [[AppKitLayerLeafView alloc] initWithFrame: NSMakeRect(20, 20, 200, 120)];
        [leaf setWantsLayer: YES];
        [content addSubview: leaf];

        [layerWin makeKeyAndOrderFront: nil];
        id pw = [layerWin platformWindow];
        check("appkit-layer-configured", waitPlatformConfigured(pw, display, 3.0));
        [layerWin display];
        id cgsWin = cgsWindowOfPlatformWindow(pw);
        check("appkit-layer-cgswindow-found", cgsWin != nil);

        resetSpy(cgsWin, pw);
        double t0 = now_ms();
        for (int i = 0; i < 200; i++) {
            [leaf setNeedsDisplay: YES];
            [layerWin displayIfNeeded];
            [layerWin flushWindow];
        }
        double elapsed = now_ms() - t0;
        printf("BENCH appkit-layer-noop-flush-200-ms=%.3f presents=%d leaf_draws=%d\n",
               elapsed, gObservedPresentCount, leaf->drawCount);
        check("appkit-layer-noop-flush-skips-all-presents", gObservedPresentCount == 0);

        [leaf release];
        [layerWin orderOut: nil];
        [layerWin release];
    }

    // 3. Client-side decorations (DARLING_WAYLAND_DECORATIONS=client)
    {
        const char *prevEnv = getenv("DARLING_WAYLAND_DECORATIONS");
        char savedEnv[32] = "";
        BOOL hadEnv = (prevEnv != NULL);
        if (hadEnv)
            strlcpy(savedEnv, prevEnv, sizeof(savedEnv));
        setenv("DARLING_WAYLAND_DECORATIONS", "client", 1);

        NSWindow *csdWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 800, 500)
                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                  backing: NSBackingStoreBuffered defer: NO];
        AppKitPartialDrawView *csdView = [[AppKitPartialDrawView alloc] initWithFrame: NSMakeRect(0, 0, 800, 500)];
        [csdWin setContentView: csdView];
        [csdWin setTitle: @"First CSD Title"];
        [csdWin makeKeyAndOrderFront: nil];
        id pw = [csdWin platformWindow];
        check("appkit-csd-configured", waitPlatformConfigured(pw, display, 3.0));
        [csdWin display];
        Ivar decIvar = class_getInstanceVariable([pw class], "_clientDecorated");
        BOOL isCSD = decIvar != NULL ? *(BOOL *) ((uint8_t *) pw + ivar_getOffset(decIvar)) : NO;
        check("appkit-csd-active", isCSD);

        id cgsWin = cgsWindowOfPlatformWindow(pw);
        resetSpy(cgsWin, pw);
        for (int i = 0; i < 20; i++) {
            [csdView setNeedsDisplayInRect: NSMakeRect(50, 50, 48, 24)];
            [csdWin displayIfNeeded];
        }
        check("appkit-csd-partial-content-presents-20", gObservedPresentCount == 20);
        check("appkit-csd-partial-content-skips-drawdecorations", gDecorationRedrawCount == 0);
        check("appkit-csd-partial-content-narrow-damage",
              gUnionPresentDamage.size.width > 0 &&
              gUnionPresentDamage.size.width < (CGFloat) gLastPresentWidth * 0.25 &&
              gUnionPresentDamage.size.height < (CGFloat) gLastPresentHeight * 0.25);

        resetSpy(cgsWin, pw);
        [csdWin setTitle: @"First CSD Title"];
        check("appkit-csd-same-title-skips-present-and-decorations",
              gObservedPresentCount == 0 && gDecorationRedrawCount == 0);

        [csdWin setTitle: @"Updated CSD Title"];
        check("appkit-csd-new-title-redraws-decorations-and-presents-full",
              gObservedPresentCount == 1 && gDecorationRedrawCount == 1 &&
              gLastPresentDamage.size.width >= (CGFloat) gLastPresentWidth &&
              gLastPresentDamage.size.height >= (CGFloat) gLastPresentHeight);

        if (hadEnv)
            setenv("DARLING_WAYLAND_DECORATIONS", savedEnv, 1);
        else
            unsetenv("DARLING_WAYLAND_DECORATIONS");

        [csdView release];
        [csdWin orderOut: nil];
        [csdWin release];
    }

    printf("SUMMARY failures=%d\n", failures);
    [pool drain];
    return failures == 0 ? 0 : 1;
}
