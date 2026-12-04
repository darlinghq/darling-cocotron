#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface KVOOptionItem : NSObject {
    NSString *_title;
    id _value;
    NSInteger _amount;
}
@property(copy) NSString *title;
@property(retain) id value;
@property(assign) NSInteger amount;
@end

@implementation KVOOptionItem
@synthesize title = _title, value = _value, amount = _amount;
- (instancetype) initWithTitle: (NSString *) title value: (id) value {
    if ((self = [super init])) {
        _title = [title copy];
        _value = [value retain];
    }
    return self;
}
- (void) dealloc {
    [_title release];
    [_value release];
    [super dealloc];
}
- (NSString *) description {
    return _title ?: @"";
}
@end

@interface KVOArrayModel : NSObject {
    NSMutableArray *_options;
    id _selected;
    NSString *_label;
@public
    int _activeObservers;
}
@property(retain) NSMutableArray *options;
@property(retain) id selected;
@property(copy) NSString *label;
@end

@implementation KVOArrayModel
@synthesize options = _options, selected = _selected, label = _label;
- (instancetype) init {
    if ((self = [super init]))
        _options = [[NSMutableArray alloc] init];
    return self;
}
- (void) addObserver: (NSObject *) observer forKeyPath: (NSString *) keyPath options: (NSKeyValueObservingOptions) options context: (void *) context {
    _activeObservers++;
    [super addObserver: observer forKeyPath: keyPath options: options context: context];
}
- (void) removeObserver: (NSObject *) observer forKeyPath: (NSString *) keyPath context: (void *) context {
    _activeObservers--;
    [super removeObserver: observer forKeyPath: keyPath context: context];
}
- (void) dealloc {
    [_options release];
    [_selected release];
    [_label release];
    [super dealloc];
}
@end

@interface BadArray : NSArray {
    NSArray *_backing;
}
- (instancetype) initWithArray: (NSArray *) array;
@end
@implementation BadArray
- (instancetype) initWithArray: (NSArray *) array {
    if ((self = [super init]))
        _backing = [array copy];
    return self;
}
- (void) dealloc {
    [_backing release];
    [super dealloc];
}
- (NSUInteger) count {
    return [_backing count];
}
- (id) objectAtIndex: (NSUInteger) index {
    return [_backing objectAtIndex: index];
}
- (id) copyWithZone: (NSZone *) zone {
    (void) zone;
    return [self retain];
}
- (void) addObserver: (NSObject *) observer toObjectsAtIndexes: (NSIndexSet *) indexes forKeyPath: (NSString *) keyPath options: (NSKeyValueObservingOptions) options context: (void *) context {
    (void) observer;
    (void) indexes;
    (void) keyPath;
    (void) options;
    (void) context;
    [NSException raise: NSInvalidArgumentException format: @"element-boom"];
}
@end

@interface BadDestination : NSObject {
@public
    int _setValueCalls;
}
@end
@implementation BadDestination
- (id) valueForKey: (NSString *) key {
    (void) key;
    return [NSNumber numberWithInteger: 42];
}
- (void) setValue: (id) value forKey: (NSString *) key {
    (void) value;
    (void) key;
    _setValueCalls++;
}
- (void) addObserver: (NSObject *) observer forKeyPath: (NSString *) keyPath options: (NSKeyValueObservingOptions) options context: (void *) context {
    (void) observer;
    (void) keyPath;
    (void) options;
    (void) context;
    [NSException raise: NSInvalidArgumentException format: @"boom"];
}
@end

static void test_content_values_plain_array_and_mutations(void) {
    KVOArrayModel *model = [[KVOArrayModel new] autorelease];
    KVOOptionItem *a = [[[KVOOptionItem alloc] initWithTitle: @"Alpha" value: @"v1"] autorelease];
    KVOOptionItem *b = [[[KVOOptionItem alloc] initWithTitle: @"Beta" value: @"v2"] autorelease];
    [model.options addObject: a];
    [model.options addObject: b];

    NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 24) pullsDown: NO] autorelease];
    [popup bind: NSContentValuesBinding toObject: model withKeyPath: @"options.title" options: nil];
    CHECK([popup numberOfItems] == 2);
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"Alpha"]);
    CHECK([[popup itemTitleAtIndex: 1] isEqualToString: @"Beta"]);

    // Element KVO update must propagate to NSPopUpButton.
    a.title = @"AlphaEdited";
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"AlphaEdited"]);

    // In-place KVO array insertion via mutableArrayValueForKey: must observe the new element too.
    KVOOptionItem *c = [[[KVOOptionItem alloc] initWithTitle: @"Gamma" value: @"v3"] autorelease];
    [[model mutableArrayValueForKey: @"options"] addObject: c];
    CHECK([popup numberOfItems] == 3);
    CHECK([[popup itemTitleAtIndex: 2] isEqualToString: @"Gamma"]);
    c.title = @"GammaEdited";
    CHECK([[popup itemTitleAtIndex: 2] isEqualToString: @"GammaEdited"]);

    // In-place removal must detach old element observers cleanly without NSRangeException.
    [[model mutableArrayValueForKey: @"options"] removeObjectAtIndex: 0];
    CHECK([popup numberOfItems] == 2);
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"Beta"]);
    a.title = @"IgnoredAfterRemoval";
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"Beta"]);

    // Whole-array replacement must detach old elements and attach new elements.
    KVOOptionItem *d = [[[KVOOptionItem alloc] initWithTitle: @"Delta" value: @"v4"] autorelease];
    model.options = [NSMutableArray arrayWithObject: d];
    CHECK([popup numberOfItems] == 1);
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"Delta"]);
    d.title = @"DeltaEdited";
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"DeltaEdited"]);

    // Transition through nil and back to a non-empty array.
    model.options = nil;
    KVOOptionItem *e = [[[KVOOptionItem alloc] initWithTitle: @"Epsilon" value: @"v5"] autorelease];
    model.options = [NSMutableArray arrayWithObject: e];
    CHECK([popup numberOfItems] == 1);
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"Epsilon"]);
    e.title = @"EpsilonEdited";
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"EpsilonEdited"]);

    [popup unbind: NSContentValuesBinding];
    e.title = @"AfterUnbind";
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"EpsilonEdited"]);
}

static void test_content_objects_and_dealloc_cleanup(void) {
    @autoreleasepool {
        KVOArrayModel *model = [[KVOArrayModel new] autorelease];
        KVOOptionItem *a = [[[KVOOptionItem alloc] initWithTitle: @"One" value: @"val1"] autorelease];
        KVOOptionItem *b = [[[KVOOptionItem alloc] initWithTitle: @"Two" value: @"val2"] autorelease];
        model.options = [NSMutableArray arrayWithObjects: a, b, nil];

        @autoreleasepool {
            NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 24) pullsDown: NO] autorelease];
            [popup bind: NSContentBinding toObject: model withKeyPath: @"options" options: nil];
            [popup bind: NSContentObjectsBinding toObject: model withKeyPath: @"options.value" options: nil];
            [popup bind: NSSelectedObjectBinding toObject: model withKeyPath: @"selected" options: nil];

            [popup selectItemAtIndex: 1];
            CHECK([model.selected isEqual: @"val2"]);

            b.value = @"val2_updated";
            [popup selectItemAtIndex: 1];
            CHECK([model.selected isEqual: @"val2_updated"]);

            [popup unbind: NSSelectedObjectBinding];
            [popup unbind: NSContentObjectsBinding];
            [popup unbind: NSContentBinding];
        }
        // Mutating elements after popup teardown must not crash or trigger stale observers.
        a.value = @"after_teardown";
        b.value = @"after_teardown";
    }
}

static void test_operator_keypath_on_plain_array(void) {
    KVOArrayModel *model = [[KVOArrayModel new] autorelease];
    KVOOptionItem *a = [[[KVOOptionItem alloc] initWithTitle: @"One" value: @"1"] autorelease];
    a.amount = 10;
    [model.options addObject: a];

    NSSlider *countSlider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    [countSlider setMinValue: 0];
    [countSlider setMaxValue: 100];
    [countSlider bind: NSValueBinding toObject: model withKeyPath: @"options.@count" options: nil];
    CHECK([countSlider integerValue] == 1);

    KVOOptionItem *b = [[[KVOOptionItem alloc] initWithTitle: @"Two" value: @"2"] autorelease];
    b.amount = 25;
    [[model mutableArrayValueForKey: @"options"] addObject: b];
    CHECK([countSlider integerValue] == 2);
    [countSlider unbind: NSValueBinding];

    // Operator with operand keypath (@sum.amount) must also observe element property mutations.
    NSSlider *sumSlider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    [sumSlider setMinValue: 0];
    [sumSlider setMaxValue: 100];
    [sumSlider bind: NSValueBinding toObject: model withKeyPath: @"options.@sum.amount" options: nil];
    CHECK([sumSlider integerValue] == 35);
    b.amount = 40;
    CHECK([sumSlider integerValue] == 50);
    [sumSlider unbind: NSValueBinding];
}

static void test_nil_to_plain_array_transition(void) {
    KVOArrayModel *model = [[KVOArrayModel new] autorelease];
    model.options = nil;

    NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 24) pullsDown: NO] autorelease];
    [popup bind: NSContentValuesBinding toObject: model withKeyPath: @"options.title" options: nil];
    CHECK([popup numberOfItems] == 0);

    KVOOptionItem *item = [[[KVOOptionItem alloc] initWithTitle: @"Late" value: @"v"] autorelease];
    model.options = [NSMutableArray arrayWithObject: item];
    CHECK([popup numberOfItems] == 1);
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"Late"]);

    item.title = @"LateUpdated";
    CHECK([[popup itemTitleAtIndex: 0] isEqualToString: @"LateUpdated"]);
    [popup unbind: NSContentValuesBinding];
}

static void test_failed_destination_observation_cleans_up_source(void) {
    BadDestination *bad = [[BadDestination new] autorelease];
    NSSlider *slider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    [slider setMinValue: 0];
    [slider setMaxValue: 100];
    // Source observation starts before destination; if destination throws, source must be unwound.
    [slider bind: NSValueBinding toObject: bad withKeyPath: @"boom" options: nil];
    CHECK([slider integerValue] == 42);
    // Writing to source must not invoke leaked binder observer on BadDestination.
    [slider setObjectValue: [NSNumber numberWithInteger: 99]];
    CHECK(bad->_setValueCalls == 0);
    [slider unbind: NSValueBinding];
}

static void test_array_controller_operator_keypath(void) {
    KVOOptionItem *a = [[[KVOOptionItem alloc] initWithTitle: @"One" value: @"1"] autorelease];
    KVOOptionItem *b = [[[KVOOptionItem alloc] initWithTitle: @"Two" value: @"2"] autorelease];
    a.amount = 10;
    b.amount = 25;

    NSArrayController *ctrl = [[[NSArrayController alloc] initWithContent: [NSMutableArray arrayWithObjects: a, b, nil]] autorelease];
    NSSlider *sumSlider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    [sumSlider setMinValue: 0];
    [sumSlider setMaxValue: 100];
    [sumSlider bind: NSValueBinding toObject: ctrl withKeyPath: @"arrangedObjects.@sum.amount" options: nil];
    CHECK([sumSlider integerValue] == 35);
    b.amount = 40;
    CHECK([sumSlider integerValue] == 50);
    [sumSlider unbind: NSValueBinding];
}

static void test_replace_array_element_exception_cleans_up(void) {
    KVOArrayModel *model = [[KVOArrayModel new] autorelease];
    KVOOptionItem *a = [[[KVOOptionItem alloc] initWithTitle: @"One" value: @"1"] autorelease];
    a.amount = 12;
    [model.options addObject: a];

    NSSlider *sumSlider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    [sumSlider setMinValue: 0];
    [sumSlider setMaxValue: 100];
    [sumSlider bind: NSValueBinding toObject: model withKeyPath: @"options.@sum.amount" options: nil];
    CHECK([sumSlider integerValue] == 12);
    CHECK(model->_activeObservers == 1);

    // Replacing with an array whose element observation throws must detach both source and _destination observers.
    model.options = (NSMutableArray *) [[[BadArray alloc] initWithArray: @[ a ]] autorelease];
    CHECK(model->_activeObservers == 0);
    [sumSlider setObjectValue: [NSNumber numberWithInteger: 99]];
    [sumSlider unbind: NSValueBinding];
    CHECK(model->_activeObservers == 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_content_values_plain_array_and_mutations();
        test_content_objects_and_dealloc_cleanup();
        test_operator_keypath_on_plain_array();
        test_array_controller_operator_keypath();
        test_replace_array_element_exception_cleans_up();
        test_nil_to_plain_array_transition();
        test_failed_destination_observation_cleans_up_source();
    }
    if (failures == 0)
        printf("PASS appkit-kvobinder-plain-array\n");
    return failures != 0;
}
