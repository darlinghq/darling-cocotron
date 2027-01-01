// Copyright (C) 2026 Darling contributors
// appkit-accessibility-hit-test: which element is at a point of the screen.
// - -accessibilityHitTest: of windows, views, controls and NSAccessibilityElement, called directly. What it expects was
//   observed on macOS 26.7.3, where this part runs too.
// - AXUIElementCopyElementAtPosition for an application with two windows, one over the other, asked by another process.
//   The program starts itself for this. macOS refuses it without the user's permission; the test says so there.
// Run with no arguments. Prints OK, or "FAIL: ..." for each check that does not hold and exits 1. Link with -framework
// AppKit -framework ApplicationServices.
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

@interface Element : NSAccessibilityElement
@end

@implementation Element
@end

// A view that is an element or not, and can have children that are not views
@interface View : NSView {
  @public
    BOOL isElement;
    NSArray *children;
}
@end

@implementation View
- (BOOL) isAccessibilityElement {
    return isElement;
}
- (NSArray *) accessibilityChildren {
    return children != nil ? children : [super accessibilityChildren];
}
@end

@interface NotHit : NSView
@end

@implementation NotHit
- (NSView *) hitTest: (NSPoint) point {
    return nil;
}
@end

static NSWindow *window;

static View *addView(NSView *parent, CGFloat x, CGFloat y, CGFloat width, CGFloat height, BOOL isElement) {
    View *view = [[View alloc] initWithFrame: NSMakeRect(x, y, width, height)];
    view->isElement = isElement;
    [parent addSubview: view];
    return view;
}

static Element *addChild(id parent, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    Element *element = [Element new];
    [element setAccessibilityParent: parent];
    [element setAccessibilityFrame: [window convertRectToScreen: NSMakeRect(x, y, width, height)]];
    return element;
}

static void checkHit(NSString *what, id asked, CGFloat x, CGFloat y, id expected) {
    NSRect point = [window convertRectToScreen: NSMakeRect(x, y, 0, 0)];
    id hit = [asked accessibilityHitTest: point.origin];
    expect(hit == expected, [NSString stringWithFormat: @"%@: %@", what, hit]);
}

static void checkDirectly(void) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyProhibited];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                         styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered
                                             defer: YES];
    [window setReleasedWhenClosed: NO];
    NSView *content = [window contentView];

    View *view = addView(content, 10, 10, 50, 50, YES), *inner = addView(view, 10, 10, 20, 20, YES);
    View *ignored = addView(content, 70, 10, 50, 50, NO);
    [addView(content, 130, 10, 50, 50, YES) setHidden: YES];
    View *lower = addView(content, 190, 10, 50, 50, YES), *upper = addView(content, 200, 10, 50, 50, YES);
    View *parent = addView(content, 10, 80, 100, 50, YES), *ignoredParent = addView(content, 120, 80, 100, 50, NO);
    Element *child = addChild(parent, 20, 90, 20, 20), *grandchild = addChild(child, 30, 90, 10, 10),
            *childOfIgnored = addChild(ignoredParent, 130, 90, 20, 20);
    parent->children = [[NSArray alloc] initWithObjects: child, nil];
    [child setAccessibilityChildren: [NSArray arrayWithObject: grandchild]];
    ignoredParent->children = [[NSArray alloc] initWithObjects: childOfIgnored, nil];
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 150, 100, 24)];
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(120, 150, 80, 24)];
    NotHit *notHit = [[NotHit alloc] initWithFrame: NSMakeRect(10, 190, 60, 40)];
    addView(notHit, 0, 0, 30, 30, YES);
    [content addSubview: field];
    [content addSubview: button];
    [content addSubview: notHit];

    checkHit(@"a view", window, 55, 15, view);
    checkHit(@"its subview", window, 25, 25, inner);
    checkHit(@"a view that is no element", window, 75, 15, window);
    checkHit(@"a hidden view", window, 135, 15, window);
    checkHit(@"two views", window, 205, 15, upper);
    checkHit(@"beside the upper one", window, 195, 15, lower);
    checkHit(@"a child that is no view", window, 22, 92, child);
    checkHit(@"a child of that", window, 35, 95, child);
    checkHit(@"beside the child", window, 80, 120, parent);
    checkHit(@"a child of a view that is no element", window, 132, 92, childOfIgnored);
    checkHit(@"beside that child", window, 200, 120, window);
    checkHit(@"a text field", window, 20, 160, [field cell]);
    checkHit(@"a button", window, 130, 160, [button cell]);
    checkHit(@"in a view that no click hits", window, 15, 195, window);
    checkHit(@"nothing", window, 390, 290, window);
    checkHit(@"the title bar", window, 200, 310, window);
    checkHit(@"outside of the window", window, 1000, 1000, window);
    checkHit(@"a view that is asked, outside of it", view, 390, 290, view);
    checkHit(@"a view that is asked, in its subview", view, 25, 25, view);
    checkHit(@"a view that is no element and is asked", ignored, 75, 15, window);
    checkHit(@"a button that is asked", button, 130, 160, [button cell]);
    checkHit(@"a cell that is asked", [button cell], 390, 290, [button cell]);
    checkHit(@"a child that is asked", child, 35, 95, child);
    checkHit(@"the application, with no window there", NSApp, 9000, 9000, nil);

    Class edited[] = {[NSTextField class], [NSSecureTextField class], [NSSearchField class], [NSComboBox class]};
    for (int i = 0; i < 4; i++) {
        NSControl *control = [[edited[i] alloc] initWithFrame: NSMakeRect(210, 190, 150, 24)];
        [content addSubview: control];
        [window makeFirstResponder: control];
        NSText *editor = [control currentEditor];
        expect(editor != nil, @"the control is edited");
        NSString *name = NSStringFromClass(edited[i]);
        checkHit([name stringByAppendingString: @", edited"], window, 240, 202, [control cell]);
        checkHit([name stringByAppendingString: @", edited, that is asked"], control, 240, 202, [control cell]);
        checkHit([name stringByAppendingString: @", its editor that is asked"], editor, 240, 202, editor);
        [window makeFirstResponder: nil];
        checkHit([name stringByAppendingString: @", not edited any more"], window, 240, 202, [control cell]);
        [control removeFromSuperview];
    }
    NSTextView *textView = [[NSTextView alloc] initWithFrame: NSMakeRect(210, 190, 150, 24)];
    [content addSubview: textView];
    [window makeFirstResponder: textView];
    checkHit(@"a text view", window, 240, 202, textView);
}

// --- Two processes ---

static NSWindow *showWindow(NSString *title, CGFloat x, NSString *buttonTitle) {
    NSWindow *result = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 200, 200, 100)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(100, 30, 90, 30)];
    [button setTitle: buttonTitle];
    [[result contentView] addSubview: button];
    [result setTitle: title];
    [result orderFront: nil];
    return result;
}

@interface TestApplication : NSApplication {
  @public
    NSWindow *lower, *upper;
}
@end

@implementation TestApplication
// The frames, so that the test does not depend on where a window manager puts the windows
- (id) accessibilityAttributeValue: (NSString *) attribute {
    if ([attribute isEqualToString: @"TestLower"])
        return [NSValue valueWithRect: [lower frame]];
    if ([attribute isEqualToString: @"TestUpper"])
        return [NSValue valueWithRect: [upper frame]];
    return [super accessibilityAttributeValue: attribute];
}
@end

static int serve(void) {
    TestApplication *application = (TestApplication *) [TestApplication sharedApplication];
    application->lower = showWindow(@"Lower", 200, @"Below");
    application->upper = showWindow(@"Upper", 300, @"Above");
    alarm(60);
    [application run];
    return 0;
}

static CGRect frameOf(AXUIElementRef app, NSString *attribute) {
    CFTypeRef value = NULL;
    CGRect frame = CGRectZero;
    if (AXUIElementCopyAttributeValue(app, (CFStringRef) attribute, &value) == kAXErrorSuccess) {
        AXValueGetValue((AXValueRef) value, kAXValueCGRectType, &frame);
        CFRelease(value);
    }
    return frame;
}

// The role and the title at a point relative to the top left corner of a window
static void checkPosition(NSString *what, AXUIElementRef asked, CGRect frame, CGFloat x, CGFloat y, NSString *expected) {
    AXUIElementRef element = NULL;
    CFTypeRef role = NULL, title = NULL;
    AXError error = AXUIElementCopyElementAtPosition(asked, frame.origin.x + x, frame.origin.y + y, &element);
    NSString *found = [NSString stringWithFormat: @"error %d", (int) error];
    if (error == kAXErrorSuccess) {
        AXUIElementCopyAttributeValue(element, CFSTR("AXRole"), &role);
        AXUIElementCopyAttributeValue(element, CFSTR("AXTitle"), &title);
        found = [NSString stringWithFormat: @"%@ %@", role, title];
    }
    expect([found isEqualToString: expected], [NSString stringWithFormat: @"%@: %@", what, found]);
}

static void checkOtherProcess(void) {
    char path[4096];
    uint32_t size = sizeof(path);
    char *arguments[] = {path, "server", NULL};
    pid_t pid;
    CFTypeRef value = NULL;

    _NSGetExecutablePath(path, &size);
    if (posix_spawn(&pid, path, NULL, NULL, arguments, environ) != 0) {
        expect(NO, @"the application does not start");
        return;
    }
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    AXError error = kAXErrorCannotComplete;
    for (int i = 0; i < 300 && error == kAXErrorCannotComplete; i++) {
        usleep(100000);
        error = AXUIElementCopyAttributeValue(app, CFSTR("AXRole"), &value);
    }
    if (error == kAXErrorAPIDisabled) {
        printf("SKIP: this system needs the user's permission for requests to other processes\n");
    } else if (error != kAXErrorSuccess) {
        expect(NO, [NSString stringWithFormat: @"the application does not answer: error %d", (int) error]);
    } else {
        usleep(500000); // for a window manager
        CGRect lower = frameOf(app, @"TestLower"), upper = frameOf(app, @"TestUpper");
        NSString *nothing = [NSString stringWithFormat: @"error %d", kAXErrorNoValue];
        checkPosition(@"the upper button", app, upper, 145, 55, @"AXButton Above");
        checkPosition(@"beside it", app, upper, 190, 5, @"AXWindow Upper");
        checkPosition(@"the lower window", app, lower, 10, 10, @"AXWindow Lower");
        // If a window manager has placed the windows apart, both buttons can be seen
        if (CGRectContainsPoint(upper, CGPointMake(lower.origin.x + 145, lower.origin.y + 55)))
            checkPosition(@"the lower button, covered", app, lower, 145, 55, @"AXWindow Upper");
        else
            checkPosition(@"the lower button", app, lower, 145, 55, @"AXButton Below");
        checkPosition(@"no window", app, CGRectZero, 30000, 30000, nothing);
        checkPosition(@"no window", app, CGRectZero, -30000, -30000, nothing);
    }
    kill(pid, SIGKILL);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        if (argc > 1)
            return serve();
        checkDirectly();
        checkOtherProcess();
        if (failures == 0)
            printf("OK\n");
    }
    return failures != 0;
}
