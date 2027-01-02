// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Verifies:
//   1. NSVisualEffectView draws distinct material colors (ContentBackground/HeaderView use
//      controlBackgroundColor, UnderPageBackground is translucent and non-opaque, dark
//      materials draw opaque dark), invalidates display on setMaterial:, and preserves
//      maskImage alpha cutouts.
//   2. NSBox with boxType == NSBoxSeparator reports a 1pt intrinsic thickness along its
//      minor axis, invalidates on separator type/orientation changes, lays out at 1pt
//      height under Auto Layout when constrained only on leading/trailing/bottom, and
//      draws visible hairline divider pixels.
// Prints PASS/FAIL lines and exits non-zero on failure.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static NSColor *samplePointRGB(NSView *view, CGFloat fx, CGFloat fy) {
    NSRect b = [view bounds];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: b];
    [view cacheDisplayInRect: b toBitmapImageRep: rep];
    NSInteger x = (NSInteger) ([rep pixelsWide] * fx);
    NSInteger y = (NSInteger) ([rep pixelsHigh] * fy);
    if (x >= [rep pixelsWide]) x = [rep pixelsWide] - 1;
    if (y >= [rep pixelsHigh]) y = [rep pixelsHigh] - 1;
    return [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
}

static NSColor *sampleCenterRGB(NSView *view) {
    return samplePointRGB(view, 0.5, 0.5);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. NSVisualEffectView material rendering, opacity, invalidation, and maskImage cutout.
        NSVisualEffectView *vev = [[[NSVisualEffectView alloc] initWithFrame: NSMakeRect(0, 0, 60, 60)] autorelease];
        [vev setMaterial: NSVisualEffectMaterialWindowBackground];
        NSColor *winCol = sampleCenterRGB(vev);
        expect([vev isOpaque] && [winCol redComponent] > 0.85 && [winCol redComponent] < 0.96 && [winCol alphaComponent] > 0.99,
               [NSString stringWithFormat: @"WindowBackground is opaque light gray (~0.925), got (%.3f,%.3f,%.3f,%.3f)",
                                           [winCol redComponent], [winCol greenComponent], [winCol blueComponent], [winCol alphaComponent]]);

        [vev setNeedsDisplay: NO];
        [vev setMaterial: NSVisualEffectMaterialContentBackground];
        expect([vev needsDisplay], @"setMaterial: marks view needsDisplay when material changes");
        NSColor *contentCol = sampleCenterRGB(vev);
        expect([vev isOpaque] && [contentCol redComponent] > 0.98 && [contentCol greenComponent] > 0.98 &&
                       [contentCol blueComponent] > 0.98 && [contentCol alphaComponent] > 0.99,
               [NSString stringWithFormat: @"ContentBackground is opaque white, got (%.3f,%.3f,%.3f,%.3f)",
                                           [contentCol redComponent], [contentCol greenComponent], [contentCol blueComponent], [contentCol alphaComponent]]);

        [vev setMaterial: NSVisualEffectMaterialHeaderView];
        NSColor *hdrCol = sampleCenterRGB(vev);
        expect([vev isOpaque] && [hdrCol redComponent] > 0.98 && [hdrCol alphaComponent] > 0.99,
               [NSString stringWithFormat: @"HeaderView is opaque white, got (%.3f,%.3f,%.3f)",
                                           [hdrCol redComponent], [hdrCol greenComponent], [hdrCol blueComponent]]);

        [vev setMaterial: NSVisualEffectMaterialUnderPageBackground];
        NSColor *underCol = sampleCenterRGB(vev);
        expect(![vev isOpaque] && [underCol alphaComponent] > 0.8 && [underCol alphaComponent] < 0.95,
               [NSString stringWithFormat: @"UnderPageBackground is non-opaque translucent (alpha=%.3f)",
                                           [underCol alphaComponent]]);

        NSVisualEffectMaterial darkMats[] = {
            NSVisualEffectMaterialDark,
            NSVisualEffectMaterialUltraDark,
            NSVisualEffectMaterialHUDWindow,
            NSVisualEffectMaterialFullScreenUI,
        };
        for (size_t i = 0; i < sizeof(darkMats) / sizeof(darkMats[0]); i++) {
            [vev setMaterial: darkMats[i]];
            NSColor *dc = sampleCenterRGB(vev);
            expect([vev isOpaque] && [dc redComponent] < 0.25 && [dc greenComponent] < 0.25 &&
                           [dc blueComponent] < 0.25 && [dc alphaComponent] > 0.99,
                   [NSString stringWithFormat: @"dark material %ld draws opaque dark fill (%.3f,%.3f,%.3f,%.3f)",
                                               (long) darkMats[i], [dc redComponent], [dc greenComponent], [dc blueComponent], [dc alphaComponent]]);
        }

        // maskImage cutout preserved with ContentBackground material.
        NSImage *mask = [[[NSImage alloc] initWithSize: NSMakeSize(60, 60)] autorelease];
        [mask lockFocus];
        [[NSColor blackColor] setFill];
        [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(0, 0, 60, 60)] fill];
        [mask unlockFocus];
        [vev setMaterial: NSVisualEffectMaterialContentBackground];
        [vev setMaskImage: mask];
        NSColor *corner = samplePointRGB(vev, 0.02, 0.02);
        NSColor *mid = sampleCenterRGB(vev);
        expect(![vev isOpaque] && [corner alphaComponent] < 0.05 && [mid redComponent] > 0.98 && [mid alphaComponent] > 0.99,
               [NSString stringWithFormat: @"maskImage cuts out corner (a=%.3f) while center stays white (r=%.3f,a=%.3f)",
                                           [corner alphaComponent], [mid redComponent], [mid alphaComponent]]);

        // 2. NSBoxSeparator intrinsicContentSize, orientation flip, and Auto Layout sizing.
        NSBox *plainBox = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
        NSSize plainIcs = [plainBox intrinsicContentSize];
        expect(plainIcs.width == NSViewNoIntrinsicMetric && plainIcs.height == NSViewNoIntrinsicMetric,
               [NSString stringWithFormat: @"NSBoxPrimary intrinsicContentSize is (-1,-1), got (%g,%g)",
                                           plainIcs.width, plainIcs.height]);

        NSBox *hSep = [[[NSBox alloc] initWithFrame: NSZeroRect] autorelease];
        [hSep setBoxType: NSBoxSeparator];
        NSSize hIcs = [hSep intrinsicContentSize];
        expect(hIcs.width == NSViewNoIntrinsicMetric && fabs(hIcs.height - 1.0) < 0.01,
               [NSString stringWithFormat: @"horizontal NSBoxSeparator intrinsicContentSize is (-1,1), got (%g,%g)",
                                           hIcs.width, hIcs.height]);

        [hSep setFrameSize: NSMakeSize(1, 80)];
        NSSize flippedV = [hSep intrinsicContentSize];
        expect(fabs(flippedV.width - 1.0) < 0.01 && flippedV.height == NSViewNoIntrinsicMetric,
               [NSString stringWithFormat: @"resizing separator to vertical updates intrinsicContentSize to (1,-1), got (%g,%g)",
                                           flippedV.width, flippedV.height]);

        // Auto Layout row with separator constrained only on leading/trailing/bottom (Mail ComposeHeaderRowView pattern).
        NSView *row = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 33)] autorelease];
        NSBox *autoSep = [[[NSBox alloc] initWithFrame: NSZeroRect] autorelease];
        [autoSep setBoxType: NSBoxSeparator];
        [autoSep setTranslatesAutoresizingMaskIntoConstraints: NO];
        [row addSubview: autoSep];
        [NSLayoutConstraint activateConstraints: @[
            [[autoSep leadingAnchor] constraintEqualToAnchor: [row leadingAnchor] constant: 24],
            [[autoSep trailingAnchor] constraintEqualToAnchor: [row trailingAnchor]],
            [[autoSep bottomAnchor] constraintEqualToAnchor: [row bottomAnchor]],
        ]];
        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 33)
                                                    styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO];
        [win setReleasedWhenClosed: NO];
        [win setContentView: row];
        [win layoutIfNeeded];

        NSRect sf = [autoSep frame];
        expect(fabs(sf.origin.x - 24) < 1 && fabs(sf.size.width - 376) < 1 && fabs(sf.size.height - 1) < 0.1,
               [NSString stringWithFormat: @"Auto Layout NSBoxSeparator lays out at (24,0 376x1), got %@",
                                           NSStringFromRect(sf)]);

        NSBitmapImageRep *sepRep = [autoSep bitmapImageRepForCachingDisplayInRect: [autoSep bounds]];
        [autoSep cacheDisplayInRect: [autoSep bounds] toBitmapImageRep: sepRep];
        CGFloat sepAlpha = [[sepRep colorAtX: [sepRep pixelsWide] / 2 y: [sepRep pixelsHigh] / 2] alphaComponent];
        expect(sepAlpha > 0.05,
               [NSString stringWithFormat: @"1pt Auto Layout NSBoxSeparator draws visible pixels (alpha=%.3f)", sepAlpha]);

        [autoSep setBoxType: NSBoxCustom];
        NSSize afterIcs = [autoSep intrinsicContentSize];
        expect(afterIcs.width == NSViewNoIntrinsicMetric && afterIcs.height == NSViewNoIntrinsicMetric,
               [NSString stringWithFormat: @"switching NSBoxSeparator to NSBoxCustom restores (-1,-1), got (%g,%g)",
                                           afterIcs.width, afterIcs.height]);

        [win close];
        [win release];
    }

    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS appkit-visual-effect-material-and-box-separator\n");
    return 0;
}
