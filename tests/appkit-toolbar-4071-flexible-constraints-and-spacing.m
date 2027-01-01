// Copyright (C) 2026 Lubos Dolezel
//
// Regression test for darlings/toolbar layout & duplicate items (#4071):
// 1. Standard space / flexible space / separator items allow duplicates and yield
//    distinct NSToolbarItem and enclosing-view instances when listed more than once
//    in toolbarDefaultItemIdentifiers: (public NSToolbarItem.allowsDuplicatesInToolbar).
// 2. An item without explicit minSize/maxSize whose view uses Auto Layout width range
//    constraints (e.g. width >= 160 @1000, width <= 2000 @450, height == 22 @1000, or
//    unbounded >= 160 @1000 -> maxSize.width 10000 as observed on macOS 26.7.3 in
//    tests/appkit-toolbar-item-view-constraint-size.m) expands with available toolbar
//    width and shrinks when the window narrows while staying >= minSize.width.
// 3. Non-regression: fixed constraints (width == 84), plain frame (80x30), NSButton
//    with intrinsicContentSize, and child-fitted container (50x10) keep exact maxSize.
// 4. Adjacent visible non-flexible items have positive horizontal spacing without overlap,
//    and centeredItemIdentifier stays centered within 1pt of the toolbar middle.
//
// Build (no ARC): clang -framework AppKit appkit-toolbar-4071-flexible-constraints-and-spacing.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures;
#define CHECK(c, ...) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); \
        fprintf(stderr, __VA_ARGS__); \
        fputc(10, stderr); \
        g_failures++; \
    } \
} while (0)

static BOOL nearVal(CGFloat a, CGFloat b, CGFloat tol) {
    return fabs(a - b) <= tol;
}

static BOOL sizeIs(NSSize s, CGFloat w, CGFloat h) {
    return nearVal(s.width, w, 0.5) && nearVal(s.height, h, 0.5);
}

@interface RangeActivityView : NSView
@end

@implementation RangeActivityView
@end

@interface Toolbar4071Delegate : NSObject <NSToolbarDelegate> {
    NSArray *_identifiers;
    NSView *_rangeTamicView;
    NSView *_unboundedNoTamicView;
    NSView *_fixedView;
    NSView *_plainView;
    NSButton *_buttonView;
    NSView *_containerView;
    NSView *_leftView;
    NSView *_rightView;
}
@property (copy) NSArray *identifiers;
@property (retain) NSView *rangeTamicView;
@property (retain) NSView *unboundedNoTamicView;
@property (retain) NSView *fixedView;
@property (retain) NSView *plainView;
@property (retain) NSButton *buttonView;
@property (retain) NSView *containerView;
@property (retain) NSView *leftView;
@property (retain) NSView *rightView;
@end

@implementation Toolbar4071Delegate
@synthesize identifiers = _identifiers;
@synthesize rangeTamicView = _rangeTamicView;
@synthesize unboundedNoTamicView = _unboundedNoTamicView;
@synthesize fixedView = _fixedView;
@synthesize plainView = _plainView;
@synthesize buttonView = _buttonView;
@synthesize containerView = _containerView;
@synthesize leftView = _leftView;
@synthesize rightView = _rightView;

- (void) dealloc {
    [_identifiers release];
    [_rangeTamicView release];
    [_unboundedNoTamicView release];
    [_fixedView release];
    [_plainView release];
    [_buttonView release];
    [_containerView release];
    [_leftView release];
    [_rightView release];
    [super dealloc];
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return _identifiers;
}

- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return _identifiers;
}

- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
      itemForItemIdentifier: (NSString *) ident
  willBeInsertedIntoToolbar: (BOOL) flag
{
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: ident] autorelease];
    if ([ident isEqualToString: @"range"]) {
        NSView *v = [[[RangeActivityView alloc] initWithFrame: NSMakeRect(0, 0, 160, 22)] autorelease];
        [[v heightAnchor] constraintEqualToConstant: 22].active = YES;
        [[v widthAnchor] constraintGreaterThanOrEqualToConstant: 160].active = YES;
        NSLayoutConstraint *maxW = [[v widthAnchor] constraintLessThanOrEqualToConstant: 2000];
        [maxW setPriority: 450];
        maxW.active = YES;
        [item setView: v];
        self.rangeTamicView = v;
    } else if ([ident isEqualToString: @"unbounded"]) {
        NSView *v = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [v setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[v widthAnchor] constraintGreaterThanOrEqualToConstant: 160].active = YES;
        [[v heightAnchor] constraintEqualToConstant: 22].active = YES;
        [item setView: v];
        self.unboundedNoTamicView = v;
    } else if ([ident isEqualToString: @"fixed"]) {
        NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 84, 22)] autorelease];
        [[v widthAnchor] constraintEqualToConstant: 84].active = YES;
        [[v heightAnchor] constraintEqualToConstant: 22].active = YES;
        [item setView: v];
        self.fixedView = v;
    } else if ([ident isEqualToString: @"plain"]) {
        NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 30)] autorelease];
        [item setView: v];
        self.plainView = v;
    } else if ([ident isEqualToString: @"btn"]) {
        NSButton *b = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
        [b setTitle: @"Action"];
        [b setBezelStyle: NSBezelStyleRounded];
        [item setView: b];
        self.buttonView = b;
    } else if ([ident isEqualToString: @"container"]) {
        NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 30)] autorelease];
        NSView *child = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [child setTranslatesAutoresizingMaskIntoConstraints: NO];
        [v addSubview: child];
        [[child widthAnchor] constraintEqualToConstant: 50].active = YES;
        [[child heightAnchor] constraintEqualToConstant: 10].active = YES;
        [[child leadingAnchor] constraintEqualToAnchor: [v leadingAnchor]].active = YES;
        [[child topAnchor] constraintEqualToAnchor: [v topAnchor]].active = YES;
        NSLayoutConstraint *trailing = [[child trailingAnchor] constraintEqualToAnchor: [v trailingAnchor]];
        NSLayoutConstraint *bottom = [[child bottomAnchor] constraintEqualToAnchor: [v bottomAnchor]];
        [trailing setPriority: NSLayoutPriorityDefaultLow];
        [bottom setPriority: NSLayoutPriorityDefaultLow];
        trailing.active = YES;
        bottom.active = YES;
        [item setView: v];
        self.containerView = v;
    } else if ([ident isEqualToString: @"left"] || [ident isEqualToString: @"right"] || [ident isEqualToString: @"adj"]) {
        NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 60, 22)] autorelease];
        [item setView: v];
        [item setMinSize: NSMakeSize(60, 22)];
        [item setMaxSize: NSMakeSize(60, 22)];
        if ([ident isEqualToString: @"left"])
            self.leftView = v;
        else if ([ident isEqualToString: @"right"])
            self.rightView = v;
    }
    return item;
}
@end

static NSToolbarItem *itemNamed(NSToolbar *tb, NSString *ident) {
    for (NSToolbarItem *it in [tb items]) {
        if ([[it itemIdentifier] isEqualToString: ident])
            return it;
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

        NSString *flex = NSToolbarFlexibleSpaceItemIdentifier;
        NSString *space = NSToolbarSpaceItemIdentifier;
        NSString *sep = NSToolbarSeparatorItemIdentifier;

        // Test 1: Multiple flexible space / space / separator items yield distinct instances + superviews,
        // range-constrained view expands and shrinks, adjacent items have positive gap, and centered item centers.
        {
            Toolbar4071Delegate *del = [[Toolbar4071Delegate alloc] init];
            del.identifiers = @[ @"left", flex, @"adj", @"range", @"right", flex, flex ];
            NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier: @"t4071-1"];
            [tb setDisplayMode: NSToolbarDisplayModeIconOnly];
            [tb setDelegate: del];
            [tb setCenteredItemIdentifier: @"range"];

            NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 1200, 200)
                                                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
            [w setToolbar: tb];
            [w orderFrontRegardless];
            [w display];
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

            NSArray *items = [tb items];
            CHECK([items count] == 7, "expected 7 items, got %lu", (unsigned long) [items count]);
            NSToolbarItem *f1 = [items objectAtIndex: 1];
            NSToolbarItem *f2 = [items objectAtIndex: 5];
            NSToolbarItem *f3 = [items objectAtIndex: 6];
            CHECK([f1 allowsDuplicatesInToolbar], "flexible space should allow duplicates");
            CHECK(f1 != f2 && f2 != f3 && f1 != f3, "flexible space instances must be distinct: %p %p %p", f1, f2, f3);

            // Check distinct enclosing views via toolbarView subview count (7 distinct items -> 7 subviews)
            NSToolbarItem *adj = itemNamed(tb, @"adj");
            NSToolbarItem *range = itemNamed(tb, @"range");
            NSToolbarItem *right = itemNamed(tb, @"right");
            NSView *tbView = [[del.leftView superview] superview];
            CHECK(tbView != nil, "toolbar view missing");
            CHECK([[tbView subviews] count] == 7, "expected 7 distinct enclosing views in toolbarView, got %lu",
                  (unsigned long) [[tbView subviews] count]);

            CHECK(sizeIs([range minSize], 160, 22), "range minSize=(%g,%g)", [range minSize].width, [range minSize].height);
            CHECK(sizeIs([range maxSize], 2000, 22), "range maxSize=(%g,%g)", [range maxSize].width, [range maxSize].height);

            NSRect rFrameWin = [del.rangeTamicView convertRect: [del.rangeTamicView bounds] toView: nil];
            NSRect adjFrameWin = [[adj view] convertRect: [[adj view] bounds] toView: nil];
            NSRect rightFrameWin = [del.rightView convertRect: [del.rightView bounds] toView: nil];
            // Compare with minSize, not the requested 1200 px: a tiling window manager may shrink the window.
            CHECK(rFrameWin.size.width > 160.5, "range view should expand past minSize, got %g (window %g wide)",
                  rFrameWin.size.width, [[w contentView] frame].size.width);

            CGFloat gapLeft = NSMinX(rFrameWin) - NSMaxX(adjFrameWin);
            CGFloat gapRight = NSMinX(rightFrameWin) - NSMaxX(rFrameWin);
            CHECK(gapLeft >= 6.0, "expected >=6pt gap between adj and range, got %g", gapLeft);
            CHECK(gapRight >= 6.0, "expected >=6pt gap between range and right, got %g", gapRight);
            CHECK(nearVal(NSMidX(rFrameWin), NSWidth([w frame]) / 2.0, 1.5),
                  "centered item midpoint %g vs window mid %g", NSMidX(rFrameWin), NSWidth([w frame]) / 2.0);

            // Narrow window: range view shrinks while staying >= 160 and no overlap
            [w setFrame: NSMakeRect(100, 100, 460, 200) display: YES];
            NSRect rNarrow = [del.rangeTamicView convertRect: [del.rangeTamicView bounds] toView: nil];
            NSRect adjNarrow = [[adj view] convertRect: [[adj view] bounds] toView: nil];
            NSRect rightNarrow = [del.rightView convertRect: [del.rightView bounds] toView: nil];
            CHECK(rNarrow.size.width >= 159.5 && rNarrow.size.width < rFrameWin.size.width,
                  "narrow range width=%g (wide was %g)", rNarrow.size.width, rFrameWin.size.width);
            CHECK(NSMinX(rNarrow) - NSMaxX(adjNarrow) >= 6.0, "narrow gapLeft=%g", NSMinX(rNarrow) - NSMaxX(adjNarrow));
            CHECK(NSMinX(rightNarrow) - NSMaxX(rNarrow) >= 6.0, "narrow gapRight=%g", NSMinX(rightNarrow) - NSMaxX(rNarrow));
            CHECK(NSMaxX(rightNarrow) <= 460.5, "narrow right maxX=%g > 460.5", NSMaxX(rightNarrow));

            [w close];
            [tb release];
            [del release];
        }

        // Test 2: Standard Space & Separator duplicates, unbounded tamic=NO, and non-regression items
        {
            Toolbar4071Delegate *del = [[Toolbar4071Delegate alloc] init];
            del.identifiers = @[ space, space, sep, sep, @"unbounded", @"fixed", @"plain", @"btn", @"container" ];
            NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier: @"t4071-2"];
            [tb setDisplayMode: NSToolbarDisplayModeIconOnly];
            [tb setDelegate: del];

            NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 200)
                                                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
            [w setToolbar: tb];
            [w orderFrontRegardless];
            [w display];
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

            NSArray *items = [tb items];
            CHECK([items count] == 9, "expected 9 items, got %lu", (unsigned long) [items count]);
            CHECK([items objectAtIndex: 0] != [items objectAtIndex: 1], "space items must be distinct");
            CHECK([[items objectAtIndex: 0] allowsDuplicatesInToolbar], "space item allows duplicates");
            CHECK([items objectAtIndex: 2] != [items objectAtIndex: 3], "separator items must be distinct");
            CHECK([[items objectAtIndex: 2] allowsDuplicatesInToolbar], "separator item allows duplicates");

            NSToolbarItem *unbounded = itemNamed(tb, @"unbounded");
            CHECK(sizeIs([unbounded minSize], 160, 22), "unbounded minSize=(%g,%g)", [unbounded minSize].width, [unbounded minSize].height);
            CHECK(sizeIs([unbounded maxSize], 10000, 22), "unbounded maxSize=(%g,%g)", [unbounded maxSize].width, [unbounded maxSize].height);
            NSRect uFrameWin = [del.unboundedNoTamicView convertRect: [del.unboundedNoTamicView bounds] toView: nil];
            CHECK(uFrameWin.size.width > 160.5, "unbounded tamic=NO view should expand past minSize in 900px window, got %g",
                  uFrameWin.size.width);

            NSToolbarItem *fixed = itemNamed(tb, @"fixed");
            CHECK(sizeIs([fixed maxSize], 84, 22), "fixed maxSize=(%g,%g)", [fixed maxSize].width, [fixed maxSize].height);
            CHECK(![fixed allowsDuplicatesInToolbar], "custom item default allowsDuplicatesInToolbar NO");

            NSToolbarItem *plain = itemNamed(tb, @"plain");
            CHECK(sizeIs([plain maxSize], 80, 30), "plain maxSize=(%g,%g)", [plain maxSize].width, [plain maxSize].height);

            NSToolbarItem *btn = itemNamed(tb, @"btn");
            NSSize btnIcs = [del.buttonView intrinsicContentSize];
            CHECK(sizeIs([btn maxSize], btnIcs.width, btnIcs.height),
                  "btn maxSize=(%g,%g) vs ics=(%g,%g)", [btn maxSize].width, [btn maxSize].height, btnIcs.width, btnIcs.height);

            NSToolbarItem *container = itemNamed(tb, @"container");
            CHECK(sizeIs([container minSize], 50, 10), "container minSize=(%g,%g)", [container minSize].width, [container minSize].height);
            CHECK(sizeIs([container maxSize], 50, 10), "container maxSize=(%g,%g)", [container maxSize].width, [container maxSize].height);

            [w close];
            [tb release];
            [del release];
        }

        if (g_failures) {
            printf("FAILURES=%d\n", g_failures);
            return 1;
        }
        printf("PASS appkit-toolbar-4071-flexible-constraints-and-spacing\n");
    }
    return 0;
}
