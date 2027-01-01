// CFLAGS: -fno-objc-arc -framework Foundation -framework ApplicationServices -framework AppKit
//
// A choice the user makes in a pop-up button is written to the model of a selection binding, whether the button or
// its cell holds it, once; a selection made by code is not written through a binding the cell holds.
// Cocoa Bindings updates the model when the user changes a value in the view, not when the program does:
// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaBindings/Concepts/HowDoBindingsWork.html
// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaBindings/Concepts/Troubleshooting.html
// The menu's keys are put at the start of the event queue before the click is sent, every click must open the menu,
// and an alarm ends a run in which the menu never closes. Needs a window server.
#import <AppKit/AppKit.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>

static int failures, menus, closed;

// A write to chosen is counted, and can select another item, choose the next one or unbind a binding while it is made,
// or raise instead of storing the value.
@interface Model : NSObject {
    NSArray *_things;
    NSArray *_others;
    id _chosen;
    @public
    int writes;
    id reselect, unbindHolder, again;
    BOOL refuses;
    NSString *unbindName;
}
@property(retain) NSArray *things;
@property(retain) NSArray *others;
@property(retain) id chosen;
@end
@implementation Model
@synthesize things = _things, others = _others, chosen = _chosen;
- (void) setChosen: (id) chosen {
    writes++;
    if (refuses) {
        refuses = NO;
        [NSException raise: @"Refused" format: @"refused"];
    }
    [chosen retain];
    [_chosen release];
    _chosen = chosen;
    [reselect selectItemAtIndex: 0];
    [unbindHolder unbind: unbindName];
    id next = again;
    again = nil;
    [next moveDown: nil];
}
@end

static Model *earlier, *latest; // the last two models made, for the counts a failed check prints
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s [writes %d, %d] (%s)\n", __LINE__, #c, \
    earlier != nil ? earlier->writes : -1, latest != nil ? latest->writes : -1, [what UTF8String]); failures++; } } while (0)

// The model holds the index plus ten.
@interface PlusTen : NSValueTransformer
@end
@implementation PlusTen
+ (BOOL) allowsReverseTransformation {
    return YES;
}
- (id) transformedValue: (id) value {
    return [NSNumber numberWithInteger: [value integerValue] - 10];
}
- (id) reverseTransformedValue: (id) value {
    return [NSNumber numberWithInteger: [value integerValue] + 10];
}
@end

// A custom view whose getter normalises its value and announces it, at most three deep.
@interface Announcer : NSView {
    NSNumber *_level;
    BOOL _announces;
    int _reading;
}
- (NSNumber *) level;
- (void) setLevel: (NSNumber *) level;
@end
@implementation Announcer
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    return ![key isEqualToString: @"level"] && [super automaticallyNotifiesObserversForKey: key];
}
- (NSNumber *) level {
    if (_announces && _reading < 3) {
        _reading++;
        [self willChangeValueForKey: @"level"];
        [self didChangeValueForKey: @"level"];
        _reading--;
    }
    return [NSNumber numberWithInteger: [_level integerValue]];
}
- (void) setLevel: (NSNumber *) level {
    _announces = NO;
    [self willChangeValueForKey: @"level"];
    [_level autorelease];
    _level = [level retain];
    _announces = YES;
    [self didChangeValueForKey: @"level"];
}
@end

// Counts how often it is asked to reverse, which a one-way transformer never is.
static int reversals;

@interface OneWay : NSValueTransformer
@end
@implementation OneWay
+ (BOOL) allowsReverseTransformation {
    return NO;
}
- (id) transformedValue: (id) value {
    return value;
}
- (id) reverseTransformedValue: (id) value {
    reversals++;
    return value;
}
@end

// A custom view with nothing but a property to bind.
@interface Level : NSView {
    NSNumber *_level;
}
@property(retain) NSNumber *level;
@end
@implementation Level
@synthesize level = _level;
@end

@interface MenuCounter : NSObject
@end
@implementation MenuCounter
- (void) menuOpened: (NSNotification *) note {
    menus++;
}
- (void) menuClosed: (NSNotification *) note {
    closed++;
}
@end

static void timedOut(int number) {
    static const char message[] = "FAIL: timed out, a menu did not close\n";

    write(1, message, sizeof(message) - 1);
    _exit(2);
}

static NSWindow *window;

static Model *makeModel(id chosen) {
    Model *model = [[Model new] autorelease];

    model.things = [NSArray arrayWithObjects: @"Alpha", @"Beta", @"Gamma", nil];
    model.chosen = chosen;
    model->writes = 0;
    earlier = latest;
    latest = model;
    return model;
}

static NSPopUpButton *makeButtonPullingDown(BOOL pullsDown) {
    return [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(20, 150, 200, 22) pullsDown: pullsDown] autorelease];
}

static NSPopUpButton *makeButton(void) {
    return makeButtonPullingDown(NO);
}

static void bindTo(id holder, NSString *binding, Model *model) {
    [holder bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [holder bind: binding toObject: model withKeyPath: @"chosen" options: nil];
}

static void postKey(NSString *characters, unsigned short code) {
    [NSApp postEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 2
                                   windowNumber: [window windowNumber] context: nil characters: characters
                    charactersIgnoringModifiers: characters isARepeat: NO keyCode: code] atStart: YES];
}

// Down the given number of times, then the last key. Each goes to the start of the queue, so the last is put first.
static void queueKeys(int downs, NSString *last, unsigned short code) {
    unichar arrow = NSDownArrowFunctionKey;

    postKey(last, code);
    while (downs-- > 0)
        postKey([NSString stringWithCharacters: &arrow length: 1], 125);
}

// Keys a menu did not take must not reach the next one.
static void drainKeys(void) {
    while ([NSApp nextEventMatchingMask: NSKeyDownMask untilDate: [NSDate distantPast] inMode: NSDefaultRunLoopMode
                                dequeue: YES] != nil)
        ;
}

// Clicks the button, then closes the menu with the given keys: Down and Return choose the next item.
static void click(NSPopUpButton *button, int downs, NSString *last, unsigned short code) {
    [[window contentView] addSubview: button];
    NSPoint point = [button convertPoint: NSMakePoint(NSMidX([button bounds]), NSMidY([button bounds])) toView: nil];

    [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseDown location: point modifierFlags: 0 timestamp: 1
                                     windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1
                                         pressure: 1] atStart: YES];
    NSEvent *event = [NSApp nextEventMatchingMask: NSLeftMouseDownMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 5]
                                           inMode: NSDefaultRunLoopMode dequeue: YES];
    int before = menus;
    NSString *what = @"click";

    queueKeys(downs, last, code);
    [NSApp sendEvent: event];
    CHECK(menus == before + 1);
    drainKeys();
    [button removeFromSuperview];
}

static void testBinding(NSString *binding, id first, id second) {
    NSString *what = binding;
    NSPopUpButton *button;
    Model *model, *other;

    // held by the cell
    button = makeButton();
    model = makeModel(first);
    bindTo([button cell], binding, model);
    click(button, 1, @"\r", 36);
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // held by the button
    button = makeButton();
    model = makeModel(first);
    bindTo(button, binding, model);
    click(button, 1, @"\r", 36);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // both, on the same model
    button = makeButton();
    model = makeModel(first);
    bindTo(button, binding, model);
    bindTo([button cell], binding, model);
    model->writes = 0; // binding is not counted here: see appkit-popup-cell-binding-no-echo
    click(button, 1, @"\r", 36);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // both, on two models
    button = makeButton();
    model = makeModel(first);
    other = makeModel(first);
    bindTo(button, binding, model);
    bindTo([button cell], binding, other);
    model->writes = other->writes = 0;
    click(button, 1, @"\r", 36);
    CHECK([model.chosen isEqual: second] && model->writes == 1);
    CHECK([other.chosen isEqual: second] && other->writes == 1);

    // the menu closed without a choice, and with the item that was selected already
    button = makeButton();
    model = makeModel(first);
    bindTo([button cell], binding, model);
    click(button, 1, @"\033", 53);
    CHECK(model->writes == 0);
    click(button, 0, @"\r", 36);
    CHECK(model->writes == 0);

    // Limitation: code selects another item, which is not written, and the user then chooses that same item
    button = makeButton();
    model = makeModel(first);
    bindTo([button cell], binding, model);
    [button selectItemAtIndex: 2];
    click(button, 0, @"\r", 36);
    CHECK([model.chosen isEqual: first]);
    CHECK(model->writes == 0);

    // selected by code
    button = makeButton();
    model = makeModel(first);
    bindTo([button cell], binding, model);
    [button selectItemAtIndex: 2];
    [[button cell] selectItemAtIndex: 1];
    [button sendAction: [button action] to: [button target]];
    CHECK([model.chosen isEqual: first]);
    CHECK(model->writes == 0);
    [button removeFromSuperview];

    // an arrow key on the button, without its menu
    button = makeButton();
    model = makeModel(first);
    bindTo([button cell], binding, model);
    [button moveDown: nil];
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);
    [button moveUp: nil];
    CHECK([model.chosen isEqual: first]);
    CHECK(model->writes == 2);
}

static NSNumber *num(NSInteger value) {
    return [NSNumber numberWithInteger: value];
}

// Items made by code, with what they stand for (NSNull: nothing) or with their tags.
static NSPopUpButton *makeItems(NSArray *objects, NSArray *tags) {
    NSPopUpButton *button = makeButton();
    NSUInteger i;

    [button addItemsWithTitles: [NSArray arrayWithObjects: @"One", @"Two", @"Three", nil]];
    for (i = 0; i < 3; i++) {
        id object = [objects objectAtIndex: i];

        [[button itemAtIndex: i] setRepresentedObject: object == [NSNull null] ? nil : object];
        [[button itemAtIndex: i] setTag: [[tags objectAtIndex: i] integerValue]];
    }
    return button;
}

// The choice stays, and no item is added, when the model's new value also names another item or none.
static void testTheChoiceStays(void) {
    NSString *what = @"nil object";
    NSPopUpButton *button = makeItems([NSArray arrayWithObjects: @"a", @"b", [NSNull null], nil],
                                      [NSArray arrayWithObjects: num(0), num(0), num(0), nil]);
    Model *model = makeModel(@"b");

    [[button cell] bind: NSSelectedObjectBinding toObject: model withKeyPath: @"chosen" options: nil];
    click(button, 1, @"\r", 36);
    CHECK([button indexOfSelectedItem] == 2 && [button numberOfItems] == 3);
    CHECK(model.chosen == nil && model->writes == 1);

    what = @"equal tags";
    button = makeItems([NSArray arrayWithObjects: @"a", @"b", @"c", nil],
                       [NSArray arrayWithObjects: num(1), num(0), num(0), nil]);
    model = makeModel(num(1));
    [[button cell] bind: NSSelectedTagBinding toObject: model withKeyPath: @"chosen" options: nil];
    click(button, 2, @"\r", 36);
    CHECK([button indexOfSelectedItem] == 2);
    CHECK([model.chosen isEqual: num(0)] && model->writes == 1);

    for (what in [NSArray arrayWithObjects: NSSelectedObjectBinding, NSSelectedValueBinding, nil]) {
        button = makeButton();
        model = makeModel(@"Alpha");
        model.things = [NSArray arrayWithObjects: @"Alpha", @"Beta", @"Beta", nil];
        bindTo([button cell], what, model);
        click(button, 2, @"\r", 36);
        CHECK([button indexOfSelectedItem] == 2 && [button numberOfItems] == 3);
        CHECK([model.chosen isEqual: @"Beta"] && model->writes == 1);
    }

    what = @"contentObjects";
    button = makeButton();
    model = makeModel(@"Alpha");
    model.others = [NSArray arrayWithObjects: @"X", @"Y", @"Z", nil];
    [[button cell] bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [[button cell] bind: NSContentObjectsBinding toObject: model withKeyPath: @"others" options: nil];
    [[button cell] bind: NSSelectedObjectBinding toObject: model withKeyPath: @"chosen" options: nil];
    click(button, 1, @"\r", 36);
    CHECK([button indexOfSelectedItem] == 1 && [button numberOfItems] == 3);
    CHECK([model.chosen isEqual: @"Y"] && model->writes == 1);
}

// The other ways to choose: through a transformer, by the item's action, by the cell's own menu and in a pull-down.
static void testOtherChoices(void) {
    NSString *what = @"transformer";
    NSPopUpButton *button = makeButton();
    Model *model = makeModel(num(10));

    [[button cell] bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [[button cell] bind: NSSelectedIndexBinding toObject: model withKeyPath: @"chosen"
                options: [NSDictionary dictionaryWithObject: [[PlusTen new] autorelease]
                                                     forKey: NSValueTransformerBindingOption]];
    click(button, 1, @"\r", 36);
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([model.chosen isEqual: num(11)] && model->writes == 1);

    what = @"_popUpItemAction:";
    button = makeButton();
    model = makeModel(num(0));
    bindTo([button cell], NSSelectedIndexBinding, model);
    [[button cell] performSelector: NSSelectorFromString(what) withObject: [button itemAtIndex: 2]];
    CHECK([model.chosen isEqual: num(2)] && model->writes == 1);

    what = @"performClickWithFrame:";
    button = makeButton();
    model = makeModel(num(0));
    bindTo([button cell], NSSelectedIndexBinding, model);
    [[window contentView] addSubview: button];
    queueKeys(1, @"\r", 36);
    [[button cell] performClickWithFrame: [button bounds] inView: button];
    drainKeys();
    [button removeFromSuperview];
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([model.chosen isEqual: num(1)] && model->writes == 1);

    what = @"pull-down";
    button = makeButtonPullingDown(YES);
    model = makeModel(num(0));
    bindTo([button cell], NSSelectedIndexBinding, model);
    click(button, 2, @"\r", 36);
    CHECK([model.chosen isEqual: num(2)] && model->writes == 1);

    // the item made for a value that matches none goes when another item is chosen
    what = @"unmatched";
    button = makeButton();
    model = makeModel(@"zzz");
    bindTo([button cell], NSSelectedObjectBinding, model);
    CHECK([button numberOfItems] == 4);
    [button moveUp: nil];
    CHECK([button numberOfItems] == 3 && [button indexOfSelectedItem] == 2);
    CHECK([model.chosen isEqual: @"Gamma"] && model->writes == 1);

    // also with an item that code added after it
    what = @"unmatched, added item";
    button = makeButton();
    model = makeModel(@"zzz");
    bindTo([button cell], NSSelectedValueBinding, model);
    [button addItemWithTitle: @"Delta"];
    [button moveDown: nil];
    CHECK([button numberOfItems] == 4 && [button indexOfSelectedItem] == 3);
    CHECK([model.chosen isEqual: @"Delta"] && model->writes == 1);
}

// The binder does not observe its source while it reads it.
static void testGetterThatAnnounces(void) {
    NSString *what = @"announcing getter";
    Announcer *view = [[[Announcer alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    Model *model = makeModel(num(1));

    [view bind: @"level" toObject: model withKeyPath: @"chosen" options: nil];
    [view setLevel: [NSNumber numberWithDouble: 2.4]];
    CHECK([model.chosen isEqual: num(2)] && model->writes == 1);
    [view setLevel: [NSNumber numberWithDouble: 5.7]];
    CHECK([model.chosen isEqual: num(5)] && model->writes == 2);
    [view unbind: @"level"];
}

// What the model does while it is written.
static void testDuringTheWrite(void) {
    NSString *what;
    NSPopUpButton *button;
    Model *model, *tagModel;
    int i;

    // it unbinds the binding being written, which then stays unbound
    for (i = 0; i < 2; i++) {
        what = i == 0 ? @"unbind, cell" : @"unbind, button";
        button = makeButton();
        model = makeModel(num(0));

        id holder = i == 0 ? (id) [button cell] : (id) button;

        bindTo(holder, NSSelectedIndexBinding, model);
        model->unbindHolder = holder;
        model->unbindName = NSSelectedIndexBinding;
        [button moveDown: nil];
        CHECK(model->writes == 1);
        model->unbindHolder = nil;
        model.chosen = num(2);
        CHECK([button indexOfSelectedItem] == 1);
    }

    // it unbinds the other binding, which is not written; it selects another item, which does not change what is
    for (i = 0; i < 2; i++) {
        what = i == 0 ? @"unbind the other" : @"reselect";
        button = makeButton();
        model = makeModel(num(0));
        tagModel = makeModel(num(0));
        bindTo([button cell], NSSelectedIndexBinding, model);
        [[button cell] bind: NSSelectedTagBinding toObject: tagModel withKeyPath: @"chosen" options: nil];
        if (i == 0) {
            model->unbindHolder = [button cell];
            model->unbindName = NSSelectedTagBinding;
        } else {
            model->reselect = button;
        }
        [button moveDown: nil];
        CHECK(tagModel->writes == i);
        CHECK([tagModel.chosen isEqual: num(i)]);
    }
}

// A binding whose transformer cannot reverse is not written. macOS 26 disables the button instead, for either holder,
// and writes through -reverseTransformedValue: when code enables it again (hosted run 53110536174); Darling leaves
// it enabled and writes nothing.
static void testOneWayTransformer(void) {
    NSString *what = @"one-way transformer";
    NSPopUpButton *button = makeButton();
    Model *model = makeModel(num(0));

    [[button cell] bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [[button cell] bind: NSSelectedIndexBinding toObject: model withKeyPath: @"chosen"
                options: [NSDictionary dictionaryWithObject: [[OneWay new] autorelease]
                                                     forKey: NSValueTransformerBindingOption]];
    [button moveDown: nil];
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([model.chosen isEqual: num(0)] && model->writes == 0 && reversals == 0);
}

// A choice in another cell that is shown in the button is not a choice of the button: what the button's cell holds is
// not written. macOS 26 writes nothing either (hosted run 53110315322).
static void testAnotherCellInTheButton(void) {
    NSString *what = @"another cell";
    NSPopUpButton *button = makeButton();
    Model *model = makeModel(num(0));
    NSPopUpButtonCell *cell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];

    bindTo([button cell], NSSelectedIndexBinding, model);
    [button selectItemAtIndex: 2];
    [cell addItemsWithTitles: [NSArray arrayWithObjects: @"One", @"Two", @"Three", nil]];
    [cell selectItemAtIndex: 0];
    [[window contentView] addSubview: button];
    queueKeys(1, @"\r", 36);
    [cell performClickWithFrame: [button bounds] inView: button];
    drainKeys();
    [button removeFromSuperview];
    CHECK([cell indexOfSelectedItem] == 1 && [button indexOfSelectedItem] == 2);
    CHECK([model.chosen isEqual: num(0)] && model->writes == 0);
}

// A write that raises leaves the binding working in both directions, for a pop-up's cell and for the write-back of any
// other view. The pop-up binding does so on macOS 26 too (hosted run 53110315322); there the model setter's exception
// did not reach the caller of -performClick:, here it does. A choice from the menu has closed the menu by then.
static void testAfterARaisingSetter(void) {
    NSString *what = @"raising, cell";
    NSPopUpButton *button = makeButton();
    Model *model = makeModel(num(0));
    BOOL raised = NO;

    bindTo([button cell], NSSelectedIndexBinding, model);
    model->refuses = YES;
    @try {
        [button moveDown: nil];
    } @catch (id ex) {
        raised = YES;
    }
    model->refuses = NO;
    CHECK(raised && model->writes == 1);
    model.chosen = num(2);
    CHECK([button indexOfSelectedItem] == 2);
    [button moveUp: nil];
    CHECK([model.chosen isEqual: num(1)] && model->writes == 3);

    what = @"raising, view";
    Level *view = [[[Level alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];

    model = makeModel(num(1));
    [view bind: @"level" toObject: model withKeyPath: @"chosen" options: nil];
    raised = NO;
    model->refuses = YES;
    @try {
        view.level = num(5);
    } @catch (id ex) {
        raised = YES;
    }
    model->refuses = NO;
    CHECK(raised && model->writes == 1);
    model.chosen = num(2);
    CHECK([view.level isEqual: num(2)]);
    view.level = num(7);
    CHECK([model.chosen isEqual: num(7)] && model->writes == 3);
    [view unbind: @"level"];

    what = @"raising, menu";
    button = makeButton();
    model = makeModel(num(0));
    bindTo([button cell], NSSelectedIndexBinding, model);
    int before = closed;

    raised = NO;
    model->refuses = YES;
    @try {
        click(button, 1, @"\r", 36);
    } @catch (id ex) {
        raised = YES;
    }
    model->refuses = NO;
    drainKeys();
    [button removeFromSuperview];
    CHECK(raised && closed == before + 1 && model->writes == 1);
    model.chosen = num(0);
    CHECK([button indexOfSelectedItem] == 0);
    click(button, 1, @"\r", 36);
    CHECK([model.chosen isEqual: num(1)] && model->writes == 3);
}

// A choice made while the previous one is being written is written too, and the model is observed afterwards.
static void testNestedWrite(void) {
    NSString *what = @"nested";
    NSPopUpButton *button = makeButton();
    Model *model = makeModel(num(0));

    bindTo([button cell], NSSelectedIndexBinding, model);
    model->again = button;
    [button moveDown: nil];
    model->again = nil;
    CHECK([model.chosen isEqual: num(2)] && model->writes == 2);
    model.chosen = num(0);
    CHECK([button indexOfSelectedItem] == 0);
}

// A checkbox bound on the control and on the cell writes once, by the control's binder. The cell's binder, which leaves
// that write to it, goes on observing: it writes when the control's binding is gone.
static void testBoundOnControlAndCell(void) {
    NSString *what = @"checkbox on both";
    NSButton *box = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)] autorelease];
    Model *model = makeModel(num(0));

    [box setButtonType: NSSwitchButton];
    [box bind: NSValueBinding toObject: model withKeyPath: @"chosen" options: nil];
    [[box cell] bind: NSValueBinding toObject: model withKeyPath: @"chosen" options: nil];
    model->writes = 0;
    [[box cell] setNextState];
    CHECK([model.chosen isEqual: num(1)] && model->writes == 1);
    [box unbind: NSValueBinding];
    model->writes = 0;
    [[box cell] setNextState];
    CHECK([model.chosen isEqual: num(0)] && model->writes == 1);
    [[box cell] unbind: NSValueBinding];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [NSApplication sharedApplication];
    // out of the menu's way: one that opens under the pointer has the item there highlighted
    CGWarpMouseCursorPosition(CGPointZero);
    signal(SIGALRM, timedOut);
    alarm(120);
    [[NSNotificationCenter defaultCenter] addObserver: [MenuCounter new] selector: @selector(menuOpened:)
                                                 name: NSMenuDidBeginTrackingNotification object: nil];
    [[NSNotificationCenter defaultCenter] addObserver: [MenuCounter new] selector: @selector(menuClosed:)
                                                 name: NSMenuDidEndTrackingNotification object: nil];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 500, 300) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
    [window makeKeyAndOrderFront: nil];

    testBinding(NSSelectedIndexBinding, [NSNumber numberWithInt: 0], [NSNumber numberWithInt: 1]);
    testBinding(NSSelectedTagBinding, [NSNumber numberWithInt: 0], [NSNumber numberWithInt: 1]);
    testBinding(NSSelectedObjectBinding, @"Alpha", @"Beta");
    testBinding(NSSelectedValueBinding, @"Alpha", @"Beta");
    testTheChoiceStays();
    testOtherChoices();
    testDuringTheWrite();
    testGetterThatAnnounces();
    testOneWayTransformer();
    testAnotherCellInTheButton();
    testAfterARaisingSetter();
    testNestedWrite();
    testBoundOnControlAndCell();

    if (failures == 0)
        printf("PASS appkit-popup-cell-binding-click-writeback\n");
    else
        printf("%d failures\n", failures);
    [pool release];
    return failures != 0;
}
