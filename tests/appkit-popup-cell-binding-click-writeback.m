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

static int failures, menus;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s (%s)\n", __LINE__, #c, [what UTF8String]); failures++; } } while (0)

// A write to chosen is counted, and can select another item or unbind a binding while it is made.
@interface Model : NSObject {
    NSArray *_things;
    NSArray *_others;
    id _chosen;
    @public
    int writes;
    id reselect, unbindHolder;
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
    [chosen retain];
    [_chosen release];
    _chosen = chosen;
    [reselect selectItemAtIndex: 0];
    [unbindHolder unbind: unbindName];
}
@end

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

@interface MenuCounter : NSObject
@end
@implementation MenuCounter
- (void) menuOpened: (NSNotification *) note {
    menus++;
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
    click(button, 1, @"\r", 36);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // both, on two models
    button = makeButton();
    model = makeModel(first);
    other = makeModel(first);
    bindTo(button, binding, model);
    bindTo([button cell], binding, other);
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

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [NSApplication sharedApplication];
    // out of the menu's way: one that opens under the pointer has the item there highlighted
    CGWarpMouseCursorPosition(CGPointZero);
    signal(SIGALRM, timedOut);
    alarm(60);
    [[NSNotificationCenter defaultCenter] addObserver: [MenuCounter new] selector: @selector(menuOpened:)
                                                 name: NSMenuDidBeginTrackingNotification object: nil];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 500, 300) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
    [window makeKeyAndOrderFront: nil];

    testBinding(NSSelectedIndexBinding, [NSNumber numberWithInt: 0], [NSNumber numberWithInt: 1]);
    testBinding(NSSelectedTagBinding, [NSNumber numberWithInt: 0], [NSNumber numberWithInt: 1]);
    testBinding(NSSelectedObjectBinding, @"Alpha", @"Beta");
    testBinding(NSSelectedValueBinding, @"Alpha", @"Beta");

    if (failures == 0)
        printf("PASS appkit-popup-cell-binding-click-writeback\n");
    else
        printf("%d failures\n", failures);
    [pool release];
    return failures != 0;
}
