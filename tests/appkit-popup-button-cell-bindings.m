// Copyright (C) 2026 Lubos Dolezel
//
// Popup bindings made on the NSPopUpButtonCell of a pop-up button (a nib binds them on the cell, a DVTPopUpButtonCell
// in Xcode's case), not on the button. Black-box observation on macOS 26.1 (arm64, tier 2, cl-probes X7): the cell
// exposes content, contentValues, contentObjects and selectedIndex; binding content and selectedIndex on the cell does
// not raise and gives the button its items and selection; the cell holds the binding (infoForBinding: on the cell is a
// dictionary, on the button nil); a new array rebuilds the items and keeps the index; a programmatic selection does
// not write back to the model; -valueForKey:@"content" on the cell raises (it is a binding, not a key).
// Build: clang -framework AppKit appkit-popup-button-cell-bindings.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Model : NSObject {
    NSArray *_things;
    id _index;
}
@property(retain) NSArray *things;
@property(retain) id index;
@end
@implementation Model
@synthesize things = _things, index = _index;
@end

static NSPopUpButton *makeButton(void) {
    return [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 22) pullsDown: NO] autorelease];
}

static Model *makeModel(void) {
    Model *model = [[Model new] autorelease];

    model.things = [NSArray arrayWithObjects: @"Alpha", @"Beta", nil];
    model.index = [NSNumber numberWithInt: 1];
    return model;
}

static void bindBoth(NSPopUpButton *button, Model *model) {
    NSPopUpButtonCell *cell = [button cell];

    [cell bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [cell bind: NSSelectedIndexBinding toObject: model withKeyPath: @"index" options: nil];
}

static void test_bindings_on_the_cell_give_items_and_selection(void) {
    NSPopUpButton *button = makeButton();

    bindBoth(button, makeModel());
    CHECK([button numberOfItems] == 2);
    CHECK(([[button itemTitles] isEqual: [NSArray arrayWithObjects: @"Alpha", @"Beta", nil]]));
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([[button titleOfSelectedItem] isEqual: @"Beta"]);
}

static void test_the_cell_holds_the_binding(void) {
    NSPopUpButton *button = makeButton();
    NSPopUpButtonCell *cell = [button cell];

    bindBoth(button, makeModel());
    CHECK([cell infoForBinding: NSContentBinding] != nil);
    CHECK([cell infoForBinding: NSSelectedIndexBinding] != nil);
    CHECK([button infoForBinding: NSContentBinding] == nil);
    CHECK([button infoForBinding: NSSelectedIndexBinding] == nil);
}

static void test_a_new_array_rebuilds_the_items_and_keeps_the_index(void) {
    NSPopUpButton *button = makeButton();
    Model *model = makeModel();

    bindBoth(button, model);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    CHECK([button numberOfItems] == 3);
    CHECK(([[button itemTitles] isEqual: [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil]]));
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([[model index] isEqual: [NSNumber numberWithInt: 1]]);
}

static void test_quirk_a_programmatic_selection_does_not_write_back(void) {
    NSPopUpButton *button = makeButton();
    Model *model = makeModel();

    bindBoth(button, model);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    [button selectItemAtIndex: 2];
    CHECK([button indexOfSelectedItem] == 2);
    CHECK([[model index] isEqual: [NSNumber numberWithInt: 1]]);
}

static void test_exposed_bindings_of_the_cell(void) {
    NSArray *names = [[makeButton() cell] exposedBindings];

    CHECK([names containsObject: NSContentBinding]);
    CHECK([names containsObject: NSContentValuesBinding]);
    CHECK([names containsObject: NSContentObjectsBinding]);
    CHECK([names containsObject: NSSelectedIndexBinding]);
}

static void test_quirk_content_is_a_binding_not_a_key_of_the_cell(void) {
    BOOL raised = NO;

    @try {
        [[makeButton() cell] valueForKey: @"content"];
    } @catch (NSException *e) {
        raised = [[e name] isEqual: NSUndefinedKeyException];
    }
    CHECK(raised);
}

#define RUN(t) do { @try { t; } @catch (id e) { fprintf(stderr, "FAIL: %s raised %s\n", #t, [[e description] UTF8String]); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    RUN(test_bindings_on_the_cell_give_items_and_selection());
    RUN(test_the_cell_holds_the_binding());
    RUN(test_a_new_array_rebuilds_the_items_and_keeps_the_index());
    RUN(test_quirk_a_programmatic_selection_does_not_write_back());
    RUN(test_exposed_bindings_of_the_cell());
    RUN(test_quirk_content_is_a_binding_not_a_key_of_the_cell());
    if (failures == 0)
        printf("PASS appkit-popup-button-cell-bindings\n");
    else
        printf("%d failures\n", failures);
    [pool release];
    return failures != 0;
}
