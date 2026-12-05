// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Developers
// Build with -framework Foundation -framework CoreGraphics (omit -framework AppKit; --appkit loads it via dlopen).
#import <AppKit/AppKit.h>
#include <CoreGraphics/CoreGraphics.h>
#import <CoreGraphics/CGSWindow.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
@interface NSObject (CGSTestInit) - (id) initWithConnectionID: (int) cid; @end

static int failures;
#define CHECK(cond, msg) do { if (cond) printf("PASS: %s\n", msg); else { printf("FAIL: %s\n", msg); failures++; } } while (0)
#define MAX_EVENTS 32
static CGSToplevelEvent heard[MAX_EVENTS];
static int heardCount, popupConfigured, mainThreadOnly = 1;
static CGSToplevelConfigure popupConfig;

static void recordMain(CGSWindow *w, const CGSToplevelEvent *e, void *info) {
    (void) w; (void) info;
    if (![NSThread isMainThread]) mainThreadOnly = 0;
    if (heardCount < MAX_EVENTS) heard[heardCount++] = *e;
}
static void recordPopup(CGSWindow *w, const CGSToplevelEvent *e, void *info) {
    (void) w; (void) info;
    if (![NSThread isMainThread]) mainThreadOnly = 0;
    if (e->kind == kCGSToplevelEventConfigured) { popupConfig = e->configure; popupConfigured = 1; }
}
static void pumpUntil(int (^done)(void), double seconds) {
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + seconds;
    while (!done() && CFAbsoluteTimeGetCurrent() < deadline)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
}
static int hasSync(const char *dir, const char *name) {
    char path[512];
    snprintf(path, sizeof(path), "%s/%s", dir, name);
    return access(path, F_OK) == 0;
}
static void touchSync(const char *dir, const char *name) {
    char path[512];
    snprintf(path, sizeof(path), "%s/%s", dir, name);
    int fd = open(path, O_CREAT | O_WRONLY, 0600);
    if (fd >= 0) close(fd);
}
static int waitUnblock(const char *syncDir) {
    for (int i = 0; i < 600 && !hasSync(syncDir, "unblock"); i++) usleep(10000);
    return hasSync(syncDir, "unblock");
}

static int runAppKit(const char *syncDir) {
    if (!dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_NOW)) { printf("SKIP: AppKit unavailable\n"); return 0; }
    Class appCls = NSClassFromString(@"NSApplication"), winCls = NSClassFromString(@"NSWindow");
    NSApplication *app = [appCls sharedApplication];
    [app setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *win = [[winCls alloc] initWithContentRect: NSMakeRect(0, 0, 320, 240)
                                              styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [app finishLaunching];
    [win makeKeyAndOrderFront: nil];
    [app activateIgnoringOtherApps: YES];
    pumpUntil(^int { return hasSync(syncDir, "configured"); }, 2.0);
    CHECK(hasSync(syncDir, "configured"), "AppKit initial configure acknowledged before stall");
    touchSync(syncDir, "stalled");
    CHECK(waitUnblock(syncDir), "AppKit answered ping while main thread stalled");
    pumpUntil(^int { return [win frame].size.width > 400 && [win frame].size.height > 300; }, 2.0);
    CHECK([win frame].size.width > 400 && [win frame].size.height > 300, "AppKit window applied queued configure after stall");
    NSWindow *popup = [[winCls alloc] initWithContentRect: NSMakeRect(10, 20, 120, 80)
                                                styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: YES];
    [popup setLevel: NSPopUpMenuWindowLevel];
    [win addChildWindow: popup ordered: NSWindowAbove];
    [popup orderFront: nil];
    pumpUntil(^int { return hasSync(syncDir, "popup_acked"); }, 2.0);
    CHECK(hasSync(syncDir, "popup_acked"), "AppKit child popup acknowledged configure on default queue");
    [popup close]; [win close];
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
    printf("RESULT failures=%d\n", failures); fflush(stdout);
    return failures != 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && strcmp(argv[2], "--appkit") == 0) return runAppKit(argv[1]);
        if (argc != 2) return 2;
        const char *syncDir = argv[1];
        CHECK(NSClassFromString(@"NSApplication") == nil, "AppKit not loaded in CoreGraphics-only phase");
        CGSWindow *(*newToplevel)(const CGSToplevelAttributes *) = dlsym(RTLD_DEFAULT, "_CGSNewToplevelWindow");
        if (!newToplevel) { printf("FAIL: _CGSNewToplevelWindow missing\n"); return 1; }
        CGSToplevelAttributes attrs = {CGRectMake(100, 100, 320, 240), false, false};
        CGSWindow *window = newToplevel(&attrs);
        if (window == nil) { printf("SKIP: no toplevel window support\n"); return 0; }
        [window setToplevelEventProc: recordMain info: NULL];
        CGSToplevelHints hints = {kCGSToplevelKindNormal, true, true, false, nil};
        [window setToplevelHints: &hints];
        CHECK([window orderWindow: kCGSOrderIn relativeTo: nil] == 0, "toplevel ordered in");
        pumpUntil(^int {
            for (int i = 0; i < heardCount; i++) if (heard[i].kind == kCGSToplevelEventConfigured) return 1;
            return 0;
        }, 2.0);
        CHECK(heardCount >= 2, "initial configure arrived before stall");

        heardCount = 0;
        touchSync(syncDir, "stalled");
        CHECK(waitUnblock(syncDir), "compositor received pong while main thread stalled");
        CHECK(heardCount == 0, "no xdg_surface events dispatched on the ping thread during stall");
        pumpUntil(^int {
            for (int i = 0; i < heardCount; i++)
                if (heard[i].kind == kCGSToplevelEventConfigured && heard[i].configure.width == 480) return 1;
            return 0;
        }, 2.0);
        int got480 = 0;
        for (int i = 0; i < heardCount; i++)
            if (heard[i].kind == kCGSToplevelEventConfigured && heard[i].configure.width == 480 &&
                heard[i].configure.height == 360 && heard[i].configure.activated) got480 = 1;
        CHECK(got480, "queued toplevel configure delivered on main run loop after stall");

        CGSToplevelAttributes popAttrs = {CGRectMake(110, 120, 120, 80), false, false};
        CGSWindow *popup = newToplevel(&popAttrs);
        [popup setToplevelEventProc: recordPopup info: NULL];
        CGSToplevelHints popHints = {kCGSToplevelKindPopupMenu, false, false, true, window};
        [popup setToplevelHints: &popHints];
        CHECK([popup orderWindow: kCGSOrderIn relativeTo: nil] == 0, "popup ordered in");
        pumpUntil(^int { return popupConfigured; }, 2.0);
        CHECK(popupConfigured && popupConfig.width == 120 && popupConfig.height == 80, "popup configure on default queue");
        CHECK(mainThreadOnly, "all window events ran on the main thread");

        [popup orderWindow: kCGSOrderOut relativeTo: nil];
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        id extra = [[NSClassFromString(@"CGSConnectionWayland") alloc] initWithConnectionID: 77];
        CHECK(extra != nil, "transient CGSConnectionWayland initialized for teardown check");
        [extra release];
        printf("RESULT failures=%d\n", failures);
        fflush(stdout);
        return failures != 0;
    }
}
