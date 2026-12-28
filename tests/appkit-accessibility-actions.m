// Copyright (C) 2026 Darling contributors
//
// The accessibility actions of AppKit's buttons, sliders, steppers, text fields, pop-up buttons, menu items and windows:
// their names, that the old and the new methods both perform them once, and that a disabled control does nothing.
//
//   guest-cc.sh -a x86_64 -o appkit-accessibility-actions tests/appkit-accessibility-actions.m -fno-objc-arc -framework AppKit -framework Foundation
// Needs a window system (X11 or Wayland). Exits 77 without one, 1 on failure. With the argument "hidden" no window is shown
// and only what can be seen without one on macOS 26.7.3 (arm64) is checked. Left out there: the results of the new methods
// (macOS answers NO from its own cells also when the action was performed; documented is YES), steppers, pop-up menus and
// menu items.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures, checks;
static BOOL hidden;
#define CHECK(c, ...) do { checks++; if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static int actions;
static id lastSender;
@interface Target : NSObject <NSMenuDelegate> {
@public
    int opened;
}
- (void)act:(id)sender;
@end
@implementation Target
- (void)act:(id)sender { actions++; lastSender = sender; }
// Escape closes the menu again; the events wait in the queue until the menu is tracked.
- (void)menuWillOpen:(NSMenu *)menu {
    opened++;
    [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:@"\e" charactersIgnoringModifiers:@"\e" isARepeat:NO keyCode:53] atStart:NO];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item { return [item tag] != 1; }
@end

// Records that it was asked to come to the front, and stays off the screen.
@interface RecordingWindow : NSWindow {
@public
    int raised;
}
@end
@implementation RecordingWindow
- (void)makeKeyAndOrderFront:(id)sender { raised++; }
@end

static void hasActions(id element, const char *what, NSArray *names) {
    NSArray *all = [element accessibilityActionNames], *entry = NSAccessibilityEntryPointActionNames(element);
    for (NSString *name in names)
        CHECK([all containsObject:name] && [entry containsObject:name], "%s has no %s", what, [name UTF8String]);
}

// Performs an action the old way, and says how often the control's action was sent.
static int perform(id element, NSString *name) {
    actions = 0;
    lastSender = nil;
    [element accessibilityPerformAction:name];
    return actions;
}

// The same with a method of the NSAccessibility protocol. Without it the action counts as not performed.
static int performNew(id element, const char *method, BOOL expected) {
    SEL selector = sel_registerName(method);
    actions = 0;
    if (![element respondsToSelector:selector]) {
        CHECK(NO, "%s has no %s", object_getClassName(element), method);
        return -1;
    }
    BOOL done = ((BOOL (*)(id, SEL))[element methodForSelector:selector])(element, selector);
    if (!hidden)
        CHECK(done == expected, "%s of %s answers %d", method, object_getClassName(element), done);
    return actions;
}

static id control(Class class, Target *target) {
    NSControl *made = [[[class alloc] initWithFrame:NSMakeRect(10, 10, 100, 24)] autorelease];
    [made setTarget:target];
    [made setAction:@selector(act:)];
    return made;
}

static void testButtons(Target *target) {
    NSButton *button = control([NSButton class], target);
    hasActions([button cell], "a button", @[@"AXPress"]);
    CHECK(perform([button cell], @"AXPress") == 1 && lastSender == button, "a press sent %d actions", actions);
    CHECK(performNew([button cell], "accessibilityPerformPress", YES) == 1, "a press sent %d actions", actions);
    CHECK(performNew(button, "accessibilityPerformPress", YES) == 1, "a press of the view sent %d actions", actions);
    CHECK(perform([button cell], @"AXIncrement") == 0, "a button was incremented");
    [button setEnabled:NO];
    hasActions([button cell], "a disabled button", @[@"AXPress"]);
    CHECK(perform([button cell], @"AXPress") == 0, "a disabled button sent %d actions", actions);
    CHECK(performNew([button cell], "accessibilityPerformPress", NO) == 0, "a disabled button sent %d actions", actions);

    NSButton *check = control([NSButton class], target);
    [check setButtonType:NSButtonTypeSwitch];
    CHECK(perform([check cell], @"AXPress") == 1 && [check state] == NSControlStateValueOn, "a check box is %d after a press", (int)[check state]);
    CHECK(perform([check cell], @"AXPress") == 1 && [check state] == NSControlStateValueOff, "a check box is %d after a second press", (int)[check state]);
}

static void testSliders(Target *target) {
    NSSlider *slider = control([NSSlider class], target);
    id cell = [slider cell];
    [slider setMinValue:0];
    [slider setMaxValue:100];
    [slider setDoubleValue:50];
    hasActions(cell, "a slider", @[@"AXIncrement", @"AXDecrement"]);
    CHECK(perform(cell, @"AXIncrement") == 1 && [slider doubleValue] == 55, "incremented to %g with %d actions", [slider doubleValue], actions);
    CHECK(perform(cell, @"AXDecrement") == 1 && [slider doubleValue] == 50, "decremented to %g with %d actions", [slider doubleValue], actions);
    CHECK(performNew(cell, "accessibilityPerformIncrement", YES) == 1 && [slider doubleValue] == 55, "incremented to %g with %d actions", [slider doubleValue], actions);
    [slider setAltIncrementValue:2];
    CHECK(perform(cell, @"AXDecrement") == 1 && [slider doubleValue] == 53, "with an increment of 2 decremented to %g", [slider doubleValue]);
    [slider setDoubleValue:99];
    CHECK(perform(cell, @"AXIncrement") == 1 && [slider doubleValue] == 100, "incremented past the end to %g", [slider doubleValue]);
    CHECK(perform(cell, @"AXIncrement") == 1 && [slider doubleValue] == 100, "incremented at the end to %g with %d actions", [slider doubleValue], actions);
    [slider setNumberOfTickMarks:5];
    [slider setAllowsTickMarkValuesOnly:YES];
    CHECK(perform(cell, @"AXDecrement") == 1 && [slider doubleValue] == 75, "with tick marks decremented to %g", [slider doubleValue]);
    [slider setEnabled:NO];
    CHECK(perform(cell, @"AXIncrement") == 0 && [slider doubleValue] == 75, "a disabled slider went to %g with %d actions", [slider doubleValue], actions);
    CHECK(performNew(cell, "accessibilityPerformIncrement", NO) == 0, "a disabled slider sent %d actions", actions);
}

static void testText(Target *target) {
    NSTextField *field = control([NSTextField class], target);
    [field setStringValue:@"text"];
    hasActions([field cell], "a text field", @[@"AXConfirm"]);
    CHECK(perform([field cell], @"AXConfirm") == 1 && [[field stringValue] isEqual:@"text"], "confirming sent %d actions", actions);
    [field setEditable:NO];
    CHECK(![NSAccessibilityEntryPointActionNames([field cell]) containsObject:@"AXConfirm"], "text that is not editable can be confirmed");
    CHECK(perform([field cell], @"AXConfirm") == 0, "text that is not editable sent %d actions", actions);
}

static void testNames(Target *target) {
    hasActions([control([NSStepper class], target) cell], "a stepper", @[@"AXIncrement", @"AXDecrement"]);
    hasActions([control([NSPopUpButton class], target) cell], "a pop-up button", @[@"AXShowMenu", @"AXPress"]);
    hasActions([[[NSMenuItem alloc] initWithTitle:@"x" action:NULL keyEquivalent:@""] autorelease], "a menu item", @[@"AXPress", @"AXPick"]);
    RecordingWindow *window = [[RecordingWindow alloc] initWithContentRect:NSMakeRect(120, 130, 320, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    hasActions(window, "a window", @[@"AXRaise"]);
    perform(window, @"AXRaise");
    CHECK(window->raised == 1, "a window was raised %d times", window->raised);

    NSStepper *stepper = control([NSStepper class], target);
    [stepper setMinValue:1];
    [stepper setMaxValue:5];
    [stepper setDoubleValue:3];
    id cell = [stepper cell];
    CHECK([[cell accessibilityRole] isEqual:@"AXIncrementor"], "the role of a stepper is %s", [[cell accessibilityRole] UTF8String]);
    CHECK([[cell accessibilityValue] isEqual:@3], "the value of a stepper is %s", [[[cell accessibilityValue] description] UTF8String]);
    CHECK([[cell accessibilityAttributeValue:@"AXMinValue"] isEqual:@1] && [[cell accessibilityAttributeValue:@"AXMaxValue"] isEqual:@5], "the range of a stepper");
    cell = [control([NSComboBox class], target) cell];
    CHECK([[cell accessibilityRole] isEqual:@"AXComboBox"], "the role of a combo box is %s", [[cell accessibilityRole] UTF8String]);
}

static void spin(BOOL (^done)(void)) {
    for (int i = 0; i < 40 && !done(); i++)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

static void testShown(Target *target) {
    NSStepper *stepper = control([NSStepper class], target);
    [stepper setMinValue:0];
    [stepper setMaxValue:4];
    [stepper setIncrement:2];
    [stepper setValueWraps:NO];
    CHECK(perform([stepper cell], @"AXIncrement") == 1 && [stepper doubleValue] == 2, "a stepper went to %g with %d actions", [stepper doubleValue], actions);
    CHECK(performNew([stepper cell], "accessibilityPerformDecrement", YES) == 1 && [stepper doubleValue] == 0, "a stepper went to %g", [stepper doubleValue]);
    CHECK(perform([stepper cell], @"AXDecrement") == 1 && [stepper doubleValue] == 0, "a stepper went below its range to %g", [stepper doubleValue]);
    [stepper setEnabled:NO];
    CHECK(performNew([stepper cell], "accessibilityPerformIncrement", NO) == 0 && [stepper doubleValue] == 0, "a disabled stepper went to %g", [stepper doubleValue]);

    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"m"] autorelease];
    NSMenuItem *item = [menu addItemWithTitle:@"one" action:@selector(act:) keyEquivalent:@""];
    NSMenuItem *off = [menu addItemWithTitle:@"two" action:@selector(act:) keyEquivalent:@""];
    NSMenuItem *parent = [menu addItemWithTitle:@"three" action:NULL keyEquivalent:@""];
    [item setTarget:target];
    [off setTarget:target];
    [off setTag:1];
    [parent setSubmenu:[[[NSMenu alloc] initWithTitle:@"s"] autorelease]];
    CHECK(perform(item, @"AXPress") == 1 && lastSender == item, "a menu item sent %d actions", actions);
    CHECK(performNew(item, "accessibilityPerformPick", YES) == 1, "picking a menu item sent %d actions", actions);
    CHECK(performNew(off, "accessibilityPerformPress", NO) == 0, "a menu item that its target disables sent %d actions", actions);
    CHECK(performNew(parent, "accessibilityPerformPress", NO) == 0, "an item with a submenu sent %d actions", actions);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(120, 130, 320, 200) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    NSWindow *other = [[NSWindow alloc] initWithContentRect:NSMakeRect(420, 130, 320, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [other makeKeyAndOrderFront:nil];
    spin(^{ return [other isKeyWindow]; });
    CHECK([other isKeyWindow], "the second window did not become key");
    // A Wayland compositor may not let the window come to the front or have the keyboard, but it becomes the main one.
    perform(window, @"AXRaise");
    spin(^{ return [window isMainWindow]; });
    CHECK([window isMainWindow], "the window was not raised");
    CHECK(performNew(other, "accessibilityPerformRaise", YES) == 0, "raising sent an action");

    NSPopUpButton *popUp = control([NSPopUpButton class], target);
    [popUp addItemsWithTitles:@[@"a", @"b"]];
    [[popUp menu] setDelegate:target];
    [[window contentView] addSubview:popUp];
    const char *methods[] = {"accessibilityPerformPress", "accessibilityPerformShowMenu"};
    for (int i = 0; i < 2; i++) {
        target->opened = 0;
        performNew([popUp cell], methods[i], YES);
        CHECK(target->opened == 1, "%s opened the menu %d times", methods[i], target->opened);
    }
    [popUp setEnabled:NO];
    target->opened = 0;
    performNew([popUp cell], "accessibilityPerformPress", NO);
    CHECK(target->opened == 0, "a disabled pop-up button opened its menu");

    NSTextField *field = control([NSTextField class], target);
    [[window contentView] addSubview:field];
    [window makeFirstResponder:field];
    [[field currentEditor] setString:@"typed"];
    CHECK(perform([field cell], @"AXConfirm") == 1 && [[field stringValue] isEqual:@"typed"], "confirmed \"%s\" with %d actions", [[field stringValue] UTF8String], actions);

    perform([[window standardWindowButton:NSWindowCloseButton] cell], @"AXPress");
    spin(^{ return (BOOL)![window isVisible]; });
    CHECK(![window isVisible], "the close button did not close the window");
}

// A view with the old methods that passes every action on to its superclass, which has nothing to do for it
@interface OldView : NSView
@end
@implementation OldView
- (NSArray *)accessibilityActionNames { return [NSArray arrayWithObject:NSAccessibilityPressAction]; }
- (void)accessibilityPerformAction:(NSString *)action {
    if (++actions < 5)
        [super accessibilityPerformAction:action];
}
@end

static void testOldView(void) {
    OldView *view = [[[OldView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    int count = perform(view, NSAccessibilityPressAction);
    CHECK(count == 1, "the old method that calls super is called %d times", count);
    actions = 0;
    [view accessibilityPerformPress];
    CHECK(actions == 1, "from the new method it is called %d times", actions);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if ([[NSScreen screens] count] == 0) {
            printf("no screen\n");
            return 77;
        }
        hidden = argc > 1 && strcmp(argv[1], "hidden") == 0;
        Target *target = [[[Target alloc] init] autorelease];
        [NSApp setActivationPolicy:hidden ? NSApplicationActivationPolicyProhibited : NSApplicationActivationPolicyRegular];
        testButtons(target);
        testSliders(target);
        testText(target);
        testNames(target);
        testOldView();
        if (!hidden) {
            [NSApp finishLaunching];
            testShown(target);
        }
    }
    printf("%d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
