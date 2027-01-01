// Tests for NSSegmentedControl/NSSegmentedCell -setAccessibilityUserInputLabels:forSegment:,
// NSSegmentedControl -toolbarAppearance/-setToolbarAppearance:, and
// NSSearchToolbarItem -minimumWidthForSearchFieldRepresentation / -preferredWidthForSearchFieldRepresentation.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef void (*SetObjSegFn)(id, SEL, id, NSInteger);
typedef id (*GetObjSegFn)(id, SEL, NSInteger);
typedef void (*SetIntFn)(id, SEL, NSInteger);
typedef NSInteger (*GetIntFn)(id, SEL);
typedef void (*SetFloatFn)(id, SEL, CGFloat);
typedef CGFloat (*GetFloatFn)(id, SEL);

static void testSegmentedUserInputLabels(void)
{
    NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 240, 24)];
    [control setSegmentCount: 3];
    [control setLabel: @"Day" forSegment: 0];
    [control setToolTip: @"Day view" forSegment: 0];
    id cell = [control cell];

    SEL setSel = sel_registerName("setAccessibilityUserInputLabels:forSegment:");
    SEL getSel = sel_registerName("accessibilityUserInputLabelsForSegment:");
    CHECK([control respondsToSelector: setSel]);
    CHECK([control respondsToSelector: getSel]);
    CHECK([cell respondsToSelector: setSel]);
    CHECK([cell respondsToSelector: getSel]);
    if (![control respondsToSelector: setSel] || ![control respondsToSelector: getSel] ||
        ![cell respondsToSelector: setSel] || ![cell respondsToSelector: getSel]) {
        [control release];
        return;
    }

    CHECK(((GetObjSegFn) objc_msgSend)(control, getSel, 0) == nil);
    CHECK(((GetObjSegFn) objc_msgSend)(cell, getSel, 0) == nil);

    NSMutableArray *labels = [NSMutableArray arrayWithObjects: @"Day", @"Today", nil];
    ((SetObjSegFn) objc_msgSend)(control, setSel, labels, 0);
    [labels addObject: @"Mutated"];

    NSArray *expected0 = [NSArray arrayWithObjects: @"Day", @"Today", nil];
    CHECK([((GetObjSegFn) objc_msgSend)(control, getSel, 0) isEqual: expected0]);
    CHECK([((GetObjSegFn) objc_msgSend)(cell, getSel, 0) isEqual: expected0]);
    CHECK(((GetObjSegFn) objc_msgSend)(control, getSel, 1) == nil);

    NSArray *expected1 = [[NSArray alloc] initWithObjects: @"Week", nil];
    ((SetObjSegFn) objc_msgSend)(cell, setSel, expected1, 1);
    [expected1 release];
    // Self-assignment with retain count 1 must copy before releasing.
    id stored1 = ((GetObjSegFn) objc_msgSend)(control, getSel, 1);
    ((SetObjSegFn) objc_msgSend)(control, setSel, stored1, 1);
    NSArray *check1 = [NSArray arrayWithObject: @"Week"];
    CHECK([((GetObjSegFn) objc_msgSend)(control, getSel, 1) isEqual: check1]);
    CHECK([((GetObjSegFn) objc_msgSend)(control, getSel, 0) isEqual: expected0]);
    CHECK([[control labelForSegment: 0] isEqual: @"Day"]);
    CHECK([[control toolTipForSegment: 0] isEqual: @"Day view"]);

    ((SetObjSegFn) objc_msgSend)(control, setSel, nil, 0);
    CHECK(((GetObjSegFn) objc_msgSend)(control, getSel, 0) == nil);
    CHECK([((GetObjSegFn) objc_msgSend)(control, getSel, 1) isEqual: check1]);

    [control setSegmentCount: 4];
    CHECK(((GetObjSegFn) objc_msgSend)(control, getSel, 3) == nil);
    CHECK([((GetObjSegFn) objc_msgSend)(control, getSel, 1) isEqual: check1]);

    BOOL raised = NO;
    @try { ((SetObjSegFn) objc_msgSend)(control, setSel, check1, 9); }
    @catch (NSException *e) { raised = [[e name] isEqual: NSRangeException]; }
    CHECK(raised);

    raised = NO;
    @try { (void) ((GetObjSegFn) objc_msgSend)(control, getSel, -1); }
    @catch (NSException *e) { raised = [[e name] isEqual: NSRangeException]; }
    CHECK(raised);

    raised = NO;
    @try { ((SetObjSegFn) objc_msgSend)(cell, setSel, check1, 4); }
    @catch (NSException *e) { raised = [[e name] isEqual: NSRangeException]; }
    CHECK(raised);

    [control release];
}

static void testSegmentedToolbarAppearance(void)
{
    NSSegmentedControl *first = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)];
    NSSegmentedControl *second = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)];
    SEL setSel = sel_registerName("setToolbarAppearance:");
    SEL getSel = sel_registerName("toolbarAppearance");

    CHECK([first respondsToSelector: setSel]);
    CHECK([first respondsToSelector: getSel]);
    if (![first respondsToSelector: setSel] || ![first respondsToSelector: getSel]) {
        [first release];
        [second release];
        return;
    }

    CHECK(((GetIntFn) objc_msgSend)(first, getSel) == 0);
    CHECK(((GetIntFn) objc_msgSend)(second, getSel) == 0);

    [first setSegmentDistribution: NSSegmentDistributionFillEqually];
    [first setSpringLoaded: YES];

    ((SetIntFn) objc_msgSend)(first, setSel, 2);
    ((SetIntFn) objc_msgSend)(second, setSel, -1);
    CHECK(((GetIntFn) objc_msgSend)(first, getSel) == 2);
    CHECK(((GetIntFn) objc_msgSend)(second, getSel) == -1);
    CHECK([first segmentDistribution] == NSSegmentDistributionFillEqually);
    CHECK([first isSpringLoaded] == YES);

    ((SetIntFn) objc_msgSend)(first, setSel, 0);
    CHECK(((GetIntFn) objc_msgSend)(first, getSel) == 0);
    CHECK(((GetIntFn) objc_msgSend)(second, getSel) == -1);

    [first release];
    [second release];
}

static void testSearchToolbarItemWidths(void)
{
    NSSearchToolbarItem *item = [[NSSearchToolbarItem alloc] initWithItemIdentifier: @"search"];
    SEL setMinSel = sel_registerName("setMinimumWidthForSearchFieldRepresentation:");
    SEL getMinSel = sel_registerName("minimumWidthForSearchFieldRepresentation");
    SEL setPrefSel = sel_registerName("setPreferredWidthForSearchFieldRepresentation:");
    SEL getPrefSel = sel_registerName("preferredWidthForSearchFieldRepresentation");

    CHECK([item respondsToSelector: setMinSel]);
    CHECK([item respondsToSelector: getMinSel]);
    CHECK([item respondsToSelector: setPrefSel]);
    CHECK([item respondsToSelector: getPrefSel]);
    if (![item respondsToSelector: setMinSel] || ![item respondsToSelector: getMinSel] ||
        ![item respondsToSelector: setPrefSel] || ![item respondsToSelector: getPrefSel]) {
        [item release];
        return;
    }

    CHECK(((GetFloatFn) objc_msgSend)(item, getPrefSel) == [item preferredWidthForSearchField]);
    CHECK(((GetFloatFn) objc_msgSend)(item, getMinSel) == 0);

    ((SetFloatFn) objc_msgSend)(item, setPrefSel, 260);
    CHECK([item preferredWidthForSearchField] == 260);
    CHECK(((GetFloatFn) objc_msgSend)(item, getPrefSel) == 260);
    CHECK([[item searchField] frame].size.width == 260);
    CHECK([item maxSize].width == 260);
    CHECK([item minSize].width == 260);

    ((SetFloatFn) objc_msgSend)(item, setMinSel, 120);
    CHECK(((GetFloatFn) objc_msgSend)(item, getMinSel) == 120);
    CHECK([item minSize].width == 120);
    CHECK([item maxSize].width == 260);
    CHECK([[item searchField] frame].size.width == 260);

    // Minimum larger than preferred clamps minSize.width to preferred until preferred grows.
    ((SetFloatFn) objc_msgSend)(item, setMinSel, 320);
    CHECK(((GetFloatFn) objc_msgSend)(item, getMinSel) == 320);
    CHECK([item minSize].width == 260);
    CHECK([item maxSize].width == 260);

    ((SetFloatFn) objc_msgSend)(item, setPrefSel, 400);
    CHECK([item minSize].width == 320);
    CHECK([item maxSize].width == 400);

    // Non-finite or out-of-domain values are ignored.
    ((SetFloatFn) objc_msgSend)(item, setMinSel, -10);
    ((SetFloatFn) objc_msgSend)(item, setMinSel, NAN);
    ((SetFloatFn) objc_msgSend)(item, setMinSel, INFINITY);
    CHECK(((GetFloatFn) objc_msgSend)(item, getMinSel) == 320);

    ((SetFloatFn) objc_msgSend)(item, setPrefSel, 0);
    ((SetFloatFn) objc_msgSend)(item, setPrefSel, -5);
    ((SetFloatFn) objc_msgSend)(item, setPrefSel, NAN);
    ((SetFloatFn) objc_msgSend)(item, setPrefSel, INFINITY);
    CHECK(((GetFloatFn) objc_msgSend)(item, getPrefSel) == 400);

    NSSearchToolbarItem *copy = [item copy];
    CHECK(((GetFloatFn) objc_msgSend)(copy, getMinSel) == 320);
    CHECK(((GetFloatFn) objc_msgSend)(copy, getPrefSel) == 400);
    CHECK([copy minSize].width == 320);
    CHECK([copy maxSize].width == 400);
    ((SetFloatFn) objc_msgSend)(copy, setMinSel, 100);
    CHECK(((GetFloatFn) objc_msgSend)(item, getMinSel) == 320);
    [copy release];

    ((SetFloatFn) objc_msgSend)(item, setMinSel, 0);
    CHECK(((GetFloatFn) objc_msgSend)(item, getMinSel) == 0);
    CHECK([item minSize].width == 400);

    // Replacing searchField preserves configured widths and adopts the new field's height.
    ((SetFloatFn) objc_msgSend)(item, setMinSel, 150);
    NSSearchField *replacement = [[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
    [item setSearchField: replacement];
    [replacement release];
    CHECK([[item searchField] frame].size.width == 400);
    CHECK([item minSize].width == 150);
    CHECK([item minSize].height == 22);
    CHECK([item maxSize].width == 400);
    CHECK([item maxSize].height == 22);

    // Setting widths while searchField is nil must not zero out minSize/maxSize height,
    // and installing a field afterward applies the stored widths.
    [item setSearchField: nil];
    ((SetFloatFn) objc_msgSend)(item, setPrefSel, 300);
    ((SetFloatFn) objc_msgSend)(item, setMinSel, 140);
    CHECK([item minSize].height == 22);
    CHECK([item maxSize].height == 22);
    NSSearchField *afterNil = [[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)];
    [item setSearchField: afterNil];
    [afterNil release];
    CHECK([[item searchField] frame].size.width == 300);
    CHECK([item minSize].width == 140);
    CHECK([item minSize].height == 24);
    CHECK([item maxSize].width == 300);
    CHECK([item maxSize].height == 24);

    [item release];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        testSegmentedUserInputLabels();
        testSegmentedToolbarAppearance();
        testSearchToolbarItemWidths();
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
