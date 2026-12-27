// Copyright (C) 2026 Darling contributors
//
// The accessibility attributes of the application, of windows and of controls: which ones an element has, what they answer,
// which can be set, and that setting them acts on the window or control. A secure text field never gives its text out.
//
//   guest-cc.sh -a x86_64 -o appkit-accessibility-window-attributes tests/appkit-accessibility-window-attributes.m -fno-objc-arc -framework AppKit -framework Foundation
// Needs a window system (X11 or Wayland). Exits 77 without one, 1 on failure. With the argument "hidden" no window is shown
// and the checks that need one are left out; that part is what passes on macOS 26.7.3 (arm64).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures, checks;
#define CHECK(c, ...) do { checks++; if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static int actions;
// A cell that takes a value for accessibility itself
@interface ValueCell : NSButtonCell
@end
@implementation ValueCell
- (void)setAccessibilityValue:(id)newValue {}
@end

@interface Target : NSObject
- (void)act:(id)sender;
@end
@implementation Target
- (void)act:(id)sender { actions++; }
@end

static id value(id element, NSString *name) { return [element accessibilityAttributeValue:name]; }
static BOOL settable(id element, NSString *name) { return [element accessibilityIsAttributeSettable:name]; }
static void set(id element, NSString *name, id newValue) { [element accessibilitySetValue:newValue forAttribute:name]; }
static BOOL same(id a, id b) { return a == b || [a isEqual:b]; }

#define VALUE(element, name, expected) do { id got = value(element, name), want = (expected); \
    CHECK(same(got, want), "%s is %s, not %s", [name UTF8String], [[got description] UTF8String], [[want description] UTF8String]); } while (0)

static void hasNames(id element, const char *what, NSArray *names) {
    NSArray *all = [element accessibilityAttributeNames];
    for (NSString *name in names)
        CHECK([all containsObject:name], "%s has no %s", what, [name UTF8String]);
    CHECK([[NSSet setWithArray:all] count] == [all count], "%s lists a name twice", what);
}

static NSWindow *makeWindow(NSWindowStyleMask style) {
    return [[NSWindow alloc] initWithContentRect:NSMakeRect(120, 130, 320, 200) styleMask:style backing:NSBackingStoreBuffered defer:YES];
}

@interface NSObject (CompositorMinimizes)
- (BOOL)compositorMinimizes;
@end

static void spin(BOOL (^done)(void)) {
    for (int i = 0; i < 40 && !done(); i++)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

static const NSWindowStyleMask allStyles = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;

static void testWindow(void) {
    NSWindow *window = makeWindow(allStyles);
    [window setTitle:@"one"];
    hasNames(window, "a window", @[@"AXRole", @"AXSubrole", @"AXTitle", @"AXParent", @"AXChildren", @"AXFocused", @"AXPosition", @"AXSize",
        @"AXMain", @"AXMinimized", @"AXModal", @"AXCloseButton", @"AXZoomButton", @"AXMinimizeButton", @"AXDefaultButton",
        @"AXCancelButton", @"AXDocument"]);
    // Inside the process a position is in AppKit's coordinates, with the origin at the bottom left.
    VALUE(window, @"AXPosition", [NSValue valueWithPoint:[window frame].origin]);
    VALUE(window, @"AXSize", [NSValue valueWithSize:[window frame].size]);
    VALUE(window, @"AXMain", @NO);
    VALUE(window, @"AXFocused", @NO);
    VALUE(window, @"AXMinimized", @NO);
    VALUE(window, @"AXModal", @NO);

    NSArray *buttons = @[@"AXCloseButton", @"AXZoomButton", @"AXMinimizeButton"];
    NSWindowButton kinds[] = {NSWindowCloseButton, NSWindowZoomButton, NSWindowMiniaturizeButton};
    for (int i = 0; i < 3; i++) {
        id button = value(window, buttons[i]);
        CHECK(button != nil && button == [[window standardWindowButton:kinds[i]] cell], "%s is not the window's button", [buttons[i] UTF8String]);
        VALUE(button, @"AXRole", @"AXButton");
        VALUE(button, @"AXSubrole", buttons[i]);
        CHECK(button != nil && [value(window, @"AXChildren") containsObject:button], "%s is not a child", [buttons[i] UTF8String]);
    }

    CHECK(settable(window, @"AXPosition") && settable(window, @"AXSize") && settable(window, @"AXMinimized"), "position, size or minimized cannot be set");
    CHECK(!settable(window, @"AXTitle") && !settable(window, @"AXRole") && !settable(window, @"AXFocused"), "title, role or focused can be set");

    VALUE(window, @"AXDefaultButton", nil);
    VALUE(window, @"AXCancelButton", nil);
    NSButton *ok = [[[NSButton alloc] initWithFrame:NSMakeRect(10, 10, 80, 30)] autorelease];
    NSButton *cancel = [[[NSButton alloc] initWithFrame:NSMakeRect(100, 10, 80, 30)] autorelease];
    [ok setKeyEquivalent:@"\r"];
    [cancel setKeyEquivalent:@"\e"];
    [window setDefaultButtonCell:[ok cell]];
    [[window contentView] addSubview:ok];
    [[window contentView] addSubview:cancel];
    VALUE(window, @"AXDefaultButton", [ok cell]);
    VALUE(window, @"AXCancelButton", [cancel cell]);
    CHECK(value(window, @"AXNoSuchAttribute") == nil, "an unknown attribute has a value");

    NSWindow *fixed = makeWindow(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable);
    CHECK(!settable(fixed, @"AXSize") && !settable(fixed, @"AXMinimized"), "a window without these styles cannot be sized or minimized");
    CHECK(settable(fixed, @"AXPosition"), "its position cannot be set");
    VALUE(makeWindow(NSWindowStyleMaskBorderless), @"AXSubrole", @"AXUnknown");
    VALUE(makeWindow(NSWindowStyleMaskBorderless), @"AXCloseButton", nil);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    VALUE(panel, @"AXSubrole", @"AXDialog");
    CHECK(!settable(panel, @"AXMain"), "a panel can become main");
    NSPanel *utility = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow backing:NSBackingStoreBuffered defer:YES];
    VALUE(utility, @"AXSubrole", @"AXFloatingWindow");
}

static void testApplication(void) {
    hasNames(NSApp, "the application", @[@"AXRole", @"AXTitle", @"AXChildren", @"AXMenuBar", @"AXWindows", @"AXFrontmost", @"AXHidden",
        @"AXMainWindow", @"AXFocusedWindow", @"AXFocusedUIElement"]);
    CHECK(![[NSApp accessibilityAttributeNames] containsObject:@"AXPosition"], "the application has a position");
    VALUE(NSApp, @"AXFrontmost", @([NSApp isActive]));
    VALUE(NSApp, @"AXHidden", @NO);
    CHECK(settable(NSApp, @"AXFrontmost") && settable(NSApp, @"AXHidden"), "frontmost or hidden cannot be set");
    CHECK(!settable(NSApp, @"AXWindows") && !settable(NSApp, @"AXMainWindow"), "the windows can be set");
    CHECK([value(NSApp, @"AXWindows") isEqual:@[]], "a window is listed that is not shown");
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"main"] autorelease];
    [menu addItemWithTitle:@"File" action:NULL keyEquivalent:@""];
    [NSApp setMainMenu:menu];
    CHECK([NSApp mainMenu] != nil && value(NSApp, @"AXMenuBar") == [NSApp mainMenu], "the menu bar is not the main menu");
    CHECK([value(NSApp, @"AXChildren") containsObject:menu], "the menu bar is not a child");
}

static void testControls(Target *target) {
    NSRect rect = NSMakeRect(0, 0, 100, 24);
    NSButton *check = [[[NSButton alloc] initWithFrame:rect] autorelease];
    [check setButtonType:NSButtonTypeSwitch];
    [check setAllowsMixedState:YES];
    NSInteger states[] = {NSControlStateValueOff, NSControlStateValueOn, NSControlStateValueMixed};
    for (int i = 0; i < 3; i++) {
        [check setState:states[i]];
        VALUE([check cell], @"AXValue", @(i));
    }
    hasNames([check cell], "a check box", @[@"AXPosition", @"AXSize", @"AXValue", @"AXEnabled", @"AXFocused"]);
    CHECK(settable([check cell], @"AXFocused"), "a check box cannot be focused");
    CHECK(!settable([check cell], @"AXValue"), "the value of a check box can be set");
    CHECK(!NSAccessibilityEntryPointIsAttributeSettable([check cell], @"AXValue"), "the entry point says that the value of a check box can be set");
    CHECK(NSAccessibilityEntryPointIsAttributeSettable([[[ValueCell alloc] initTextCell:@"x"] autorelease], @"AXValue"),
          "the entry point says that a cell's own setter is not one");
    [check setEnabled:NO];
    CHECK(!settable([check cell], @"AXFocused"), "a disabled check box can be focused");

    NSSlider *slider = [[[NSSlider alloc] initWithFrame:rect] autorelease];
    [slider setMinValue:10];
    [slider setMaxValue:20];
    [slider setDoubleValue:12];
    [slider setTarget:target];
    [slider setAction:@selector(act:)];
    id cell = [slider cell];
    hasNames(cell, "a slider", @[@"AXValue", @"AXMinValue", @"AXMaxValue", @"AXOrientation"]);
    VALUE(cell, @"AXMinValue", @10);
    VALUE(cell, @"AXMaxValue", @20);
    VALUE(cell, @"AXOrientation", @"AXHorizontalOrientation");
    CHECK(settable(cell, @"AXValue"), "the value of a slider cannot be set");
    actions = 0;
    set(cell, @"AXValue", @15);
    CHECK([slider doubleValue] == 15 && actions == 1, "the slider is at %g after %d actions", [slider doubleValue], actions);
    set(cell, @"AXValue", @99);
    CHECK([slider doubleValue] == 20 && actions == 2, "the slider is at %g after %d actions", [slider doubleValue], actions);
    [slider setEnabled:NO];
    CHECK(!settable(cell, @"AXValue"), "the value of a disabled slider can be set");
    set(cell, @"AXValue", @11);
    CHECK([slider doubleValue] == 20 && actions == 2, "a disabled slider moved to %g after %d actions", [slider doubleValue], actions);

    NSPopUpButton *popUp = [[[NSPopUpButton alloc] initWithFrame:rect pullsDown:NO] autorelease];
    VALUE([popUp cell], @"AXRole", @"AXPopUpButton");
    popUp = [[[NSPopUpButton alloc] initWithFrame:rect pullsDown:YES] autorelease];
    VALUE([popUp cell], @"AXRole", @"AXMenuButton");
    VALUE([[[[NSSearchField alloc] initWithFrame:rect] autorelease] cell], @"AXSubrole", @"AXSearchField");
}

// macOS answers with a placeholder for each character, Darling with an empty string.
static void givesNoText(id element, NSString *text) {
    NSMutableArray *answers = [NSMutableArray arrayWithObject:[element accessibilityValue] ?: @""];
    for (NSString *name in [element accessibilityAttributeNames])
        [answers addObject:value(element, name) ?: @""];
    for (id answer in answers) {
        if ([answer isKindOfClass:[NSAttributedString class]])
            answer = [answer string];
        CHECK(![answer isKindOfClass:[NSString class]] || [answer rangeOfString:text].length == 0, "the text of a secure field is given out");
    }
}

static void testText(Target *target) {
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)] autorelease];
    [field setPlaceholderString:@"name"];
    [field setStringValue:@"first"];
    [field setTarget:target];
    [field setAction:@selector(act:)];
    id cell = [field cell];
    VALUE(cell, @"AXValue", @"first");
    VALUE(cell, @"AXPlaceholderValue", @"name");
    CHECK(settable(cell, @"AXValue") && settable(cell, @"AXFocused"), "the text cannot be set or the field cannot be focused");
    actions = 0;
    set(cell, @"AXValue", @"second");
    CHECK([[field stringValue] isEqual:@"second"] && actions == 0, "the field has \"%s\" after %d actions", [[field stringValue] UTF8String], actions);
    [field setStringValue:@"third"];
    VALUE(cell, @"AXValue", @"third");
    [field setEditable:NO];
    CHECK(!settable(cell, @"AXValue"), "text that is not editable can be set");
    set(cell, @"AXValue", @"no");
    CHECK([[field stringValue] isEqual:@"third"], "text that is not editable was changed");
    [field setEditable:YES];
    [field setEnabled:NO];
    CHECK(!settable(cell, @"AXValue"), "the text of a disabled field can be set");

    NSSecureTextField *secure = [[[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)] autorelease];
    [secure setStringValue:@"secret"];
    cell = [secure cell];
    VALUE(cell, @"AXRole", @"AXTextField");
    VALUE(cell, @"AXSubrole", @"AXSecureTextField");
    givesNoText(cell, @"secret");
    givesNoText(secure, @"secret");
    set(cell, @"AXValue", @"other");
    CHECK([[secure stringValue] isEqual:@"other"], "the text of a secure field was not set");
    givesNoText(cell, @"other");
    [secure setAccessibilityValue:@"third"];
    givesNoText(secure, @"third");
}

static void testShown(void) {
    NSWindow *window = makeWindow(allStyles), *second = makeWindow(allStyles);
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(10, 60, 100, 24)] autorelease];
    NSSecureTextField *secure = [[[NSSecureTextField alloc] initWithFrame:NSMakeRect(10, 100, 100, 24)] autorelease];
    [secure setStringValue:@"secret"];
    [[window contentView] addSubview:field];
    [[window contentView] addSubview:secure];
    [NSApp activateIgnoringOtherApps:YES];
    [second orderFront:nil];
    [window makeKeyAndOrderFront:nil];
    spin(^{ return (BOOL)([window isKeyWindow] && [NSApp isActive]); });
    CHECK([window isKeyWindow] && [window isMainWindow], "the window did not become key and main");

    NSArray *windows = value(NSApp, @"AXWindows");
    CHECK([windows count] == 2 && [windows containsObject:window] && [windows containsObject:second], "%lu windows", (unsigned long)[windows count]);
    VALUE(NSApp, @"AXMainWindow", window);
    VALUE(NSApp, @"AXFocusedWindow", window);
    VALUE(NSApp, @"AXFrontmost", @([NSApp isActive]));
    VALUE(window, @"AXSubrole", @"AXStandardWindow");
    CHECK(settable(window, @"AXMain"), "main cannot be set");
    VALUE(window, @"AXMain", @YES);
    VALUE(window, @"AXFocused", @YES);
    VALUE(second, @"AXMain", @NO);

    set([field cell], @"AXFocused", @YES);
    CHECK([field currentEditor] != nil, "focusing the field did not start editing");
    VALUE([field cell], @"AXFocused", @YES);
    VALUE([secure cell], @"AXFocused", @NO);
    VALUE(NSApp, @"AXFocusedUIElement", [field cell]);
    set([secure cell], @"AXFocused", @YES);
    VALUE(NSApp, @"AXFocusedUIElement", [secure cell]);
    givesNoText([secure cell], @"secret");
    givesNoText([secure currentEditor], @"secret");

    set(second, @"AXMain", @YES);
    spin(^{ return [second isMainWindow]; });
    VALUE(NSApp, @"AXMainWindow", second);
    VALUE(window, @"AXMain", @NO);

    NSRect frame = [window frame];
    set(window, @"AXSize", [NSValue valueWithSize:NSMakeSize(400, 260)]);
    NSRect sized = [window frame];
    CHECK(NSEqualSizes(sized.size, NSMakeSize(400, 260)) && NSMaxY(sized) == NSMaxY(frame) && NSMinX(sized) == NSMinX(frame),
          "sized from %s to %s", [NSStringFromRect(frame) UTF8String], [NSStringFromRect(sized) UTF8String]);
    set(window, @"AXPosition", [NSValue valueWithPoint:NSMakePoint(200, 210)]);
    CHECK(NSEqualPoints([window frame].origin, NSMakePoint(200, 210)), "moved to %s", [NSStringFromRect([window frame]) UTF8String]);
    VALUE(window, @"AXPosition", [NSValue valueWithPoint:NSMakePoint(200, 210)]);

    // On Wayland a window can be minimized once the compositor has said that it minimizes windows, which it does some time
    // after the window is shown; some compositors never do.
    id platform = [window performSelector:@selector(_platformWindow)];
    BOOL wayland = [platform respondsToSelector:@selector(compositorMinimizes)];
    if (wayland)
        spin(^{ return (BOOL)[platform compositorMinimizes]; });
    if (wayland && ![platform compositorMinimizes]) {
        printf("SKIP minimizing: the compositor does not minimize windows\n");
    } else {
        set(window, @"AXMinimized", @YES);
        spin(^{ return [window isMiniaturized]; });
        CHECK([window isMiniaturized], "the window was not miniaturized");
        VALUE(window, @"AXMinimized", @YES);
        CHECK([value(NSApp, @"AXWindows") containsObject:window], "a miniaturized window is not listed");
        set(window, @"AXMinimized", @NO);
        spin(^{ return (BOOL)![window isMiniaturized]; });
        VALUE(window, @"AXMinimized", @NO);
    }

    set(NSApp, @"AXHidden", @YES);
    CHECK([NSApp isHidden], "the application was not hidden");
    VALUE(NSApp, @"AXHidden", @YES);
    set(NSApp, @"AXHidden", @NO);
    CHECK(![NSApp isHidden], "the application is still hidden");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if ([[NSScreen screens] count] == 0) {
            printf("no screen\n");
            return 77;
        }
        BOOL hidden = argc > 1 && strcmp(argv[1], "hidden") == 0;
        Target *target = [[[Target alloc] init] autorelease];
        [NSApp setActivationPolicy:hidden ? NSApplicationActivationPolicyProhibited : NSApplicationActivationPolicyRegular];
        testApplication();
        testWindow();
        testControls(target);
        testText(target);
        if (!hidden) {
            [NSApp finishLaunching];
            testShown();
        }
    }
    printf("%d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
