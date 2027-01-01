/*
 * Guest test: NSToolbarView layoutViews must not re-add enclosing item views
 * that are already subviews of the toolbar view, so fast-enumerating
 * [toolbarView subviews] during a relayout (e.g. DVTStructuredLayoutKit)
 * does not raise NSGenericException, while overflowed items still detach
 * and re-attach when space returns.
 */
#import <AppKit/AppKit.h>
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

@interface ToolbarEnumDelegate : NSObject <NSToolbarDelegate> {
    NSArray *_identifiers;
    NSArray *_allowedIdentifiers;
    NSDictionary *_itemsById;
}
- (id)initWithIdentifiers:(NSArray *)ids allowed:(NSArray *)allowed items:(NSDictionary *)items;
@end

@implementation ToolbarEnumDelegate

- (id)initWithIdentifiers:(NSArray *)ids allowed:(NSArray *)allowed items:(NSDictionary *)items {
    self = [super init];
    if (self) {
        _identifiers = [ids copy];
        _allowedIdentifiers = [allowed copy];
        _itemsById = [items copy];
    }
    return self;
}

- (void)dealloc {
    [_identifiers release];
    [_allowedIdentifiers release];
    [_itemsById release];
    [super dealloc];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return _allowedIdentifiers;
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

static NSToolbarItem *makeItem(NSString *ident, CGFloat width) {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    [item setLabel:ident];
    NSView *v = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, 28)] autorelease];
    [item setView:v];
    [item setMinSize:NSMakeSize(width, 28)];
    [item setMaxSize:NSMakeSize(width, 28)];
    return item;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 300)
                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [win setReleasedWhenClosed:NO];

    NSToolbarItem *itemA = makeItem(@"a", 100);
    NSToolbarItem *itemB = makeItem(@"b", 100);
    NSToolbarItem *itemC = makeItem(@"c", 100);
    NSToolbarItem *itemMid = makeItem(@"mid", 100);
    [itemMid setVisibilityPriority:NSToolbarItemVisibilityPriorityLow];
    NSArray *ids = [NSArray arrayWithObjects:@"a", @"b", @"c", nil];
    NSArray *allowedIds = [NSArray arrayWithObjects:@"a", @"mid", @"b", @"c", nil];
    NSDictionary *map = [NSDictionary dictionaryWithObjectsAndKeys:
        itemA, @"a",
        itemMid, @"mid",
        itemB, @"b",
        itemC, @"c",
        nil];
    ToolbarEnumDelegate *del = [[ToolbarEnumDelegate alloc] initWithIdentifiers:ids allowed:allowedIds items:map];

    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"tb-enum"];
    [tb setDisplayMode:NSToolbarDisplayModeIconOnly];
    [tb setDelegate:del];
    [win setToolbar:tb];

    NSView *enclosingA = [[itemA view] superview];
    NSView *enclosingB = [[itemB view] superview];
    NSView *enclosingC = [[itemC view] superview];
    NSView *toolbarView = [enclosingA superview];

    CHECK(enclosingA != nil, "itemA missing enclosing view");
    CHECK(enclosingB != nil, "itemB missing enclosing view");
    CHECK(enclosingC != nil, "itemC missing enclosing view");
    CHECK(toolbarView != nil, "toolbarView missing");
    CHECK([[toolbarView subviews] count] == 3,
          "expected 3 toolbar subviews, got %lu",
          (unsigned long)[[toolbarView subviews] count]);

    /* Test 1: relayout during fast enumeration of [toolbarView subviews] must not mutate it */
    CGFloat widthBefore = NSWidth([toolbarView frame]);
    CGFloat widthAfter = widthBefore;
    NSArray *before = [[toolbarView subviews] copy];
    NSException *caught = nil;
    NSUInteger enumerated = 0;
    @try {
        for (NSView *sub in [toolbarView subviews]) {
            if (enumerated == 0) {
                [win setFrame:NSMakeRect(0, 0, 560, 300) display:NO];
                widthAfter = NSWidth([toolbarView frame]);
            }
            enumerated++;
            (void)sub;
        }
    } @catch (NSException *ex) {
        caught = [[ex retain] autorelease];
    }

    CHECK(caught == nil, "unexpected exception during relayout: %s (%s)",
          [[caught name] UTF8String], [[caught reason] UTF8String]);
    CHECK(widthAfter > widthBefore,
          "toolbarView did not resize during relayout (%.1f -> %.1f)",
          (double)widthBefore, (double)widthAfter);
    CHECK(enumerated == 3, "enumerated=%lu want 3", (unsigned long)enumerated);
    CHECK([[toolbarView subviews] isEqualToArray:before],
          "toolbar subviews order/identity changed on relayout");
    CHECK([enclosingA superview] == toolbarView, "enclosingA detached unexpectedly");
    [before release];

    /* Test 2: overflow still detaches an item view and widening re-attaches it */
    [win setFrame:NSMakeRect(0, 0, 140, 300) display:NO];
    CHECK([enclosingC superview] == nil, "overflowed itemC enclosing view still attached");
    CHECK([[toolbarView subviews] count] < 3,
          "expected < 3 subviews on overflow, got %lu",
          (unsigned long)[[toolbarView subviews] count]);

    [win setFrame:NSMakeRect(0, 0, 560, 300) display:NO];
    CHECK([enclosingC superview] == toolbarView, "itemC enclosing view did not re-attach");
    CHECK([[toolbarView subviews] count] == 3,
          "expected 3 subviews after widening, got %lu",
          (unsigned long)[[toolbarView subviews] count]);

    /* Test 3: mid-list insert and non-trailing overflow + restore preserve subview order */
    [tb insertItemWithItemIdentifier:@"mid" atIndex:1];
    NSView *enclosingMid = [[itemMid view] superview];
    NSArray *expectedOrder = [NSArray arrayWithObjects:enclosingA, enclosingMid, enclosingB, enclosingC, nil];
    CHECK(enclosingMid != nil && [enclosingMid superview] == toolbarView,
          "inserted mid enclosing view missing from toolbarView");
    CHECK([[toolbarView subviews] isEqualToArray:expectedOrder],
          "subviews order mismatch after mid-list insert");

    [win setFrame:NSMakeRect(0, 0, 400, 300) display:NO];
    CHECK([enclosingMid superview] == nil,
          "low-priority mid item did not detach on narrow width (tb=%.1f)",
          (double)NSWidth([toolbarView frame]));
    CHECK([enclosingC superview] == toolbarView,
          "higher-priority itemC should remain attached (tb=%.1f)",
          (double)NSWidth([toolbarView frame]));

    [win setFrame:NSMakeRect(0, 0, 560, 300) display:NO];
    CHECK([enclosingMid superview] == toolbarView, "mid item did not re-attach on widen");
    CHECK([[toolbarView subviews] isEqualToArray:expectedOrder],
          "subviews order not preserved after non-trailing overflow restore");

    /* Test 4: leading (index 0) overflow + restore preserves leading order via NSWindowBelow */
    [itemMid setVisibilityPriority:NSToolbarItemVisibilityPriorityStandard];
    [itemA setVisibilityPriority:NSToolbarItemVisibilityPriorityLow];
    [win setFrame:NSMakeRect(0, 0, 400, 300) display:NO];
    CHECK([enclosingA superview] == nil,
          "low-priority leading itemA did not detach on narrow width (tb=%.1f)",
          (double)NSWidth([toolbarView frame]));
    CHECK([enclosingMid superview] == toolbarView && [enclosingC superview] == toolbarView,
          "higher-priority items should remain attached when itemA detaches");

    [win setFrame:NSMakeRect(0, 0, 560, 300) display:NO];
    CHECK([enclosingA superview] == toolbarView, "leading itemA did not re-attach on widen");
    CHECK([[toolbarView subviews] isEqualToArray:expectedOrder],
          "subviews order not preserved after leading overflow restore");

    [win close];
    [win release];
    [tb release];
    [del release];

    if (g_failures == 0) {
        printf("ALL PASSED (%d checks)\n", g_checks);
    } else {
        printf("FAILED %d of %d checks\n", g_failures, g_checks);
    }
    [pool release];
    return g_failures ? 1 : 0;
}
