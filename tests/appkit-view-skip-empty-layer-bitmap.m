/*
 * Copyright (C) 2026 Darling Team
 * Copyright (C) 2026 Marco Rolappe
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Guest test: displayRectIgnoringOpacity: skips allocating a backing bitmap
// context via lockFocus/unlockFocus for (1) layer-backed views with
// wantsUpdateLayer == YES, and (2) plain layer-backed container views that
// inherit NSView's empty -drawRect: and have no layer.contents, or ones a client
// set, which stay (as observed on macOS 15.8.3), while still
// displaying subviews, honoring custom -lockFocus overrides, and drawing views
// that override -drawRect:.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

static CGImageRef makeImage(CGFloat r, CGFloat g, CGFloat b) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
            NULL, 20, 20, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(ctx, r, g, b, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 20, 20));
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return img;
}

static unsigned centerPixel(CALayer *layer) {
    CGImageRef image = (CGImageRef) [layer contents];
    if (image == NULL || CFGetTypeID(image) != CGImageGetTypeID())
        return 0;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    unsigned char rgba[4] = {0, 0, 0, 0};
    CGContextRef ctx = CGBitmapContextCreate(
            rgba, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(ctx,
                       CGRectMake(-(CGFloat) CGImageGetWidth(image) / 2,
                                  -(CGFloat) CGImageGetHeight(image) / 2,
                                  CGImageGetWidth(image),
                                  CGImageGetHeight(image)),
                       image);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return ((unsigned) rgba[0] << 24) | ((unsigned) rgba[1] << 16) |
           ((unsigned) rgba[2] << 8) | (unsigned) rgba[3];
}

static CGImageRef gRedImage;

@interface UpdateLayerTestView : NSView {
    int _lockFocusCalls;
    int _updateLayerCalls;
    int _drawRectCalls;
}
@property (readonly) int lockFocusCalls;
@property (readonly) int updateLayerCalls;
@property (readonly) int drawRectCalls;
@end

@implementation UpdateLayerTestView
@synthesize lockFocusCalls = _lockFocusCalls;
@synthesize updateLayerCalls = _updateLayerCalls;
@synthesize drawRectCalls = _drawRectCalls;

- (BOOL) wantsUpdateLayer {
    return YES;
}
- (void) lockFocus {
    _lockFocusCalls++;
    [super lockFocus];
}
- (void) updateLayer {
    _updateLayerCalls++;
    [[self layer] setContents: (id) gRedImage];
}
- (void) drawRect: (NSRect) rect {
    (void) rect;
    _drawRectCalls++;
}
@end

@interface CustomDrawTestView : NSView {
    int _drawRectCalls;
}
@property (readonly) int drawRectCalls;
@end

@implementation CustomDrawTestView
@synthesize drawRectCalls = _drawRectCalls;

- (void) drawRect: (NSRect) rect {
    (void) rect;
    _drawRectCalls++;
    [[NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1] set];
    NSRectFill([self bounds]);
}
@end

@interface LockFocusHookView : NSView {
    int _lockFocusCalls;
}
@property (readonly) int lockFocusCalls;
@end

@implementation LockFocusHookView
@synthesize lockFocusCalls = _lockFocusCalls;

- (void) lockFocus {
    _lockFocusCalls++;
    [super lockFocus];
}
@end

@interface SetUpGStateHookView : NSView {
    int _setUpGStateCalls;
}
@property (readonly) int setUpGStateCalls;
@end

@implementation SetUpGStateHookView
@synthesize setUpGStateCalls = _setUpGStateCalls;

- (void) setUpGState {
    _setUpGStateCalls++;
    [super setUpGState];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        gRedImage = makeImage(1, 0, 0);

        NSWindow *win = [[NSWindow alloc]
                initWithContentRect: NSMakeRect(100, 100, 320, 200)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO];
        [win setReleasedWhenClosed: NO];

        // Plain layer-backed container inheriting NSView's empty -drawRect:.
        NSView *container = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 320, 200)];
        [container setWantsLayer: YES];
        [win setContentView: container];

        // 1. Subview with wantsUpdateLayer == YES inside the plain container.
        UpdateLayerTestView *upd = [[UpdateLayerTestView alloc]
                initWithFrame: NSMakeRect(10, 10, 80, 60)];
        [upd setWantsLayer: YES];
        [container addSubview: upd];

        // 2. Subview with custom -drawRect: inside the plain container.
        CustomDrawTestView *custom = [[CustomDrawTestView alloc]
                initWithFrame: NSMakeRect(100, 10, 80, 60)];
        [custom setWantsLayer: YES];
        [container addSubview: custom];

        // 3. Subview inheriting -drawRect: but overriding -lockFocus.
        LockFocusHookView *hooked = [[LockFocusHookView alloc]
                initWithFrame: NSMakeRect(190, 10, 80, 60)];
        [hooked setWantsLayer: YES];
        [container addSubview: hooked];

        // 4. Subview inheriting -drawRect: but overriding -setUpGState.
        SetUpGStateHookView *gstateHooked = [[SetUpGStateHookView alloc]
                initWithFrame: NSMakeRect(190, 90, 80, 60)];
        [gstateHooked setWantsLayer: YES];
        [container addSubview: gstateHooked];

        // 5. Plain container view that already had non-nil layer.contents.
        NSView *prepopulated = [[NSView alloc] initWithFrame: NSMakeRect(10, 90, 80, 60)];
        [prepopulated setWantsLayer: YES];
        [[prepopulated layer] setContents: (id) gRedImage];
        [container addSubview: prepopulated];

        [win makeKeyAndOrderFront: nil];
        [win display];

        // Plain container: no backing bitmap created, needsDisplay cleared.
        CHECK([[container layer] contents] == nil,
              "plain layer-backed container leaves layer.contents nil");
        CHECK(![container needsDisplay],
              "plain layer-backed container clears needsDisplay");

        // wantsUpdateLayer view: updateLayer ran, lockFocus and drawRect did not.
        CHECK(upd.updateLayerCalls > 0, "wantsUpdateLayer view called updateLayer");
        CHECK(upd.drawRectCalls == 0, "wantsUpdateLayer view did not call drawRect:");
        CHECK(upd.lockFocusCalls == 0, "wantsUpdateLayer view skipped lockFocus");
        CHECK(centerPixel([upd layer]) == 0xFF0000FF,
              "wantsUpdateLayer view preserved red contents");

        // Custom drawRect subview inside skipped container still drew normally.
        CHECK(custom.drawRectCalls > 0, "custom drawRect subview drew");
        CHECK(centerPixel([custom layer]) == 0x00FF00FF,
              "custom drawRect subview produced green backing contents");

        // Subclass overriding -lockFocus or -setUpGState was not skipped.
        CHECK(hooked.lockFocusCalls > 0,
              "subclass overriding -lockFocus still ran lockFocus");
        CHECK(gstateHooked.setUpGStateCalls > 0,
              "subclass overriding -setUpGState still ran setUpGState");

        // A plain view keeps the contents a client set, as on macOS.
        CHECK([[prepopulated layer] contents] == (id) gRedImage,
              "prepopulated plain backing layer keeps the client's contents");

        // Redisplaying container again keeps layer.contents nil.
        [container setNeedsDisplay: YES];
        [win displayIfNeeded];
        CHECK([[container layer] contents] == nil,
              "plain container still has nil contents after redisplay");

        // Root contentView with wantsUpdateLayer == YES also skips lockFocus.
        NSWindow *updWin = [[NSWindow alloc]
                initWithContentRect: NSMakeRect(140, 140, 200, 120)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO];
        [updWin setReleasedWhenClosed: NO];
        UpdateLayerTestView *rootUpd = [[UpdateLayerTestView alloc]
                initWithFrame: NSMakeRect(0, 0, 200, 120)];
        [rootUpd setWantsLayer: YES];
        [updWin setContentView: rootUpd];
        [updWin makeKeyAndOrderFront: nil];
        [updWin display];
        CHECK(rootUpd.updateLayerCalls > 0, "root wantsUpdateLayer called updateLayer");
        CHECK(rootUpd.lockFocusCalls == 0, "root wantsUpdateLayer skipped lockFocus");
        CHECK(centerPixel([rootUpd layer]) == 0xFF0000FF,
              "root wantsUpdateLayer preserved red contents");
        [updWin orderOut: nil];
        [updWin close];
        [rootUpd release];
        [updWin release];

        [win orderOut: nil];
        [win close];
        [prepopulated release];
        [gstateHooked release];
        [hooked release];
        [custom release];
        [upd release];
        [container release];
        [win release];
        CGImageRelease(gRedImage);
    }

    if (failures != 0) {
        fprintf(stderr, "FAILED: %d check(s) failed\n", failures);
        return 1;
    }
    printf("PASS: appkit-view-skip-empty-layer-bitmap\n");
    return 0;
}
