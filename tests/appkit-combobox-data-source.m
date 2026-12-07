/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSComboBox with usesDataSource set. The contract is the NSComboBox and NSComboBoxCell references:
// the items come from the data source, which is asked each time (numberOfItemsInComboBox:,
// comboBox:objectValueForItemAtIndex:, comboBox:indexOfItemWithStringValue:, comboBox:completedString:);
// -reloadData and -noteNumberOfItemsChanged make the combo box ask again; a cell used on its own asks
// the NSComboBoxCellDataSource methods (comboBoxCell: ...). No window is shown.
// Build: clang -framework AppKit appkit-combobox-data-source.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The same words answer both protocols, so one class serves a combo box and a bare cell.
@interface Words : NSObject <NSComboBoxDataSource, NSComboBoxCellDataSource> {
@public
    NSMutableArray *words;
    int countCalls, boxCalls, cellCalls;
}
@end
@implementation Words
- (instancetype) init {
    if ((self = [super init]))
        words = [[NSMutableArray alloc] initWithObjects: @"Debug", @"Release", @"Profile", nil];
    return self;
}
- (void) dealloc {
    [words release];
    [super dealloc];
}
- (NSInteger) numberOfItemsInComboBox: (NSComboBox *) box {
    countCalls++;
    boxCalls++;
    return [words count];
}
- (id) comboBox: (NSComboBox *) box objectValueForItemAtIndex: (NSInteger) index {
    return [words objectAtIndex: index];
}
- (NSUInteger) comboBox: (NSComboBox *) box indexOfItemWithStringValue: (NSString *) string {
    return [words indexOfObject: string];
}
- (NSString *) comboBox: (NSComboBox *) box completedString: (NSString *) string {
    for (NSString *word in words)
        if ([word hasPrefix: string])
            return word;
    return nil;
}
- (NSInteger) numberOfItemsInComboBoxCell: (NSComboBoxCell *) cell {
    cellCalls++;
    return [words count];
}
- (id) comboBoxCell: (NSComboBoxCell *) cell objectValueForItemAtIndex: (NSInteger) index {
    return [words objectAtIndex: index];
}
- (NSUInteger) comboBoxCell: (NSComboBoxCell *) cell indexOfItemWithStringValue: (NSString *) string {
    return [words indexOfObject: string];
}
- (NSString *) comboBoxCell: (NSComboBoxCell *) cell completedString: (NSString *) string {
    for (NSString *word in words)
        if ([word hasPrefix: string])
            return [word uppercaseString];
    return nil;
}
@end

static NSComboBox *makeBox(Words *words) {
    NSComboBox *box = [[[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)] autorelease];

    [box setUsesDataSource: YES];
    [box setDataSource: words];
    return box;
}

// GUESS: the references do not say what itemObjectValueAtIndex: and indexOfItemWithObjectValue: answer with a data source;
// they answer from it here, as numberOfItems does (documented to ask the data source).
static void test_items_come_from_the_data_source(void) {
    Words *words = [[Words new] autorelease];
    NSComboBox *box = makeBox(words);

    CHECK([box usesDataSource]);
    CHECK([box numberOfItems] == 3);
    CHECK([[box itemObjectValueAtIndex: 0] isEqual: @"Debug"]);
    CHECK([[box itemObjectValueAtIndex: 2] isEqual: @"Profile"]);
    CHECK([box indexOfItemWithObjectValue: @"Release"] == 1);
    CHECK([box indexOfItemWithObjectValue: @"Nothing"] == NSNotFound);
}

static void test_changes_to_the_data_are_seen_after_reload(void) {
    Words *words = [[Words new] autorelease];
    NSComboBox *box = makeBox(words);

    [words->words addObject: @"Archive"];
    [box noteNumberOfItemsChanged];
    CHECK([box numberOfItems] == 4);
    CHECK([[box itemObjectValueAtIndex: 3] isEqual: @"Archive"]);
    [words->words removeAllObjects];
    [box reloadData];
    CHECK([box numberOfItems] == 0);
}

static void test_selecting_an_item_sets_the_value(void) {
    Words *words = [[Words new] autorelease];
    NSComboBox *box = makeBox(words);

    [box selectItemAtIndex: 1];
    CHECK([[box objectValue] isEqual: @"Release"]);
    CHECK([box indexOfSelectedItem] == 1);
    [box selectItemAtIndex: 9];
    CHECK([[box objectValue] isEqual: @"Release"]);
    [box setStringValue: @"Nothing"];
    CHECK([box indexOfSelectedItem] == -1);
}

static void test_completion_asks_the_data_source(void) {
    Words *words = [[Words new] autorelease];
    NSComboBox *box = makeBox(words);

    CHECK([[[box cell] completedString: @"Rel"] isEqual: @"Release"]);
    CHECK([[box cell] completedString: @"Zzz"] == nil);
}

// A combo box asks its data source with comboBox: ..., not the cell's methods.
static void test_a_combo_box_asks_the_box_methods(void) {
    Words *words = [[Words new] autorelease];
    NSComboBox *box = makeBox(words);

    words->boxCalls = words->cellCalls = 0;
    (void) [box numberOfItems];
    CHECK(words->boxCalls == 1 && words->cellCalls == 0);
}

// The cell used on its own asks comboBoxCell: ....
static void test_a_bare_cell_asks_the_cell_methods(void) {
    Words *words = [[Words new] autorelease];
    NSComboBoxCell *cell = [[[NSComboBoxCell alloc] initTextCell: @""] autorelease];

    [cell setUsesDataSource: YES];
    [cell setDataSource: words];
    words->boxCalls = words->cellCalls = 0;
    CHECK([cell numberOfItems] == 3);
    CHECK([[cell itemObjectValueAtIndex: 1] isEqual: @"Release"]);
    CHECK([cell indexOfItemWithObjectValue: @"Profile"] == 2);
    CHECK([[cell completedString: @"Pro"] isEqual: @"PROFILE"]);
    CHECK(words->cellCalls >= 1 && words->boxCalls == 0);
}

// Without the data source's own items the stored list is the one that counts.
static void test_stored_items_are_used_without_a_data_source(void) {
    NSComboBox *box = [[[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)] autorelease];

    [box addItemsWithObjectValues: [NSArray arrayWithObjects: @"a", @"b", nil]];
    CHECK([box numberOfItems] == 2);
    [box noteNumberOfItemsChanged];
    [box reloadData];
    CHECK([box numberOfItems] == 2);
}

int main(void) {
    @autoreleasepool {
        test_items_come_from_the_data_source();
        test_changes_to_the_data_are_seen_after_reload();
        test_selecting_an_item_sets_the_value();
        test_completion_asks_the_data_source();
        test_a_combo_box_asks_the_box_methods();
        test_a_bare_cell_asks_the_cell_methods();
        test_stored_items_are_used_without_a_data_source();
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
