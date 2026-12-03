// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Regression tests for large/extra-large rounded push button metrics,
// NSImageOnly toggle sizing, button contentView vertical centering inside
// alignmentRectForFrame:, white title rendering on rounded and automatic (0)
// default/accented/tinted push buttons, and control-event dispatch.
//
// No display needed. No ARC.

#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond);    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface NSButton (ButtonMetricsEventsTestPrivate)
- (NSView *) contentView;
- (void) setContentView: (NSView *) view;
- (void) addTarget: (id) target action: (SEL) action forControlEvents: (NSUInteger) events;
- (void) removeTarget: (id) target action: (SEL) action forControlEvents: (NSUInteger) events;
- (void) _sendActionsForControlEvents: (NSUInteger) events;
- (NSUInteger) _darlingTargetActionCountForControlEvents: (NSUInteger) events;
@end

@interface NSView (ButtonMetricsArtworkTestPrivate)
- (BOOL) _getIntrinsicArtworkSize: (NSSize *) artwork
              alignmentRectInsets: (NSEdgeInsets *) alignment
               idealContentInsets: (NSEdgeInsets *) ideal
                 maxContentInsets: (NSEdgeInsets *) maximum;
@end

@interface EventSink : NSObject {
  @public
    int _primaryCount;
    int _touchUpCount;
    int _valueChangedCount;
}
- (void) primaryFired: (id) sender;
- (void) touchUpFired: (id) sender;
- (void) valueChangedFired: (id) sender;
@end

@implementation EventSink
- (void) primaryFired: (id) sender { _primaryCount++; }
- (void) touchUpFired: (id) sender { _touchUpCount++; }
- (void) valueChangedFired: (id) sender { _valueChangedCount++; }
@end

@interface TestKeyWindow : NSWindow
@end

@implementation TestKeyWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end

static BOOL edgesEqual(NSEdgeInsets a, NSEdgeInsets b) {
    return a.top == b.top && a.left == b.left && a.bottom == b.bottom && a.right == b.right;
}

static void testLargePushButtonMetricsAndArtwork(void) {
    struct {
        NSControlSize size;
        CGFloat height;
        CGFloat artWidth;
        CGFloat padH;
        CGFloat padV;
    } cases[] = {
        {NSControlSizeRegular, 21, 28, 10, 3},
        {NSControlSizeSmall, 18, 22, 8, 2},
        {NSControlSizeMini, 15, 18, 6, 1},
        {NSControlSizeLarge, 28, 32, 12, 6},
        {NSControlSizeExtraLarge, 36, 36, 14, 8},
    };

    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 60)];
        [b setBezelStyle: NSBezelStyleRounded];
        [b setTitle: @"Action"];
        [[b cell] setControlSize: cases[i].size];
        [b setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: cases[i].size]]];

        NSSize intrinsic = [b intrinsicContentSize];
        CHECK(intrinsic.height == cases[i].height);

        NSSize fitSmall = [b sizeThatFits: NSMakeSize(200, 4)];
        NSEdgeInsets insets = [b alignmentRectInsets];
        CHECK(fitSmall.height >= cases[i].height + insets.top + insets.bottom);

        NSSize art = NSZeroSize;
        NSEdgeInsets align = NSEdgeInsetsMake(-1, -1, -1, -1);
        NSEdgeInsets ideal = NSEdgeInsetsMake(-1, -1, -1, -1);
        NSEdgeInsets maxInsets = NSEdgeInsetsMake(-1, -1, -1, -1);
        BOOL ok = [b _getIntrinsicArtworkSize: &art
                          alignmentRectInsets: &align
                           idealContentInsets: &ideal
                             maxContentInsets: &maxInsets];
        CHECK(ok);
        CHECK(art.width == cases[i].artWidth && art.height == cases[i].height);
        CHECK(edgesEqual(align, insets));
        CHECK(edgesEqual(ideal, NSEdgeInsetsMake(cases[i].padV, cases[i].padH, cases[i].padV, cases[i].padH)));
        CHECK(edgesEqual(maxInsets, ideal));
        CHECK([b _getIntrinsicArtworkSize: NULL alignmentRectInsets: NULL idealContentInsets: NULL maxContentInsets: NULL]);
        [b release];
    }

    // Plain NSView and borderless button delegate to base zero artwork metrics.
    NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)];
    NSSize plainArt = NSMakeSize(9, 9);
    NSEdgeInsets plainIdeal = NSEdgeInsetsMake(5, 5, 5, 5);
    CHECK([plain _getIntrinsicArtworkSize: &plainArt
                      alignmentRectInsets: NULL
                       idealContentInsets: &plainIdeal
                         maxContentInsets: NULL]);
    CHECK(plainArt.width == 0 && plainArt.height == 0);
    CHECK(edgesEqual(plainIdeal, NSEdgeInsetsMake(0, 0, 0, 0)));
    [plain release];

    NSButton *borderless = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)];
    [borderless setBordered: NO];
    [borderless setBezelStyle: NSBezelStyleRounded];
    NSSize bArt = NSMakeSize(9, 9);
    CHECK([borderless _getIntrinsicArtworkSize: &bArt
                           alignmentRectInsets: NULL
                            idealContentInsets: NULL
                              maxContentInsets: NULL]);
    CHECK(bArt.width == 0 && bArt.height == 0);
    [borderless release];
}

static void testToggleImageOnlySizing(void) {
    NSControlSize sizes[3] = {NSControlSizeRegular, NSControlSizeSmall, NSControlSizeMini};
    const CGFloat expected[3] = {14, 12, 10};

    for (int isRadio = 0; isRadio < 2; isRadio++) {
        for (int s = 0; s < 3; s++) {
            NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)];
            [b setButtonType: isRadio ? NSButtonTypeRadio : NSButtonTypeSwitch];
            [b setImagePosition: NSImageOnly];
            [[b cell] setControlSize: sizes[s]];

            NSSize cellSize = [[b cell] cellSize];
            NSSize intrinsic = [b intrinsicContentSize];
            CHECK(cellSize.width == expected[s] && cellSize.height == expected[s]);
            CHECK(intrinsic.width == expected[s] && intrinsic.height == expected[s]);
            [b release];
        }
    }
}

static void testContentViewCenteringAndSizing(void) {
    NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 60)];
    [b setBezelStyle: NSBezelStyleRounded];
    [[b cell] setControlSize: NSControlSizeLarge];

    NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 14)];
    [b setContentView: content];
    CHECK([b contentView] == content && [content superview] == b);

    NSSize intrinsic = [b intrinsicContentSize];
    CHECK(intrinsic.width == 78 && intrinsic.height == 28);

    [b sizeToFit];
    NSEdgeInsets insets = [b alignmentRectInsets];
    CHECK([b frame].size.width == 78 + insets.left + insets.right);
    CHECK([b frame].size.height == 28 + insets.top + insets.bottom);

    [b setFrameSize: NSMakeSize(120, 50)];
    [b setNeedsLayout: YES];
    [b layoutSubtreeIfNeeded];

    NSRect alignRect = [b alignmentRectForFrame: [b bounds]];
    NSRect cf = [content frame];
    CGFloat expectedY = NSMinY(alignRect) + floor((NSHeight(alignRect) - 14.0) * 0.5);
    CHECK(cf.origin.x == NSMinX(alignRect));
    CHECK(cf.origin.y == expectedY);
    CHECK(cf.size.width == NSWidth(alignRect));
    CHECK(cf.size.height == 14);

    NSView *replacement = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 10)];
    [b setContentView: replacement];
    CHECK([content superview] == nil && [b contentView] == replacement);
    [replacement removeFromSuperview];
    CHECK([b contentView] == nil && [b intrinsicContentSize].height == 28);
    [b setContentView: nil];
    CHECK([b contentView] == nil);

    [replacement release];
    [content release];
    [b release];
}

static BOOL bitmapHasInk(NSBitmapImageRep *rep, BOOL white) {
    for (NSInteger y = 4; y < [rep pixelsHigh] - 4; y++) {
        for (NSInteger x = 14; x < [rep pixelsWide] - 14; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if ([c alphaComponent] <= 0.9)
                continue;
            if (white ? ([c redComponent] > 0.85 && [c greenComponent] > 0.85 && [c blueComponent] > 0.85)
                      : ([c redComponent] < 0.25 && [c greenComponent] < 0.25 && [c blueComponent] < 0.25))
                return YES;
        }
    }
    return NO;
}

static void testWhitePushButtonTitles(void) {
    NSWindow *win = [[TestKeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 120)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];

    // 1. Default button with NSBezelStyleRounded renders white title ink on blue bezel.
    NSButton *roundedDefault = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 100, 32)];
    [[win contentView] addSubview: roundedDefault];
    [roundedDefault setBezelStyle: NSBezelStyleRounded];
    [roundedDefault setTitle: @"MMMM"];
    [roundedDefault setKeyEquivalent: @"\r"];
    NSBitmapImageRep *rep = [roundedDefault bitmapImageRepForCachingDisplayInRect: [roundedDefault bounds]];
    [roundedDefault cacheDisplayInRect: [roundedDefault bounds] toBitmapImageRep: rep];
    CHECK(bitmapHasInk(rep, YES));
    [roundedDefault removeFromSuperview];
    [roundedDefault release];

    // 2. Primary accented button with NSBezelStyleAutomatic (0) renders white title ink.
    NSButton *autoAccented = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 100, 32)];
    [[win contentView] addSubview: autoAccented];
    [autoAccented setBezelStyle: (NSBezelStyle) 0];
    [autoAccented setTitle: @"MMMM"];
    [autoAccented setTintProminence: NSTintProminencePrimary];
    rep = [autoAccented bitmapImageRepForCachingDisplayInRect: [autoAccented bounds]];
    [autoAccented cacheDisplayInRect: [autoAccented bounds] toBitmapImageRep: rep];
    CHECK(bitmapHasInk(rep, YES));
    [autoAccented removeFromSuperview];
    [autoAccented release];

    // 3. Dark custom bezelColor renders white title; light bezelColor + accented/defaulted/DarkAqua keeps dark title.
    NSButton *tinted = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 100, 32)];
    [[win contentView] addSubview: tinted];
    [tinted setBezelStyle: NSBezelStyleRounded];
    [tinted setTitle: @"MMMM"];
    [tinted setBezelColor: [NSColor colorWithCalibratedRed: 0.15 green: 0.15 blue: 0.2 alpha: 1.0]];
    rep = [tinted bitmapImageRepForCachingDisplayInRect: [tinted bounds]];
    [tinted cacheDisplayInRect: [tinted bounds] toBitmapImageRep: rep];
    CHECK(bitmapHasInk(rep, YES));

    [tinted setBezelColor: [NSColor colorWithCalibratedRed: 0.95 green: 0.95 blue: 0.95 alpha: 1.0]];
    [tinted setTintProminence: NSTintProminencePrimary];
    [tinted setKeyEquivalent: @"\r"];
    rep = [tinted bitmapImageRepForCachingDisplayInRect: [tinted bounds]];
    [tinted cacheDisplayInRect: [tinted bounds] toBitmapImageRep: rep];
    CHECK(bitmapHasInk(rep, NO));

    // Clear bezelColor skips accent tint so title stays dark in Aqua.
    [tinted setKeyEquivalent: @""];
    [win setDefaultButtonCell: nil];
    [tinted setBezelColor: [NSColor clearColor]];
    rep = [tinted bitmapImageRepForCachingDisplayInRect: [tinted bounds]];
    [tinted cacheDisplayInRect: [tinted bounds] toBitmapImageRep: rep];
    CHECK(bitmapHasInk(rep, NO));

    [tinted removeFromSuperview];
    [tinted release];
    [win release];
}

static void testControlEventDispatchOnPerformClick(void) {
    NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)];
    EventSink *sink = [[EventSink alloc] init];

    [b setTarget: sink];
    [b setAction: @selector(primaryFired:)];

    // Matching primary target/action should not fire twice.
    [b addTarget: sink action: @selector(primaryFired:) forControlEvents: (1UL << 6)];
    [b addTarget: sink action: @selector(touchUpFired:) forControlEvents: (1UL << 6)];
    [b addTarget: sink action: @selector(valueChangedFired:) forControlEvents: (1UL << 12)];

    CHECK([b _darlingTargetActionCountForControlEvents: (1UL << 6)] == 2);
    CHECK([b _darlingTargetActionCountForControlEvents: (1UL << 12)] == 1);

    [b performClick: nil];
    CHECK(sink->_primaryCount == 1);
    CHECK(sink->_touchUpCount == 1);
    CHECK(sink->_valueChangedCount == 0);

    // Zero-mask addTarget is ignored; partial-mask removeTarget preserves remaining bits.
    [b addTarget: sink action: @selector(valueChangedFired:) forControlEvents: 0];
    CHECK([b _darlingTargetActionCountForControlEvents: ~0UL] == 3);
    [b addTarget: sink action: @selector(touchUpFired:) forControlEvents: (1UL << 6) | (1UL << 13)];
    [b removeTarget: sink action: @selector(touchUpFired:) forControlEvents: (1UL << 6)];
    CHECK([b _darlingTargetActionCountForControlEvents: (1UL << 6)] == 1);
    CHECK([b _darlingTargetActionCountForControlEvents: (1UL << 13)] == 1);
    [b performClick: nil];
    CHECK(sink->_primaryCount == 2);
    CHECK(sink->_touchUpCount == 2);

    [b removeTarget: sink action: @selector(touchUpFired:) forControlEvents: (1UL << 13)];
    [b performClick: nil];
    CHECK(sink->_primaryCount == 3);
    CHECK(sink->_touchUpCount == 2);

    [sink release];
    [b release];
}

static NSEvent *mouseEvent(NSEventType type, NSPoint pt, NSInteger winNum) {
    return [NSEvent mouseEventWithType: type
                              location: pt
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: winNum
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1.0];
}

static void testMouseTrackingNextStateAndControlEvents(void) {
    CHECK([NSButtonCell prefersTrackingUntilMouseUp]);

    NSWindow *win = [[TestKeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 120)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
    NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 80, 24)];
    [b setButtonType: NSButtonTypeSwitch];
    [b setAllowsMixedState: YES];
    [b setState: NSControlStateValueOff];
    [[win contentView] addSubview: b];

    // bezelColor and tintProminence invalidate display.
    CHECK([b bezelColor] == nil);
    [b setNeedsDisplay: NO];
    [b setBezelColor: [NSColor redColor]];
    CHECK([[b bezelColor] isEqual: [NSColor redColor]] && [b needsDisplay]);
    [b setNeedsDisplay: NO];
    [b setTintProminence: NSTintProminencePrimary];
    CHECK([b needsDisplay]);

    EventSink *sink = [[EventSink alloc] init];
    [b setTarget: sink];
    [b setAction: @selector(primaryFired:)];
    [b addTarget: sink action: @selector(touchUpFired:) forControlEvents: (1UL << 6)];

    // Drag outside and release outside: does not advance state or fire actions.
    NSInteger wn = [win windowNumber];
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseDragged, NSMakePoint(150, 80), wn) atStart: NO];
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, NSMakePoint(150, 80), wn) atStart: NO];
    [b mouseDown: mouseEvent(NSEventTypeLeftMouseDown, NSMakePoint(30, 20), wn)];
    CHECK([b state] == NSControlStateValueOff);
    CHECK(sink->_primaryCount == 0 && sink->_touchUpCount == 0);

    // Click inside: uses setNextState (Off -> Mixed) and fires primary + control events.
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, NSMakePoint(30, 20), wn) atStart: NO];
    [b mouseDown: mouseEvent(NSEventTypeLeftMouseDown, NSMakePoint(30, 20), wn)];
    CHECK([b state] == NSControlStateValueMixed);
    CHECK(sink->_primaryCount == 1 && sink->_touchUpCount == 1);

    // Direct cell trackMouse: unhighlights on completion (non-NSControl caller safety).
    [NSApp postEvent: mouseEvent(NSEventTypeLeftMouseUp, NSMakePoint(30, 20), wn) atStart: NO];
    BOOL tracked = [[b cell] trackMouse: mouseEvent(NSEventTypeLeftMouseDown, NSMakePoint(30, 20), wn)
                                 inRect: [b bounds]
                                 ofView: b
                           untilMouseUp: YES];
    CHECK(tracked && ![[b cell] isHighlighted]);

    [b removeFromSuperview];
    [sink release];
    [b release];
    [win release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testLargePushButtonMetricsAndArtwork();
        testToggleImageOnlySizing();
        testContentViewCenteringAndSizing();
        testWhitePushButtonTitles();
        testControlEventDispatchOnPerformClick();
        testMouseTrackingNextStateAndControlEvents();
    }
    if (failures != 0)
        return 1;
    puts("PASS: appkit-button-metrics-events");
    return 0;
}
