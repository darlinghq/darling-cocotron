// Copyright (C) 2026 Darling contributors
//
// Keys that a program posts pass each of its event taps once, also when the window of another process gets them: that
// process asks each tap about the keys that arrive, and those of the poster have seen them already. The same goes for the
// taps of a third process. What the user types in between reaches the taps as input of the user. A posted scroll of several
// steps, which the window system sends as one event for each step, passes each tap once as well.
//
// The test starts itself again for each process. The keys of the user have to come from the window system:
// appkit-event-tap-other-process.sh runs the test and types what it asks for. On Wayland the desktop has to let the test
// post keys and use the pointer, before the first one.
//
// Build: clang -arch x86_64 -framework AppKit -framework Carbon -o appkit-event-tap-posted-keys appkit-event-tap-posted-keys.m
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>

extern char **environ;

// MARK: a process with a window, taps or keys to post, which does what it reads on its standard input

static NSMutableString *received, *tapped[2];
static int tapCount;
static NSWindow *window;

// The letter and + or -, S for the shift key, or scroll, with ! when the event is not a posted one.
static void append(NSMutableString *log, CGEventRef event) {
    CGEventType type = CGEventGetType(event);
    if (type == kCGEventScrollWheel) {
        [log appendString: CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID) == 0 ? @"scroll! " : @"scroll "];
        return;
    }
    UniChar character = 'S';
    UniCharCount length = 0;
    BOOL down = type == kCGEventKeyDown;
    if (type == kCGEventFlagsChanged)
        down = (CGEventGetFlags(event) & kCGEventFlagMaskShift) != 0;
    else
        CGEventKeyboardGetUnicodeString(event, 1, &length, &character);
    BOOL user = CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID) == 0;
    [log appendFormat: @"%c%s%c ", tolower(character) == 's' ? 'S' : tolower(character), user ? "!" : "", down ? '+' : '-'];
}

static CGEventRef tapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventTapDisabledByTimeout)
        [(id) info appendString: @"timeout "];
    else if (type == kCGEventKeyDown || type == kCGEventKeyUp || type == kCGEventFlagsChanged || type == kCGEventScrollWheel)
        append(info, event);
    return event;
}

static void postKey(CGKeyCode code, CGEventType type, CGEventFlags flags) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, type == kCGEventKeyDown || flags != 0);
    CGEventSetType(event, type);
    CGEventSetFlags(event, flags);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

// <pause in microseconds> <letters, or . for a pause of its own>; a capital letter with the shift key around it
static void *postKeys(void *info) {
    static const struct { char letter; CGKeyCode code; } keys[] = {
        {'a', kVK_ANSI_A}, {'b', kVK_ANSI_B}, {'c', kVK_ANSI_C}, {'d', kVK_ANSI_D}, {'e', kVK_ANSI_E}, {'f', kVK_ANSI_F}};
    NSArray *words = info;
    useconds_t pause = [[words objectAtIndex: 1] intValue];
    for (const char *c = [[words objectAtIndex: 2] UTF8String]; *c != 0; c++) {
        CGEventFlags flags = isupper(*c) ? kCGEventFlagMaskShift : 0;
        for (int i = 0; i < 6; i++) {
            if (keys[i].letter != tolower(*c))
                continue;
            if (flags != 0)
                postKey(kVK_Shift, kCGEventFlagsChanged, flags);
            postKey(keys[i].code, kCGEventKeyDown, flags);
            usleep(pause);
            postKey(keys[i].code, kCGEventKeyUp, flags);
            if (flags != 0)
                postKey(kVK_Shift, kCGEventFlagsChanged, 0);
        }
        usleep(pause);
    }
    [words release];
    return NULL;
}

@interface Helper : NSApplication
@end

@implementation Helper
- (void) sendEvent: (NSEvent *) event {
    if ([event type] == NSEventTypeKeyDown || [event type] == NSEventTypeKeyUp)
        [received appendFormat: @"%@%c ", [event characters], [event type] == NSEventTypeKeyDown ? '+' : '-'];
    if ([event type] == NSEventTypeScrollWheel)
        [received appendString: @"scroll "];
    [super sendEvent: event];
}

- (NSString *) perform: (NSArray *) words {
    NSString *command = [words objectAtIndex: 0];
    if ([command isEqual: @"window"]) {
        [self setActivationPolicy: NSApplicationActivationPolicyRegular];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        [window makeKeyAndOrderFront: nil];
        [self activateIgnoringOtherApps: YES];
    }
    if ([command isEqual: @"tap"]) { // <listen or active> <types besides those of the keyboard and the wheel>
        CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) | CGEventMaskBit(kCGEventFlagsChanged)
            | CGEventMaskBit(kCGEventScrollWheel);
        tapped[tapCount] = [NSMutableString new];
        CFMachPortRef tap = CGEventTapCreate(kCGAnnotatedSessionEventTap, kCGHeadInsertEventTap,
            [[words objectAtIndex: 1] isEqual: @"listen"] ? kCGEventTapOptionListenOnly : kCGEventTapOptionDefault,
            mask | [[words objectAtIndex: 2] intValue], tapCallback, tapped[tapCount]);
        if (tap == NULL)
            return @"none";
        tapCount++;
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopCommonModes);
    }
    if ([command isEqual: @"post"]) {
        pthread_t thread;
        pthread_create(&thread, NULL, postKeys, [words retain]);
    }
    if ([command isEqual: @"scroll"]) { // <steps>, in the middle of the windows
        CGPoint middle = CGPointMake(250, NSMaxY([[NSScreen mainScreen] frame]) - 200);
        CGEventRef move = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, middle, 0);
        CGEventRef scroll = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, [[words objectAtIndex: 1] intValue]);
        CGEventPost(kCGHIDEventTap, move);
        CGEventPost(kCGHIDEventTap, scroll);
        CFRelease(move);
        CFRelease(scroll);
    }
    if ([command isEqual: @"received"] || [command isEqual: @"tapped"]) {
        NSMutableString *log = [command isEqual: @"received"] ? received : tapped[[[words objectAtIndex: 1] intValue]];
        NSString *result = [[log copy] autorelease];
        [log setString: @""];
        return result;
    }
    if ([command isEqual: @"active"])
        return [self isActive] && [window isKeyWindow] ? @"yes" : @"no";
    return @"ok";
}

- (void) commandsArrived: (NSNotification *) notification {
    NSData *data = [[notification userInfo] objectForKey: NSFileHandleNotificationDataItem];
    if ([data length] == 0)
        exit(0);
    NSString *text = [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
    for (NSString *line in [text componentsSeparatedByString: @"\n"]) {
        if ([line length] > 0) {
            printf("%s\n", [[self perform: [line componentsSeparatedByString: @" "]] UTF8String]);
            fflush(stdout);
        }
    }
    [[NSFileHandle fileHandleWithStandardInput] readInBackgroundAndNotify];
}
@end

static int helper(void) {
    received = [NSMutableString new];
    [Helper sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
    [[NSNotificationCenter defaultCenter] addObserver: NSApp
                                             selector: @selector(commandsArrived:)
                                                 name: NSFileHandleReadCompletionNotification
                                               object: nil];
    [[NSFileHandle fileHandleWithStandardInput] readInBackgroundAndNotify];
    [NSApp run];
    return 0;
}

// MARK: the test

typedef struct {
    pid_t pid;
    int commands;
    FILE *answers;
} Process;

static int failures;

static Process start(void) {
    char path[4096];
    uint32_t size = sizeof(path);
    int in[2], out[2];
    Process process;
    _NSGetExecutablePath(path, &size);
    pipe(in);
    pipe(out);
    fcntl(in[1], F_SETFD, FD_CLOEXEC);
    fcntl(out[0], F_SETFD, FD_CLOEXEC);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, in[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&actions, out[1], STDOUT_FILENO);
    char *arguments[] = {path, "helper", NULL};
    posix_spawn(&process.pid, path, &actions, NULL, arguments, environ);
    close(in[0]);
    close(out[1]);
    process.commands = in[1];
    process.answers = fdopen(out[0], "r");
    return process;
}

static NSString *tell(Process process, NSString *command) {
    static char line[65536];
    NSString *text = [command stringByAppendingString: @"\n"];
    write(process.commands, [text UTF8String], strlen([text UTF8String]));
    if (fgets(line, sizeof(line), process.answers) == NULL)
        return @"(gone)";
    line[strcspn(line, "\n")] = 0;
    return [NSString stringWithUTF8String: line];
}

static void quit(Process process) {
    kill(process.pid, SIGKILL);
    waitpid(process.pid, NULL, 0);
    close(process.commands);
    fclose(process.answers);
}

static void waitActive(Process process) {
    tell(process, @"window");
    for (int i = 0; i < 50 && ![tell(process, @"active") isEqual: @"yes"]; i++)
        usleep(100000);
    sleep(1);
}

// How often each key is in the log, down and up, without the shift key when `letters`.
static NSString *counted(NSString *log, BOOL letters) {
    NSCountedSet *set = [NSCountedSet set];
    for (NSString *key in [log componentsSeparatedByString: @" "])
        if ([key length] > 0 && !(letters && [key hasPrefix: @"S"]))
            [set addObject: [key lowercaseString]];
    NSMutableArray *all = [NSMutableArray array];
    for (NSString *key in set)
        [all addObject: [NSString stringWithFormat: @"%@%d", key, (int) [set countForObject: key]]];
    return [[all sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @" "];
}

static void expect(NSString *got, NSString *wanted, const char *what) {
    BOOL ok = [got isEqual: wanted];
    printf("%s %s (%s%s%s)\n", ok ? "PASS" : "FAIL", what, [got UTF8String], ok ? "" : ", not ", ok ? "" : [wanted UTF8String]);
    failures += !ok;
}

static void drain(Process front, Process poster, Process third) {
    tell(front, @"received");
    tell(poster, @"tapped 0");
    tell(poster, @"tapped 1");
    tell(third, @"tapped 0");
    tell(third, @"tapped 1");
}

static void arrived(Process front, Process poster, Process third, NSString *letters, NSString *user, const char *what) {
    sleep(2); // time for the last key, and for one that comes twice
    NSMutableString *keys = [NSMutableString string], *arrive = [NSMutableString string];
    for (NSUInteger i = 0; i < [letters length]; i++) {
        unichar c = [letters characterAtIndex: i];
        [keys appendFormat: @"%c+ %c- ", tolower(c), tolower(c)];
        if (isupper(c))
            [keys appendString: @"S+ S- "];
        [arrive appendFormat: @"%c+ %c- ", c, c];
    }
    for (NSUInteger i = 0; i < [user length]; i++) {
        unichar c = [user characterAtIndex: i];
        [keys appendFormat: @"%c!+ %c!- ", c, c];
        [arrive appendFormat: @"%c+ %c- ", c, c];
    }
    printf("%s\n", what);
    expect(counted(tell(front, @"received"), YES), counted(arrive, YES), "  the window gets each key once");
    expect(counted(tell(poster, @"tapped 0"), NO), counted(keys, NO), "  the first tap of the poster");
    expect(counted(tell(poster, @"tapped 1"), NO), counted(keys, NO), "  the second one");
    expect(counted(tell(third, @"tapped 0"), NO), counted(keys, NO), "  the first tap of a third process");
    expect(counted(tell(third, @"tapped 1"), NO), counted(keys, NO), "  the second one");
}

static void run(Process front, Process poster, Process third) {
    drain(front, poster, third);
    tell(poster, @"post 20000 abc");
    arrived(front, poster, third, @"abc", @"", "keys one after the other");
    tell(poster, @"post 0 aaaaaaaa");
    arrived(front, poster, third, @"aaaaaaaa", @"", "the same key eight times at once");
    tell(poster, @"post 0 AbCdEfAAbb");
    arrived(front, poster, third, @"AbCdEfAAbb", @"", "with the shift key around some");
    tell(poster, @"post 0 abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdef");
    arrived(front, poster, third, @"abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdef", @"", "sixty keys at once");
    tell(poster, @"post 0 ab");
    usleep(500000);
    printf("TYPE a\n");
    arrived(front, poster, third, @"ab", @"a", "the same key from the user half a second later");
    tell(poster, @"post 20000 abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdef");
    usleep(300000);
    printf("TYPE u\n");
    arrived(front, poster, third, @"abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdef", @"u", "a key of the user in between");
    tell(poster, @"scroll 3");
    sleep(1);
    printf("a scroll of three steps\n");
    expect([tell(front, @"received") hasPrefix: @"scroll "] ? @"yes" : @"no", @"yes", "  the window gets it");
    expect(tell(poster, @"tapped 0"), @"scroll ", "  the first tap of the poster");
    expect(tell(poster, @"tapped 1"), @"scroll ", "  the second one");
    expect(tell(third, @"tapped 0"), @"scroll ", "  the first tap of a third process");
    expect(tell(third, @"tapped 1"), @"scroll ", "  the second one");
}

int main(int argc, char **argv) {
    [NSAutoreleasePool new];
    if (argc > 1 && strcmp(argv[1], "helper") == 0)
        return helper();
    setvbuf(stdout, NULL, _IONBF, 0);
    signal(SIGPIPE, SIG_IGN);
    alarm(200);

    Process front = start(), poster = start(), third = start();
    waitActive(front);
    tell(poster, @"tap active 0");
    tell(poster, @"tap listen 16384");
    tell(third, @"tap active 0");
    tell(third, @"tap listen 16384");
    usleep(700000);
    run(front, poster, third);

    // The third process has the keyboard itself
    printf("the window of the third process has the keyboard\n");
    waitActive(third);
    drain(front, poster, third);
    tell(third, @"received");
    run(third, poster, third);

    quit(front);
    quit(poster);
    quit(third);
    printf("DONE %d failed\n", failures);
    return failures != 0;
}
