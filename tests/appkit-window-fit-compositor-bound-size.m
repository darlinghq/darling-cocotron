/*
 Copyright (C) 2026 Darling Contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// Regression test for -[NSWindow _fitContentSizeToConstraints] on compositor-bound windows
// (fullscreen, maximized, and Wayland resizable tiled windows).
//
// Modes:
//   (no args)                 Offline unit checks (no display required):
//                             1. Floating window grows to satisfy required content constraints.
//                             2. Fullscreen window keeps its frame and fits after leaving fullscreen.
//                             3. Platform window reporting -hasCompositorBoundSize == YES keeps its
//                                frame without calling -setFrame:, and fits as soon as it returns NO.
//   --wayland <dir> [secs]    Live Wayland/Sway tiled check driven by appkit-window-fit-compositor-bound-size.sh.
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

#define CHECK(cond, ...) do { \
    if (cond) { printf("PASS: "); } else { printf("FAIL: "); failures++; } \
    printf(__VA_ARGS__); printf("\n"); \
} while (0)

@interface StubBoundPlatformWindow : NSObject {
    BOOL _bound;
    int _setFrameCount;
}
@property(assign) BOOL bound;
@property(readonly) int setFrameCount;
@end

@implementation StubBoundPlatformWindow
@synthesize bound = _bound;
@synthesize setFrameCount = _setFrameCount;

- (BOOL) hasCompositorBoundSize {
    return _bound;
}

- (BOOL) isMiniaturized { return NO; }
- (BOOL) isOccluded { return NO; }
- (BOOL) isFullScreen { return NO; }
- (NSUInteger) styleMask { return NSWindowStyleMaskTitled | NSWindowStyleMaskResizable; }

- (void) setFrame: (NSRect) frame {
    (void) frame;
    _setFrameCount++;
}

- (void) sizeLimitsChanged {}
- (void) flushBuffer {}
- (void) setDelegate: (id) delegate { (void) delegate; }
- (void) invalidate {}
@end

@interface TestBoundWindow : NSWindow
- (void) installStubPlatformWindow: (id) stub;
@end

@implementation TestBoundWindow
- (void) installStubPlatformWindow: (id) stub {
    _platformWindow = (CGWindow *) stub;
}
@end

static NSView *addRequiredMinSize(NSWindow *w, CGFloat minW, CGFloat minH) {
    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *content = [w contentView];
    [content addSubview: child];
    [NSLayoutConstraint activateConstraints: @[
        [[child leadingAnchor] constraintEqualToAnchor: [content leadingAnchor]],
        [[child trailingAnchor] constraintEqualToAnchor: [content trailingAnchor]],
        [[child topAnchor] constraintEqualToAnchor: [content topAnchor]],
        [[child bottomAnchor] constraintEqualToAnchor: [content bottomAnchor]],
        [[child widthAnchor] constraintGreaterThanOrEqualToConstant: minW],
        [[child heightAnchor] constraintGreaterThanOrEqualToConstant: minH],
    ]];
    return child;
}

static int runOfflineChecks(void) {
    [NSApplication sharedApplication];

    // 1. Floating window fits its content constraints.
    NSWindow *floating = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                     styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
    [floating setReleasedWhenClosed: NO];
    addRequiredMinSize(floating, 760, 420);
    [floating layoutIfNeeded];
    NSSize floatSize = [floating contentRectForFrameRect: [floating frame]].size;
    CHECK(fabs(floatSize.width - 760) < 1.0 && fabs(floatSize.height - 420) < 1.0,
          "floating window grows to required constraints (%gx%g, expected 760x420)",
          floatSize.width, floatSize.height);
    [floating close];
    [floating release];

    // 2. Fullscreen window does not grow past its fullscreen frame during constraint layout,
    //    and once fullscreen ends, constraint fitting resumes.
    NSWindow *fs = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 350)
                                               styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable |
                                                          NSWindowStyleMaskFullScreen
                                                 backing: NSBackingStoreBuffered
                                                   defer: NO];
    [fs setReleasedWhenClosed: NO];
    addRequiredMinSize(fs, 820, 460);
    [fs layoutIfNeeded];
    NSSize fsSize = [fs contentRectForFrameRect: [fs frame]].size;
    CHECK(fabs(fsSize.width - 500) < 1.0 && fabs(fsSize.height - 350) < 1.0,
          "fullscreen window keeps frame during layoutIfNeeded (%gx%g, expected 500x350)",
          fsSize.width, fsSize.height);

    [fs setStyleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable];
    [fs layoutIfNeeded];
    NSSize afterFs = [fs contentRectForFrameRect: [fs frame]].size;
    CHECK(fabs(afterFs.width - 820) < 1.0 && fabs(afterFs.height - 460) < 1.0,
          "window fits constraints after leaving fullscreen (%gx%g, expected 820x460)",
          afterFs.width, afterFs.height);
    [fs close];
    [fs release];

    // 3. Platform window reporting -hasCompositorBoundSize == YES keeps its frame during
    //    repeated layoutIfNeeded passes (fails before fix: grows to 820x460), and fits as
    //    soon as -hasCompositorBoundSize flips to NO without invalidating constraints.
    TestBoundWindow *boundWin = [[TestBoundWindow alloc]
            initWithContentRect: NSMakeRect(0, 0, 500, 350)
                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                        backing: NSBackingStoreBuffered
                          defer: NO];
    [boundWin setReleasedWhenClosed: NO];
    StubBoundPlatformWindow *stub = [[StubBoundPlatformWindow alloc] init];
    [stub setBound: YES];
    [boundWin installStubPlatformWindow: stub];
    addRequiredMinSize(boundWin, 820, 460);
    [boundWin layoutIfNeeded];
    [boundWin layoutIfNeeded];
    NSSize boundSize = [boundWin contentRectForFrameRect: [boundWin frame]].size;
    CHECK(fabs(boundSize.width - 500) < 1.0 && fabs(boundSize.height - 350) < 1.0 &&
          [stub setFrameCount] == 0,
          "compositor-bound window keeps frame without platform setFrame (%gx%g, setFrame=%d, expected 500x350, 0)",
          boundSize.width, boundSize.height, [stub setFrameCount]);

    [stub setBound: NO];
    [boundWin layoutIfNeeded];
    NSSize unboundSize = [boundWin contentRectForFrameRect: [boundWin frame]].size;
    CHECK(fabs(unboundSize.width - 820) < 1.0 && fabs(unboundSize.height - 460) < 1.0,
          "window fits constraints once no longer compositor-bound (%gx%g, expected 820x460)",
          unboundSize.width, unboundSize.height);
    [boundWin installStubPlatformWindow: nil];
    [boundWin close];
    [boundWin release];
    [stub release];

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}

static int runWaylandMode(const char *dirPath, double seconds, CGFloat minWidth) {
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    TestIgnoreArgumentWords();
    [NSApp finishLaunching];

    NSString *dir = [NSString stringWithUTF8String: dirPath];
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 200, 400, 300)
                                              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                         NSWindowStyleMaskResizable
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setTitle: @"fit-win"];
    [w setReleasedWhenClosed: NO];
    NSView *child = addRequiredMinSize(w, minWidth, 300);
    [w orderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    printf("READY\n");

    NSSize last = NSZeroSize;
    BOOL ranGo = NO, ranFloat = NO;
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            NSEvent *e = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
            if (e != nil)
                [NSApp sendEvent: e];
            NSSize sz = [w frame].size;
            if (!NSEqualSizes(sz, last)) {
                last = sz;
                printf("frame %g %g\n", sz.width, sz.height);
            }
            if (!ranGo && [[NSFileManager defaultManager] fileExistsAtPath: [dir stringByAppendingString: @"/go"]]) {
                ranGo = YES;
                // Trigger multiple constraint/layout/display passes (more than the once-only
                // _refusedSize guard in WaylandWindow -setFrame:).
                for (int i = 0; i < 4; i++) {
                    [child setNeedsUpdateConstraints: YES];
                    [w layoutIfNeeded];
                    [w displayIfNeeded];
                    NSEvent *ev = [NSApp nextEventMatchingMask: NSEventMaskAny
                                                     untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                                        inMode: NSDefaultRunLoopMode
                                                       dequeue: YES];
                    if (ev != nil)
                        [NSApp sendEvent: ev];
                    NSSize cur = [w frame].size;
                    if (!NSEqualSizes(cur, last)) {
                        last = cur;
                        printf("frame %g %g\n", cur.width, cur.height);
                    }
                }
                NSSize after = [w frame].size;
                printf("AFTER_GO %g %g\n", after.width, after.height);
            }
            if (!ranFloat && [[NSFileManager defaultManager] fileExistsAtPath: [dir stringByAppendingString: @"/float"]]) {
                ranFloat = YES;
                [child setNeedsUpdateConstraints: YES];
                [w layoutIfNeeded];
                [w displayIfNeeded];
                NSSize after = [w frame].size;
                printf("AFTER_FLOAT %g %g\n", after.width, after.height);
            }
            if ([[NSFileManager defaultManager] fileExistsAtPath: [dir stringByAppendingString: @"/done"]])
                break;
        }
    }
    [w close];
    [w release];
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc >= 3 && strcmp(argv[1], "--wayland") == 0) {
            double secs = argc > 3 ? atof(argv[3]) : 60.0;
            CGFloat minW = argc > 4 ? atof(argv[4]) : 1400.0;
            return runWaylandMode(argv[2], secs, minW);
        }
        return runOfflineChecks();
    }
}
