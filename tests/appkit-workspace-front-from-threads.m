/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSWorkspace frontmostApplication] asked on other threads while the front application changes. The other thread gets
// the application that is in front now. The change is reported on the main thread, once and in order: key-value
// observers, NSWorkspaceDidActivateApplicationNotification, NSWorkspaceDidDeactivateApplicationNotification. An
// observer block on an operation queue makes the reporting thread wait, for the main queue or for a block that asks
// for the front application itself; neither may stop the program.
// Needs a display (X11 or Wayland), but no window and no focus.
// clang -arch x86_64 -arch i386 -framework AppKit -framework ApplicationServices. Prints PASS on success.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

extern char **environ;
static int failures;
static const char *step = "start";

#define CHECK(condition, ...) do { \
    BOOL ok = (condition); printf(ok ? "ok: " : "FAIL: "); printf(__VA_ARGS__); printf("\n"); if (!ok) failures++; \
} while (0)

static void hung(int number) {
    printf("FAIL: the program hangs: %s\n", step);
    _exit(1);
}

static void pumpFor(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            [NSApp nextEventMatchingMask: NSEventMaskAny
                               untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                  inMode: NSDefaultRunLoopMode
                                 dequeue: YES];
        }
    }
}

static pid_t front(void) {
    @autoreleasepool {
        return [[[NSWorkspace sharedWorkspace] frontmostApplication] processIdentifier];
    }
}

static void bringToFront(pid_t pid) {
    ProcessSerialNumber number;
    if (GetProcessForPID(pid, &number) != noErr || SetFrontProcess(&number) != noErr)
        printf("FAIL: cannot make %d the front process\n", (int) pid), failures++;
}

@interface Recorder : NSObject {
@public
    NSMutableArray *log;
    int elsewhere; // reports that did not come on the main thread
}
@end

@implementation Recorder
- (void) add: (NSString *) entry {
    @synchronized(log) {
        [log addObject: entry];
        elsewhere += ![NSThread isMainThread];
    }
}
- (void) note: (NSNotification *) notification {
    BOOL activated = [[notification name] isEqual: NSWorkspaceDidActivateApplicationNotification];
    NSRunningApplication *application = [[notification userInfo] objectForKey: NSWorkspaceApplicationKey];
    [self add: [NSString stringWithFormat: @"%c%d", activated ? '+' : '-', (int) [application processIdentifier]]];
}
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change
                        context: (void *) context {
    [self add: [NSString stringWithFormat: @"%d>%d", (int) [[change objectForKey: NSKeyValueChangeOldKey] processIdentifier],
                                           (int) [[change objectForKey: NSKeyValueChangeNewKey] processIdentifier]]];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        if (argc > 1) {
            write(1, "R", 1);
            pumpFor(60);
            return 0;
        }
        signal(SIGALRM, hung);

        int ends[2];
        char ready, *arguments[] = {argv[0], "child", NULL};
        pid_t child = 0, me = getpid();
        posix_spawn_file_actions_t actions;
        pipe(ends);
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, ends[1], 1);
        posix_spawn(&child, argv[0], &actions, NULL, arguments, environ);
        close(ends[1]);
        CHECK(read(ends[0], &ready, 1) == 1, "the second application runs");

        bringToFront(me);
        pumpFor(0.5);
        CHECK(front() == me, "this application is in front");

        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        NSNotificationCenter *center = [workspace notificationCenter];
        Recorder *recorder = [Recorder new];
        recorder->log = [NSMutableArray new];
        __block int onMain = 0, onQueue = 0;
        NSOperationQueue *queue = [NSOperationQueue new];
        [workspace addObserver: recorder
                    forKeyPath: @"frontmostApplication"
                       options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew
                       context: NULL];
        for (NSString *name in @[NSWorkspaceDidActivateApplicationNotification, NSWorkspaceDidDeactivateApplicationNotification]) {
            [center addObserver: recorder selector: @selector(note:) name: name object: nil];
            [center addObserverForName: name object: nil queue: [NSOperationQueue mainQueue]
                            usingBlock: ^(NSNotification *notification) { onMain++; }];
            [center addObserverForName: name object: nil queue: queue
                            usingBlock: ^(NSNotification *notification) { onQueue += front() > 0; }];
        }

        // Another thread sees the change first: the main thread is busy.
        alarm(20);
        step = "the main thread is busy when the front application changes";
        dispatch_semaphore_t asked = dispatch_semaphore_create(0);
        __block pid_t seen = 0;
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            bringToFront(child);
            seen = front();
            dispatch_semaphore_signal(asked);
        });
        BOOL answered = dispatch_semaphore_wait(asked, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0;
        CHECK(answered && seen == child, "another thread is told the new front application at once");
        pumpFor(1);
        NSString *expected = [NSString stringWithFormat: @"%d>%d +%d -%d", (int) me, (int) child, (int) child, (int) me];
        NSString *got = [recorder->log componentsJoinedByString: @" "];
        CHECK([got isEqual: expected], "one report, in order: %s (expected %s)", [got UTF8String], [expected UTF8String]);
        CHECK(!recorder->elsewhere, "it comes on the main thread (%d did not)", recorder->elsewhere);
        CHECK(onMain == 2 && onQueue == 2, "observer blocks run (%d on the main queue, %d on another)", onMain, onQueue);
        CHECK(front() == child, "the main thread gets the same application");

        // Threads that keep asking while it changes.
        alarm(40);
        step = "threads ask while the front application changes";
        [recorder->log removeAllObjects];
        __block BOOL done = NO;
        dispatch_group_t group = dispatch_group_create();
        for (int i = 0; i < 4; i++)
            dispatch_group_async(group, dispatch_get_global_queue(0, 0), ^{
                while (!done) {
                    front();
                    usleep(500);
                }
            });
        for (int i = 0; i < 40; i++) {
            bringToFront(i % 2 ? child : me);
            pumpFor(0.05);
        }
        pumpFor(0.5);
        done = YES;
        dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

        int current = child, wrong = 0;
        NSUInteger count = [recorder->log count];
        for (NSUInteger i = 0; i + 2 < count; i += 3) {
            int next = current == child ? me : child;
            NSString *one = [NSString stringWithFormat: @"%d>%d +%d -%d", current, next, next, current];
            wrong += ![[[recorder->log subarrayWithRange: NSMakeRange(i, 3)] componentsJoinedByString: @" "] isEqual: one];
            current = next;
        }
        CHECK(count == 120 && !wrong && current == child, "40 changes: %d reports, %d not in order", (int) count, wrong);
        CHECK(!recorder->elsewhere, "all on the main thread (%d were not)", recorder->elsewhere);

        kill(child, SIGKILL);
        waitpid(child, NULL, 0);
    }
    printf(failures ? "FAIL: %d\n" : "PASS\n", failures);
    return failures != 0;
}
