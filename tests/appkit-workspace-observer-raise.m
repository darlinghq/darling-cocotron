/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// An observer of NSWorkspace that raises: when another application is activated, launched or terminated, and when the
// frontmostApplication property changes. The exception reaches -[NSApplication reportException:], the application goes
// on, the next change of the same kind is reported, and the main dispatch queue still runs its blocks.
// The other applications are copies of this program, in bundles made in $TMPDIR (or the current directory); they open no
// windows and end with this program. Needs a display (X11 or Wayland), but no window and no focus.
// clang -arch x86_64 -arch i386 -framework AppKit -framework ApplicationServices. Prints PASS on success. With one of the
// words activate, launch, terminate, property as argument only that part runs.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int failures;
static volatile int seen, reported, fromObserver; // calls of the observer, exceptions reported, and those with its stack
static volatile BOOL raises;
static NSString *expectedName;
static pid_t expectedPid;
static volatile pid_t activated; // as last reported

#define CHECK(condition, ...) do { \
    BOOL ok = (condition); printf(ok ? "ok: " : "FAIL: "); printf(__VA_ARGS__); printf("\n"); if (!ok) failures++; \
} while (0)

@interface Application : NSApplication
@end

@implementation Application
- (void) reportException: (NSException *) exception {
    if ([[exception name] isEqual: @"ObserverRaised"]) {
        reported++;
        fromObserver += [[[exception callStackSymbols] description] rangeOfString: @"-[Observer called:]"].length != 0;
    } else
        [super reportException: exception];
}
@end

@interface Observer : NSObject
@end

@implementation Observer
- (void) called: (NSRunningApplication *) application {
    if ([application processIdentifier] != expectedPid)
        return;
    seen++;
    if (raises) {
        raises = NO; // once: a compositor may move the focus back and forth
        [NSException raise: @"ObserverRaised" format: @"on purpose"];
        raises = NO; // never reached: keeps the call above from being a tail call, so that this frame is in its stack
    }
}
- (void) note: (NSNotification *) notification {
    NSRunningApplication *application = [[notification userInfo] objectForKey: NSWorkspaceApplicationKey];
    if ([[notification name] isEqual: NSWorkspaceDidActivateApplicationNotification])
        activated = [application processIdentifier];
    if ([[notification name] isEqual: expectedName])
        [self called: application];
}
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change
                        context: (void *) context {
    id application = [change objectForKey: NSKeyValueChangeNewKey]; // NSNull when no application is in front
    if ([expectedName isEqual: path] && [application isKindOfClass: [NSRunningApplication class]])
        [self called: application];
}
@end

static BOOL waitUntil(volatile int *value, int wanted) {
    for (int i = 0; i < 100 && *value < wanted; i++)
        usleep(50 * 1000);
    usleep(500 * 1000); // for anything that should not come
    return *value >= wanted;
}

static BOOL mainQueueRuns(void) {
    dispatch_semaphore_t ran = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{ dispatch_semaphore_signal(ran); });
    return dispatch_semaphore_wait(ran, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0;
}

static NSString *makeHelper(const char *program) {
    const char *directory = getenv("TMPDIR") ?: ".";
    NSString *bundle = [NSString stringWithFormat: @"%s/observer-raise-%d.app", directory, (int) getpid()];
    NSString *binary = [bundle stringByAppendingPathComponent: @"Contents/MacOS/helper"];
    NSFileManager *files = [NSFileManager defaultManager];

    [files createDirectoryAtPath: [binary stringByDeletingLastPathComponent] withIntermediateDirectories: YES attributes: nil error: NULL];
    [files copyItemAtPath: [NSString stringWithUTF8String: program] toPath: binary error: NULL];
    [@{@"CFBundleExecutable": @"helper", @"CFBundleIdentifier": @"org.darlinghq.test.observer-raise", @"CFBundlePackageType": @"APPL"}
        writeToFile: [bundle stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return bundle;
}

static NSString *helper;

// expect is set before the helper connects to the window system: it waits for the byte
static pid_t start(BOOL expect) {
    const char *binary = [[helper stringByAppendingPathComponent: @"Contents/MacOS/helper"] fileSystemRepresentation];
    int in[2], out[2];
    char byte = 'G';

    pipe(in);
    pipe(out);
    pid_t pid = fork();
    if (pid == 0) {
        dup2(in[0], 0);
        dup2(out[1], 1);
        close(in[1]);
        close(out[0]);
        execl(binary, binary, "helper", (char *) NULL);
        _exit(127);
    }
    close(in[0]);
    close(out[1]);
    if (expect)
        expectedPid = pid;
    write(in[1], &byte, 1);
    if (read(out[0], &byte, 1) != 1)
        printf("FAIL: the helper does not run\n"), failures++;
    return pid; // the helper ends when in[1] is closed: with this program
}

static void end(pid_t pid) {
    kill(pid, SIGKILL);
    waitpid(pid, NULL, 0);
}

static void bringToFront(pid_t pid) {
    ProcessSerialNumber number;
    if (GetProcessForPID(pid, &number) != noErr || SetFrontProcess(&number) != noErr)
        printf("FAIL: cannot make %d the front process\n", (int) pid), failures++;
}

// Activates one application, and the other one once that was reported
static void activate(pid_t first, pid_t second) {
    bringToFront(first);
    for (int i = 0; i < 40 && activated != first; i++)
        usleep(50 * 1000);
    expectedPid = second;
    bringToFront(second);
}

// Two changes of a kind: the observer raises at the first, and is called for the second
static void part(const char *what, NSString *name, void (^change)(int number)) {
    expectedName = name;
    seen = reported = 0;
    raises = YES;
    change(0);
    CHECK(waitUntil(&seen, 1), "%s: the observer is called (%d)", what, seen);
    CHECK(waitUntil(&reported, 1) && reported == 1, "%s: the application reports the exception once (%d)", what, reported);
    seen = 0;
    change(1);
    CHECK(waitUntil(&seen, 1), "%s: the next change is reported too (%d)", what, seen);
    CHECK(mainQueueRuns(), "%s: the main queue runs", what);
}

static void run(const char *only) {
    pid_t me = getpid(), other = start(NO), more[2] = {0, 0}, *started = more;

#define PART(word) if (only == NULL || strcmp(only, word) == 0)
    PART("activate")
        part("activate", NSWorkspaceDidActivateApplicationNotification, ^(int number) {
            number ? activate(other, me) : activate(me, other);
        });
    PART("launch")
        part("launch", NSWorkspaceDidLaunchApplicationNotification, ^(int number) { started[number] = start(YES); });
    PART("terminate") {
        for (int i = 0; i < 2; i++)
            if (more[i] == 0)
                more[i] = start(NO);
        usleep(500 * 1000);
        part("terminate", NSWorkspaceDidTerminateApplicationNotification, ^(int number) {
            expectedPid = started[number];
            end(started[number]);
        });
    }
    PART("property")
        part("property", @"frontmostApplication", ^(int number) {
            number ? activate(other, me) : activate(me, other);
        });
#if __LP64__ // symbols of the stack
    if (only == NULL)
        CHECK(fromObserver == 4, "the exceptions still have the stack of the observer (%d of 4)", fromObserver);
#endif
    end(other);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        char byte;
        if (argc > 1 && strcmp(argv[1], "helper") == 0) {
            read(0, &byte, 1);
            dispatch_async(dispatch_get_global_queue(0, 0), ^{ char c; read(0, &c, 1); _exit(0); });
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
            dispatch_async(dispatch_get_main_queue(), ^{ write(1, "R", 1); });
            [NSApp run];
            return 0;
        }
        setvbuf(stdout, NULL, _IONBF, 0);
        signal(SIGPIPE, SIG_IGN);
        [Application sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        helper = [makeHelper(argv[0]) retain];

        Observer *observer = [Observer new];
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        for (NSString *name in @[NSWorkspaceDidActivateApplicationNotification, NSWorkspaceDidLaunchApplicationNotification,
                                 NSWorkspaceDidTerminateApplicationNotification])
            [[workspace notificationCenter] addObserver: observer selector: @selector(note:) name: name object: nil];
        [workspace addObserver: observer forKeyPath: @"frontmostApplication" options: NSKeyValueObservingOptionNew context: NULL];

        const char *only = argc > 1 ? argv[1] : NULL;
        // After launching, which waits for events in a place of its own
        [[NSNotificationCenter defaultCenter] addObserverForName: NSApplicationDidFinishLaunchingNotification object: nil queue: nil
                                                      usingBlock: ^(NSNotification *launched) {
            [NSThread detachNewThreadWithBlock: ^{
                @autoreleasepool {
                    run(only);
                    [[NSFileManager defaultManager] removeItemAtPath: helper error: NULL];
                }
                printf(failures ? "FAIL: %d\n" : "PASS\n", failures);
                _exit(failures != 0);
            }];
        }];
        [NSApp run];
    }
    return 2;
}
