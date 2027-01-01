// Copyright (C) 2026 Darling contributors
// appkit-accessibility-server: an application answers the accessibility requests of another process (AXUIElement.h).
// This program is both: it starts itself with the argument "server" as an application with a window, and asks it.
// - Attributes, their types and coordinates, parameterized attributes, actions and hit testing arrive as the elements
//   answer them; exceptions, unknown names and elements that are gone give the documented errors.
// - Setting an attribute AppKit does not know reaches -accessibilitySetValue:forAttribute: of the program; an
//   attribute that the element does not let be set gives another error than one it does not have.
// - Setting the value of a text view, text field or slider to one of the wrong type changes nothing and gives an error.
// - Negative ranges are refused, as on macOS, and so are ranges that end after the largest integer, NaN and infinity,
//   which macOS 26.7.3 passes on.
// - The text of a secure text field is in no answer.
// - AppKit is only called on the main thread, also for a request of the process to itself.
// Run with no arguments. Prints OK, or "FAIL: ..." for each check that does not hold and exits 1. Link with -framework
// AppKit -framework ApplicationServices. macOS refuses requests to other processes without the user's permission; the
// test says so there and ends. What it expects was observed on macOS 26.7.3 with requests of a program to itself.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>

extern char **environ;
extern CFTypeRef NSAccessibilityCreateAXUIElementRef(id element);
extern void NSAccessibilityUnregisterUniqueIdForUIElement(id element);

static int failures;

static void expect(BOOL ok, NSString *what) {
    if (!ok) {
        printf("FAIL: %s\n", [what UTF8String]);
        failures++;
    }
}

// --- The application that is asked ---

static NSWindow *window;
static NSView *legacy, *modern, *oldSwitch, *removable;
static NSSecureTextField *secure;
static NSArray *typed; // elements whose value has to be of one type
static NSString *last = @"";   // what the last set or action did
static BOOL offMainThread, stopModal;

static void note(NSString *what) {
    [last release];
    last = [what copy];
}

static void *askSelf(void *result) {
    @autoreleasepool {
        CFTypeRef value = NULL;
        AXUIElementRef app = AXUIElementCreateApplication(getpid());
        *(AXError *) result = AXUIElementCopyAttributeValue(app, CFSTR("AXRole"), &value);
        CFRelease(app);
    }
    return NULL;
}

@interface TestApplication : NSApplication
@end

@implementation TestApplication
- (void) accessibilitySetValue: (id) value forAttribute: (NSString *) attribute {
    note([NSString stringWithFormat: @"%@=%@", attribute, value]);
    if ([attribute isEqualToString: @"TestRemove"]) {
        [removable removeFromSuperview];
        [removable release];
        removable = nil;
    } else if ([attribute isEqualToString: @"TestStop"])
        stopModal = YES;
    else if (![attribute isEqualToString: @"AXManualAccessibility"])
        [super accessibilitySetValue: value forAttribute: attribute];
}

- (id) accessibilityAttributeValue: (NSString *) attribute {
    offMainThread |= ![NSThread isMainThread];
    if ([attribute isEqualToString: @"TestLast"])
        return last;
    if ([attribute isEqualToString: @"TestElements"])
        return [NSArray arrayWithObjects: legacy, modern, oldSwitch, removable, nil];
    if ([attribute isEqualToString: @"TestTyped"])
        return typed;
    if ([attribute isEqualToString: @"TestSecure"]) { // the field, its cell, its editor and one of a program's own
        static NSTextView *editor;
        if (editor == nil) {
            editor = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
            [editor setFieldEditor: YES];
            [editor setString: @"hunter2"];
            [editor setDelegate: (id) secure];
        }
        return [NSArray arrayWithObjects: secure, [secure cell], editor, [secure currentEditor], nil];
    }
    if ([attribute isEqualToString: @"TestOffMainThread"])
        return [NSNumber numberWithBool: offMainThread];
    if ([attribute isEqualToString: @"TestAskSelf"]) {
        AXError error = 1;
        pthread_t thread;
        pthread_create(&thread, NULL, askSelf, &error);
        pthread_join(thread, NULL); // the main thread waits for the one that asks
        AXError here = 1;
        askSelf(&here);
        return [NSArray arrayWithObjects: [NSNumber numberWithInt: error], [NSNumber numberWithInt: here], nil];
    }
    return [super accessibilityAttributeValue: attribute];
}
@end

// Has the methods from before the NSAccessibility protocol
@interface Legacy : NSView
@end

@implementation Legacy
- (BOOL) accessibilityIsIgnored {
    return NO;
}
- (BOOL) isAccessibilityElement {
    return YES;
}
- (NSArray *) accessibilityAttributeNames {
    return [NSArray arrayWithObjects: @"AXRole", @"AXPosition", @"AXSize", @"point", @"rect", @"range", @"items",
                                      @"nil", @"raise", @"badArgument", @"self", @"dictionary", @"window", nil];
}
- (id) accessibilityAttributeValue: (NSString *) attribute {
    if ([attribute isEqualToString: @"AXRole"])
        return @"AXGroup";
    if ([attribute isEqualToString: @"AXPosition"])
        return [NSValue valueWithPoint: NSMakePoint(10, 20)];
    if ([attribute isEqualToString: @"AXSize"])
        return [NSValue valueWithSize: NSMakeSize(30, 40)];
    if ([attribute isEqualToString: @"point"])
        return [NSValue valueWithPoint: NSMakePoint(1, 2)];
    if ([attribute isEqualToString: @"rect"])
        return [NSValue valueWithRect: NSMakeRect(1, 2, 3, 4)];
    if ([attribute isEqualToString: @"range"])
        return [NSValue valueWithRange: NSMakeRange(5, 6)];
    if ([attribute isEqualToString: @"items"])
        return [NSArray arrayWithObjects: @"0", @"1", @"2", @"3", nil];
    if ([attribute isEqualToString: @"raise"])
        [NSException raise: @"TestException" format: @"test"];
    if ([attribute isEqualToString: @"badArgument"])
        NSAccessibilityRaiseBadArgumentException(self, attribute, nil);
    if ([attribute isEqualToString: @"self"])
        return self;
    if ([attribute isEqualToString: @"dictionary"])
        return [NSDictionary dictionaryWithObject: self forKey: @"element"];
    if ([attribute isEqualToString: @"window"])
        return window;
    if ([attribute isEqualToString: @"unlisted"])
        return @"unlisted value";
    return nil;
}
- (BOOL) accessibilityIsAttributeSettable: (NSString *) attribute {
    return [attribute isEqualToString: @"settable"];
}
- (void) accessibilitySetValue: (id) value forAttribute: (NSString *) attribute {
    if ([attribute isEqualToString: @"raise"])
        [NSException raise: @"TestException" format: @"test"];
    note(value == self ? @"self" : [value isKindOfClass: [NSValue class]] && ![value isKindOfClass: [NSNumber class]]
                                           ? NSStringFromPoint([value pointValue]) : [value description]);
}
- (NSArray *) accessibilityActionNames {
    return [NSArray arrayWithObjects: @"AXPress", @"raise", @"modal", @"track", nil];
}
- (NSString *) accessibilityActionDescription: (NSString *) action {
    return [@"does " stringByAppendingString: action];
}
- (void) accessibilityPerformAction: (NSString *) action {
    if ([action isEqualToString: @"raise"])
        [NSException raise: @"TestException" format: @"test"];
    note(action);
    stopModal = NO;
    while (!stopModal && ([action isEqualToString: @"modal"] || [action isEqualToString: @"track"]))
        [[NSRunLoop currentRunLoop] runMode: [action isEqualToString: @"modal"] ? NSModalPanelRunLoopMode
                                                                               : NSEventTrackingRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}
- (NSArray *) accessibilityParameterizedAttributeNames {
    return [NSArray arrayWithObjects: @"double", @"location", nil];
}
- (id) accessibilityAttributeValue: (NSString *) attribute forParameter: (id) parameter {
    NSRange range = [parameter rangeValue];
    if ([attribute isEqualToString: @"location"])
        return [NSNumber numberWithBool: range.location == NSNotFound && range.length == 0];
    return [NSValue valueWithRange: NSMakeRange(range.location * 2, range.length * 2)];
}
- (id) accessibilityHitTest: (NSPoint) point {
    note(NSStringFromPoint(point));
    return self;
}
@end

// Overrides methods of the protocol
@interface Modern : NSView
@end

@implementation Modern
- (BOOL) isAccessibilityElement {
    return YES;
}
- (NSString *) accessibilityRole {
    return @"AXButton";
}
- (NSString *) accessibilityLabel {
    return @"label";
}
- (NSRect) accessibilityFrame {
    return NSMakeRect(10, 20, 30, 40);
}
- (void) setAccessibilityValue: (id) value {
    note([value description]);
}
- (BOOL) accessibilityPerformPress {
    note(@"modern press");
    return YES;
}
- (BOOL) accessibilityPerformCancel {
    return NO;
}
@end

// Overrides the old method of a class of AppKit that has the one of the protocol
@interface OldSwitch : NSSwitch
@end

@implementation OldSwitch
- (NSArray *) accessibilityActionNames {
    return [NSArray arrayWithObject: @"AXPress"];
}
- (void) accessibilityPerformAction: (NSString *) action {
    note(@"overridden action");
}
@end

static int serve(void) {
    [TestApplication sharedApplication];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                         styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    legacy = [[Legacy alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    modern = [[Modern alloc] initWithFrame: NSMakeRect(20, 0, 10, 10)];
    oldSwitch = [[OldSwitch alloc] initWithFrame: NSMakeRect(60, 0, 40, 20)];
    removable = [[Modern alloc] initWithFrame: NSMakeRect(40, 0, 10, 10)];
    secure = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(10, 50, 100, 22)];
    [secure setStringValue: @"hunter2"];
    NSTextField *plain = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 100, 22)];
    [plain setStringValue: @"visible text"];
    NSTextView *text = [[NSTextView alloc] initWithFrame: NSMakeRect(120, 50, 100, 22)];
    NSSlider *slider = [[NSSlider alloc] initWithFrame: NSMakeRect(120, 100, 100, 22)];
    [text setString: @"visible text"];
    [slider setMaxValue: 10];
    [slider setDoubleValue: 1];
    typed = [[NSArray alloc] initWithObjects: text, [plain cell], [slider cell], nil];
    @autoreleasepool { // nothing but the window may keep the removable view
        for (NSView *view in [NSArray arrayWithObjects: legacy, modern, oldSwitch, removable, secure, plain, text, slider, nil])
            [[window contentView] addSubview: view];
    }
    [window makeKeyAndOrderFront: nil];
    [window makeFirstResponder: secure];
    [NSApp run];
    return 0;
}

// --- The client ---

static AXUIElementRef app;

static AXError get(AXUIElementRef element, NSString *attribute, id *value) {
    *value = nil;
    AXError error = AXUIElementCopyAttributeValue(element, (CFStringRef) attribute, (CFTypeRef *) value);
    [*value autorelease];
    return error;
}

static void expectError(AXError error, AXError expected, NSString *what) {
    expect(error == expected, [NSString stringWithFormat: @"%@: error %d, expected %d", what, error, expected]);
}

static void expectValue(AXUIElementRef element, NSString *attribute, id expected) {
    id value;
    AXError error = get(element, attribute, &value);
    expect(error == kAXErrorSuccess && [value isEqual: expected],
           [NSString stringWithFormat: @"%@: error %d, value %@, expected %@", attribute, error, value, expected]);
}

static void expectLast(NSString *expected) {
    expectValue(app, @"TestLast", expected);
}

static id structure(AXValueType type, const void *bytes) {
    return [(id) AXValueCreate(type, bytes) autorelease];
}

// Everything that can be read of the element and of those below, as text
static void readAll(AXUIElementRef element, NSMutableString *text, int depth) {
    static NSString *const more[] = {@"AXValue", @"AXSelectedText", @"AXNumberOfCharacters", @"AXSelectedTextRange",
                                     @"AXVisibleCharacterRange", @"AXTitle", @"AXDescription", @"AXHelp"};
    NSArray *names = nil;
    AXUIElementCopyAttributeNames(element, (CFArrayRef *) &names);
    NSMutableSet *all = [NSMutableSet setWithArray: names ? names : [NSArray array]];
    [all addObjectsFromArray: [NSArray arrayWithObjects: more count: sizeof(more) / sizeof(*more)]];
    for (NSString *name in all) {
        id value;
        if (get(element, name, &value) == kAXErrorSuccess)
            [text appendFormat: @"%@=%@\n", name, value];
        if ([name isEqualToString: @"AXChildren"] && depth < 8)
            for (id child in value)
                readAll((AXUIElementRef) child, text, depth + 1);
    }
    CFRange range = {0, 7};
    static NSString *const ranges[] = {@"AXStringForRange", @"AXAttributedStringForRange", @"AXRTFForRange"};
    for (int i = 0; i < 3; i++) {
        id value = nil;
        if (AXUIElementCopyParameterizedAttributeValue(element, (CFStringRef) ranges[i],
                    (CFTypeRef) structure(kAXValueCFRangeType, &range), (CFTypeRef *) &value) == kAXErrorSuccess)
            [text appendFormat: @"%@=%@\n", ranges[i], value];
    }
}

static void checkReading(AXUIElementRef old, AXUIElementRef new) {
    CGFloat height = CGDisplayBounds(CGMainDisplayID()).size.height;
    CGPoint point = {1, height - 2}, corner = {10, height - 60};
    CGSize size = {30, 40};
    CGRect rect = {{1, height - 6}, {3, 4}}, frame = {corner, size};
    CFRange range = {5, 6};
    NSArray *names = nil;
    id value;

    expectValue(app, @"AXRole", @"AXApplication");
    expectError(get(app, @"TestUnknown", &value), kAXErrorAttributeUnsupported,
                @"unknown attribute of the application");
    expectValue(old, @"point", structure(kAXValueCGPointType, &point));
    expectValue(old, @"rect", structure(kAXValueCGRectType, &rect));
    expectValue(old, @"range", structure(kAXValueCFRangeType, &range));
    for (int i = 0; i < 2; i++) {
        AXUIElementRef element = i == 0 ? old : new;
        expectValue(element, @"AXPosition", structure(kAXValueCGPointType, &corner));
        expectValue(element, @"AXSize", structure(kAXValueCGSizeType, &size));
        expectValue(element, @"AXFrame", structure(kAXValueCGRectType, &frame));
        expectError(AXUIElementCopyAttributeNames(element, (CFArrayRef *) &names), kAXErrorSuccess, @"attribute names");
        expect([names containsObject: @"AXRole"] && [names containsObject: @"AXFrame"], @"attribute names");
    }
    expectValue(new, @"AXDescription", @"label");
    expectValue(old, @"unlisted", @"unlisted value");
    expectValue(old, @"self", (id) old);
    expectValue(old, @"dictionary", [NSDictionary dictionaryWithObject: (id) old forKey: @"element"]);
    expect(!CFEqual(old, new), @"two elements are equal");
    expectError(get(old, @"nil", &value), kAXErrorNoValue, @"no value");
    expectError(get(old, @"raise", &value), kAXErrorFailure, @"exception");
    expectError(get(old, @"badArgument", &value), kAXErrorIllegalArgument, @"bad argument exception");

    // The window leads to the application, and the application to the window
    expectError(get(old, @"window", &value), kAXErrorSuccess, @"window");
    AXUIElementRef element = (AXUIElementRef) value;
    expectValue(element, @"AXRole", @"AXWindow");
    expectValue(element, @"AXParent", (id) app);
    expect(get(app, @"AXChildren", &value) == kAXErrorSuccess && [value containsObject: (id) element],
           @"the window is no child of the application");
    expect(get(element, @"AXChildren", &value) == kAXErrorSuccess && [value containsObject: (id) old],
           @"the view is no child of the window");

    CFIndex count = -1;
    CFArrayRef values = NULL;
    expectError(AXUIElementGetAttributeValueCount(old, CFSTR("items"), &count), kAXErrorSuccess, @"count");
    expect(count == 4, @"count");
    expectError(AXUIElementGetAttributeValueCount(old, CFSTR("AXRole"), &count), kAXErrorIllegalArgument,
                @"count of a string");
    expectError(AXUIElementCopyAttributeValues(old, CFSTR("items"), 2, 10, &values), kAXErrorSuccess, @"values");
    expect([(id) values isEqual: [NSArray arrayWithObjects: @"2", @"3", nil]], @"values");
    expectError(AXUIElementCopyAttributeValues(old, CFSTR("items"), 4, 1, &values), kAXErrorIllegalArgument,
                @"values after the end");
}

static void checkSecure(void) {
    NSMutableString *text = [NSMutableString string];
    id value;

    expectError(get(app, @"TestSecure", &value), kAXErrorSuccess, @"secure elements");
    expect([value count] == 4, @"the secure text field is not being edited");
    for (id element in value) {
        expectValue((AXUIElementRef) element, @"AXValue", @"");
        readAll((AXUIElementRef) element, text, 8);
    }
    readAll(app, text, 0);
    expect([text rangeOfString: @"visible text"].length > 0, @"the text of the plain text field was not found");
    expect([text rangeOfString: @"hunter"].length == 0, @"the text of the secure text field was sent");
}

// A value of the wrong type changes nothing, and the client is told.
static void checkTypes(void) {
    id elements, string = @"new text", number = [NSNumber numberWithInt: 5];
    expectError(get(app, @"TestTyped", &elements), kAXErrorSuccess, @"elements with a value");
    id others[] = {[[[NSAttributedString alloc] initWithString: @"attributed"] autorelease], [NSArray arrayWithObject: string],
                   [NSURL URLWithString: @"http://localhost/"]};
    for (int i = 0; i < 3; i++) {
        AXUIElementRef element = (AXUIElementRef) [elements objectAtIndex: i];
        BOOL isSlider = i == 2;
        id value;
        expectError(get(element, @"AXValue", &value), kAXErrorSuccess, @"value");
        for (int j = 0; j < 4; j++) {
            id wrong = j < 3 ? others[j] : isSlider ? string : number;
            expectError(AXUIElementSetAttributeValue(element, CFSTR("AXValue"), (CFTypeRef) wrong), kAXErrorIllegalArgument,
                        [NSString stringWithFormat: @"element %d, value %@", i, wrong]);
            expectValue(element, @"AXValue", value);
        }
        expectError(AXUIElementSetAttributeValue(element, CFSTR("AXValue"), (CFTypeRef) (isSlider ? number : string)),
                    kAXErrorSuccess, @"value of the right type");
        expectValue(element, @"AXValue", isSlider ? number : string);
    }
}

static void checkGone(AXUIElementRef element) {
    id value;

    expectError(get(element, @"AXRole", &value), kAXErrorSuccess, @"element that will go away");
    AXUIElementSetAttributeValue(app, CFSTR("TestRemove"), kCFBooleanTrue);
    expectError(get(element, @"AXRole", &value), kAXErrorInvalidUIElement, @"element that went away");
}

// Values that a hostile client can send: they do not reach the element, alone or in an array, set or as a parameter.
static void checkHostileValues(AXUIElementRef old) {
    CFRange ranges[] = {{-1, 5}, {5, -1}, {LONG_MAX, 1}, {LONG_MAX, 0}};
    CGPoint points[] = {{NAN, 1}, {1, INFINITY}};
    CGSize sizes[] = {{NAN, 1}, {1, -INFINITY}};
    CGRect rects[] = {{{NAN, 0}, {1, 1}}, {{0, INFINITY}, {1, 1}}, {{0, 0}, {INFINITY, 1}}, {{0, 0}, {1, NAN}}};
    struct { NSString *name; id value; } values[] = {
        {@"a range before the start", structure(kAXValueCFRangeType, &ranges[0])},
        {@"a range of negative length", structure(kAXValueCFRangeType, &ranges[1])},
        {@"a range after the largest integer", structure(kAXValueCFRangeType, &ranges[2])},
        {@"a point with NaN", structure(kAXValueCGPointType, &points[0])},
        {@"a point with infinity", structure(kAXValueCGPointType, &points[1])},
        {@"a size with NaN", structure(kAXValueCGSizeType, &sizes[0])},
        {@"a size with infinity", structure(kAXValueCGSizeType, &sizes[1])},
        {@"a rectangle with x NaN", structure(kAXValueCGRectType, &rects[0])},
        {@"a rectangle with y infinity", structure(kAXValueCGRectType, &rects[1])},
        {@"a rectangle with infinite width", structure(kAXValueCGRectType, &rects[2])},
        {@"a rectangle with height NaN", structure(kAXValueCGRectType, &rects[3])},
        {@"the number NaN", [NSNumber numberWithDouble: NAN]},
        {@"the number infinity", [NSNumber numberWithDouble: INFINITY]},
        {@"the date NaN", [NSDate dateWithTimeIntervalSinceReferenceDate: NAN]},
    };
    CFTypeRef result = NULL;

    AXUIElementSetAttributeValue(old, CFSTR("settable"), CFSTR("nothing arrived"));
    for (int i = 0; i < sizeof(values) / sizeof(*values); i++) {
        CFTypeRef value = (CFTypeRef) values[i].value;
        expectError(AXUIElementSetAttributeValue(old, CFSTR("settable"), value), kAXErrorIllegalArgument,
                    values[i].name);
        CFTypeRef array = (CFTypeRef) [NSArray arrayWithObject: (id) value];
        expectError(AXUIElementSetAttributeValue(old, CFSTR("settable"), array), kAXErrorIllegalArgument,
                    [values[i].name stringByAppendingString: @" in an array"]);
        expectError(AXUIElementCopyParameterizedAttributeValue(old, CFSTR("double"), value, &result),
                    kAXErrorIllegalArgument, [values[i].name stringByAppendingString: @" as a parameter"]);
    }
    expectLast(@"nothing arrived");
    // NSNotFound without a length is a usual range
    expectError(AXUIElementCopyParameterizedAttributeValue(old, CFSTR("location"),
                    (CFTypeRef) structure(kAXValueCFRangeType, &ranges[3]), &result), kAXErrorSuccess, @"NSNotFound");
    expect([(id) result isEqual: [NSNumber numberWithBool: YES]], @"NSNotFound");
    expectError(AXUIElementSetAttributeValue(old, CFSTR("settable"), (CFTypeRef) [NSNumber numberWithDouble: 1.5]),
                kAXErrorSuccess, @"a number");
    expectLast(@"1.5");
}

static void checkActing(AXUIElementRef old, AXUIElementRef new, AXUIElementRef pressed) {
    CGFloat height = CGDisplayBounds(CGMainDisplayID()).size.height;
    CGPoint point = {5, 100};
    CFRange range = {5, 6}, twice = {10, 12};
    Boolean settable = 9;
    NSArray *names = nil;
    NSString *description = nil;
    CFTypeRef value = NULL;
    AXUIElementRef hit = NULL;

    // Unknown to AppKit
    expectError(AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue), kAXErrorSuccess,
                @"attribute the application handles");
    expectLast(@"AXManualAccessibility=1");
    expectError(AXUIElementSetAttributeValue(app, CFSTR("TestUnknown"), CFSTR("x")), kAXErrorAttributeUnsupported,
                @"attribute the application passes on to AppKit");
    expectLast(@"TestUnknown=x");
    expectError(AXUIElementSetAttributeValue(new, CFSTR("TestUnknown"), CFSTR("x")), kAXErrorAttributeUnsupported,
                @"unknown attribute of a view");

    // Known, but not to be set
    expectError(AXUIElementSetAttributeValue(new, CFSTR("AXRole"), CFSTR("x")), kAXErrorIllegalArgument,
                @"read-only attribute of a view");
    expectError(AXUIElementSetAttributeValue(app, CFSTR("AXRole"), CFSTR("x")), kAXErrorIllegalArgument,
                @"read-only attribute the application passes on to AppKit");
    expectValue(new, @"AXRole", @"AXButton");

    expectError(AXUIElementIsAttributeSettable(old, CFSTR("settable"), &settable), kAXErrorSuccess, @"settable");
    expect(settable == 1, @"settable");
    expectError(AXUIElementIsAttributeSettable(old, CFSTR("AXRole"), &settable), kAXErrorSuccess, @"not settable");
    expect(settable == 0, @"not settable");
    expectError(AXUIElementIsAttributeSettable(old, CFSTR("TestUnknown"), &settable), kAXErrorAttributeUnsupported,
                @"settable, unknown attribute");
    CFTypeRef place = (CFTypeRef) structure(kAXValueCGPointType, &point);
    expectError(AXUIElementSetAttributeValue(old, CFSTR("settable"), place), kAXErrorSuccess, @"setting a point");
    expectLast(NSStringFromPoint(NSMakePoint(5, height - 100)));
    expectError(AXUIElementSetAttributeValue(old, CFSTR("settable"), old), kAXErrorSuccess, @"setting an element");
    expectLast(@"self");
    expectError(AXUIElementSetAttributeValue(old, CFSTR("raise"), CFSTR("x")), kAXErrorFailure, @"setter that raises");
    expectError(AXUIElementIsAttributeSettable(new, CFSTR("AXValue"), &settable), kAXErrorSuccess,
                @"overridden setter");
    expect(settable == 1, @"overridden setter");
    expectError(AXUIElementSetAttributeValue(new, CFSTR("AXValue"), CFSTR("new value")), kAXErrorSuccess,
                @"overridden setter");
    expectLast(@"new value");
    expectError(AXUIElementSetAttributeValue(new, CFSTR("AXSelected"), kCFBooleanTrue), kAXErrorAttributeUnsupported,
                @"setter that is not overridden");

    expectError(AXUIElementCopyParameterizedAttributeNames(old, (CFArrayRef *) &names), kAXErrorSuccess,
                @"parameterized names");
    expect([names containsObject: @"double"], @"parameterized names");
    CFTypeRef parameter = (CFTypeRef) structure(kAXValueCFRangeType, &range);
    expectError(AXUIElementCopyParameterizedAttributeValue(old, CFSTR("double"), parameter, &value), kAXErrorSuccess,
                @"parameterized attribute");
    expect([(id) value isEqual: structure(kAXValueCFRangeType, &twice)], @"parameterized attribute");
    expectError(AXUIElementCopyParameterizedAttributeValue(old, CFSTR("TestUnknown"), parameter, &value),
                kAXErrorParameterizedAttributeUnsupported, @"unknown parameterized attribute");

    expectError(AXUIElementCopyActionNames(old, (CFArrayRef *) &names), kAXErrorSuccess, @"action names");
    expect([names containsObject: @"AXPress"] && [names containsObject: @"modal"], @"action names");
    expectError(AXUIElementCopyActionDescription(old, CFSTR("AXPress"), (CFStringRef *) &description), kAXErrorSuccess,
                @"action description");
    expect([description isEqual: @"does AXPress"], @"action description");
    expectError(AXUIElementPerformAction(old, CFSTR("AXPress")), kAXErrorSuccess, @"action");
    expectLast(@"AXPress");
    expectError(AXUIElementPerformAction(new, CFSTR("AXPress")), kAXErrorSuccess, @"action of the protocol");
    expectLast(@"modern press");
    expectError(AXUIElementPerformAction(pressed, CFSTR("AXPress")), kAXErrorSuccess, @"overridden action");
    expectLast(@"overridden action");
    expectError(AXUIElementPerformAction(new, CFSTR("AXCancel")), kAXErrorFailure, @"action that answers NO");
    expectError(AXUIElementPerformAction(new, CFSTR("TestUnknown")), kAXErrorActionUnsupported, @"unknown action");
    expectError(AXUIElementPerformAction(old, CFSTR("raise")), kAXErrorFailure, @"action that raises");

    expectError(AXUIElementCopyElementAtPosition(old, 7, 100, &hit), kAXErrorSuccess, @"hit test");
    expect(hit != NULL && CFEqual(hit, old), @"hit test");
    expectLast(NSStringFromPoint(NSMakePoint(7, height - 100)));

    // An action that runs a loop, as an alert or a menu does: the client gives up, and the loop answers requests.
    for (NSString *action in [NSArray arrayWithObjects: @"modal", @"track", nil]) {
        AXUIElementSetMessagingTimeout(old, 0.5);
        expectError(AXUIElementPerformAction(old, (CFStringRef) action), kAXErrorCannotComplete, action);
        AXUIElementSetMessagingTimeout(old, 0);
        expectLast(action);
        expectError(AXUIElementSetAttributeValue(app, CFSTR("TestStop"), kCFBooleanTrue), kAXErrorSuccess, action);
    }
    expectValue(app, @"AXRole", @"AXApplication");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1)
            return serve();

        char path[PATH_MAX];
        uint32_t size = sizeof(path);
        char *arguments[] = {path, "server", NULL};
        pid_t pid;
        id value;

        setvbuf(stdout, NULL, _IONBF, 0);
        _NSGetExecutablePath(path, &size);
        if (posix_spawn(&pid, path, NULL, NULL, arguments, environ) != 0)
            return 1;
        app = AXUIElementCreateApplication(pid);

        AXError error = kAXErrorCannotComplete;
        for (int i = 0; i < 300 && error == kAXErrorCannotComplete; i++) {
            error = get(app, @"TestElements", &value);
            usleep(100000);
        }
        if (error == kAXErrorAPIDisabled) {
            printf("SKIP: this system needs the user's permission for requests to other processes\n");
        } else if (error != kAXErrorSuccess) {
            expectError(error, kAXErrorSuccess, @"the application does not answer");
        } else {
            NSArray *elements = [[value retain] autorelease];
            AXUIElementRef old = (AXUIElementRef) [elements objectAtIndex: 0];
            AXUIElementRef new = (AXUIElementRef) [elements objectAtIndex: 1];
            checkReading(old, new);
            checkSecure();
            checkTypes();
            checkGone((AXUIElementRef) [elements lastObject]);
            checkActing(old, new, (AXUIElementRef) [elements objectAtIndex: 2]);
            checkHostileValues(old);
            // On another thread, and on the main thread
            NSArray *answers = [NSArray arrayWithObjects: [NSNumber numberWithInt: kAXErrorCannotComplete],
                                                          [NSNumber numberWithInt: kAXErrorSuccess], nil];
            expectValue(app, @"TestAskSelf", answers);
            expectValue(app, @"TestOffMainThread", [NSNumber numberWithBool: NO]);
        }
        kill(pid, SIGKILL);
        if (failures == 0 && error == kAXErrorSuccess)
            printf("OK\n");
    }
    return failures != 0;
}
