/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An inspector-like pane built only from public AppKit: a vertical stack view of sections, each a
// stack view of a disclosure header and a grid view of label and pop-up rows. The expected numbers
// follow from the documented behavior: a stack view arranges its views one after the other with its
// spacing; a hidden arranged view is detached (and takes no room) when detachesHiddenViews is set and
// comes back when shown; a grid view is as high as its rows plus the row spacing; a pop-up button
// bound to a model shows its content and writes the choice back; a text field with a formatter shows
// the formatted value. Frame based (no window): the views are laid out when their frames or contents
// change. Sizes are those of fixed-size stand-ins, so no font metrics matter.
// Build: clang -framework AppKit appkit-inspector-pane.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_NEAR(a, b) do { double a_ = (a), b_ = (b); if (fabs(a_ - b_) > 0.01) { fprintf(stderr, "FAIL line %d: %s = %g, want %g\n", __LINE__, #a, a_, b_); failures++; } } while (0)

@interface FixedSizeView : NSView {
    NSSize _size;
}
- (instancetype) initWithSize: (NSSize) size;
@end
@implementation FixedSizeView
- (instancetype) initWithSize: (NSSize) size {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, size.width, size.height)]))
        _size = size;
    return self;
}
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

static const CGFloat headerHeight = 20, labelWidth = 60, controlWidth = 100, rowHeight = 22, rowSpacing = 6, sectionSpacing = 4,
                     paneSpacing = 10;

static NSGridView *makeGrid(NSUInteger rows) {
    NSMutableArray *content = [NSMutableArray array];

    for (NSUInteger i = 0; i < rows; i++)
        [content addObject: [NSArray arrayWithObjects: [[[FixedSizeView alloc] initWithSize: NSMakeSize(labelWidth, 16)] autorelease],
                                                       [[[FixedSizeView alloc] initWithSize: NSMakeSize(controlWidth, rowHeight)] autorelease],
                                                       nil]];
    return [NSGridView gridViewWithViews: content];
}

static CGFloat gridHeight(NSUInteger rows) {
    return rows * rowHeight + (rows - 1) * rowSpacing;
}

// A section: a header and a body, one under the other.
static NSStackView *makeSection(NSView *header, NSView *body) {
    NSStackView *section = [NSStackView stackViewWithViews: [NSArray arrayWithObjects: header, body, nil]];

    [section setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [section setAlignment: NSLayoutAttributeLeading];
    [section setSpacing: sectionSpacing];
    [section setDetachesHiddenViews: YES];
    [section setFrame: NSMakeRect(0, 0, 200, 100)];
    return section;
}

static NSStackView *makePane(NSArray *sections) {
    NSStackView *pane = [NSStackView stackViewWithViews: sections];

    [pane setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [pane setAlignment: NSLayoutAttributeLeading];
    [pane setSpacing: paneSpacing];
    [pane setDetachesHiddenViews: YES];
    [pane setFrame: NSMakeRect(0, 0, 270, 500)];
    return pane;
}

// The distance of a view's top edge from the top of its (not flipped) superview.
static CGFloat fromTop(NSView *view) {
    return NSMaxY([[view superview] bounds]) - NSMaxY([view frame]);
}

static void test_grid_in_a_section_takes_its_rows(void) {
    NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
    NSGridView *grid = makeGrid(2);
    NSStackView *section = makeSection(header, grid);

    CHECK_NEAR([grid fittingSize].height, gridHeight(2));
    CHECK_NEAR([section intrinsicContentSize].height, headerHeight + sectionSpacing + gridHeight(2));
    CHECK_NEAR(NSHeight([grid frame]), gridHeight(2));
    CHECK_NEAR(fromTop(header), 0);
    CHECK_NEAR(fromTop(grid), headerHeight + sectionSpacing);
}

// Hiding the body collapses the section; showing it restores it.
static void test_hiding_the_body_collapses_the_section(void) {
    NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
    NSGridView *grid = makeGrid(3);
    NSStackView *section = makeSection(header, grid);

    [grid setHidden: YES];
    CHECK([[section arrangedSubviews] count] == 1);
    CHECK([[section detachedViews] count] == 1);
    CHECK_NEAR([section intrinsicContentSize].height, headerHeight);
    CHECK_NEAR(fromTop(header), 0);

    [grid setHidden: NO];
    CHECK([[section arrangedSubviews] count] == 2);
    CHECK([grid superview] == section);
    CHECK_NEAR([section intrinsicContentSize].height, headerHeight + sectionSpacing + gridHeight(3));
    CHECK_NEAR(fromTop(grid), headerHeight + sectionSpacing);
}

// The sections of the pane follow each other; hiding one moves the later ones up.
static void test_hiding_a_section_moves_the_later_sections_up(void) {
    NSMutableArray *sections = [NSMutableArray array];
    NSMutableArray *grids = [NSMutableArray array];

    for (int i = 0; i < 3; i++) {
        NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
        NSGridView *grid = makeGrid(2);

        [grids addObject: grid];
        [sections addObject: makeSection(header, grid)];
    }

    NSStackView *pane = makePane(sections);
    CGFloat sectionHeight = headerHeight + sectionSpacing + gridHeight(2);

    CHECK_NEAR(fromTop([sections objectAtIndex: 0]), 0);
    CHECK_NEAR(fromTop([sections objectAtIndex: 1]), sectionHeight + paneSpacing);
    CHECK_NEAR(fromTop([sections objectAtIndex: 2]), 2 * (sectionHeight + paneSpacing));

    // The whole section goes: the pane detaches it and the third section takes its place.
    [[sections objectAtIndex: 1] setHidden: YES];
    CHECK([[pane arrangedSubviews] count] == 2);
    CHECK_NEAR(fromTop([sections objectAtIndex: 2]), sectionHeight + paneSpacing);

    // Only the body of the first section goes: the section is the header high, and the others follow it.
    [[sections objectAtIndex: 1] setHidden: NO];
    [[grids objectAtIndex: 0] setHidden: YES];
    [pane layoutSubtreeIfNeeded];
    CHECK_NEAR(NSHeight([[sections objectAtIndex: 0] frame]), headerHeight);
    CHECK_NEAR(fromTop([sections objectAtIndex: 1]), headerHeight + paneSpacing);
    CHECK_NEAR(fromTop([sections objectAtIndex: 2]), headerHeight + paneSpacing + sectionHeight + paneSpacing);

    [[grids objectAtIndex: 0] setHidden: NO];
    [pane layoutSubtreeIfNeeded];
    CHECK_NEAR(NSHeight([[sections objectAtIndex: 0] frame]), sectionHeight);
    CHECK_NEAR(fromTop([sections objectAtIndex: 1]), sectionHeight + paneSpacing);
}

// A row of the grid that is hidden takes no room; the sections around it follow.
static void test_hiding_a_grid_row_shrinks_the_pane(void) {
    NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
    NSGridView *grid = makeGrid(3);
    NSStackView *section = makeSection(header, grid);
    NSStackView *pane = makePane([NSArray arrayWithObject: section]);

    [[grid rowAtIndex: 1] setHidden: YES];
    CHECK_NEAR([grid fittingSize].height, gridHeight(2));
    [pane layoutSubtreeIfNeeded];
    CHECK_NEAR(NSHeight([grid frame]), gridHeight(2));
    CHECK_NEAR(NSHeight([section frame]), headerHeight + sectionSpacing + gridHeight(2));
    [[grid rowAtIndex: 1] setHidden: NO];
    [pane layoutSubtreeIfNeeded];
    CHECK_NEAR(NSHeight([section frame]), headerHeight + sectionSpacing + gridHeight(3));
}

@interface Settings : NSObject {
    NSArray *_modes;
    NSNumber *_index;
    id _mode;
    NSNumber *_amount;
}
@property(retain) NSArray *modes;
@property(retain) NSNumber *index;
@property(retain) id mode;
@property(retain) NSNumber *amount;
@end
@implementation Settings
@synthesize modes = _modes, index = _index, mode = _mode, amount = _amount;
@end

static void test_bound_popups_in_a_grid_follow_the_model(void) {
    Settings *settings = [[Settings new] autorelease];
    NSPopUpButton *byIndex = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, controlWidth, rowHeight) pullsDown: NO] autorelease];
    NSPopUpButton *byValue = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, controlWidth, rowHeight) pullsDown: NO] autorelease];
    NSGridView *grid = [NSGridView gridViewWithViews: [NSArray arrayWithObjects:
            [NSArray arrayWithObjects: [[[FixedSizeView alloc] initWithSize: NSMakeSize(labelWidth, 16)] autorelease], byIndex, nil],
            [NSArray arrayWithObjects: [[[FixedSizeView alloc] initWithSize: NSMakeSize(labelWidth, 16)] autorelease], byValue, nil], nil]];

    settings.modes = [NSArray arrayWithObjects: @"Debug", @"Release", @"Profile", nil];
    settings.index = [NSNumber numberWithInt: 2];
    settings.mode = @"Release";
    [byIndex bind: NSContentValuesBinding toObject: settings withKeyPath: @"modes" options: nil];
    [byIndex bind: NSSelectedIndexBinding toObject: settings withKeyPath: @"index" options: nil];
    [byValue bind: NSContentValuesBinding toObject: settings withKeyPath: @"modes" options: nil];
    [byValue bind: NSSelectedValueBinding toObject: settings withKeyPath: @"mode" options: nil];

    CHECK([byIndex numberOfItems] == 3);
    CHECK([byIndex indexOfSelectedItem] == 2);
    CHECK([[byValue titleOfSelectedItem] isEqual: @"Release"]);

    settings.index = [NSNumber numberWithInt: 0];
    settings.mode = @"Profile";
    CHECK([byIndex indexOfSelectedItem] == 0);
    CHECK([[byValue titleOfSelectedItem] isEqual: @"Profile"]);

    [byIndex selectItemAtIndex: 1];
    [byValue selectItemAtIndex: 0];
    CHECK([settings.index intValue] == 1);
    CHECK([settings.mode isEqual: @"Debug"]);

    // The grid still sees its pop-ups as its content views.
    CHECK([[grid cellAtColumnIndex: 1 rowIndex: 0] contentView] == byIndex);
    CHECK([[grid cellAtColumnIndex: 1 rowIndex: 1] contentView] == byValue);

    settings.modes = [NSArray arrayWithObjects: @"One", @"Two", nil];
    CHECK([byIndex numberOfItems] == 2);
    // QUIRK (AppKit/NSPopUpButton.m, _selectUnmatchedItemTitled: a bound selectedValue that matches no item gets an item of its
    // own, observed on macOS 26.7.3 and 10.14.4, probe 641.20 for selectedValue and 641.13 for selectedObject): the bound value
    // "Debug" is not among the new titles, so there are three items. UNVERIFIED: both probe cases built the items from
    // content, not from contentValues as here.
    CHECK([byValue numberOfItems] == 3);
    CHECK([byValue indexOfItemWithTitle: @"One"] >= 0 && [byValue indexOfItemWithTitle: @"Two"] >= 0);
    CHECK([byValue indexOfItemWithTitle: @"Release"] < 0 && [byValue indexOfItemWithTitle: @"Profile"] < 0);

    [byIndex unbind: NSSelectedIndexBinding];
    [byValue unbind: NSSelectedValueBinding];
    [byIndex unbind: NSContentValuesBinding];
    [byValue unbind: NSContentValuesBinding];
}

static void test_formatted_field_shows_the_bound_number(void) {
    Settings *settings = [[Settings new] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 22)] autorelease];
    NSNumberFormatter *formatter = [[[NSNumberFormatter alloc] init] autorelease];

    [formatter setLocale: [[[NSLocale alloc] initWithLocaleIdentifier: @"en_US"] autorelease]];
    [formatter setNumberStyle: NSNumberFormatterDecimalStyle];
    [formatter setMaximumFractionDigits: 2];
    [field setFormatter: formatter];
    settings.amount = [NSNumber numberWithDouble: 1234.5];
    [field bind: NSValueBinding toObject: settings withKeyPath: @"amount" options: nil];

    CHECK([[field stringValue] isEqual: @"1,234.5"]);
    settings.amount = [NSNumber numberWithDouble: 0.5];
    CHECK([[field stringValue] isEqual: @"0.5"]);

    NSNumber *parsed = nil;
    NSString *error = nil;

    CHECK([formatter getObjectValue: &parsed forString: @"2,000.75" errorDescription: &error]);
    CHECK([parsed doubleValue] == 2000.75);
    CHECK(![formatter getObjectValue: &parsed forString: @"abc" errorDescription: &error] && error != nil);
    [field unbind: NSValueBinding];
}

int main(void) {
    @autoreleasepool {
        test_grid_in_a_section_takes_its_rows();
        test_hiding_the_body_collapses_the_section();
        test_hiding_a_section_moves_the_later_sections_up();
        test_hiding_a_grid_row_shrinks_the_pane();
        test_bound_popups_in_a_grid_follow_the_model();
        test_formatted_field_shows_the_bound_number();
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
