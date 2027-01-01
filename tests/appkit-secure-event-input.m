// Copyright (C) 2026 Darling contributors
//
// Secure event input is the state of all processes: IsSecureEventInputEnabled() is true while another process has called
// EnableSecureEventInput() more often than DisableSecureEventInput(), or while a secure text field of the active application
// has the keyboard (Apple's Technical Note TN2150). It ends with the process that turned it on.
// The test starts itself again as that other process, and as one that only asks. It takes half a minute, because the state
// must also last when nothing happens for a while.
//
// Build: clang -arch x86_64 -framework AppKit -framework Carbon -o appkit-secure-event-input appkit-secure-event-input.m
// Needs a window system for the text field; run it on one of its own (Xvfb).
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>

extern char **environ;
static int failures, commands[2], answers[2];
static pid_t child;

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

// The other process: does what it reads, and answers each command when it is done.
static int other(const char *path, const char *answer) {
    char command;
    NSWindow *window = nil;
    NSPanel *panel = nil;
    NSTextField *plain = nil, *secure = nil;
    if (answer != NULL)
        write(STDOUT_FILENO, answer, 1);
    while (read(STDIN_FILENO, &command, 1) == 1) {
        if (command == '+')
            EnableSecureEventInput();
        if (command == '-')
            DisableSecureEventInput();
        if (command == 'w') {
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
            window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                 styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
            plain = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 100, 200, 24)];
            secure = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(20, 40, 200, 24)];
            [[window contentView] addSubview: plain];
            [[window contentView] addSubview: secure];
            [window setInitialFirstResponder: plain];
            [NSApp finishLaunching];
            [window makeKeyAndOrderFront: nil];
            [NSApp activateIgnoringOtherApps: YES];
            spin(1);
        }
        if (command == 's')
            [window makeFirstResponder: secure];
        if (command == 'p')
            [window makeFirstResponder: plain];
        if (command == 'o')
            [window orderOut: nil];
        if (command == 'n') {
            spin(1); // hears that it is not active any more
            NSRect frame = NSMakeRect(450, 100, 300, 100);
            panel = [[NSPanel alloc] initWithContentRect: frame
                                               styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskNonactivatingPanel
                                                 backing: NSBackingStoreBuffered
                                                   defer: NO];
            NSTextField *field = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(20, 40, 200, 24)];
            [[panel contentView] addSubview: field];
            [panel makeKeyAndOrderFront: nil];
            [panel makeFirstResponder: field];
            spin(1);
        }
        if (command == 'c') {
            [panel orderOut: nil];
            spin(1);
        }
        if (command == 'f' && fork() == 0) {
            sleep(3);
            _exit(0);
        }
        if (command == 'x')
            execl(path, path, "other", "x", NULL);
        // Whether such a panel can have the keyboard at all: on X11; no Wayland client can take it without being activated.
        if (command == 'n' &&
            ![[NSClassFromString(@"NSDisplay") currentDisplay] respondsToSelector: @selector(panelsTakeKeyboardWithoutActivating)])
            command = '!';
        write(STDOUT_FILENO, &command, 1);
    }
    return 0;
}

static char tell(char command) {
    write(commands[1], &command, 1);
    read(answers[0], &command, 1);
    return command;
}

static void startOther(void) {
    char path[4096];
    uint32_t size = sizeof(path);
    _NSGetExecutablePath(path, &size);
    pipe(commands);
    pipe(answers);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, commands[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&actions, answers[1], STDOUT_FILENO);
    char *arguments[] = {path, "other", NULL};
    posix_spawn(&child, path, &actions, NULL, arguments, environ);
}

// What a process is told that has not asked before
static BOOL newProcessSeesIt(void) {
    char path[4096];
    uint32_t size = sizeof(path);
    pid_t pid;
    int status = 0;
    _NSGetExecutablePath(path, &size);
    char *arguments[] = {path, "ask", NULL};
    posix_spawn(&pid, path, NULL, NULL, arguments, environ);
    waitpid(pid, &status, 0);
    return WIFEXITED(status) && WEXITSTATUS(status) == 1;
}

int main(int argc, char **argv) {
    [NSAutoreleasePool new];
    alarm(120);
    if (argc > 1 && strcmp(argv[1], "ask") == 0)
        return IsSecureEventInputEnabled() ? 1 : 0;
    if (argc > 1)
        return other(argv[0], argc > 2 ? argv[2] : NULL);
    setvbuf(stdout, NULL, _IONBF, 0);

    expect(!IsSecureEventInputEnabled(), "off at first");
    EnableSecureEventInput();
    EnableSecureEventInput();
    DisableSecureEventInput();
    expect(IsSecureEventInputEnabled(), "on after two calls to turn it on and one to turn it off");
    DisableSecureEventInput();
    DisableSecureEventInput();
    expect(!IsSecureEventInputEnabled(), "off after as many");
    EnableSecureEventInput();
    expect(IsSecureEventInputEnabled(), "a call too many to turn it off is not kept");
    DisableSecureEventInput();

    startOther();
    tell('+');
    expect(IsSecureEventInputEnabled(), "another process turned it on");
    tell('+');
    tell('-');
    expect(IsSecureEventInputEnabled(), "that process turned it on twice and off once");
    tell('-');
    expect(!IsSecureEventInputEnabled(), "that process turned it off");
    BOOL right = YES;
    for (int i = 0; i < 100; i++) {
        tell('+');
        right = right && IsSecureEventInputEnabled();
        tell('-');
        right = right && !IsSecureEventInputEnabled();
    }
    expect(right, "on and off 100 times");

    tell('w');
    expect(!IsSecureEventInputEnabled(), "an ordinary text field has the keyboard");
    tell('s');
    expect(IsSecureEventInputEnabled(), "a secure text field has the keyboard");
    sleep(26);
    expect(newProcessSeesIt(), "a new process sees that after 26 seconds");
    tell('-');
    expect(IsSecureEventInputEnabled(), "a call too many does not turn off that of the text field");
    tell('p');
    expect(!IsSecureEventInputEnabled(), "the ordinary text field has it again");
    tell('s');
    tell('o');
    expect(!IsSecureEventInputEnabled(), "the window with the secure text field is closed");

    // The process has a window with the keyboard and loses it to another application, which stays the active one while a
    // panel of the process takes the keyboard.
    tell('w');
    int first[2] = {commands[1], answers[0]};
    pid_t firstChild = child;
    startOther();
    tell('w');
    pid_t front = child;
    commands[1] = first[0], answers[0] = first[1], child = firstChild;
    if (tell('n') == '!')
        printf("SKIP a secure text field in a nonactivating panel (the panel cannot take the keyboard here)\n");
    else
        expect(IsSecureEventInputEnabled(), "a secure text field in a nonactivating panel has the keyboard");
    tell('c');
    expect(!IsSecureEventInputEnabled(), "that panel is closed");
    kill(front, SIGKILL);
    waitpid(front, NULL, 0);

    tell('+');
    kill(child, SIGSTOP);
    expect(newProcessSeesIt(), "a stopped process still has it on");
    kill(child, SIGCONT);
    tell('f');
    kill(child, SIGKILL);
    waitpid(child, NULL, 0);
    for (int i = 0; i < 20 && IsSecureEventInputEnabled(); i++)
        usleep(50000);
    expect(!IsSecureEventInputEnabled(), "it ends with the process, also when a child that it forked goes on");

    startOther();
    tell('+');
    expect(IsSecureEventInputEnabled(), "another process turns it on");
    tell('x');
    expect(!IsSecureEventInputEnabled(), "it ends when that process executes a program");
    kill(child, SIGKILL);
    waitpid(child, NULL, 0);

    printf("%d failed\n", failures);
    return failures != 0;
}
