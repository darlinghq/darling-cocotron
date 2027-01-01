// CFLAGS: -fno-objc-arc -framework Foundation -framework ApplicationServices -framework AppKit
//
// A choice the user makes in a pop-up button is written to the model of a selection binding, whether the button or
// its cell holds it, once; a selection made by code is not written through a binding the cell holds.
// Cocoa Bindings updates the model when the user changes a value in the view, not when the program does:
// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaBindings/Concepts/HowDoBindingsWork.html
// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaBindings/Concepts/Troubleshooting.html
// The click is posted with the menu's keys queued behind it. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s (%s)\n", __LINE__, #c, [what UTF8String]); failures++; } } while (0)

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

static NSWindow *window;

static Model *makeModel(id chosen) {
    Model *model = [[Model new] autorelease];

    model.things = [NSArray arrayWithObjects: @"Alpha", @"Beta", @"Gamma", nil];
    model.chosen = chosen;
    model->writes = 0;
    return model;
}

static NSPopUpButton *makeButton(void) {
    NSPopUpButton *button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(20, 150, 200, 22) pullsDown: NO] autorelease];

    [[window contentView] addSubview: button];
    return button;
}

static void bindTo(id holder, NSString *binding, Model *model) {
    [holder bind: NSContentBinding toObject: model withKeyPath: @"things" options: nil];
    [holder bind: binding toObject: model withKeyPath: @"chosen" options: nil];
}

static void postKey(NSString *characters, unsigned short code) {
    [NSApp postEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 2
                                   windowNumber: [window windowNumber] context: nil characters: characters
                    charactersIgnoringModifiers: characters isARepeat: NO keyCode: code] atStart: NO];
}

// Clicks the button, then closes the menu with the given keys: Down and Return choose the next item.
static void click(NSPopUpButton *button, BOOL down, NSString *last, unsigned short code) {
    NSPoint point = [button convertPoint: NSMakePoint(NSMidX([button bounds]), NSMidY([button bounds])) toView: nil];
    unichar arrow = NSDownArrowFunctionKey;

    [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseDown location: point modifierFlags: 0 timestamp: 1
                                     windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1
                                         pressure: 1] atStart: NO];
    if (down)
        postKey([NSString stringWithCharacters: &arrow length: 1], 125);
    postKey(last, code);

    NSEvent *event = [NSApp nextEventMatchingMask: NSLeftMouseDownMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 5]
                                           inMode: NSDefaultRunLoopMode dequeue: YES];
    [NSApp sendEvent: event];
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
    click(button, YES, @"\r", 36);
    CHECK([button indexOfSelectedItem] == 1);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // held by the button
    button = makeButton();
    model = makeModel(first);
    bindTo(button, binding, model);
    click(button, YES, @"\r", 36);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // both, on the same model
    button = makeButton();
    model = makeModel(first);
    bindTo(button, binding, model);
    bindTo([button cell], binding, model);
    click(button, YES, @"\r", 36);
    CHECK([model.chosen isEqual: second]);
    CHECK(model->writes == 1);

    // both, on two models
    button = makeButton();
    model = makeModel(first);
    other = makeModel(first);
    bindTo(button, binding, model);
    bindTo([button cell], binding, other);
    click(button, YES, @"\r", 36);
    CHECK([model.chosen isEqual: second] && model->writes == 1);
    CHECK([other.chosen isEqual: second] && other->writes == 1);

    // the menu closed without a choice, and with the item that was selected already
    button = makeButton();
    model = makeModel(first);
    bindTo([button cell], binding, model);
    click(button, YES, @"\033", 53);
    CHECK(model->writes == 0);
    [[window contentView] addSubview: button];
    click(button, NO, @"\r", 36);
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
    [button removeFromSuperview];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [NSApplication sharedApplication];
    // out of the menu's way: one that opens under the pointer has the item there highlighted
    CGWarpMouseCursorPosition(CGPointZero);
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
