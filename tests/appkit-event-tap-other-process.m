// Copyright (C) 2026 Darling contributors
//
// Event taps see the input of the other processes: keys typed into a window of one process pass the tap of another one
// first, which can listen, change or swallow them. They get no key while secure event input is on. A tap that takes too
// long, stops or dies does not keep the keyboard from working. What a callback posts with CGEventTapPostEvent goes to the
// process whose event the callback was given, also while events of several processes wait for the tap.
//
// The keys have to come from the window system: appkit-event-tap-other-process.sh runs the test and types what it asks for.
// The test starts itself again for each process that has a window or a tap.
//
// With "launchd" as the argument it kills the launchd of the user and checks that taps get no key under secure event input
// then. Everything else that this launchd keeps is lost, so run that only in a container of its own.
//
// Build: clang -arch x86_64 -framework AppKit -framework Carbon -o appkit-event-tap-other-process appkit-event-tap-other-process.m
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <libproc.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>

extern char **environ;

// MARK: a process with a window or a tap, which does what it reads on its standard input

static NSMutableString *received, *tapped;
static NSString *mode;
static NSTextField *plain, *secure;
static NSWindow *window;
static CFMachPortRef tap;
static CGEventTapProxy lastProxy;

static CGEventRef tapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventTapDisabledByTimeout) {
        [tapped appendString: @"timeout "];
        return event;
    }
    UniChar character = 0;
    UniCharCount length = 0;
    CGEventKeyboardGetUnicodeString(event, 1, &length, &character);
    [tapped appendFormat: @"%C%c ", character, type == kCGEventKeyDown ? '+' : '-'];
    if ([mode isEqual: @"slow"])
        sleep(3);
    if ([mode isEqual: @"delay"])
        usleep(60000);
    if ([mode isEqual: @"drop"])
        return NULL;
    if ([mode isEqual: @"change"]) {
        UniChar z = 'z';
        CGEventSetIntegerValueField(event, kCGKeyboardEventKeycode, kVK_ANSI_Z);
        CGEventKeyboardSetUnicodeString(event, 1, &z);
    }
    if ([mode isEqual: @"post"] && character == 'a') {
        CGEventRef more = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_X, type == kCGEventKeyDown);
        CGEventPost(kCGSessionEventTap, more);
        CFRelease(more);
    }
    lastProxy = proxy;
    if ([mode hasPrefix: @"proxy"] || [mode isEqual: @"listen-proxy"]) { // x in front of a, y in front of b
        if ([mode isEqual: @"proxy-wait"] && type == kCGEventKeyDown)
            usleep(250000);
        if ([mode isEqual: @"proxy-nested"] && character == 'a')
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, false);
        if ([mode isEqual: @"proxy-late"] && type == kCGEventKeyDown)
            usleep(1500000);
        if ([mode isEqual: @"proxy-untap"])
            CFMachPortInvalidate(tap);
        CGEventRef more = CGEventCreateKeyboardEvent(NULL, character == 'a' ? kVK_ANSI_X : kVK_ANSI_Y, type == kCGEventKeyDown);
        CGEventTapPostEvent(proxy, more);
        CFRelease(more);
    }
    return event;
}

@interface Helper : NSApplication
@end

@implementation Helper
- (void) sendEvent: (NSEvent *) event {
    if ([event type] == NSEventTypeKeyDown || [event type] == NSEventTypeKeyUp)
        [received appendFormat: @"%@%c ", [event characters], [event type] == NSEventTypeKeyDown ? '+' : '-'];
    [super sendEvent: event];
}

- (void) postWithProxy: (NSString *) which {
    usleep(300000);
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_X, true);
    CGEventTapPostEvent([which isEqual: @"last"] ? lastProxy : NULL, event);
    CFRelease(event);
}

- (NSString *) perform: (NSArray *) words {
    NSString *command = [words objectAtIndex: 0];
    if ([command isEqual: @"window"]) {
        [self setActivationPolicy: NSApplicationActivationPolicyRegular];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        [window setTitle: @"tap-other-process"];
        plain = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 100, 200, 24)];
        secure = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(20, 40, 200, 24)];
        [[window contentView] addSubview: plain];
        [[window contentView] addSubview: secure];
        [window setInitialFirstResponder: plain];
        [window makeKeyAndOrderFront: nil];
        [self activateIgnoringOtherApps: YES];
    }
    if ([command isEqual: @"tap"]) { // <mode> <location> <process ID or 0>
        mode = [[words objectAtIndex: 1] copy];
        CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp);
        CGEventTapOptions options = [mode hasPrefix: @"listen"] ? kCGEventTapOptionListenOnly : kCGEventTapOptionDefault;
        if ([mode isEqual: @"listen"])
            mode = @"drop"; // which it cannot
        pid_t pid = [[words objectAtIndex: 3] intValue];
        tap = pid != 0 ? CGEventTapCreateForPid(pid, kCGHeadInsertEventTap, options, mask, tapCallback, NULL)
                       : CGEventTapCreate([[words objectAtIndex: 2] intValue], kCGHeadInsertEventTap, options, mask, tapCallback, NULL);
        if (tap == NULL)
            return @"none";
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopCommonModes);
    }
    if ([command isEqual: @"mode"])
        mode = [[words objectAtIndex: 1] copy];
    if ([command isEqual: @"self"]) { // <a or b>, for this process only
        for (int down = 1; down >= 0; down--) {
            CGEventRef event = CGEventCreateKeyboardEvent(NULL, [[words objectAtIndex: 1] isEqual: @"a"] ? kVK_ANSI_A : kVK_ANSI_B, down);
            CGEventPostToPid(getpid(), event);
            CFRelease(event);
        }
    }
    if ([command isEqual: @"outside"]) // <last or none>: posts with that proxy, from no callback, in 0.3 seconds
        [self performSelector: @selector(postWithProxy:) withObject: [words objectAtIndex: 1] afterDelay: 0];
    if ([command isEqual: @"enable"])
        CGEventTapEnable(tap, true);
    if ([command isEqual: @"enabled"])
        return CGEventTapIsEnabled(tap) ? @"yes" : @"no";
    if ([command isEqual: @"untap"])
        CFMachPortInvalidate(tap);
    if ([command isEqual: @"plain"])
        [window makeFirstResponder: plain];
    if ([command isEqual: @"secure"])
        [window makeFirstResponder: secure];
    if ([command isEqual: @"on"])
        EnableSecureEventInput();
    if ([command isEqual: @"off"])
        DisableSecureEventInput();
    if ([command isEqual: @"received"] || [command isEqual: @"tapped"]) {
        NSMutableString *log = [command isEqual: @"received"] ? received : tapped;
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
    tapped = [NSMutableString new];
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
    char line[1024] = "";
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

static void type(const char *keys) {
    printf("TYPE %s\n", keys);
    usleep(700000);
}

// What the process has seen, once that is what is wanted or five seconds are over: how long a key takes is up to the window system.
static NSString *see(Process process, NSString *command, NSString *wanted) {
    NSMutableString *all = [NSMutableString string];
    for (int i = 0; i < 100; i++) {
        [all appendString: tell(process, command)];
        if ([[all stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] isEqual: wanted])
            break;
        usleep(50000);
    }
    return all;
}

static void expect(NSString *got, NSString *wanted, const char *what) {
    BOOL ok = [[got stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] isEqual: wanted];
    printf("%s %s (%s)\n", ok ? "PASS" : "FAIL", what, [got UTF8String]);
    failures += !ok;
}

// Without the order: the window system may send the release of a key before or after what a callback posts.
static NSString *sorted(NSString *log) {
    NSArray *keys = [[log stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] componentsSeparatedByString: @" "];
    return [[keys sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @" "];
}

static Process startWindow(void) {
    Process process = start();
    tell(process, @"window");
    for (int i = 0; i < 50 && ![tell(process, @"active") isEqual: @"yes"]; i++)
        usleep(100000);
    sleep(1);
    return process;
}

// Both forget what they have seen. The others need a moment to learn of a new tap.
static Process startTap(Process front, NSString *command) {
    Process process = start();
    tell(process, command);
    usleep(700000);
    tell(front, @"received");
    return process;
}

static void killLaunchd(void) {
    static pid_t pids[4096];
    int count = proc_listallpids(pids, sizeof(pids));
    for (int i = 0; i < count; i++) {
        struct proc_bsdshortinfo info;
        if (proc_pidinfo(pids[i], PROC_PIDT_SHORTBSDINFO, 0, &info, sizeof(info)) > 0 && info.pbsi_ppid == 1
            && info.pbsi_uid == getuid() && strcmp(info.pbsi_comm, "launchd") == 0)
            printf("killed launchd %d: %d\n", pids[i], kill(pids[i], SIGKILL));
    }
    sleep(12); // it is started again after ten seconds
}

static int withoutLaunchd(void) {
    Process holder = start();
    tell(holder, @"on");
    killLaunchd();
    Process front = startWindow();
    Process other = startTap(front, @"tap listen 1 0");
    type("a");
    expect(tell(other, @"tapped"), @"", "launchd was killed: no key for the tap while a process without the keyboard has secure input on");
    Process third = start();
    tell(third, @"on");
    tell(third, @"off");
    type("a");
    expect(tell(other, @"tapped"), @"", "  nor after another one had it on for a moment");
    quit(third);
    quit(holder);
    tell(front, @"on");
    type("a");
    expect(tell(other, @"tapped"), @"", "  nor while the process with the keyboard has");
    tell(front, @"off");
    tell(front, @"secure");
    quit(other);
    killLaunchd();
    other = startTap(front, @"tap listen 1 0");
    type("a");
    expect(see(front, @"received", @"a+ a-"), @"a+ a-", "killed again while a secure text field has the keyboard: it gets the keys");
    expect(tell(other, @"tapped"), @"", "  and a new tap gets none");
    quit(front);
    front = startWindow();
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "the tap gets the keys when secure input is off");
    quit(other);
    quit(front);
    printf("DONE %d failed\n", failures);
    return failures != 0;
}

// CGEventTapPostEvent while events of several processes wait for the tap. Each process posts for itself only.
static void postedFromTap(void) {
    Process first = start(), second = start(), other = startTap(first, @"tap proxy-wait 2 0");
    tell(second, @"received");

    tell(other, @"self a");
    tell(first, @"self b");
    expect(see(other, @"received", @"x+ a+ x- a-"), @"x+ a+ x- a-", "what the callback posts for a key of its own process goes there, while a key of another one waits");
    expect(see(first, @"received", @"y+ b+ y- b-"), @"y+ b+ y- b-", "  and what it posts for that one goes to the other");

    tell(other, @"mode proxy-nested");
    tell(first, @"self a");
    usleep(50000);
    tell(second, @"self b");
    expect(see(first, @"received", @"x+ a+ x- a-"), @"x+ a+ x- a-", "a callback within another one, for two processes: the first one gets what was posted for it");
    expect(see(second, @"received", @"y+ b+ y- b-"), @"y+ b+ y- b-", "  and the second one");
    expect(tell(other, @"received"), @"", "  and the process with the tap nothing");

    tell(other, @"mode pass");
    tell(other, @"outside last");
    tell(first, @"self a");
    expect(see(first, @"received", @"a+ a-"), @"a+ a-", "posted from no callback while a key of another process waits: that one does not get it");
    expect(see(other, @"received", @"x+"), @"x+", "  but the process that posts");
    tell(other, @"outside none");
    expect(see(other, @"received", @"x+"), @"x+", "  which also gets what is posted with no proxy");

    tell(other, @"mode proxy-late");
    tell(first, @"self a");
    sleep(3);
    expect(tell(first, @"received"), @"a+ a-", "posted after the key went on without the tap: the process with the key does not get it");
    expect(tell(other, @"received"), @"", "  nor the one with the tap");
    tell(other, @"mode proxy-untap");
    tell(other, @"enable");
    usleep(500000);
    tell(first, @"self a");
    sleep(1);
    expect(tell(first, @"received"), @"a+ a-", "the same when the callback has ended its tap");
    expect(tell(other, @"received"), @"", "  nor the one with the tap");
    quit(other);

    other = startTap(first, @"tap listen-proxy 2 0");
    tell(first, @"self a");
    expect(see(other, @"received", @"x+ x-"), @"x+ x-", "posted by a tap that only listens: its own process gets it");
    expect(see(first, @"received", @"a+ a-"), @"a+ a-", "  and not the one with the key");
    quit(other);
    quit(first);
    quit(second);
}

int main(int argc, char **argv) {
    [NSAutoreleasePool new];
    if (argc > 1 && strcmp(argv[1], "helper") == 0)
        return helper();
    setvbuf(stdout, NULL, _IONBF, 0);
    signal(SIGPIPE, SIG_IGN);
    alarm(200);
    if (argc > 1 && strcmp(argv[1], "launchd") == 0)
        return withoutLaunchd();

    Process front = startWindow();

    Process other = startTap(front, @"tap pass 1 0");
    tell(front, @"secure");
    type("a b");
    expect(see(front, @"received", @"a+ a- b+ b-"), @"a+ a- b+ b-", "a secure text field gets the keys");
    expect(tell(other, @"tapped"), @"", "  and the tap gets none");
    tell(front, @"plain");
    tell(front, @"on");
    type("a");
    expect(tell(other, @"tapped"), @"", "no key for the tap while the process has turned secure input on");
    tell(front, @"off");
    Process third = start();
    tell(third, @"on");
    type("a");
    expect(tell(other, @"tapped"), @"", "  nor while a process without the keyboard has");
    quit(third);
    usleep(300000);
    tell(front, @"received");
    type("a b");
    expect(see(other, @"tapped", @"a+ a- b+ b-"), @"a+ a- b+ b-", "the tap gets the keys when it is off, also by the end of that process");
    expect(see(front, @"received", @"a+ a- b+ b-"), @"a+ a- b+ b-", "  and the window gets them after it");
    tell(other, @"mode change");
    type("a");
    expect(see(front, @"received", @"z+ z-"), @"z+ z-", "the tap changes a key");
    tell(other, @"mode drop");
    type("a");
    expect(tell(front, @"received"), @"", "the tap swallows a key");
    tell(other, @"mode delay");
    tell(other, @"tapped");
    type("a b c d");
    expect(see(front, @"received", @"a+ a- b+ b- c+ c- d+ d-"), @"a+ a- b+ b- c+ c- d+ d-", "keys keep their order when the tap takes its time");
    expect(see(other, @"tapped", @"a+ a- b+ b- c+ c- d+ d-"), @"a+ a- b+ b- c+ c- d+ d-", "  and the tap sees them all");
    tell(other, @"mode post");
    type("a");
    expect(sorted(tell(front, @"received")), @"a+ a- x+ x-", "a key that the callback posts with CGEventPost arrives once");
    expect(sorted(tell(other, @"tapped")), @"a+ a- x+ x-", "  and is seen by its tap once");
    tell(other, @"mode proxy");
    type("a");
    expect(see(front, @"received", @"x+ a+ x- a-"), @"x+ a+ x- a-", "one posted with CGEventTapPostEvent arrives before the key");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "  and is not seen by its tap");
    tell(other, @"untap");
    usleep(300000);
    type("a");
    expect(see(front, @"received", @"a+ a-"), @"a+ a-", "without the tap the window gets the keys");
    quit(other);

    other = startTap(front, @"tap listen 0 0");
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "a tap that only listens sees the keys");
    expect(see(front, @"received", @"a+ a-"), @"a+ a-", "  and cannot swallow them");
    quit(other);

    other = startTap(front, @"tap slow 1 0");
    type("a b");
    sleep(2);
    expect(see(front, @"received", @"a+ a- b+ b-"), @"a+ a- b+ b-", "the keys arrive although a tap takes too long");
    sleep(2);
    expect(see(other, @"tapped", @"a+ timeout"), @"a+ timeout", "  the tap is told");
    expect(tell(other, @"enabled"), @"no", "  and is disabled");
    tell(other, @"mode pass");
    tell(other, @"enable");
    usleep(500000);
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "it gets keys again when it is enabled again");
    tell(front, @"received");

    kill(other.pid, SIGSTOP);
    type("a b");
    sleep(2);
    expect(see(front, @"received", @"a+ a- b+ b-"), @"a+ a- b+ b-", "the keys arrive although the process with the tap is stopped");
    kill(other.pid, SIGCONT);
    sleep(1);
    tell(other, @"tapped");
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "  whose tap was not too slow, and gets keys when the process goes on");
    tell(front, @"received");
    tell(other, @"mode slow");
    tell(other, @"enable");
    usleep(500000);
    type("a");
    quit(other);
    usleep(200000);
    expect(see(front, @"received", @"a+ a-"), @"a+ a-", "the key goes on when the process with the tap dies while it has it");

    other = startTap(front, @"tap pass 1 0");
    third = startTap(front, @"tap drop 1 0");
    type("a");
    expect(tell(other, @"tapped"), @"", "of two processes, the later head tap is the first");
    quit(third);
    usleep(300000);
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "  and the other one gets the keys after its end");
    // Now the front process has a tap as well: each has to ask the other about its keys
    tell(front, @"received");
    tell(front, @"tap delay 1 0");
    tell(other, @"mode delay");
    usleep(700000);
    type("a b");
    expect(see(front, @"received", @"a+ a- b+ b-"), @"a+ a- b+ b-", "two processes with a tap each");
    expect(see(other, @"tapped", @"a+ a- b+ b-"), @"a+ a- b+ b-", "  one sees the keys of the other");
    expect(see(front, @"tapped", @"a+ a- b+ b-"), @"a+ a- b+ b-", "  which sees them too");
    tell(other, @"window");
    for (int i = 0; i < 50 && ![tell(other, @"active") isEqual: @"yes"]; i++)
        usleep(100000);
    usleep(500000);
    type("c d");
    expect(see(other, @"received", @"c+ c- d+ d-"), @"c+ c- d+ d-", "the same with the other window in front");
    expect(see(front, @"tapped", @"c+ c- d+ d-"), @"c+ c- d+ d-", "  and the tap of the first process");

    // The process with the keys ends while a tap holds one
    tell(front, @"mode slow");
    printf("TYPE a\n");
    usleep(300000);
    quit(other);
    sleep(3);
    tell(front, @"mode pass");
    tell(front, @"enable");
    tell(front, @"plain");
    for (int i = 0; i < 50 && ![tell(front, @"active") isEqual: @"yes"]; i++)
        usleep(100000);
    tell(front, @"received");
    type("a");
    expect(see(front, @"received", @"a+ a-"), @"a+ a-", "after the process whose key was held has ended, the keyboard works");
    quit(front);

    front = startWindow();
    other = startTap(front, [NSString stringWithFormat: @"tap pass 1 %d", front.pid]);
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "a tap for the process with the window");
    quit(other);
    other = startTap(front, [NSString stringWithFormat: @"tap pass 1 %d", getpid()]);
    type("a");
    expect(tell(other, @"tapped"), @"", "a tap for another process sees nothing of it");
    quit(other);
    quit(front);

    postedFromTap();

    // A tap and secure input that have been there for a while
    other = start();
    tell(other, @"tap listen 1 0");
    third = start();
    tell(third, @"on");
    sleep(26);
    front = startWindow();
    type("a");
    expect(tell(other, @"tapped"), @"", "a new process knows that another one turned secure input on 26 seconds ago");
    quit(third);
    usleep(300000);
    type("a");
    expect(see(other, @"tapped", @"a+ a-"), @"a+ a-", "  and that there is a tap");
    quit(other);
    quit(front);

    printf("DONE %d failed\n", failures);
    return failures != 0;
}
