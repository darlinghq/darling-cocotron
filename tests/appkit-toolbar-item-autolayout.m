// Copyright (C) 2026 Lubos Dolezel
// A custom NSToolbarItem view with translatesAutoresizingMaskIntoConstraints = NO stays
// positioned inside its enclosing toolbar item view after Auto Layout runs (observed on
// macOS 26.1, Mac probe X43b), rather than drifting to an unconstrained origin.
// Covers: (1) required width/height constraints; (2) flexible width <= 420 @450 with
// intrinsicContentSize and min/max item sizes (matching Xcode's IDEKit.WindowTitleView);
// (3) item with a label (view centered above label) and IconOnly mode (centered in full height);
// (4) setting tamic = NO after setView:; (5) stale large initial frame and NSZeroRect initial frame;
// (6) toggling tamic YES -> NO and NO -> YES after initial layout; (7) window resize keeps views
// centered inside their item views.
// Build (no ARC): clang -framework AppKit appkit-toolbar-item-autolayout.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures;
#define CHECK(name, cond) do { \
    if (cond) printf("PASS %s\n", name); \
    else { printf("FAIL %s (line %d)\n", name, __LINE__); g_failures++; } \
    fflush(stdout); \
} while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

@interface IntrinsicView : NSView {
    NSSize _intrinsic;
}
@property NSSize intrinsic;
@end
@implementation IntrinsicView
@synthesize intrinsic = _intrinsic;
- (NSSize)intrinsicContentSize {
    return _intrinsic.width > 0 ? _intrinsic : [super intrinsicContentSize];
}
@end

// Adds an internal child pinned to all 4 attributes of v (like IDEKit.WindowTitleView),
// so Auto Layout mentions v.x and v.y and actually solves v's origin.
static void addPinnedChild(NSView *v) {
    NSView *child = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints:NO];
    [v addSubview:child];
    [[child widthAnchor] constraintEqualToAnchor:[v widthAnchor]].active = YES;
    [[child heightAnchor] constraintEqualToAnchor:[v heightAnchor]].active = YES;
    [[child centerXAnchor] constraintEqualToAnchor:[v centerXAnchor]].active = YES;
    [[child centerYAnchor] constraintEqualToAnchor:[v centerYAnchor]].active = YES;
}

@interface ToolbarAutoLayoutDelegate : NSObject <NSToolbarDelegate> {
    IntrinsicView *_titleView;
    IntrinsicView *_flexView;
    IntrinsicView *_labeledView;
    IntrinsicView *_lateView;
    IntrinsicView *_staleView;
    IntrinsicView *_zeroView;
    IntrinsicView *_toggleView;
}
@property (retain) IntrinsicView *titleView;
@property (retain) IntrinsicView *flexView;
@property (retain) IntrinsicView *labeledView;
@property (retain) IntrinsicView *lateView;
@property (retain) IntrinsicView *staleView;
@property (retain) IntrinsicView *zeroView;
@property (retain) IntrinsicView *toggleView;
@end

@implementation ToolbarAutoLayoutDelegate
@synthesize titleView = _titleView;
@synthesize flexView = _flexView;
@synthesize labeledView = _labeledView;
@synthesize lateView = _lateView;
@synthesize staleView = _staleView;
@synthesize zeroView = _zeroView;
@synthesize toggleView = _toggleView;

- (void)dealloc {
    [_titleView release];
    [_flexView release];
    [_labeledView release];
    [_lateView release];
    [_staleView release];
    [_zeroView release];
    [_toggleView release];
    [super dealloc];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return @[ NSToolbarFlexibleSpaceItemIdentifier, @"TitleItem", @"FlexItem", @"LabeledItem",
              @"LateItem", @"StaleItem", @"ZeroItem", @"ToggleItem" ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return @[ NSToolbarFlexibleSpaceItemIdentifier, @"TitleItem", @"FlexItem", @"LabeledItem",
              @"LateItem", @"StaleItem", @"ZeroItem", @"ToggleItem", NSToolbarFlexibleSpaceItemIdentifier ];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSToolbarItemIdentifier)ident
 willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    if ([ident isEqualToString:@"TitleItem"]) {
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 146, 34)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        [[v widthAnchor] constraintEqualToConstant:146].active = YES;
        [[v heightAnchor] constraintEqualToConstant:34].active = YES;
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(128, 34)];
        [item setMaxSize:NSMakeSize(146, 34)];
        self.titleView = v;
    } else if ([ident isEqualToString:@"FlexItem"]) {
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 146, 34)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        v.intrinsic = NSMakeSize(146, 34);
        NSLayoutConstraint *w = [[v widthAnchor] constraintLessThanOrEqualToConstant:420];
        [w setPriority:450];
        w.active = YES;
        [[v heightAnchor] constraintEqualToConstant:34].active = YES;
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(128, 34)];
        [item setMaxSize:NSMakeSize(146, 34)];
        self.flexView = v;
    } else if ([ident isEqualToString:@"LabeledItem"]) {
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 80, 22)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        [[v widthAnchor] constraintEqualToConstant:80].active = YES;
        [[v heightAnchor] constraintEqualToConstant:22].active = YES;
        addPinnedChild(v);
        [item setLabel:@"Status"];
        [item setView:v];
        [item setMinSize:NSMakeSize(80, 22)];
        [item setMaxSize:NSMakeSize(80, 22)];
        self.labeledView = v;
    } else if ([ident isEqualToString:@"LateItem"]) {
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 64, 24)] autorelease];
        [item setView:v];
        [item setMinSize:NSMakeSize(64, 24)];
        [item setMaxSize:NSMakeSize(64, 24)];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        [[v widthAnchor] constraintEqualToConstant:64].active = YES;
        [[v heightAnchor] constraintEqualToConstant:24].active = YES;
        addPinnedChild(v);
        self.lateView = v;
    } else if ([ident isEqualToString:@"StaleItem"]) {
        // Large stale frame (500x100) with tamic=NO and intrinsic 90x26; item min/max is 90x26.
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 500, 100)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        v.intrinsic = NSMakeSize(90, 26);
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(90, 26)];
        [item setMaxSize:NSMakeSize(90, 26)];
        self.staleView = v;
    } else if ([ident isEqualToString:@"ZeroItem"]) {
        // NSZeroRect initial frame with tamic=NO; item min/max is 72x26.
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSZeroRect] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(72, 26)];
        [item setMaxSize:NSMakeSize(72, 26)];
        self.zeroView = v;
    } else if ([ident isEqualToString:@"ToggleItem"]) {
        // Starts frame-based (tamic=YES), toggled to NO and back to YES after initial layout.
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 60, 24)] autorelease];
        [item setView:v];
        [item setMinSize:NSMakeSize(60, 24)];
        [item setMaxSize:NSMakeSize(60, 24)];
        self.toggleView = v;
    }
    return item;
}
@end

static BOOL centeredInSuperviewX(NSView *v) {
    NSView *sv = [v superview];
    if (!sv) return NO;
    return fabs(NSMidX([v frame]) - NSMidX([sv bounds])) < 1.5;
}

static BOOL centeredInSuperviewY(NSView *v) {
    NSView *sv = [v superview];
    if (!sv) return NO;
    return fabs(NSMidY([v frame]) - NSMidY([sv bounds])) < 1.5;
}

static BOOL insideSuperviewBounds(NSView *v) {
    NSView *sv = [v superview];
    if (!sv) return NO;
    NSRect vf = [v frame], sb = [sv bounds];
    return vf.origin.x >= sb.origin.x - 1.0 && NSMaxX(vf) <= NSMaxX(sb) + 1.0 &&
           vf.origin.y >= sb.origin.y - 1.0 && NSMaxY(vf) <= NSMaxY(sb) + 1.0;
}

static BOOL insideWindowBounds(NSView *v, NSWindow *w) {
    NSRect wr = [v convertRect:[v bounds] toView:nil];
    NSRect wb = NSMakeRect(0, 0, [w frame].size.width, [w frame].size.height);
    return wr.origin.x >= -1.0 && NSMaxX(wr) <= NSMaxX(wb) + 1.0 &&
           wr.origin.y >= -1.0 && NSMaxY(wr) <= NSMaxY(wb) + 1.0;
}

static void layoutFullWindow(NSWindow *win) {
    // Pump the runloop so the automatic display cycle lays out _backgroundView (including NSToolbarView),
    // not only _contentView.
    [[[win contentView] superview] setNeedsLayout:YES];
    spin(0.35);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1200, 400)
                                                    styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable)
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [win setReleasedWhenClosed:NO];
        ToolbarAutoLayoutDelegate *del = [[ToolbarAutoLayoutDelegate alloc] init];
        NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"ToolbarAutoLayoutTest"];
        [tb setDelegate:del];
        [win setToolbar:tb];
        [win orderFront:nil];
        layoutFullWindow(win);

        // (1) TitleItem (required width == 146, height == 34, tamic NO)
        IntrinsicView *tv = del.titleView;
        CHECK("TitleItem keeps tamic NO", tv != nil && ![tv translatesAutoresizingMaskIntoConstraints]);
        CHECK("TitleItem size 146x34", fabs([tv frame].size.width - 146.0) < 0.5 && fabs([tv frame].size.height - 34.0) < 0.5);
        CHECK("TitleItem centered horizontally and inside superview", centeredInSuperviewX(tv) && insideSuperviewBounds(tv));
        CHECK("TitleItem stays inside window bounds", insideWindowBounds(tv, win));

        // (2) FlexItem (width <= 420 @450, intrinsic 146x34, min 128 max 146, tamic NO)
        IntrinsicView *fv = del.flexView;
        CHECK("FlexItem keeps tamic NO", fv != nil && ![fv translatesAutoresizingMaskIntoConstraints]);
        CHECK("FlexItem width in [128, 146] and height 34",
              [fv frame].size.width >= 127.5 && [fv frame].size.width <= 146.5 && fabs([fv frame].size.height - 34.0) < 0.5);
        CHECK("FlexItem centered horizontally and inside superview", centeredInSuperviewX(fv) && insideSuperviewBounds(fv));
        CHECK("FlexItem stays inside window bounds", insideWindowBounds(fv, win));

        // (3) LabeledItem (label below view -> view sits above superview midY)
        IntrinsicView *lv = del.labeledView;
        CHECK("LabeledItem centered horizontally and inside superview", centeredInSuperviewX(lv) && insideSuperviewBounds(lv));
        CHECK("LabeledItem sits above label (midY > superview midY)",
              NSMidY([lv frame]) > NSMidY([[lv superview] bounds]) + 2.0);
        CHECK("LabeledItem stays inside window bounds", insideWindowBounds(lv, win));

        // (4) LateItem (tamic set to NO after setView:)
        IntrinsicView *late = del.lateView;
        CHECK("LateItem keeps tamic NO", late != nil && ![late translatesAutoresizingMaskIntoConstraints]);
        CHECK("LateItem size 64x24 and centered in superview",
              fabs([late frame].size.width - 64.0) < 0.5 && fabs([late frame].size.height - 24.0) < 0.5 &&
              centeredInSuperviewX(late) && insideSuperviewBounds(late));
        CHECK("LateItem stays inside window bounds", insideWindowBounds(late, win));

        // (5) StaleItem (500x100 initial frame must not crush 90x26 item size) and ZeroItem (NSZeroRect)
        IntrinsicView *sv = del.staleView;
        CHECK("StaleItem sized to 90x26 (not stale 500x100) and inside superview",
              fabs([sv frame].size.width - 90.0) < 0.5 && fabs([sv frame].size.height - 26.0) < 0.5 &&
              centeredInSuperviewX(sv) && insideSuperviewBounds(sv));
        IntrinsicView *zv = del.zeroView;
        CHECK("ZeroItem sized to 72x26 from item sizes and inside superview",
              fabs([zv frame].size.width - 72.0) < 0.5 && fabs([zv frame].size.height - 26.0) < 0.5 &&
              centeredInSuperviewX(zv) && insideSuperviewBounds(zv));

        // (6) ToggleItem: toggle tamic YES -> NO after initial layout, then NO -> YES
        IntrinsicView *tog = del.toggleView;
        [tog setTranslatesAutoresizingMaskIntoConstraints:NO];
        [[tog widthAnchor] constraintEqualToConstant:60].active = YES;
        [[tog heightAnchor] constraintEqualToConstant:24].active = YES;
        addPinnedChild(tog);
        layoutFullWindow(win);
        CHECK("ToggleItem YES->NO after initial layout stays centered and inside superview",
              fabs([tog frame].size.width - 60.0) < 0.5 && fabs([tog frame].size.height - 24.0) < 0.5 &&
              centeredInSuperviewX(tog) && insideSuperviewBounds(tog) && insideWindowBounds(tog, win));

        [tog setTranslatesAutoresizingMaskIntoConstraints:YES];
        layoutFullWindow(win);
        CHECK("ToggleItem NO->YES removes toolbar item view constraints cleanly",
              [[[tog superview] constraints] count] == 0 && centeredInSuperviewX(tog) && insideSuperviewBounds(tog));

        // (7) IconOnly display mode: no label strip, so view centers vertically on full superview height.
        [tb setDisplayMode:NSToolbarDisplayModeIconOnly];
        layoutFullWindow(win);
        CHECK("IconOnly mode centers TitleItem vertically in superview",
              centeredInSuperviewX(tv) && centeredInSuperviewY(tv) && insideSuperviewBounds(tv));

        // (8) Resize window wider and narrower (triggering full _backgroundView layout)
        [win setContentSize:NSMakeSize(1400, 400)];
        layoutFullWindow(win);
        CHECK("After widen TitleItem/FlexItem/LateItem stay centered and inside window",
              centeredInSuperviewX(tv) && centeredInSuperviewY(tv) && insideWindowBounds(tv, win) &&
              centeredInSuperviewX(fv) && centeredInSuperviewY(fv) && insideWindowBounds(fv, win) &&
              centeredInSuperviewX(late) && centeredInSuperviewY(late) && insideWindowBounds(late, win));

        [win setContentSize:NSMakeSize(650, 400)];
        layoutFullWindow(win);
        CHECK("After narrow FlexItem stays centered and within [128, 146]",
              [fv frame].size.width >= 127.5 && [fv frame].size.width <= 146.5 &&
              centeredInSuperviewX(fv) && centeredInSuperviewY(fv) && insideWindowBounds(fv, win));

        [win close];
        [win setToolbar:nil];
        [tb release];
        [del release];
        [win release];
    }
    printf(g_failures ? "FAILED\n" : "ALL-PASS\n");
    return g_failures ? 1 : 0;
}
