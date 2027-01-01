// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// Popup bindings made on the NSPopUpButtonCell of a pop-up button (a nib binds them on the cell, a DVTPopUpButtonCell
// in Xcode's case), not on the button. Black-box observation on macOS 26.1 (arm64, tier 2, cl-probes X7): the cell
// exposes content, contentValues, contentObjects and selectedIndex; binding content and selectedIndex on the cell does
// not raise and gives the button its items and selection; the cell holds the binding (infoForBinding: on the cell is a
// dictionary, on the button nil); a new array rebuilds the items and keeps the index; a programmatic selection does
// not write back to the model (nothing writes back on this path; for a user click see
// appkit-popup-cell-binding-click-writeback.m); -valueForKey:@"content"
// on the cell raises (it is a binding, not a key). cl-probes X8 (macOS 26.1): with the selection binding on the cell,
// neither [button selectItemAtIndex:] plus [button sendAction:to:] nor [cell selectItemAtIndex:] wrote to the model,
// while the same binding held by the button did.
// Build: clang -framework AppKit appkit-popup-button-cell-bindings.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Model : NSObject {
    NSArray *_things;
    NSArray *_titles;
    id _index;
    id _selected;
    id _value;
    id _tag;
}
@property(retain) NSArray *things;
@property(retain) NSArray *titles;
@property(retain) id index;
@property(retain) id selected;
@property(retain) id value;
@property(retain) id tag;
@end
@implementation Model
@synthesize things = _things, titles = _titles, index = _index, selected = _selected, value = _value, tag = _tag;
@end

@interface CellComputedOpt : NSObject {
    NSArray *_langs;
    NSString *_source;
}
@property(copy) NSArray *langs;
@property(copy) NSString *source;
- (NSArray *) displayValues;
@end
@implementation CellComputedOpt
@synthesize langs = _langs, source = _source;
+ (NSSet *) keyPathsForValuesAffectingDisplayValues {
    return [NSSet setWithObject: @"source"];
}
- (NSArray *) displayValues {
    NSMutableArray *arr = [NSMutableArray array];
    for (NSString *s in _langs ?: [NSArray array]) {
        [arr addObject: [NSDictionary dictionaryWithObjectsAndKeys: s, @"title", s, @"value", nil]];
    }
    return [NSArray arrayWithArray: arr];
}
- (void) dealloc {
    [_langs release];
    [_source release];
    [super dealloc];
}
@end

@interface CellMutableItem : NSObject {
    NSString *_title;
}
@property(copy) NSString *title;
@end
@implementation CellMutableItem
@synthesize title = _title;
- (void) dealloc {
    [_title release];
    [super dealloc];
}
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

static void test_quirk_nothing_writes_back_to_the_model(void) {
    NSPopUpButton *button = makeButton();
    Model *model = makeModel();

    bindBoth(button, model);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    [button selectItemAtIndex: 2];
    CHECK([button indexOfSelectedItem] == 2);
    CHECK([[model index] isEqual: [NSNumber numberWithInt: 1]]);
}

// cl-probes X8 path b: the button's sendAction (with no action set) writes a button-held binding back, not a cell-held one.
static void test_quirk_a_send_action_does_not_write_a_cell_held_selection_back(void) {
    NSPopUpButton *button = makeButton();
    Model *model = makeModel();

    bindBoth(button, model);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    [button selectItemAtIndex: 2];
    [button sendAction: [button action] to: [button target]];
    CHECK([button indexOfSelectedItem] == 2);
    CHECK([[model index] isEqual: [NSNumber numberWithInt: 1]]);
}

// The button and the cell both hold selectedIndex; unbinding the cell's keeps the button's in the order of the selection
// bindings, so a change of the content still puts the model's selection back.
static void test_a_selection_binding_held_by_the_button_survives_the_cell_unbinding(void) {
    NSPopUpButton *button = makeButton();
    Model *model = makeModel();

    [button bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [button bind: NSSelectedIndexBinding toObject: model withKeyPath: @"index" options: nil];
    [[button cell] bind: NSSelectedIndexBinding toObject: model withKeyPath: @"index" options: nil];
    [[button cell] unbind: NSSelectedIndexBinding];
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    CHECK([button indexOfSelectedItem] == 1);
}

static void test_exposed_bindings_of_the_cell(void) {
    NSArray *names = [[makeButton() cell] exposedBindings];
    NSSet *expected = [NSSet setWithObjects: @"font", @"selectedValue", @"selectedObject", @"onStateImage", @"fontBold",
            @"editable", @"offStateImage", @"mixedStateImage", @"fontItalic", @"selectedTag", @"fontFamilyName",
            @"enabled", @"contentObjects", @"contentValues", @"fontSize", @"fontName", @"selectedIndex", @"content", nil];

    CHECK([names containsObject: NSContentBinding]);
    CHECK([names containsObject: NSContentValuesBinding]);
    CHECK([names containsObject: NSContentObjectsBinding]);
    CHECK([names containsObject: NSSelectedIndexBinding]);
    CHECK([names count] == 18);
    CHECK([[NSSet setWithArray: names] isEqual: expected]);
}

static void test_unbinding_on_the_cell_stops_the_items_following_the_model(void) {
    NSPopUpButton *button = makeButton();
    NSPopUpButtonCell *cell = [button cell];
    Model *model = makeModel();

    bindBoth(button, model);
    [cell unbind: NSContentBinding];
    CHECK([cell infoForBinding: NSContentBinding] == nil);
    CHECK([cell infoForBinding: NSSelectedIndexBinding] != nil);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    CHECK([button numberOfItems] == 2);
}

// The other popup bindings on the cell mirror the button path (tests/appkit-popup-button-content-bindings.m); X7 only
// observed content and selectedIndex.
static void test_the_other_popup_bindings_take_effect_on_the_cell(void) {
    NSPopUpButton *values = makeButton();
    Model *valuesModel = makeModel();

    valuesModel.titles = [NSArray arrayWithObjects: @"A", @"B", @"C", nil];
    valuesModel.value = @"C";
    [[values cell] bind: NSContentValuesBinding toObject: valuesModel withKeyPath: @"titles" options: nil];
    [[values cell] bind: NSSelectedValueBinding toObject: valuesModel withKeyPath: @"value" options: nil];
    CHECK((([[values itemTitles] isEqual: [NSArray arrayWithObjects: @"A", @"B", @"C", nil]])));
    CHECK([values indexOfSelectedItem] == 2);

    NSPopUpButton *objects = makeButton();
    Model *objectsModel = makeModel();

    objectsModel.selected = @"Beta";
    objectsModel.titles = [NSArray arrayWithObjects: @"x", @"y", nil];
    [[objects cell] bind: NSContentBinding toObject: objectsModel withKeyPath: @"things" options: nil];
    [[objects cell] bind: NSContentObjectsBinding toObject: objectsModel withKeyPath: @"titles" options: nil];
    [[objects cell] bind: NSSelectedObjectBinding toObject: objectsModel withKeyPath: @"selected" options: nil];
    CHECK([objects numberOfItems] == 2);
    CHECK([[objects cell] infoForBinding: NSContentObjectsBinding] != nil);
    CHECK([objects indexOfSelectedItem] == 1);

    NSPopUpButton *tagged = makeButton();
    Model *taggedModel = makeModel();

    taggedModel.tag = [NSNumber numberWithInt: 0];
    [[tagged cell] bind: NSContentBinding toObject: taggedModel withKeyPath: @"things" options: nil];
    [[tagged cell] bind: NSSelectedTagBinding toObject: taggedModel withKeyPath: @"tag" options: nil];
    CHECK([tagged indexOfSelectedItem] == 0);
    taggedModel.tag = [NSNumber numberWithInt: 1];
    CHECK([tagged indexOfSelectedItem] == 1);
}

// The binders are kept by cell address, so a cell freed with its bindings made would be messaged on a model change.
static void test_a_freed_cell_is_not_messaged_by_its_model(void) {
    Model *model = makeModel();
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 22) pullsDown: NO];

    bindBoth(button, model);
    CHECK([model observationInfo] != NULL);
    [button release];
    [pool release];
    // Observers are all gone: the binders left the model with the cell.
    CHECK([model observationInfo] == NULL);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    model.index = [NSNumber numberWithInt: 2];
    CHECK([model.things count] == 3);
}

static void test_a_cell_that_outlives_its_button_has_no_control_view(void) {
    NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 22) pullsDown: NO];
    NSPopUpButtonCell *cell = [[button cell] retain];
    Model *model = makeModel();

    bindBoth(button, model);
    [button release];
    CHECK([cell controlView] == nil);
    model.things = [NSArray arrayWithObjects: @"Gamma", @"Delta", @"Epsilon", nil];
    [cell release];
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

static void test_cell_computed_collection_and_mutable_dict_observation(void) {
    NSPopUpButton *button = makeButton();
    NSPopUpButtonCell *cell = [button cell];
    CellComputedOpt *opt = [[CellComputedOpt new] autorelease];

    opt.langs = [NSArray arrayWithObjects: @"Swift", @"Objective-C", nil];
    opt.source = @"init";
    [cell bind: NSContentBinding toObject: opt withKeyPath: @"displayValues" options: nil];
    [cell bind: NSContentValuesBinding toObject: opt withKeyPath: @"displayValues.title" options: nil];
    [cell bind: NSContentObjectsBinding toObject: opt withKeyPath: @"displayValues.value" options: nil];
    CHECK(([[button itemTitles] isEqual: [NSArray arrayWithObjects: @"Swift", @"Objective-C", nil]]));

    opt.langs = [NSArray arrayWithObject: @"C"];
    opt.source = @"changed";
    CHECK(([[button itemTitles] isEqual: [NSArray arrayWithObject: @"C"]]));

    opt.langs = [NSArray arrayWithObject: @"Rust"];
    [cell unbind: NSContentValuesBinding];
    [cell unbind: NSContentObjectsBinding];
    [cell unbind: NSContentBinding];
    CHECK([opt observationInfo] == NULL);

    NSPopUpButton *mutButton = makeButton();
    NSPopUpButtonCell *mutCell = [mutButton cell];
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            @"Alpha", @"title", @"a", @"value", nil];
    Model *m = [[Model new] autorelease];
    m.things = [NSArray arrayWithObject: d];
    [mutCell bind: NSContentBinding toObject: m withKeyPath: @"things" options: nil];
    [mutCell bind: NSContentValuesBinding toObject: m withKeyPath: @"things.title" options: nil];
    [mutCell bind: NSContentObjectsBinding toObject: m withKeyPath: @"things.value" options: nil];
    CHECK([d observationInfo] != NULL);
    [d setObject: @"Beta" forKey: @"title"];
    [d setObject: @"b" forKey: @"value"];
    CHECK([[mutButton itemTitleAtIndex: 0] isEqualToString: @"Beta"]);
    CHECK([[[mutButton itemAtIndex: 0] representedObject] isEqual: @"b"]);
    [mutCell unbind: NSContentValuesBinding];
    [mutCell unbind: NSContentObjectsBinding];
    [mutCell unbind: NSContentBinding];
    CHECK([m observationInfo] == NULL);
    // Darling Foundation keeps an empty NSKeyValueObservationInfo on unswizzled classes such as
    // NSMutableDictionary after removing the last observer (src/NSKeyValueObserving.m:694-702, darling#5480),
    // so verify no UI update here and use CellMutableItem below to prove unbind detaches observers.
    [d setObject: @"AfterUnbind" forKey: @"title"];
    [d setObject: @"after-unbind" forKey: @"value"];
    CHECK([[mutButton itemTitleAtIndex: 0] isEqualToString: @"Beta"]);
    CHECK([[[mutButton itemAtIndex: 0] representedObject] isEqual: @"b"]);

    CellMutableItem *item = [[CellMutableItem new] autorelease];
    item.title = @"Live";
    Model *mItem = [[Model new] autorelease];
    mItem.things = [NSArray arrayWithObject: item];
    NSPopUpButton *itemButton = makeButton();
    NSPopUpButtonCell *itemCell = [itemButton cell];
    [itemCell bind: NSContentBinding toObject: mItem withKeyPath: @"things" options: nil];
    [itemCell bind: NSContentValuesBinding toObject: mItem withKeyPath: @"things.title" options: nil];
    CHECK([item observationInfo] != NULL);
    item.title = @"Live2";
    CHECK([[itemButton itemTitleAtIndex: 0] isEqualToString: @"Live2"]);
    [itemCell unbind: NSContentValuesBinding];
    [itemCell unbind: NSContentBinding];
    CHECK([item observationInfo] == NULL);
    CHECK([mItem observationInfo] == NULL);
}

#define RUN(t) do { @try { t; } @catch (id e) { fprintf(stderr, "FAIL: %s raised %s\n", #t, [[e description] UTF8String]); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    RUN(test_bindings_on_the_cell_give_items_and_selection());
    RUN(test_the_cell_holds_the_binding());
    RUN(test_a_new_array_rebuilds_the_items_and_keeps_the_index());
    RUN(test_quirk_nothing_writes_back_to_the_model());
    RUN(test_exposed_bindings_of_the_cell());
    RUN(test_quirk_a_send_action_does_not_write_a_cell_held_selection_back());
    RUN(test_a_selection_binding_held_by_the_button_survives_the_cell_unbinding());
    RUN(test_unbinding_on_the_cell_stops_the_items_following_the_model());
    RUN(test_the_other_popup_bindings_take_effect_on_the_cell());
    RUN(test_quirk_content_is_a_binding_not_a_key_of_the_cell());
    RUN(test_a_cell_that_outlives_its_button_has_no_control_view());
    RUN(test_a_freed_cell_is_not_messaged_by_its_model());
    RUN(test_cell_computed_collection_and_mutable_dict_observation());
    if (failures == 0)
        printf("PASS appkit-popup-button-cell-bindings\n");
    else
        printf("%d failures\n", failures);
    [pool release];
    return failures != 0;
}
