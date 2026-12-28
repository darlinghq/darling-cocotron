// Copyright (C) 2026 Darling contributors
//
// A panel with NSWindowStyleMaskNonactivatingPanel becomes the key window and gets the keyboard while another application
// stays the active one (NSWindowStyleMaskNonactivatingPanel and -[NSPanel becomesKeyOnlyIfNeeded] in Apple's documentation).
// The test is the application with the panel; it starts itself again as the application in front, which has a text field.
// Keys and clicks are posted with CGEventPost() and go wherever the window system's keyboard focus is.
//
// Needs X11 with XTEST, best a server of its own (Xvfb). With "wm" as the argument it also checks that the keyboard goes
// back when the panel is closed, which takes a window manager.
// Not run on macOS: it takes the focus and posts keys.
//
// Build: clang -arch x86_64 -framework AppKit -o appkit-nonactivating-panel appkit-nonactivating-panel.m
#import <AppKit/AppKit.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>

extern char **environ;
static int failures, fromFront = -1;
static BOOL frontActive;
static NSString *frontText = @"";

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static void spin(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [pool drain];
    }
}

static NSString *textOf(NSTextField *field) {
    return [field currentEditor] != nil ? [[field currentEditor] string] : [field stringValue];
}

static NSTextField *addField(NSWindow *window) {
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 100, 200, 24)];
    [[window contentView] addSubview: field];
    [window setInitialFirstResponder: field];
    return field;
}

// The application in front: tells its state whenever it changes.
static int front(void) {
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 400, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSTextField *field = addField(window);
    [NSApp finishLaunching];
    [window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    NSString *last = @"";
    for (;;) {
        spin(0.05);
        NSString *state = [NSString stringWithFormat: @"%d%@\n", [NSApp isActive], textOf(field)];
        if (![state isEqualToString: last]) {
            [last release];
            last = [state retain];
            write(STDOUT_FILENO, [state UTF8String], strlen([state UTF8String]));
        }
    }
}

static void readFront(void) {
    char buffer[4096];
    ssize_t length = read(fromFront, buffer, sizeof(buffer) - 1);
    if (length <= 0)
        return;
    buffer[length] = 0;
    NSArray *lines = [[NSString stringWithUTF8String: buffer] componentsSeparatedByString: @"\n"];
    NSString *state = [lines count] > 1 ? [lines objectAtIndex: [lines count] - 2] : @"";
    if ([state length] == 0)
        return;
    frontActive = [state characterAtIndex: 0] == '1';
    [frontText release];
    frontText = [[state substringFromIndex: 1] retain];
}

static void type(CGKeyCode key) {
    for (int down = 1; down >= 0; down--) {
        CGEventRef event = CGEventCreateKeyboardEvent(NULL, key, down);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
    }
    spin(0.7);
    readFront();
}

@interface Panel : NSPanel {
@public
    BOOL can;
}
@end
@implementation Panel
// As a panel does that takes the keyboard only when it asks for it.
- (BOOL) canBecomeKeyWindow {
    return can || [super isKeyWindow];
}
@end

// Makes the window of its field larger whenever the text changes.
@interface Grower : NSObject <NSTextFieldDelegate>
@end
@implementation Grower
- (void) controlTextDidChange: (NSNotification *) note {
    NSWindow *window = [(NSTextField *) [note object] window];
    NSRect frame = [window frame];
    frame.size.width += 6;
    frame.size.height += 12;
    frame.origin.y -= 12;
    [window setFrame: frame display: YES];
}
@end

static void clickAt(NSRect rect) {
    CGPoint point = {NSMidX(rect), NSMaxY([[[NSScreen screens] objectAtIndex: 0] frame]) - NSMidY(rect)};
    CGEventType types[] = {kCGEventMouseMoved, kCGEventLeftMouseDown, kCGEventLeftMouseUp};
    for (int i = 0; i < 3; i++) {
        CGEventRef event = CGEventCreateMouseEvent(NULL, types[i], point, kCGMouseButtonLeft);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
        if (i == 0)
            spin(0.3);
    }
    spin(1);
}

static void click(NSView *view) {
    clickAt([[view window] convertRectToScreen: [view convertRect: [view bounds] toView: nil]]);
}

// Types "hgfehgfe" into a panel that grows with the text.
static void typeWhileGrowing(NSPanel *panel, NSTextField *field, const char *what) {
    NSString *before = [[frontText copy] autorelease];
    NSRect frame = [panel frame];
    [field setDelegate: [Grower new]];
    for (int i = 0; i < 8; i++)
        type((CGKeyCode[]) {4, 5, 3, 14}[i % 4]);
    BOOL right = [textOf(field) hasSuffix: @"hgfehgfe"] && [frontText isEqualToString: before] && [panel isKeyWindow];
    expect(right && NSHeight([panel frame]) == NSHeight(frame) + 96 && frontActive && ![NSApp isActive], what);
    if (!right)
        printf("     panel \"%s\", front \"%s\"\n", [textOf(field) UTF8String], [frontText UTF8String]);
}

static Panel *makePanel(NSTextField **field) {
    Panel *panel = [[Panel alloc] initWithContentRect: NSMakeRect(500, 400, 300, 200)
                                            styleMask: NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                              backing: NSBackingStoreBuffered
                                                defer: NO];
    [panel setHidesOnDeactivate: NO];
    *field = addField(panel);
    return panel;
}

int main(int argc, char **argv) {
    [NSAutoreleasePool new];
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(100);
    [NSApplication sharedApplication];
    if (argc > 1 && strcmp(argv[1], "front") == 0)
        return front();
    BOOL managed = argc > 1 && strcmp(argv[1], "wm") == 0;

    // An ordinary window has the focus first, so that losing it to the other application makes this one inactive.
    [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 100, 100)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [NSApp finishLaunching];
    [window makeKeyAndOrderFront: nil];
    spin(1);

    char path[4096];
    uint32_t size = sizeof(path);
    _NSGetExecutablePath(path, &size);
    int ends[2];
    pipe(ends);
    fcntl(ends[0], F_SETFL, O_NONBLOCK);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, ends[1], STDOUT_FILENO);
    char *arguments[] = {path, "front", NULL};
    pid_t child = 0;
    posix_spawn(&child, path, &actions, NULL, arguments, environ);
    fromFront = ends[0];
    for (int i = 0; i < 150 && !frontActive; i++) {
        spin(0.1);
        readFront();
    }
    spin(1);
    type(0);
    expect(frontActive && ![NSApp isActive] && [frontText isEqualToString: @"a"],
          "the application in front is active and has the keyboard");

    NSTextField *field;
    Panel *panel = makePanel(&field);
    [panel makeKeyAndOrderFront: nil];
    expect(![panel isKeyWindow], "a panel that cannot become key does not");
    type(11);
    expect([frontText isEqualToString: @"ab"], "the application in front keeps the keyboard");

    // The panel is on the screen; what -canBecomeKeyWindow answers has changed since it was shown.
    panel->can = YES;
    [panel makeKeyAndOrderFront: nil];
    BOOL key = [panel isKeyWindow];
    panel->can = NO;
    expect(key && [NSApp keyWindow] == panel, "the panel is key when -makeKeyAndOrderFront: returns");
    spin(1);
    type(8);
    expect([textOf(field) isEqualToString: @"c"] && [frontText isEqualToString: @"ab"], "the panel gets the keyboard");
    expect([panel isKeyWindow], "the panel stays key");
    expect(![NSApp isActive], "its application does not become active");
    expect(frontActive, "the application in front stays active");

    typeWhileGrowing(panel, field, "a panel that grows with its text keeps the keyboard");

    [panel orderOut: nil];
    spin(1);
    expect(![panel isKeyWindow] && [NSApp keyWindow] == nil, "no window is key when the panel is closed");
    type(2);
    expect(![NSApp isActive], "its application is not active after that");
    if (managed)
        expect(frontActive && [frontText isEqualToString: @"abd"], "the application in front has the keyboard again");
    else
        printf("SKIP the keyboard goes back (needs a window manager)\n");

    // One with a title bar above the other windows, which gets the keyboard by a click into its text field
    NSUInteger style = NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow | NSWindowStyleMaskNonactivatingPanel;
    NSPanel *utility = [[NSPanel alloc] initWithContentRect: NSMakeRect(500, 400, 300, 200)
                                                  styleMask: style
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
    [utility setHidesOnDeactivate: NO];
    [utility setBecomesKeyOnlyIfNeeded: YES];
    [utility setLevel: NSFloatingWindowLevel];
    field = addField(utility);
    [utility orderFrontRegardless];
    spin(1);
    expect(![utility isKeyWindow] && frontActive, "a panel that is only shown does not get the keyboard");
    click(field);
    expect([utility isKeyWindow] && frontActive && ![NSApp isActive], "a click into its text field makes it key");
    typeWhileGrowing(utility, field, "that panel keeps the keyboard while it grows");

    if (managed) {
        // The panel is key in the active application, and the user clicks the window of the other one (see front()).
        [utility orderOut: nil];
        [NSApp activateIgnoringOtherApps: YES];
        [window makeKeyAndOrderFront: nil];
        spin(1);
        panel->can = YES;
        [panel makeKeyAndOrderFront: nil];
        spin(1);
        expect([NSApp isActive] && [panel isKeyWindow], "a panel is the key window of the active application");
        clickAt(NSMakeRect(120, 500, 200, 24));
        readFront();
        expect(frontActive && ![NSApp isActive], "a click in the other application activates that one");
        expect(![panel isKeyWindow] && [NSApp keyWindow] == nil, "the panel is not key any more");
    } else {
        printf("SKIP a click activates the other application (needs a window manager)\n");
    }

    kill(child, SIGKILL);
    printf("%d failed\n", failures);
    return failures != 0;
}
