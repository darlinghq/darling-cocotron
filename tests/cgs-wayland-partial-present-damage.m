/*
 * Copyright (C) 2026 Darling Developers
 *
 * Verifies per-slot dirty-rect tracking and partial backing copies in
 * CGSWindowWaylandPresent on a live Wayland compositor.
 *
 * Needs a Wayland compositor (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY).
 * No ARC.
 */
#import <AppKit/AppKit.h>
#import <CoreGraphics/CGSWindow.h>
#import <IOSurface/IOSurface.h>
#include <math.h>
#include <objc/runtime.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>

@interface NSObject (CGSPartialPresentProbe)
+ (id) currentDisplay;
- (void) processPendingEvents;
- (void) commitUISurface;
@end

static int failures = 0;
static int gObservedCommitCount = 0;
static CGRect gLastCommitDamage = {{0, 0}, {0, 0}};
static id gWatchedCGSWindow = nil;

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

@interface CGSCommitSpyHook : NSObject
- (void) spy_cgs_commitUISurface;
@end

@implementation CGSCommitSpyHook
- (void) spy_cgs_commitUISurface
{
    if (self == gWatchedCGSWindow) {
        Class cls = [self class];
        Ivar pendIvar = class_getInstanceVariable(cls, "_uiBackingPending");
        Ivar dmgIvar = class_getInstanceVariable(cls, "_uiBackingDamage");
        if (pendIvar != NULL && dmgIvar != NULL) {
            BOOL pend = *(BOOL *) ((uint8_t *) self + ivar_getOffset(pendIvar));
            if (pend) {
                gObservedCommitCount++;
                gLastCommitDamage = *(CGRect *) ((uint8_t *) self + ivar_getOffset(dmgIvar));
            }
        }
    }
    [self spy_cgs_commitUISurface];
}
@end

@interface CGSBackingOwner : NSObject {
@public
    int tag;
}
@end
@implementation CGSBackingOwner
@end

struct CGSEventState {
    int configured;
};

static void onCGSToplevelEvent(CGSWindow *window, const CGSToplevelEvent *event, void *info)
{
    struct CGSEventState *state = (struct CGSEventState *) info;
    if (event->kind == kCGSToplevelEventConfigured) {
        state->configured++;
        [window toplevelConfigureApplied];
    }
}

static void fillPixelRect(uint32_t *pixels, size_t w, size_t h, size_t x, size_t y, size_t rw, size_t rh, uint32_t argb)
{
    size_t xEnd = (x + rw > w) ? w : (x + rw);
    size_t yEnd = (y + rh > h) ? h : (y + rh);
    for (size_t row = y; row < yEnd; row++) {
        for (size_t col = x; col < xEnd; col++)
            pixels[row * w + col] = argb;
    }
}

static BOOL readSlotPixel(id cgsWin, int slot, size_t x, size_t y, uint32_t *outPixel, BOOL *outHasBuffer)
{
    Class cls = [cgsWin class];
    Ivar bufsIvar = class_getInstanceVariable(cls, "_uiBuffers");
    Ivar cbIvar = class_getInstanceVariable(cls, "_uiFrameCallback");
    if (bufsIvar == NULL || cbIvar == NULL)
        return NO;
    ptrdiff_t offsetBufs = ivar_getOffset(bufsIvar);
    ptrdiff_t offsetCb = ivar_getOffset(cbIvar);
    if (offsetCb <= offsetBufs)
        return NO;
    size_t slotStride = (size_t) (offsetCb - offsetBufs) / 2;
    const char *enc = ivar_getTypeEncoding(bufsIvar);
    BOOL hasIOSurface = (enc != NULL && strstr(enc, "IOSurface") != NULL);

    uint8_t *slotPtr = (uint8_t *) cgsWin + offsetBufs + (size_t) slot * slotStride;
    if (*(void **) (slotPtr + 0) == NULL) {
        *outHasBuffer = NO;
        return YES;
    }
    *outHasBuffer = YES;
    void *shmData = *(void **) (slotPtr + sizeof(void *));
    size_t widthOff = sizeof(void *) * 2 + sizeof(size_t) + (hasIOSurface ? sizeof(void *) : 0);
    int32_t width = *(int32_t *) (slotPtr + widthOff);
    int32_t height = *(int32_t *) (slotPtr + widthOff + sizeof(int32_t));
    if (width <= 0 || height <= 0 || x >= (size_t) width || y >= (size_t) height)
        return NO;

    if (shmData != NULL) {
        *outPixel = ((const uint32_t *) shmData)[y * (size_t) width + x];
        return YES;
    }
    if (hasIOSurface) {
        IOSurfaceRef ioSurf = *(IOSurfaceRef *) (slotPtr + sizeof(void *) * 2 + sizeof(size_t));
        if (ioSurf != NULL && IOSurfaceLock(ioSurf, kIOSurfaceLockReadOnly, NULL) == kIOSurfaceSuccess) {
            uint8_t *base = (uint8_t *) IOSurfaceGetBaseAddressOfPlane(ioSurf, 0);
            size_t stride = IOSurfaceGetBytesPerRowOfPlane(ioSurf, 0);
            if (base != NULL && stride >= (size_t) width * 4)
                *outPixel = *(const uint32_t *) (base + y * stride + x * 4);
            IOSurfaceUnlock(ioSurf, kIOSurfaceLockReadOnly, NULL);
            return base != NULL;
        }
    }
    return NO;
}

static BOOL waitFrameReady(id cgsWin, id display, double timeoutSec)
{
    Class cls = [cgsWin class];
    Ivar cbIvar = class_getInstanceVariable(cls, "_uiFrameCallback");
    Ivar pendIvar = class_getInstanceVariable(cls, "_uiBackingPending");
    if (cbIvar == NULL || pendIvar == NULL)
        return NO;
    ptrdiff_t cbOff = ivar_getOffset(cbIvar);
    ptrdiff_t pendOff = ivar_getOffset(pendIvar);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeoutSec];
    while ([deadline timeIntervalSinceNow] > 0) {
        if (*(void **) ((uint8_t *) cgsWin + cbOff) == NULL &&
            !(*(BOOL *) ((uint8_t *) cgsWin + pendOff)))
            return YES;
        spinStep(display, 0.002);
    }
    return *(void **) ((uint8_t *) cgsWin + cbOff) == NULL &&
           !(*(BOOL *) ((uint8_t *) cgsWin + pendOff));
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
    Method origM = class_getInstanceMethod(cgsCls, @selector(commitUISurface));
    Method spyM = class_getInstanceMethod([CGSCommitSpyHook class], @selector(spy_cgs_commitUISurface));
    BOOL hookOk = (origM != NULL && spyM != NULL);
    if (hookOk) {
        class_addMethod(cgsCls, @selector(spy_cgs_commitUISurface), method_getImplementation(spyM), method_getTypeEncoding(spyM));
        method_exchangeImplementations(origM, class_getInstanceMethod(cgsCls, @selector(spy_cgs_commitUISurface)));
    }
    check("cgs-commit-spy-installed", hookOk);

    enum { BW = 2560, BH = 1440 };
    uint32_t *pixels = (uint32_t *) malloc((size_t) BW * BH * sizeof(uint32_t));
    fillPixelRect(pixels, BW, BH, 0, 0, BW, BH, 0xFF112233U);

    CGSToplevelAttributes attrs = {
        .frame = CGRectMake(60, 60, 320, 200),
        .unmanaged = NO,
        .translucent = YES,
    };
    CGSWindow *cgsWin = _CGSNewToplevelWindow(&attrs);
    check("cgs-toplevel-created", cgsWin != nil);

    struct CGSEventState evState = {0};
    [cgsWin setToplevelEventProc: onCGSToplevelEvent info: &evState];
    [cgsWin setProperty: kCGSWindowTitle value: @"cgs-partial-damage-probe"];
    [cgsWin setPresentedBackingScale: 120 integerScale: 1 logicalSize: CGSizeMake(BW, BH)];
    CGSBackingOwner *owner1 = [[CGSBackingOwner alloc] init];
    owner1->tag = 1;
    [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                         damage: CGRectMake(0, 0, BW, BH) opaque: YES owner: owner1];
    [cgsWin orderWindow: kCGSOrderIn relativeTo: nil];

    NSDate *cfgDeadline = [NSDate dateWithTimeIntervalSinceNow: 3.0];
    while (evState.configured == 0 && [cfgDeadline timeIntervalSinceNow] > 0)
        spinStep(display, 0.01);
    check("cgs-toplevel-configured", evState.configured > 0);
    check("cgs-initial-frame-ready", waitFrameReady(cgsWin, display, 2.0));

    // Frames 2 and 3 initialize active buffer slots before poisoning an undamaged pixel.
    fillPixelRect(pixels, BW, BH, 20, 20, 40, 40, 0xFF00AA55U);
    [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                         damage: CGRectMake(20, 20, 40, 40) opaque: YES owner: owner1];
    check("cgs-frame2-ready", waitFrameReady(cgsWin, display, 2.0));

    fillPixelRect(pixels, BW, BH, 200, 150, 40, 40, 0xFFCC4411U);
    [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                         damage: CGRectMake(200, 150, 40, 40) opaque: YES owner: owner1];
    check("cgs-frame3-ready", waitFrameReady(cgsWin, display, 2.0));

    // Poison undamaged (2000, 1200) and present Rect C across two frames.
    pixels[1200 * BW + 2000] = 0xFFDEAD01U;
    fillPixelRect(pixels, BW, BH, 400, 300, 40, 40, 0xFF8899AAU);
    gWatchedCGSWindow = cgsWin;
    gObservedCommitCount = 0;
    gLastCommitDamage = CGRectNull;
    [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                         damage: CGRectMake(400, 300, 40, 40) opaque: YES owner: owner1];
    check("cgs-frame4-ready", waitFrameReady(cgsWin, display, 2.0));
    check("cgs-frame4-narrow-commit-damage",
          gObservedCommitCount == 1 && CGRectEqualToRect(gLastCommitDamage, CGRectMake(400, 300, 40, 40)));

    [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                         damage: CGRectMake(400, 300, 40, 40) opaque: YES owner: owner1];
    check("cgs-frame5-ready", waitFrameReady(cgsWin, display, 2.0));

    int activeSlots = 0;
    BOOL coherenceOk = YES;
    BOOL partialSkippedUndamaged = YES;
    for (int s = 0; s < 2; s++) {
        BOOL hasBuf = NO;
        uint32_t pxA = 0, pxB = 0, pxC = 0, pxPoison = 0;
        if (!readSlotPixel(cgsWin, s, 30, 30, &pxA, &hasBuf))
            coherenceOk = NO;
        if (!hasBuf)
            continue;
        activeSlots++;
        if (!readSlotPixel(cgsWin, s, 210, 160, &pxB, &hasBuf) ||
            !readSlotPixel(cgsWin, s, 410, 310, &pxC, &hasBuf) ||
            !readSlotPixel(cgsWin, s, 2000, 1200, &pxPoison, &hasBuf)) {
            coherenceOk = NO;
            break;
        }
        if (pxA != 0xFF00AA55U || pxB != 0xFFCC4411U || pxC != 0xFF8899AAU)
            coherenceOk = NO;
        if (pxPoison != 0xFF112233U)
            partialSkippedUndamaged = NO;
    }
    check("cgs-at-least-one-slot-active", activeSlots >= 1);
    check("cgs-double-buffer-coherence", coherenceOk);
    check("cgs-partial-copy-skips-undamaged-pixel", partialSkippedUndamaged);

    // Replacing the backing even with NaN damage must force full commit damage and full copy.
    CGSBackingOwner *owner2 = [[CGSBackingOwner alloc] init];
    owner2->tag = 2;
    gObservedCommitCount = 0;
    gLastCommitDamage = CGRectNull;
    [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                         damage: CGRectMake(NAN, 0, 10, 10) opaque: YES owner: owner2];
    check("cgs-owner2-ready", waitFrameReady(cgsWin, display, 2.0));
    check("cgs-replace-with-nan-forces-full-commit-damage",
          gObservedCommitCount >= 1 && gLastCommitDamage.size.width == BW && gLastCommitDamage.size.height == BH);
    BOOL sawPoisonAfterReplace = NO;
    for (int s = 0; s < 2; s++) {
        BOOL hasBuf = NO;
        uint32_t px = 0;
        if (readSlotPixel(cgsWin, s, 2000, 1200, &px, &hasBuf) && hasBuf && px == 0xFFDEAD01U)
            sawPoisonAfterReplace = YES;
    }
    check("cgs-backing-replace-forces-full-copy", sawPoisonAfterReplace);

    double totalCopyCpuMs = 0.0;
    for (int i = 0; i < 40; i++) {
        waitFrameReady(cgsWin, display, 0.5);
        CGRect dmg = CGRectMake((i % 20) * 64, (i / 20) * 32, 64, 32);
        double t0 = now_ms();
        [cgsWin presentBackingBytes: pixels width: BW height: BH bytesPerRow: BW * 4
                             damage: dmg opaque: YES owner: owner2];
        totalCopyCpuMs += now_ms() - t0;
    }
    waitFrameReady(cgsWin, display, 0.5);
    printf("BENCH cgs-partial-present-40x2560x1440-cpu-ms=%.3f\n", totalCopyCpuMs);

    [cgsWin discardPresentedBacking];
    [cgsWin orderWindow: kCGSOrderOut relativeTo: nil];
    [owner1 release];
    [owner2 release];
    CGSReleaseWindow(CGSMainConnectionID(), [cgsWin windowId]);
    free(pixels);

    printf("SUMMARY failures=%d\n", failures);
    [pool drain];
    return failures == 0 ? 0 : 1;
}
