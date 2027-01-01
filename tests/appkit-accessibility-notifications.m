// Copyright (C) 2026 Darling contributors
// appkit-accessibility-notifications: an application tells another process what happens to its elements (AXObserver).
// This program is both: it starts itself with the argument "server" as an application with a window, and observes it.
// - Showing, naming, moving, resizing and hiding a window, new values of controls, text and the first responder are
//   posted by AppKit itself, for the elements that a client finds in the application, and not if nothing changed.
// - NSAccessibilityPostNotification and NSAccessibilityPostNotificationWithUserInfo reach the observers of the element
//   and of the application, and those of no other element.
// Run with no arguments. Prints OK, or "FAIL: ..." for each check that does not hold and exits 1. Link with -framework
// AppKit -framework ApplicationServices. macOS refuses this without the user's permission; the test says so there and
// ends. What it expects was observed on macOS 26.7.3 with a program that observes itself. There, the text of the title
// has a new value too, and a view is destroyed when it leaves its window; Darling does not post these.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>

extern char **environ;

static int failures;

static void expect(BOOL ok, NSString *what) {
    if (!ok) {
        printf("FAIL: %s\n", [what UTF8String]);
        failures++;
    }
}

// --- The application that is observed ---

@interface Thing : NSAccessibilityElement
@end

@implementation Thing
@end

static NSWindow *window;
static NSTextField *field;
static NSSecureTextField *secure;
static NSButton *check;
static NSSlider *slider;
static NSPopUpButton *popUp;
static NSTextView *text;
static Thing *thing, *other;

static void act(NSString *what) {
    if ([what isEqualToString: @"title"])
        [window setTitle: @"Other"];
    else if ([what isEqualToString: @"move"])
        [window setFrameOrigin: NSMakePoint(150, 160)];
    else if ([what isEqualToString: @"resize"])
        [window setContentSize: NSMakeSize(420, 310)];
    else if ([what isEqualToString: @"out"])
        [window orderOut: nil];
    else if ([what isEqualToString: @"in"])
        [window orderFront: nil];
    else if ([what isEqualToString: @"field"])
        [field setStringValue: @"new"];
    else if ([what isEqualToString: @"check"])
        [check setState: NSControlStateValueOn];
    else if ([what isEqualToString: @"click"])
        [check performClick: nil];
    else if ([what isEqualToString: @"slider"])
        [slider setDoubleValue: 5];
    else if ([what isEqualToString: @"pop-up"])
        [popUp selectItemAtIndex: 1];
    else if ([what isEqualToString: @"focus"])
        [window makeFirstResponder: field];
    else if ([what isEqualToString: @"type"])
        [[field currentEditor] insertText: @"x"];
    else if ([what isEqualToString: @"focus secure"])
        [window makeFirstResponder: secure];
    else if ([what isEqualToString: @"select secure"])
        [[secure currentEditor] setSelectedRange: NSMakeRange(1, 2)];
    else if ([what isEqualToString: @"select"])
        [text setSelectedRange: NSMakeRange(1, 3)];
    else if ([what isEqualToString: @"post"])
        NSAccessibilityPostNotification(thing, @"TestNotification");
    else if ([what isEqualToString: @"post other"])
        NSAccessibilityPostNotification(other, @"TestNotification");
    else if ([what isEqualToString: @"post info"])
        NSAccessibilityPostNotificationWithUserInfo(
                thing, @"TestNotification",
                [NSDictionary dictionaryWithObjectsAndKeys: [NSArray arrayWithObject: other], NSAccessibilityUIElementsKey,
                                                            @"text", NSAccessibilityAnnouncementKey, nil]);
    else if ([what isEqualToString: @"post nothing"]) {
        NSAccessibilityPostNotification(nil, @"TestNotification");
        NSAccessibilityPostNotification(@"no element", @"TestNotification");
    } else if ([what isEqualToString: @"release"]) {
        [thing release];
        thing = nil;
    }
}

@interface TestApplication : NSApplication
@end

@implementation TestApplication
- (void) accessibilitySetValue: (id) value forAttribute: (NSString *) attribute {
    if ([attribute isEqualToString: @"TestAct"]) {
        @autoreleasepool {
            act(value);
        }
    } else
        [super accessibilitySetValue: value forAttribute: attribute];
}

- (id) accessibilityAttributeValue: (NSString *) attribute {
    if ([attribute isEqualToString: @"TestThing"])
        return thing;
    if ([attribute isEqualToString: @"TestOther"])
        return other;
    return [super accessibilityAttributeValue: attribute];
}
@end

static int serve(void) {
    [TestApplication sharedApplication];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                         styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    [window setTitle: @"First"];
    [window setReleasedWhenClosed: NO];
    field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 150, 24)];
    secure = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(170, 10, 150, 24)];
    [secure setStringValue: @"secret"];
    check = [[NSButton alloc] initWithFrame: NSMakeRect(10, 50, 150, 24)];
    [check setButtonType: NSButtonTypeSwitch];
    [check setTitle: @"Check"];
    slider = [[NSSlider alloc] initWithFrame: NSMakeRect(170, 50, 150, 24)];
    [slider setMaxValue: 10];
    popUp = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(10, 90, 150, 24) pullsDown: NO];
    [popUp addItemsWithTitles: [NSArray arrayWithObjects: @"a", @"b", nil]];
    text = [[NSTextView alloc] initWithFrame: NSMakeRect(10, 130, 300, 60)];
    [text setString: @"some text"];
    for (NSView *view in [NSArray arrayWithObjects: field, secure, check, slider, popUp, text, nil])
        [[window contentView] addSubview: view];
    thing = [Thing new];
    other = [Thing new];
    [window orderFront: nil];
    alarm(100);
    [NSApp run];
    return 0;
}

// --- The observer ---

static AXUIElementRef app;
static NSMutableArray *seen; // "name role title"
static NSDictionary *lastInfo;
static id lastElement;

static NSString *string(AXUIElementRef element, NSString *attribute) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(element, (CFStringRef) attribute, &value) != kAXErrorSuccess)
        return @"-";
    return [[(id) value autorelease] description];
}

static void callback(AXObserverRef observer, AXUIElementRef element, CFStringRef name, CFDictionaryRef info, void *refcon) {
    [seen addObject: refcon != NULL ? [NSString stringWithFormat: @"%s: %@", (char *) refcon, name]
                                    : [NSString stringWithFormat: @"%@ %@", name, string(element, @"AXRole")]];
    [lastInfo release];
    lastInfo = [(id) info retain];
    [lastElement release];
    lastElement = [(id) element retain];
}

// Lets the application do something, and compares what it tells. The order, and that something is said twice, do not
// matter: Darling's AppKit announces some changes twice.
static void perform(NSString *what, NSArray *expected) {
    [seen removeAllObjects];
    AXError error = AXUIElementSetAttributeValue(app, CFSTR("TestAct"), (CFStringRef) what);
    expect(error == kAXErrorSuccess, [NSString stringWithFormat: @"%@: error %d", what, (int) error]);
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + (failures == 0 ? 5 : 1);
    while ([[NSSet setWithArray: seen] count] < [expected count] && CFAbsoluteTimeGetCurrent() < end)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
    // Longer than the 0.25 seconds in which Darling's AXObserver asks for new notifications
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.6, false);
    // Darling's NSWindow says that it has moved whenever it is ordered; what matters here is what else is said
    if (![what isEqualToString: @"move"]) {
        [seen removeObject: @"AXMoved AXWindow"];
        [seen removeObject: @"AXWindowMoved AXWindow"];
    }
    // With a window manager, a window that comes back can get the focus again
    if ([what isEqualToString: @"in"])
        [seen removeObject: @"AXFocusedUIElementChanged AXTextField"];
    expect([[NSSet setWithArray: seen] isEqual: [NSSet setWithArray: expected]],
           [NSString stringWithFormat: @"%@: %@", what, [seen componentsJoinedByString: @", "]]);
}
#define CHECK(what, ...) perform(what, [NSArray arrayWithObjects: __VA_ARGS__, nil])

static AXUIElementRef copyElement(NSString *attribute) {
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue(app, (CFStringRef) attribute, &value);
    expect(error == kAXErrorSuccess, [NSString stringWithFormat: @"%@: error %d", attribute, (int) error]);
    return value;
}

static int observe(const char *path) {
    char *arguments[] = {(char *) path, "server", NULL};
    pid_t pid;
    if (posix_spawn(&pid, path, NULL, NULL, arguments, environ) != 0) {
        printf("FAIL: the application does not start\n");
        return 1;
    }
    app = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(app, 10);
    CFTypeRef value = NULL;
    AXError error = kAXErrorCannotComplete;
    for (int i = 0; i < 300 && error == kAXErrorCannotComplete; i++) {
        usleep(100000);
        error = AXUIElementCopyAttributeValue(app, CFSTR("TestThing"), &value);
    }
    if (error == kAXErrorAPIDisabled) {
        printf("SKIP: this system needs the user's permission for requests to other processes\n");
        kill(pid, SIGKILL);
        return 0;
    }
    if (error != kAXErrorSuccess) {
        printf("FAIL: the application does not answer: error %d\n", (int) error);
        kill(pid, SIGKILL);
        return 1;
    }
    seen = [NSMutableArray new];

    AXObserverRef observer = NULL;
    error = AXObserverCreateWithInfoCallback(pid, callback, &observer);
    expect(error == kAXErrorSuccess, [NSString stringWithFormat: @"observer: error %d", (int) error]);
    if (observer != NULL) {
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), kCFRunLoopDefaultMode);
        AXUIElementRef first = copyElement(@"TestThing"), second = copyElement(@"TestOther");
        expect(AXObserverAddNotification(observer, first, CFSTR("TestNotification"), "thing") == kAXErrorSuccess, @"add");
        CHECK(@"post", @"thing: TestNotification");
        expect(lastElement != nil && CFEqual(lastElement, first), @"post: another element");
        expect([lastInfo count] == 0, @"post: user info where there is none");
        CHECK(@"post info", @"thing: TestNotification");
        expect([[lastInfo objectForKey: NSAccessibilityAnnouncementKey] isEqual: @"text"] &&
                       [[lastInfo objectForKey: NSAccessibilityUIElementsKey] isEqual: [NSArray arrayWithObject: (id) second]],
               [NSString stringWithFormat: @"post info: %@", lastInfo]);
        CHECK(@"post other", nil);
        CHECK(@"post nothing", nil);
        expect(AXObserverAddNotification(observer, app, CFSTR("TestNotification"), "app") == kAXErrorSuccess, @"add");
        CHECK(@"post other", @"app: TestNotification");
        expect(lastElement != nil && CFEqual(lastElement, second), @"post other: another element");
        CHECK(@"post nothing", nil);
        AXObserverAddNotification(observer, first, CFSTR("AXUIElementDestroyed"), "thing");
        CHECK(@"release", @"thing: AXUIElementDestroyed");

        for (NSString *name in [NSArray arrayWithObjects:
                NSAccessibilityCreatedNotification, NSAccessibilityWindowCreatedNotification, NSAccessibilityMovedNotification,
                NSAccessibilityWindowMovedNotification, NSAccessibilityResizedNotification,
                NSAccessibilityWindowResizedNotification, NSAccessibilityTitleChangedNotification,
                NSAccessibilityValueChangedNotification, NSAccessibilitySelectedTextChangedNotification,
                NSAccessibilityFocusedUIElementChangedNotification, nil])
            expect(AXObserverAddNotification(observer, app, (CFStringRef) name, NULL) == kAXErrorSuccess, name);
        CHECK(@"title", @"AXTitleChanged AXWindow");
        CHECK(@"title", nil);
        CHECK(@"move", @"AXMoved AXWindow", @"AXWindowMoved AXWindow");
        CHECK(@"resize", @"AXResized AXWindow", @"AXWindowResized AXWindow");
        CHECK(@"field", @"AXValueChanged AXTextField");
        expect(lastElement != nil && [string((AXUIElementRef) lastElement, @"AXValue") isEqual: @"new"], @"field: value");
        CHECK(@"field", nil);
        CHECK(@"check", @"AXValueChanged AXCheckBox");
        CHECK(@"check", nil);
        CHECK(@"click", @"AXValueChanged AXCheckBox");
        CHECK(@"slider", @"AXValueChanged AXSlider");
        CHECK(@"pop-up", @"AXValueChanged AXPopUpButton");
        CHECK(@"focus", @"AXFocusedUIElementChanged AXTextField", @"AXSelectedTextChanged AXTextField");
        CHECK(@"type", @"AXSelectedTextChanged AXTextField", @"AXValueChanged AXTextField");
        CHECK(@"focus secure", @"AXFocusedUIElementChanged AXTextField");
        CHECK(@"select secure", nil);

        AXObserverAddNotification(observer, app, CFSTR("AXUIElementDestroyed"), "app");
        CHECK(@"out", @"app: AXUIElementDestroyed");
        CHECK(@"in", @"AXCreated AXWindow", @"AXWindowCreated AXWindow");
        CFRelease(observer);
    }
    kill(pid, SIGKILL);
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}

int main(int argc, char **argv) {
    char path[4096];
    uint32_t size = sizeof path;
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "server") == 0)
            return serve();
        _NSGetExecutablePath(path, &size);
        return observe(path);
    }
}
