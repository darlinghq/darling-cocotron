// CFLAGS: -framework Foundation -framework AppKit -framework ApplicationServices
// Copyright (C) 2026 Darling contributors
//
// CGEventPostToPid (and CGEventPostToPSN) to another process: keys, text (CGEventKeyboardSetUnicodeString), clicks and
// scrolls reach the application with that process ID as events of its own windows, in order, and nobody else. The event
// names the process that posted it, whatever the poster wrote there. A process that takes no events, or does not exist,
// gets none and does not hold up the poster.
// The test starts itself a second time as the application that is posted to, and as a poster, once with open(1).
// It takes half a minute, because an application must also get events when it has been running for longer than launchd's
// idle exit (10 s); a launchd without darling #6076 forgets its port then.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Not run on macOS, because it posts events: the expected values
// follow from the documentation of CGEventPostToPid and of the event fields.
// Needs a window system (DISPLAY, or WAYLAND_DISPLAY with DARLING_APPKIT_BACKEND=wayland).
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#pragma mark The application that is posted to

static NSTextView *text;

@interface Clicks : NSView
@end
@implementation Clicks
- (void) report: (NSEvent *) event as: (const char *) name {
    NSPoint at = [self convertPoint: [event locationInWindow] fromView: nil];
    printf("%s %.0f,%.0f clicks %ld from %d\n", name, at.x, at.y, (long) [event clickCount],
           (int) CGEventGetIntegerValueField([event CGEvent], kCGEventSourceUnixProcessID));
}
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}
- (void) mouseDown: (NSEvent *) event {
    [self report: event as: "down"];
}
- (void) mouseUp: (NSEvent *) event {
    [self report: event as: "up"];
}
- (void) scrollWheel: (NSEvent *) event {
    printf("scroll %.0f\n", [event deltaY]);
}
@end

@interface App : NSApplication
@end
@implementation App
- (void) sendEvent: (NSEvent *) event {
    if ([event type] == NSEventTypeKeyDown) {
        CGEventRef cg = [event CGEvent];
        // The F13 key ends a step: the text so far is reported and cleared
        if ([event keyCode] == 105) {
            printf("text %s\n", [[text string] UTF8String]);
            [text setString: @""];
            return;
        }
        UniCharCount units = 0;
        CGEventKeyboardGetUnicodeString(cg, 0, &units, NULL);
        printf("key %d units %lu from %d to %d data %lld flags %x\n", [event keyCode], (unsigned long) units,
               (int) CGEventGetIntegerValueField(cg, kCGEventSourceUnixProcessID),
               (int) CGEventGetIntegerValueField(cg, kCGEventTargetUnixProcessID),
               (long long) CGEventGetIntegerValueField(cg, kCGEventSourceUserData),
               (unsigned) [event modifierFlags] & 0xffff0000);
    }
    [super sendEvent: event];
}
@end

static int application(void) {
    [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(120);
    [App sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    text = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 100, 300, 100)];
    [[window contentView] addSubview: text];
    [[window contentView] addSubview: [[Clicks alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)]];
    [window makeFirstResponder: text];
    [NSApp finishLaunching];
    [window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NSPoint origin = [window convertRectToScreen: NSZeroRect].origin;
        printf("ready %.0f %.0f key %d\n", origin.x, CGDisplayBounds(CGMainDisplayID()).size.height - origin.y,
               [window isKeyWindow]);
    });
    [NSApp run];
    return 0;
}

#pragma mark The poster

static int failures;
static FILE *output;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static double now(void) {
    struct timeval t;
    gettimeofday(&t, NULL);
    return t.tv_sec + t.tv_usec / 1e6;
}

// The next line of the application, or an empty string after some seconds without one
static const char *line(double seconds) {
    static char buffer[65536];
    static size_t length, used;
    memmove(buffer, buffer + used, length - used);
    length -= used;
    used = 0;
    for (double end = now() + seconds;;) {
        char *newline = memchr(buffer, '\n', length);
        if (newline != NULL) {
            *newline = 0;
            used = newline + 1 - buffer;
            return buffer;
        }
        struct pollfd p = {fileno(output), POLLIN, 0};
        double left = end - now();
        if (left <= 0 || poll(&p, 1, (int) (left * 1000) + 1) <= 0)
            return "";
        ssize_t n = read(fileno(output), buffer + length, sizeof(buffer) - length);
        if (n <= 0)
            return "";
        length += n;
    }
}

static void expectLine(const char *wanted, const char *what) {
    const char *got = line(5);
    BOOL ok = strcmp(got, wanted) == 0;
    expect(ok, what);
    if (!ok)
        printf("     got '%.200s', expected '%.200s'\n", got, wanted);
}

static void post(pid_t pid, CGEventRef event) {
    CGEventPostToPid(pid, event);
    CFRelease(event);
}

static void key(pid_t pid, CGKeyCode code) {
    post(pid, CGEventCreateKeyboardEvent(NULL, code, true));
    post(pid, CGEventCreateKeyboardEvent(NULL, code, false));
}

static void type(pid_t pid, NSString *string) {
    UniChar *units = malloc([string length] * sizeof(UniChar));
    [string getCharacters: units range: NSMakeRange(0, [string length])];
    for (int down = 1; down >= 0; down--) {
        CGEventRef event = CGEventCreateKeyboardEvent(NULL, 0, down);
        CGEventKeyboardSetUnicodeString(event, [string length], units);
        post(pid, event);
    }
    free(units);
}

static pid_t start(const char *path, const char *argument, int *out) {
    int fds[2];
    pid_t pid = 0;
    posix_spawn_file_actions_t actions;
    pipe(fds);
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, fds[1], 1);
    posix_spawn_file_actions_addclose(&actions, fds[0]);
    posix_spawn_file_actions_addclose(&actions, fds[1]);
    char *arguments[] = {(char *) path, (char *) argument, NULL};
    if (posix_spawn(&pid, path, &actions, NULL, arguments, environ) != 0)
        exit(2);
    close(fds[1]);
    *out = fds[0];
    return pid;
}

// Posts a key from a program that LaunchServices starts, which is in another context of launchd than this one
static void postFromBundle(const char *path, pid_t pid) {
    NSString *bundle = [NSTemporaryDirectory() stringByAppendingPathComponent: [NSString stringWithFormat: @"poster-%d.app", getpid()]];
    NSString *folder = [bundle stringByAppendingPathComponent: @"Contents/MacOS"];
    NSFileManager *files = [NSFileManager defaultManager];
    [files createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    [files copyItemAtPath: [NSString stringWithUTF8String: path] toPath: [folder stringByAppendingPathComponent: @"poster"] error: NULL];
    [@{@"CFBundleExecutable": @"poster", @"CFBundleIdentifier": @"org.darlinghq.test.poster", @"CFBundlePackageType": @"APPL"}
        writeToFile: [bundle stringByAppendingPathComponent: @"Contents/Info.plist"]
         atomically: YES];
    char number[16];
    snprintf(number, sizeof(number), "%d", pid);
    char *arguments[] = {"/usr/bin/open", "-n", (char *) [bundle fileSystemRepresentation], "--args", "post", number, NULL};
    pid_t open = 0;
    if (posix_spawn(&open, arguments[0], NULL, NULL, arguments, environ) == 0)
        waitpid(open, NULL, 0);
    int from = 0;
    expect(sscanf(line(15), "key 11 units 1 from %d", &from) == 1 && from != getpid(),
           "a key arrives from a program that was started with open");
    [files removeItemAtPath: bundle error: NULL];
}

static void stop(pid_t pid) {
    kill(pid, SIGKILL);
    waitpid(pid, NULL, 0);
}

int main(int argc, const char *argv[]) {
    if (argc > 2 && strcmp(argv[1], "post") == 0) {
        CGEventPostToPid(atoi(argv[2]), CGEventCreateKeyboardEvent(NULL, 11, true));
        return 0;
    }
    if (argc > 1)
        return application();

    [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(180);
    signal(SIGPIPE, SIG_IGN);

    int fd, other;
    float x = 0, y = 0;
    char wanted[256];
    pid_t me = getpid();
    pid_t app = start(argv[0], "application", &fd);
    output = fdopen(fd, "r");
    int isKey = 0;
    if (sscanf(line(30), "ready %f %f key %d", &x, &y, &isKey) != 3) {
        printf("FAIL the application did not start\nFAILED 1\n");
        stop(app);
        return 1;
    }
    printf("application %d, window at %.0f,%.0f, key %d\n", app, x, y, isKey);

    // A key with everything the poster can say about it
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, 11, true);
    CGEventSetFlags(event, kCGEventFlagMaskShift);
    CGEventSetIntegerValueField(event, kCGEventSourceUserData, 0x123456789aLL);
    CGEventSetIntegerValueField(event, kCGEventSourceUnixProcessID, 1);
    post(app, event);
    snprintf(wanted, sizeof(wanted), "key 11 units 1 from %d to %d data %lld flags %x", me, app, 0x123456789aLL,
             (unsigned) NSEventModifierFlagShift);
    expectLine(wanted, "a key arrives with its flags and user data, and names the process that posted it");
    key(app, 105);
    expectLine("text B", "the key types its character");

    NSString *string = @"Gr\u00fc\u00dfe \u6f22\u5b57 \U0001F600";
    type(app, string);
    line(5);
    key(app, 105);
    snprintf(wanted, sizeof(wanted), "text %s", [string UTF8String]);
    expectLine(wanted, "a Unicode string is typed");

    NSString *longString = [@"" stringByPaddingToLength: 20000 withString: @"0123456789" startingAtIndex: 0];
    type(app, longString);
    expect(strncmp(line(5), "key 0 units 20000 ", 18) == 0, "an event with 20000 characters arrives");
    key(app, 105);
    line(5);

    // Clicks in the lower view: 50,40 from its lower left corner
    CGPoint at = CGPointMake(x + 50, y - 40);
    for (int click = 1; click <= 2; click++) {
        for (int up = 0; up < 2; up++) {
            event = CGEventCreateMouseEvent(NULL, up ? kCGEventLeftMouseUp : kCGEventLeftMouseDown, at, kCGMouseButtonLeft);
            CGEventSetIntegerValueField(event, kCGMouseEventClickState, click);
            post(app, event);
            snprintf(wanted, sizeof(wanted), "%s 50,40 clicks %d from %d", up ? "up" : "down", click, me);
            expectLine(wanted, up ? "the release arrives in the same view" : "a press arrives in the view at its location");
        }
    }
    event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 3);
    CGEventSetLocation(event, at);
    post(app, event);
    expectLine("scroll 3", "a scroll arrives in the view at its location");

    ProcessSerialNumber psn = {0, app};
    event = CGEventCreateKeyboardEvent(NULL, 11, true);
    CGEventSetFlags(event, kCGEventFlagMaskShift);
    CGEventPostToPSN(&psn, event);
    CFRelease(event);
    snprintf(wanted, sizeof(wanted), "key 11 units 1 from %d to %d data 0 flags %x", me, app,
             (unsigned) NSEventModifierFlagShift);
    expectLine(wanted, "a key posted to the process serial number arrives");
    key(app, 105);
    line(5);

    postFromBundle(argv[0], app);
    key(app, 105);
    line(5);

    // Order: 300 characters typed one by one
    char all[301] = "";
    for (int i = 0; i < 300; i++) {
        all[i] = 'a' + i % 26;
        type(app, [NSString stringWithFormat: @"%c", all[i]]);
    }
    key(app, 105);
    const char *got;
    for (got = line(5); strncmp(got, "key ", 4) == 0;)
        got = line(5);
    expect(strncmp(got, "text ", 5) == 0 && strcmp(got + 5, all) == 0, "300 characters arrive in order");

    // The poster itself gets none of them
    expect(CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, 11) == false,
           "the key is not down in the process that posted it");

    // Nobody takes these events. They are made only once, because that can take milliseconds.
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, 0, true), release = CGEventCreateKeyboardEvent(NULL, 0, false);
    char *sleeper[] = {"/bin/sleep", "100", NULL};
    pid_t sleeping = 0;
    posix_spawn(&sleeping, sleeper[0], NULL, NULL, sleeper, environ);
    double started = now();
    for (int i = 0; i < 100; i++) {
        CGEventPostToPid(sleeping, down);
        CGEventPostToPid(sleeping, release);
    }
    stop(sleeping);
    CGEventPostToPid(sleeping, down);
    expect(now() - started < 2, "a process that takes no events does not hold up the poster");

    kill(app, SIGSTOP);
    started = now();
    for (int i = 0; i < 3000; i++) {
        CGEventPostToPid(app, down);
        CGEventPostToPid(app, release);
    }
    double took = now() - started;
    expect(took < 5, "a stopped process does not hold up the poster");
    printf("     6000 events in %.2f s\n", took);
    kill(app, SIGCONT);

    // Another process while the first one still runs, and after it has ended
    pid_t second = start(argv[0], "application", &other);
    close(fd);
    stop(app);
    key(app, 0);
    output = fdopen(other, "r");
    while (*(got = line(30)) != 0 && sscanf(got, "ready %f %f key %d", &x, &y, &isKey) != 3)
        ;
    type(second, @"second");
    line(5);
    key(second, 105);
    expectLine("text second", "a second process gets its own events");
    sleep(26);
    pid_t poster = 0;
    char number[16];
    snprintf(number, sizeof(number), "%d", second);
    char *arguments[] = {(char *) argv[0], "post", number, NULL};
    posix_spawn(&poster, argv[0], NULL, NULL, arguments, environ);
    waitpid(poster, NULL, 0);
    int from = 0;
    expect(sscanf(line(5), "key 11 units 1 from %d", &from) == 1 && from == poster,
           "a key arrives from a new process after 26 seconds");
    stop(second);

    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
