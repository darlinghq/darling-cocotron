// Copyright (C) 2026 Lubos Dolezel
// A custom NSToolbarItem view with translatesAutoresizingMaskIntoConstraints = NO stays
// positioned inside its enclosing toolbar item view after Auto Layout runs (observed on
// macOS 26.1, Mac probe X43b), rather than drifting to an unconstrained origin.
// Covers: (1) required width/height constraints; (2) flexible width <= 420 @450 with
// intrinsicContentSize and min/max item sizes (matching Xcode's IDEKit.WindowTitleView);
// (3) item with a label (view centered above label) and IconOnly mode (centered in full height);
// (4) setting tamic = NO after setView:; (5) stale large initial frame and NSZeroRect initial frame;
// (6) toggling tamic YES -> NO and NO -> YES (restoring displaced frame); (7) explicit-size height
// non-stretch when maxSize.height is unbounded (minSize only) or taller than intrinsic height, plus
// flexible width expansion (maxSize.width > intrinsic.width); (8) @1000 view size beats @997 item
// target size without conflict; (9) _sizeFollowsView (no explicit min/max) + invalidateIntrinsicContentSize;
// (10) setView: replacement/nil and item removal/re-insertion; (11) window resize.
// Needs a screen at least 1600 points wide, else exits with 77 (skipped): a narrower screen gives a narrower window
// (seen on macOS 26.7.3 with a 1280 point screen, and from Wayland compositors), where the toolbar has to squeeze items
// and the checks below do not apply.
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
    IntrinsicView *_minOnlyView;
    IntrinsicView *_wideFlexView;
    IntrinsicView *_priorityView;
    IntrinsicView *_followsView;
    NSToolbarItem *_replaceItem;
}
@property (retain) IntrinsicView *titleView;
@property (retain) IntrinsicView *flexView;
@property (retain) IntrinsicView *labeledView;
@property (retain) IntrinsicView *lateView;
@property (retain) IntrinsicView *staleView;
@property (retain) IntrinsicView *zeroView;
@property (retain) IntrinsicView *toggleView;
@property (retain) IntrinsicView *minOnlyView;
@property (retain) IntrinsicView *wideFlexView;
@property (retain) IntrinsicView *priorityView;
@property (retain) IntrinsicView *followsView;
@property (retain) NSToolbarItem *replaceItem;
@end

@implementation ToolbarAutoLayoutDelegate
@synthesize titleView = _titleView;
@synthesize flexView = _flexView;
@synthesize labeledView = _labeledView;
@synthesize lateView = _lateView;
@synthesize staleView = _staleView;
@synthesize zeroView = _zeroView;
@synthesize toggleView = _toggleView;
@synthesize minOnlyView = _minOnlyView;
@synthesize wideFlexView = _wideFlexView;
@synthesize priorityView = _priorityView;
@synthesize followsView = _followsView;
@synthesize replaceItem = _replaceItem;

- (void)dealloc {
    [_titleView release];
    [_flexView release];
    [_labeledView release];
    [_lateView release];
    [_staleView release];
    [_zeroView release];
    [_toggleView release];
    [_minOnlyView release];
    [_wideFlexView release];
    [_priorityView release];
    [_followsView release];
    [_replaceItem release];
    [super dealloc];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return @[ NSToolbarFlexibleSpaceItemIdentifier, @"TitleItem", @"FlexItem", @"LabeledItem",
              @"LateItem", @"StaleItem", @"ZeroItem", @"ToggleItem", @"MinOnlyItem",
              @"WideFlexItem", @"PriorityItem", @"FollowsItem", @"ReplaceItem" ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return @[ NSToolbarFlexibleSpaceItemIdentifier, @"TitleItem", @"FlexItem", @"LabeledItem",
              @"LateItem", @"StaleItem", @"ZeroItem", @"ToggleItem", @"MinOnlyItem",
              @"WideFlexItem", @"PriorityItem", @"FollowsItem", @"ReplaceItem",
              NSToolbarFlexibleSpaceItemIdentifier ];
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
    } else if ([ident isEqualToString:@"MinOnlyItem"]) {
        // Only setMinSize: called (maxSize stays {0,0}); intrinsic height 22 must not stretch to 40.
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 80, 22)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        v.intrinsic = NSMakeSize(80, 22);
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(80, 22)];
        self.minOnlyView = v;
    } else if ([ident isEqualToString:@"WideFlexItem"]) {
        // Flexible width > intrinsic (maxSize 180 > intrinsic 80), maxSize.height 40 > intrinsic 22.
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 80, 22)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        v.intrinsic = NSMakeSize(80, 22);
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(80, 22)];
        [item setMaxSize:NSMakeSize(180, 40)];
        self.wideFlexView = v;
    } else if ([ident isEqualToString:@"PriorityItem"]) {
        // View @1000 size (92x20) differs from item target (120x30): @1000 must win over @997.
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 92, 20)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        [[v widthAnchor] constraintEqualToConstant:92].active = YES;
        [[v heightAnchor] constraintEqualToConstant:20].active = YES;
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(120, 30)];
        [item setMaxSize:NSMakeSize(120, 30)];
        self.priorityView = v;
    } else if ([ident isEqualToString:@"FollowsItem"]) {
        // No explicit minSize/maxSize (_sizeFollowsView == YES).
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSZeroRect] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        v.intrinsic = NSMakeSize(70, 24);
        addPinnedChild(v);
        [item setView:v];
        self.followsView = v;
    } else if ([ident isEqualToString:@"ReplaceItem"]) {
        IntrinsicView *v = [[[IntrinsicView alloc] initWithFrame:NSMakeRect(0, 0, 56, 22)] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints:NO];
        v.intrinsic = NSMakeSize(56, 22);
        addPinnedChild(v);
        [item setView:v];
        [item setMinSize:NSMakeSize(56, 22)];
        [item setMaxSize:NSMakeSize(56, 22)];
        self.replaceItem = item;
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
        if (NSWidth([[NSScreen mainScreen] frame]) < 1600) {
            printf("SKIP: the screen is narrower than 1600 points\n");
            return 77;
        }
        NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1600, 400)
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
        // Displace frame before layout so NO->YES restore must actively re-center it.
        [tog setFrameOrigin:NSMakePoint(45, -18)];
        layoutFullWindow(win);
        CHECK("ToggleItem NO->YES removes constraints and restores centered frame",
              [[[tog superview] constraints] count] == 0 && centeredInSuperviewX(tog) && insideSuperviewBounds(tog));

        // (7) Explicit-size height non-stretch & flexible width expansion
        IntrinsicView *mo = del.minOnlyView;
        CHECK("MinOnlyItem keeps natural height 22 (not stretched to toolbar height)",
              fabs([mo frame].size.height - 22.0) < 0.5 && fabs([mo frame].size.width - 80.0) < 0.5 &&
              centeredInSuperviewX(mo) && insideSuperviewBounds(mo));
        IntrinsicView *wf = del.wideFlexView;
        CHECK("WideFlexItem expands width beyond intrinsic 80 while keeping height 22",
              [wf frame].size.width > 80.5 && [wf frame].size.width <= 180.5 &&
              fabs([wf frame].size.height - 22.0) < 0.5 && centeredInSuperviewX(wf) && insideSuperviewBounds(wf));

        // (8) Required @1000 view size beats @997 item target size without conflict
        IntrinsicView *pv = del.priorityView;
        CHECK("PriorityItem @1000 size 92x20 beats @997 target 120x30 and stays centered",
              fabs([pv frame].size.width - 92.0) < 0.5 && fabs([pv frame].size.height - 20.0) < 0.5 &&
              centeredInSuperviewX(pv) && insideSuperviewBounds(pv));

        // (9) _sizeFollowsView (no explicit min/max) + invalidateIntrinsicContentSize
        IntrinsicView *fol = del.followsView;
        CHECK("FollowsItem sizes to intrinsic 70x24 and centers",
              fabs([fol frame].size.width - 70.0) < 0.5 && fabs([fol frame].size.height - 24.0) < 0.5 &&
              centeredInSuperviewX(fol) && insideSuperviewBounds(fol));
        fol.intrinsic = NSMakeSize(110, 28);
        [fol invalidateIntrinsicContentSize];
        layoutFullWindow(win);
        CHECK("FollowsItem tracks invalidateIntrinsicContentSize to 110x28",
              fabs([fol frame].size.width - 110.0) < 0.5 && fabs([fol frame].size.height - 28.0) < 0.5 &&
              centeredInSuperviewX(fol) && insideSuperviewBounds(fol));

        // (10) setView: replacement, setView:nil, and toolbar item removal + re-insertion
        NSToolbarItem *repItem = del.replaceItem;
        NSView *repEnc = [[repItem view] superview];
        IntrinsicView *rep2 = [[[IntrinsicView alloc] initWithFrame:NSZeroRect] autorelease];
        [rep2 setTranslatesAutoresizingMaskIntoConstraints:NO];
        rep2.intrinsic = NSMakeSize(56, 22);
        addPinnedChild(rep2);
        [repItem setView:rep2];
        layoutFullWindow(win);
        CHECK("setView: replacement centers new tamic=NO view cleanly",
              [rep2 superview] == repEnc && fabs([rep2 frame].size.width - 56.0) < 0.5 &&
              centeredInSuperviewX(rep2) && insideSuperviewBounds(rep2));
        [repItem setView:nil];
        layoutFullWindow(win);
        CHECK("setView:nil removes all enclosing view constraints",
              [[repEnc constraints] count] == 0);
        NSUInteger titleIdx = [[tb items] indexOfObjectPassingTest:^BOOL(NSToolbarItem *it, NSUInteger idx, BOOL *stop) {
            return [[it itemIdentifier] isEqualToString:@"TitleItem"];
        }];
        [tb removeItemAtIndex:titleIdx];
        [tb insertItemWithItemIdentifier:@"TitleItem" atIndex:titleIdx];
        layoutFullWindow(win);
        tv = del.titleView;
        CHECK("Removed and re-inserted TitleItem re-centers cleanly",
              tv != nil && fabs([tv frame].size.width - 146.0) < 0.5 &&
              centeredInSuperviewX(tv) && insideSuperviewBounds(tv) && insideWindowBounds(tv, win));

        // (11) IconOnly display mode: no label strip, so view centers vertically on full superview height.
        [tb setDisplayMode:NSToolbarDisplayModeIconOnly];
        layoutFullWindow(win);
        CHECK("IconOnly mode centers TitleItem vertically in superview",
              centeredInSuperviewX(tv) && centeredInSuperviewY(tv) && insideSuperviewBounds(tv));

        // (12) Resize window wider and narrower (triggering full _backgroundView layout)
        [win setContentSize:NSMakeSize(1750, 400)];
        layoutFullWindow(win);
        CHECK("After widen TitleItem/FlexItem/LateItem stay centered and inside window",
              centeredInSuperviewX(tv) && centeredInSuperviewY(tv) && insideWindowBounds(tv, win) &&
              centeredInSuperviewX(fv) && centeredInSuperviewY(fv) && insideWindowBounds(fv, win) &&
              centeredInSuperviewX(late) && centeredInSuperviewY(late) && insideWindowBounds(late, win));

        [win setContentSize:NSMakeSize(1100, 400)];
        layoutFullWindow(win);
        CHECK("After narrow FlexItem and ToggleItem stay centered and inside window",
              [fv frame].size.width >= 127.5 && [fv frame].size.width <= 146.5 &&
              centeredInSuperviewX(fv) && centeredInSuperviewY(fv) && insideWindowBounds(fv, win) &&
              centeredInSuperviewX(tog) && centeredInSuperviewY(tog) && insideWindowBounds(tog, win));

        [win close];
        [win setToolbar:nil];
        [tb release];
        [del release];
        [win release];
    }
    printf(g_failures ? "FAILED\n" : "ALL-PASS\n");
    return g_failures ? 1 : 0;
}
