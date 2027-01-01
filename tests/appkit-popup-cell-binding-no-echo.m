// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
//
// A selection binding of the pop-up button's cell applies its value without the button's own binding of the same key
// writing it back: not when the cell is bound, and not when the model changes. macOS does the same for each of the four
// keys, with the two bindings on one model or on two, and announces nothing for the button's key. With two models, a
// change of one side's content shows that side's value. Not documented. Evidence: black-box observation on macOS 26
// (x86_64, hosted runs 53094980214, 53095300681 and 53096173495).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s (%s)\n", __LINE__, #c, [what UTF8String]); failures++; } } while (0)
#define CHECK_WRITES(model, n) do { if ((model)->writes != (n)) { printf("FAIL line %d: %s->writes == %d, not %d (%s)\n", \
    __LINE__, #model, (model)->writes, (n), [what UTF8String]); failures++; } } while (0)

@interface Model : NSObject {
    NSArray *_things;
    id _chosen;
    @public
    int writes;
}
@property(retain) NSArray *things;
@property(retain) id chosen;
@end
@implementation Model
@synthesize things = _things, chosen = _chosen;
- (void) setChosen: (id) chosen {
    writes++;
    [chosen retain];
    [_chosen release];
    _chosen = chosen;
}
@end

// counts what is announced for the button's key
@interface Watcher : NSObject {
    @public
    int announced;
}
@end
@implementation Watcher
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change
                        context: (void *) context {
    announced++;
}
@end

static Model *makeModel(id chosen) {
    Model *model = [[Model new] autorelease];

    model.things = [NSArray arrayWithObjects: @"Alpha", @"Beta", @"Gamma", nil];
    model.chosen = chosen;
    model->writes = 0;
    return model;
}

static NSPopUpButton *makeButton(void) {
    return [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 200, 22) pullsDown: NO] autorelease];
}

static void bindTo(id holder, NSString *binding, Model *model) {
    [holder bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [holder bind: binding toObject: model withKeyPath: @"chosen" options: nil];
}

// binds the cell and watches the button's key from before its selection binding: the content binding of the cell
// applies the button's own selection binding again, which Darling announces
static void bindCell(NSPopUpButton *button, NSString *binding, Model *model, Watcher *watcher) {
    [[button cell] bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    watcher->announced = 0;
    [button addObserver: watcher forKeyPath: binding options: 0 context: NULL];
    [[button cell] bind: binding toObject: model withKeyPath: @"chosen" options: nil];
}

static void testBinding(NSString *binding, id first, id second, id third) {
    NSString *what = binding;
    NSPopUpButton *button = makeButton();
    Model *model = makeModel(second), *other;
    Watcher *watcher = [[Watcher new] autorelease];
    // different arrays: a content array equal to what the items already stand for is not applied again here
    NSArray *more = [NSArray arrayWithObjects: @"Alpha", @"Beta", @"Gamma", @"Delta", nil];
    NSArray *longer = [more arrayByAddingObject: @"Epsilon"];

    // both on one model
    bindTo(button, binding, model);
    bindCell(button, binding, model, watcher);
    CHECK(watcher->announced == 0);
    CHECK([button indexOfSelectedItem] == 1);
    CHECK_WRITES(model, 0);

    // code changes the model: the only write is its own
    model->writes = 0;
    model.chosen = third;
    CHECK([button indexOfSelectedItem] == 2);
    CHECK_WRITES(model, 1);

    // Darling behaviour (on macOS only choices by the user were made): [button selectItemAtIndex: 0] writes the model
    // through the button's binding and announces the key, which also shows that the watcher is heard
    model->writes = 0;
    watcher->announced = 0;
    [button selectItemAtIndex: 0];
    CHECK([model.chosen isEqual: first]);
    CHECK_WRITES(model, 1);
    CHECK(watcher->announced > 0);
    [button removeObserver: watcher forKeyPath: binding];

    // two models: the cell's value does not reach the button's
    button = makeButton();
    model = makeModel(first);
    other = makeModel(second);
    bindTo(button, binding, model);
    bindCell(button, binding, other, watcher);
    CHECK(watcher->announced == 0);
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([model.chosen isEqual: first]);
    CHECK_WRITES(model, 0);
    model->writes = 0;
    watcher->announced = 0;
    other.chosen = third;
    CHECK(watcher->announced == 0);
    CHECK([button indexOfSelectedItem] == 2);
    CHECK([model.chosen isEqual: first]);
    CHECK_WRITES(model, 0);

    // a change of one side's content shows that side's value; one of the cell's announces nothing
    model->writes = other->writes = 0;
    watcher->announced = 0;
    other.things = more;
    CHECK(watcher->announced == 0);
    CHECK([button numberOfItems] == 4 && [button indexOfSelectedItem] == 2);
    model.things = longer;
    CHECK([button indexOfSelectedItem] == 0);
    watcher->announced = 0;
    other.things = more;
    CHECK(watcher->announced == 0);
    CHECK([button indexOfSelectedItem] == 2);
    CHECK_WRITES(model, 0);
    CHECK_WRITES(other, 0);
    [button removeObserver: watcher forKeyPath: binding];

    // also with the cell bound first
    button = makeButton();
    model = makeModel(first);
    other = makeModel(second);
    bindTo([button cell], binding, other);
    bindTo(button, binding, model);
    CHECK([button indexOfSelectedItem] == 0);
    watcher->announced = 0;
    [button addObserver: watcher forKeyPath: binding options: 0 context: NULL];
    other.things = more;
    CHECK(watcher->announced == 0);
    CHECK([button indexOfSelectedItem] == 1);
    [button removeObserver: watcher forKeyPath: binding];
    model.things = longer;
    CHECK([button indexOfSelectedItem] == 0);
    CHECK_WRITES(model, 0);
    CHECK_WRITES(other, 0);

    // Darling behaviour, not observed on macOS: no item has the tag of the cell's model, so a change of the cell's
    // content leaves the first item, not the one of the button's model
    if ([binding isEqualToString: NSSelectedTagBinding]) {
        button = makeButton();
        model = makeModel(second);
        other = makeModel([NSNumber numberWithInteger: 7]);
        bindTo(button, binding, model);
        bindTo([button cell], binding, other);
        other.things = more;
        CHECK([button indexOfSelectedItem] == 0);
        CHECK_WRITES(model, 0);
        CHECK_WRITES(other, 0);
    }
}

static NSNumber *num(NSInteger value) {
    return [NSNumber numberWithInteger: value];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];
    testBinding(NSSelectedIndexBinding, num(0), num(1), num(2));
    testBinding(NSSelectedTagBinding, num(0), num(1), num(2));
    testBinding(NSSelectedObjectBinding, @"Alpha", @"Beta", @"Gamma");
    testBinding(NSSelectedValueBinding, @"Alpha", @"Beta", @"Gamma");
    if (failures == 0)
        printf("PASS appkit-popup-cell-binding-no-echo\n");
    else
        printf("%d failures\n", failures);
    [pool release];
    return failures != 0;
}
