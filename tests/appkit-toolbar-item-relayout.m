/*
 * Guest test: NSToolbar relayout when item sizing, label, visibility priority,
 * or a descendant view's intrinsic content size changes after attachment.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures;
static int g_checks;

#define CHECK(cond, fmt, ...) do { \
    g_checks++; \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__); \
        g_failures++; \
    } \
} while (0)

@interface RelayoutToolbarDelegate : NSObject <NSToolbarDelegate> {
    NSArray *_identifiers;
    NSMutableDictionary *_itemsById;
}
- (id)initWithIdentifiers:(NSArray *)ids items:(NSDictionary *)items;
@end

@implementation RelayoutToolbarDelegate

- (id)initWithIdentifiers:(NSArray *)ids items:(NSDictionary *)items {
    self = [super init];
    if (self) {
        _identifiers = [ids copy];
        _itemsById = [items mutableCopy];
    }
    return self;
}

- (void)dealloc {
    [_identifiers release];
    [_itemsById release];
    [super dealloc];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return _identifiers;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return _identifiers;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSString *)ident
 willBeInsertedIntoToolbar:(BOOL)flag {
    return [_itemsById objectForKey:ident];
}

@end

static NSRect winRectOf(NSView *view) {
    return [view convertRect:[view bounds] toView:nil];
}

static NSToolbarItem *makeViewItem(NSString *ident, NSString *label, NSSize frameSize) {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    [item setLabel:label];
    NSView *v = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, frameSize.width, frameSize.height)] autorelease];
    [item setView:v];
    return item;
}

static void testMinMaxSizeAndLabelRelayout(void) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 200)
                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];

    NSToolbarItem *first = makeViewItem(@"first", @"A", NSMakeSize(80, 24));
    [[first view] setAutoresizingMask:NSViewWidthSizable];
    [first setMinSize:NSMakeSize(80, 24)];
    [first setMaxSize:NSMakeSize(80, 24)];

    NSToolbarItem *second = makeViewItem(@"second", @"B", NSMakeSize(80, 24));
    [second setMinSize:NSMakeSize(80, 24)];
    [second setMaxSize:NSMakeSize(80, 24)];

    NSToolbarItem *soloMin = makeViewItem(@"soloMin", @"M", NSMakeSize(60, 24));
    [[soloMin view] setAutoresizingMask:NSViewWidthSizable];

    NSDictionary *map = [NSDictionary dictionaryWithObjectsAndKeys:
        first, @"first",
        soloMin, @"soloMin",
        second, @"second",
        nil];
    NSArray *ids = [NSArray arrayWithObjects:@"first", @"soloMin", @"second", nil];
    RelayoutToolbarDelegate *del = [[RelayoutToolbarDelegate alloc] initWithIdentifiers:ids items:map];

    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"tb-minmax"];
    [tb setDisplayMode:NSToolbarDisplayModeIconAndLabel];
    [tb setDelegate:del];
    [win setToolbar:tb];

    NSRect r1Init = winRectOf([first view]);
    NSRect rSoloInit = winRectOf([soloMin view]);
    NSRect r2Init = winRectOf([second view]);
    CHECK(fabs(NSWidth(r1Init) - 80.0) < 1.0,
          "initial first width=%.1f want 80", (double)NSWidth(r1Init));
    CHECK(fabs(NSWidth(rSoloInit) - 60.0) < 1.0,
          "initial soloMin width=%.1f want 60", (double)NSWidth(rSoloInit));
    CHECK(NSMinX(r2Init) >= NSMaxX(rSoloInit) - 0.5,
          "initial second.minX=%.1f overlaps soloMin.maxX=%.1f",
          (double)NSMinX(r2Init), (double)NSMaxX(rSoloInit));

    /* 1a. Transition _hasExplicitSizes NO -> YES via setMinSize: alone (no setMaxSize:) */
    [soloMin setMinSize:NSMakeSize(150, 24)];
    NSRect rSoloGrow1 = winRectOf([soloMin view]);
    NSRect r2AfterSolo1 = winRectOf([second view]);
    CHECK(fabs(NSWidth(rSoloGrow1) - 150.0) < 1.0,
          "after isolated setMinSize(150): soloMin width=%.1f want 150", (double)NSWidth(rSoloGrow1));
    CHECK(NSMinX(r2AfterSolo1) >= NSMaxX(rSoloGrow1) - 0.5,
          "after isolated setMinSize(150): second.minX=%.1f overlaps soloMin.maxX=%.1f",
          (double)NSMinX(r2AfterSolo1), (double)NSMaxX(rSoloGrow1));
    CHECK(NSMinX(r2AfterSolo1) > NSMinX(r2Init) + 80.0,
          "after isolated setMinSize(150): second did not shift right (%.1f -> %.1f)",
          (double)NSMinX(r2Init), (double)NSMinX(r2AfterSolo1));

    /* 1b. Shrink soloMin via setMinSize: alone (hadExplicit already YES) */
    [soloMin setMinSize:NSMakeSize(60, 24)];
    NSRect rSoloShrink = winRectOf([soloMin view]);
    NSRect r2AfterSolo2 = winRectOf([second view]);
    CHECK(fabs(NSWidth(rSoloShrink) - 60.0) < 1.0,
          "after isolated setMinSize(60): soloMin width=%.1f want 60", (double)NSWidth(rSoloShrink));
    CHECK(NSMinX(r2AfterSolo2) < NSMinX(r2AfterSolo1) - 80.0,
          "after isolated setMinSize(60): second did not shift left (%.1f -> %.1f)",
          (double)NSMinX(r2AfterSolo1), (double)NSMinX(r2AfterSolo2));

    /* 1c. Grow minSize + maxSize after attachment */
    [first setMinSize:NSMakeSize(220, 24)];
    [first setMaxSize:NSMakeSize(220, 24)];
    NSRect r1Grow = winRectOf([first view]);
    NSRect r2Grow = winRectOf([second view]);
    CHECK(fabs(NSWidth(r1Grow) - 220.0) < 1.0,
          "after setMinSize/setMaxSize(220): first width=%.1f want 220", (double)NSWidth(r1Grow));
    CHECK(NSMinX(r2Grow) >= NSMaxX(r1Grow) - 0.5,
          "after grow: second.minX=%.1f overlaps first.maxX=%.1f",
          (double)NSMinX(r2Grow), (double)NSMaxX(r1Grow));
    CHECK(NSMinX(r2Grow) > NSMinX(r2AfterSolo2) + 100.0,
          "after grow: second did not shift right (%.1f -> %.1f)",
          (double)NSMinX(r2AfterSolo2), (double)NSMinX(r2Grow));

    /* 2. Allow flexible expansion via setMaxSize:, then shrink back */
    [first setMaxSize:NSMakeSize(360, 24)];
    NSRect r1Flex = winRectOf([first view]);
    NSRect r2Flex = winRectOf([second view]);
    CHECK(fabs(NSWidth(r1Flex) - 360.0) < 1.0,
          "after setMaxSize(360): first width=%.1f want 360", (double)NSWidth(r1Flex));
    CHECK(NSMinX(r2Flex) >= NSMaxX(r1Flex) - 0.5,
          "after flex expand: second.minX=%.1f overlaps first.maxX=%.1f",
          (double)NSMinX(r2Flex), (double)NSMaxX(r1Flex));

    [first setMinSize:NSMakeSize(90, 24)];
    [first setMaxSize:NSMakeSize(90, 24)];
    NSRect r1Shrink = winRectOf([first view]);
    NSRect r2Shrink = winRectOf([second view]);
    CHECK(fabs(NSWidth(r1Shrink) - 90.0) < 1.0,
          "after shrink(90): first width=%.1f want 90", (double)NSWidth(r1Shrink));
    CHECK(NSMinX(r2Shrink) < NSMinX(r2Flex) - 200.0,
          "after shrink: second did not shift left (%.1f -> %.1f)",
          (double)NSMinX(r2Flex), (double)NSMinX(r2Shrink));

    /* 3. Height change on a vertically resizable view when toolbar height does not change */
    [[first view] setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [first setMinSize:NSMakeSize(90, 12)];
    [first setMaxSize:NSMakeSize(90, 12)];
    CHECK(fabs(NSHeight([[first view] frame]) - 12.0) < 1.0,
          "after height shrink(12): height=%.1f want 12", (double)NSHeight([[first view] frame]));
    [first setMinSize:NSMakeSize(90, 24)];
    [first setMaxSize:NSMakeSize(90, 24)];
    CHECK(fabs(NSHeight([[first view] frame]) - 24.0) < 1.0,
          "after height restore(24): height=%.1f want 24", (double)NSHeight([[first view] frame]));

    /* 4. Lengthening label in IconAndLabel mode widens item and shifts neighbor */
    NSRect r2BeforeLabel = winRectOf([second view]);
    [first setLabel:@"Very Long Toolbar Item Label Name"];
    NSRect r1AfterLabel = winRectOf([[first view] superview]);
    NSRect r2AfterLabel = winRectOf([second view]);
    CHECK(NSWidth(r1AfterLabel) > 140.0,
          "after long setLabel: enclosing width=%.1f want >140", (double)NSWidth(r1AfterLabel));
    CHECK(NSMinX(r2AfterLabel) > NSMinX(r2BeforeLabel) + 40.0,
          "after long setLabel: second did not shift right (%.1f -> %.1f)",
          (double)NSMinX(r2BeforeLabel), (double)NSMinX(r2AfterLabel));
    CHECK(NSMinX(r2AfterLabel) >= NSMaxX(r1AfterLabel) - 0.5,
          "after long setLabel: second.minX=%.1f overlaps first.maxX=%.1f",
          (double)NSMinX(r2AfterLabel), (double)NSMaxX(r1AfterLabel));

    /* Shortening label shrinks back, including nil -> non-nil transition */
    [first setLabel:nil];
    NSRect r2NilLabel = winRectOf([second view]);
    CHECK(NSMinX(r2NilLabel) < NSMinX(r2AfterLabel) - 40.0,
          "after nil setLabel: second did not shift left (%.1f -> %.1f)",
          (double)NSMinX(r2AfterLabel), (double)NSMinX(r2NilLabel));

    [first setLabel:@"Very Long Toolbar Item Label Name"];
    NSRect r2FromNil = winRectOf([second view]);
    CHECK(NSMinX(r2FromNil) > NSMinX(r2NilLabel) + 40.0,
          "after nil -> long setLabel: second did not shift right (%.1f -> %.1f)",
          (double)NSMinX(r2NilLabel), (double)NSMinX(r2FromNil));

    [first setLabel:@"A"];
    NSRect r2ShortLabel = winRectOf([second view]);
    CHECK(NSMinX(r2ShortLabel) < NSMinX(r2FromNil) - 40.0,
          "after short setLabel: second did not shift left (%.1f -> %.1f)",
          (double)NSMinX(r2FromNil), (double)NSMinX(r2ShortLabel));

    /* In IconOnly mode, lengthening label does not widen the item */
    [tb setDisplayMode:NSToolbarDisplayModeIconOnly];
    NSRect r2IconOnlyBefore = winRectOf([second view]);
    [first setLabel:@"Extremely Long Label Ignored In IconOnly Mode"];
    NSRect r2IconOnlyAfter = winRectOf([second view]);
    CHECK(fabs(NSMinX(r2IconOnlyAfter) - NSMinX(r2IconOnlyBefore)) < 0.5,
          "IconOnly setLabel should not shift neighbor (%.1f -> %.1f)",
          (double)NSMinX(r2IconOnlyBefore), (double)NSMinX(r2IconOnlyAfter));

    [win close];
    [win release];
    [tb release];
    [del release];
}

static void testDescendantIntrinsicSizeRelayout(void) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 200)
                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];

    /* Container view (no explicit min/max on item) wrapping a constrained NSTextField */
    NSView *container = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 24)] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];
    [field setEditable:NO];
    [field setBezeled:NO];
    [field setDrawsBackground:NO];
    [field setStringValue:@"Hi"];
    [field setTranslatesAutoresizingMaskIntoConstraints:NO];
    [container addSubview:field];

    NSArray *cs = [NSArray arrayWithObjects:
        [NSLayoutConstraint constraintWithItem:field attribute:NSLayoutAttributeLeading
                                     relatedBy:NSLayoutRelationEqual toItem:container
                                     attribute:NSLayoutAttributeLeading multiplier:1.0 constant:4.0],
        [NSLayoutConstraint constraintWithItem:container attribute:NSLayoutAttributeTrailing
                                     relatedBy:NSLayoutRelationEqual toItem:field
                                     attribute:NSLayoutAttributeTrailing multiplier:1.0 constant:4.0],
        [NSLayoutConstraint constraintWithItem:field attribute:NSLayoutAttributeTop
                                     relatedBy:NSLayoutRelationEqual toItem:container
                                     attribute:NSLayoutAttributeTop multiplier:1.0 constant:2.0],
        [NSLayoutConstraint constraintWithItem:container attribute:NSLayoutAttributeBottom
                                     relatedBy:NSLayoutRelationEqual toItem:field
                                     attribute:NSLayoutAttributeBottom multiplier:1.0 constant:2.0],
        nil];
    [container addConstraints:cs];

    NSToolbarItem *dynItem = [[[NSToolbarItem alloc] initWithItemIdentifier:@"dyn"] autorelease];
    [dynItem setLabel:@""];
    [dynItem setView:container];

    NSToolbarItem *neighbor = makeViewItem(@"neighbor", @"", NSMakeSize(80, 24));
    [neighbor setMinSize:NSMakeSize(80, 24)];
    [neighbor setMaxSize:NSMakeSize(80, 24)];

    NSDictionary *map = [NSDictionary dictionaryWithObjectsAndKeys:
        dynItem, @"dyn",
        neighbor, @"neighbor",
        nil];
    NSArray *ids = [NSArray arrayWithObjects:@"dyn", @"neighbor", nil];
    RelayoutToolbarDelegate *del = [[RelayoutToolbarDelegate alloc] initWithIdentifiers:ids items:map];

    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"tb-descendant"];
    [tb setDisplayMode:NSToolbarDisplayModeIconOnly];
    [tb setDelegate:del];
    [win setToolbar:tb];

    NSRect rDyn1 = winRectOf(container);
    NSRect rNbr1 = winRectOf([neighbor view]);
    CHECK(NSWidth(rDyn1) > 10.0 && NSWidth(rDyn1) < 100.0,
          "initial descendant container width=%.1f expected (10..100)", (double)NSWidth(rDyn1));
    CHECK(NSMinX(rNbr1) >= NSMaxX(rDyn1) - 0.5,
          "initial neighbor.minX=%.1f overlaps dyn.maxX=%.1f",
          (double)NSMinX(rNbr1), (double)NSMaxX(rDyn1));

    /* Grow descendant text: invalidation must propagate up through container to NSToolbarItemView */
    [field setStringValue:@"TestXcodeOnLinux - My Mac (Apple Silicon)"];
    NSRect rDyn2 = winRectOf(container);
    NSRect rNbr2 = winRectOf([neighbor view]);
    CHECK(NSWidth(rDyn2) > NSWidth(rDyn1) + 120.0,
          "after descendant string grew: width %.1f -> %.1f (expected +120)",
          (double)NSWidth(rDyn1), (double)NSWidth(rDyn2));
    CHECK(NSMinX(rNbr2) >= NSMaxX(rDyn2) - 0.5,
          "after descendant grew: neighbor.minX=%.1f overlaps dyn.maxX=%.1f",
          (double)NSMinX(rNbr2), (double)NSMaxX(rDyn2));

    /* Shrink descendant text back */
    [field setStringValue:@"Hi"];
    NSRect rDyn3 = winRectOf(container);
    NSRect rNbr3 = winRectOf([neighbor view]);
    CHECK(fabs(NSWidth(rDyn3) - NSWidth(rDyn1)) < 2.0,
          "after descendant shrunk: width=%.1f want ~%.1f",
          (double)NSWidth(rDyn3), (double)NSWidth(rDyn1));
    CHECK(NSMinX(rNbr3) < NSMinX(rNbr2) - 120.0,
          "after descendant shrunk: neighbor did not shift left (%.1f -> %.1f)",
          (double)NSMinX(rNbr2), (double)NSMinX(rNbr3));

    [win close];
    [win release];
    [tb release];
    [del release];
}

static void testVisibilityPriorityRelayout(void) {
    /* Width 300: 10pt margins + 32pt overflow arrow leave 258pt -> two 110pt items fit, third overflows. */
    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];

    NSToolbarItem *a = makeViewItem(@"a", @"", NSMakeSize(110, 24));
    [a setMinSize:NSMakeSize(110, 24)];
    [a setMaxSize:NSMakeSize(110, 24)];
    [a setVisibilityPriority:NSToolbarItemVisibilityPriorityStandard];

    NSToolbarItem *b = makeViewItem(@"b", @"", NSMakeSize(110, 24));
    [b setMinSize:NSMakeSize(110, 24)];
    [b setMaxSize:NSMakeSize(110, 24)];
    [b setVisibilityPriority:NSToolbarItemVisibilityPriorityStandard];

    NSToolbarItem *c = makeViewItem(@"c", @"", NSMakeSize(110, 24));
    [c setMinSize:NSMakeSize(110, 24)];
    [c setMaxSize:NSMakeSize(110, 24)];
    [c setVisibilityPriority:NSToolbarItemVisibilityPriorityLow];

    NSDictionary *map = [NSDictionary dictionaryWithObjectsAndKeys:
        a, @"a", b, @"b", c, @"c", nil];
    NSArray *ids = [NSArray arrayWithObjects:@"a", @"b", @"c", nil];
    RelayoutToolbarDelegate *del = [[RelayoutToolbarDelegate alloc] initWithIdentifiers:ids items:map];

    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"tb-prio"];
    [tb setDisplayMode:NSToolbarDisplayModeIconOnly];
    [tb setDelegate:del];
    [win setToolbar:tb];

    CHECK([[tb visibleItems] count] == 2,
          "initial: expected 2 visible items, got %lu", (unsigned long)[[tb visibleItems] count]);
    CHECK([[tb visibleItems] containsObject:a], "initial: a should be visible");
    CHECK([[tb visibleItems] containsObject:b], "initial: b should be visible");
    CHECK(![[tb visibleItems] containsObject:c], "initial: low-priority c should overflow");

    /* Raise c's priority above a and b: toolbar must relayout, keeping a and c while overflowing trailing b */
    [c setVisibilityPriority:NSToolbarItemVisibilityPriorityHigh];
    CHECK([[tb visibleItems] count] == 2,
          "after raising priority: expected 2 visible items, got %lu", (unsigned long)[[tb visibleItems] count]);
    CHECK([[tb visibleItems] containsObject:a], "after raising priority: a should remain visible");
    CHECK([[tb visibleItems] containsObject:c], "after raising priority: c should be visible");
    CHECK(![[tb visibleItems] containsObject:b], "after raising c: trailing b should overflow");

    [win close];
    [win release];
    [tb release];
    [del release];
}

static void testUnattachedItemSettersSafe(void) {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:@"detached"];
    [item setMinSize:NSMakeSize(60, 20)];
    [item setMaxSize:NSMakeSize(120, 20)];
    [item setLabel:@"Detached"];
    [item setLabel:@"Detached"];
    [item setLabel:nil];
    [item setVisibilityPriority:NSToolbarItemVisibilityPriorityHigh];
    CHECK(fabs([item minSize].width - 60.0) < 0.5, "detached minSize width");
    CHECK(fabs([item maxSize].width - 120.0) < 0.5, "detached maxSize width");
    CHECK([item visibilityPriority] == NSToolbarItemVisibilityPriorityHigh, "detached priority");
    [item release];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    testMinMaxSizeAndLabelRelayout();
    testDescendantIntrinsicSizeRelayout();
    testVisibilityPriorityRelayout();
    testUnattachedItemSettersSafe();

    [pool drain];
    if (g_failures) {
        fprintf(stderr, "FAILED: %d of %d checks\n", g_failures, g_checks);
        return 1;
    }
    printf("PASS: appkit-toolbar-item-relayout (%d checks)\n", g_checks);
    return 0;
}
