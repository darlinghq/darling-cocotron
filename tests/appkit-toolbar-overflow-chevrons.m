// CFLAGS: -framework AppKit -fobjc-arc
// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A toolbar with more items than its window holds marks its right end with two thin chevrons, as light as the toolbar
// symbols beside them and in the ink of an enabled item, dark on a light toolbar and light on a dark one. A click there
// opens the menu of the other items. A toolbar that holds all its items draws nothing there. Needs a display and
// Darling's AppKit (the toolbar view is not public).
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    failures += !ok;
}

static const CGFloat kOverflowWidth = 32;

@interface Delegate : NSObject <NSToolbarDelegate> {
    NSMutableArray<NSImageView *> *_views;
}
@property(strong) NSMutableArray<NSImageView *> *views;
@end
@implementation Delegate
@synthesize views = _views;
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"0", @"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9" ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier: identifier];
    NSImageView *view = [[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 16, 16)];
    view.image = [NSImage imageWithSystemSymbolName: @"folder" accessibilityDescription: nil];
    view.contentTintColor = [NSColor controlTextColor];
    item.label = identifier;
    item.view = view;
    if (flag)
        [self.views addObject: view];
    return item;
}
@end

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static NSView *findToolbarView(NSView *view) {
    if ([view isKindOfClass: NSClassFromString(@"NSToolbarView")])
        return view;
    for (NSView *subview in view.subviews) {
        NSView *found = findToolbarView(subview);
        if (found != nil)
            return found;
    }
    return nil;
}

static CGFloat luminance(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent;
}

// How far the pixels of rect (in the frame view's coordinates) are from the background colour found at its corner:
// their sum, and the furthest towards white and towards black.
static CGFloat ink(NSBitmapImageRep *rep, NSView *frameView, NSRect rect, CGFloat *lighter, CGFloat *darker) {
    CGFloat scale = rep.pixelsWide / NSWidth(frameView.bounds);
    NSInteger left = NSMinX(rect) * scale, right = NSMaxX(rect) * scale;
    NSInteger top = rep.pixelsHigh - NSMaxY(rect) * scale, bottom = rep.pixelsHigh - NSMinY(rect) * scale;
    CGFloat background = luminance(rep, right - 2, top + 1), sum = 0;

    *lighter = *darker = 0;
    for (NSInteger y = top + 1; y < bottom - 1; y++)
        for (NSInteger x = left; x < right - 1; x++) {
            CGFloat difference = luminance(rep, x, y) - background;
            sum += fabs(difference);
            *lighter = MAX(*lighter, difference);
            *darker = MAX(*darker, -difference);
        }
    return sum;
}

static void run(NSAppearanceName appearance, CGFloat width) {
    Delegate *delegate = [[Delegate alloc] init];
    delegate.views = [NSMutableArray array];
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:
            [NSString stringWithFormat: @"chevrons-%@-%d", appearance, (int) width]];
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;
    toolbar.delegate = delegate;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, width, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.releasedWhenClosed = NO;
    window.appearance = [NSAppearance appearanceNamed: appearance];
    window.toolbar = toolbar;
    [window makeKeyAndOrderFront: nil];
    spin();

    BOOL narrow = toolbar.visibleItems.count < toolbar.items.count;
    BOOL dark = [appearance isEqualToString: NSAppearanceNameDarkAqua];
    NSString *what = [NSString stringWithFormat: @"%@, %d wide", appearance, (int) width];
    NSView *frameView = window.contentView.superview;
    NSView *toolbarView = findToolbarView(frameView);
    expect(toolbarView != nil && narrow == (width < 300), [what stringByAppendingString: @": the items overflow as set up"]);
    if (toolbarView == nil)
        return;

    NSRect bar = [toolbarView convertRect: toolbarView.bounds toView: frameView];
    NSRect end = NSMakeRect(NSMaxX(bar) - kOverflowWidth, NSMinY(bar), kOverflowWidth, NSHeight(bar));
    NSBitmapImageRep *rep = [frameView bitmapImageRepForCachingDisplayInRect: frameView.bounds];
    [frameView cacheDisplayInRect: frameView.bounds toBitmapImageRep: rep];

    CGFloat lighter, darker, unused;
    CGFloat chevrons = ink(rep, frameView, end, &lighter, &darker);

    if (!narrow) {
        expect(chevrons < 1, [NSString stringWithFormat: @"%@: nothing at the right end (%.1f)", what, chevrons]);
        [window close];
        return;
    }

    NSImageView *first = delegate.views.firstObject;
    NSRect symbol = NSInsetRect([first convertRect: first.bounds toView: frameView], -2, -2);
    CGFloat ratio = chevrons / ink(rep, frameView, symbol, &unused, &unused);
    // A host rendering of the drawings gives 0.45 for the chevrons and 3 for the black arrow picture used before.
    expect(ratio > 0.25 && ratio < 0.9,
           [NSString stringWithFormat: @"%@: the ink at the right end is %.2f times that of a symbol", what, ratio]);
    expect(dark ? lighter > 0.25 && darker < 0.1 : darker > 0.25 && lighter < 0.1,
           [NSString stringWithFormat: @"%@: the ink suits the appearance (lighter %.2f, darker %.2f)", what, lighter, darker]);

    __block NSUInteger offered = 0;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSMenuDidBeginTrackingNotification
            object: nil queue: nil usingBlock: ^(NSNotification *note) {
        NSMenu *menu = note.object;
        NSTimer *timer = [NSTimer timerWithTimeInterval: 0.3 repeats: NO block: ^(NSTimer *t) {
            offered = menu.numberOfItems;
            [menu cancelTracking];
        }];
        [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
    }];
    NSPoint point = [frameView convertPoint: NSMakePoint(NSMidX(end), NSMidY(end)) toView: nil];
    [window sendEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: point modifierFlags: 0
            timestamp: [NSProcessInfo processInfo].systemUptime windowNumber: window.windowNumber context: nil
            eventNumber: 0 clickCount: 1 pressure: 1]];
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    expect(offered == toolbar.items.count - toolbar.visibleItems.count,
           [NSString stringWithFormat: @"%@: a click opens the menu of the %lu other items (%lu)", what,
                    (unsigned long) (toolbar.items.count - toolbar.visibleItems.count), (unsigned long) offered]);
    [window close];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        for (NSAppearanceName appearance in @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]) {
            run(appearance, 160);
            run(appearance, 600);
        }
        printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    }
    return failures != 0;
}
