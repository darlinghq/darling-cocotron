// Copyright (C) 2027 Lubos Dolezel
// appkit-launch-did-finish-after-return: -[NSApplication finishLaunching] returns before the launch's initial event is
// handled, so applicationDidFinishLaunching: does not run inside it. A run loop alone does not deliver it; an event
// fetch does, also in a mode other than the default one. A subclass that sets up its own event loop in -run after
// calling -finishLaunching therefore has done so when its delegate is told.
// The program then runs itself again with the argument "load": it calls NSApplicationLoad and fetches events without -finishLaunching:
// the first fetch delivers applicationDidFinishLaunching:, a run loop alone does not, no will-finish is posted, and a
// later -run posts neither of the two again.
// Prints "FAIL: ..." for each check that does not hold and exits 1 if any did. Link with -framework AppKit.
// Also passes on Mac OS X 10.14.4, opened as an application (a bare executable is not activated there).
#import <AppKit/AppKit.h>
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;

static int failures;
static BOOL willFinish, didFinish, loopSetUp, loopSetUpAtDidFinish;

static void expect(BOOL ok, NSString *what) {
    if (!ok) {
        printf("FAIL: %s\n", [what UTF8String]);
        failures++;
    }
}

@interface Delegate : NSObject <NSApplicationDelegate>
@end

@implementation Delegate
- (void) applicationWillFinishLaunching: (NSNotification *) note {
    willFinish = YES;
}
- (void) applicationDidFinishLaunching: (NSNotification *) note {
    didFinish = YES;
    loopSetUpAtDidFinish = loopSetUp;
}
@end

@interface OwnLoopApplication : NSApplication
@end

@implementation OwnLoopApplication
- (void) run {
    [self finishLaunching];
    expect(willFinish, @"applicationWillFinishLaunching: runs inside -finishLaunching");
    expect(!didFinish, @"applicationDidFinishLaunching: does not run inside -finishLaunching");
    expect([self isActive], @"a launched application that calls -finishLaunching itself is active when it returns");

    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
    expect(!didFinish, @"a run loop alone does not deliver applicationDidFinishLaunching:");

    loopSetUp = YES;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10];
    while (!didFinish && [deadline timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            [self nextEventMatchingMask: NSEventMaskAny
                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                 inMode: NSModalPanelRunLoopMode
                                dequeue: YES];
        }
    }
    expect(didFinish, @"fetching events delivers applicationDidFinishLaunching:");
    expect(loopSetUpAtDidFinish, @"the program's event loop is set up when the delegate is told");
}
@end

static int loadOnly(void) {
    NSApplicationLoad();
    Delegate *delegate = [[Delegate alloc] init];
    [NSApp setDelegate: delegate];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
    expect(!didFinish, @"after NSApplicationLoad a run loop alone does not deliver applicationDidFinishLaunching:");
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10];
    while (!didFinish && [deadline timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            [NSApp nextEventMatchingMask: NSEventMaskAny
                               untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                  inMode: NSDefaultRunLoopMode
                                 dequeue: YES];
        }
    }
    expect(didFinish, @"after NSApplicationLoad the first event fetch delivers applicationDidFinishLaunching:");
    expect(!willFinish, @"no will-finish notification after NSApplicationLoad alone");

    didFinish = NO;
    [NSTimer scheduledTimerWithTimeInterval: 1.0 repeats: NO block: ^(NSTimer *timer) {
        expect(!willFinish && !didFinish, @"a later -run posts neither launch notification");
        printf(failures ? "appkit-launch-did-finish-after-return load: FAILED\n"
                        : "appkit-launch-did-finish-after-return load: OK\n");
        exit(failures ? 1 : 0);
    }];
    [NSApp run];
    return 1;
}

// The second shape needs a process of its own: a program launches once.
static BOOL runLoadOnly(const char *program) {
    char *arguments[] = { (char *) program, (char *) "load", NULL };
    pid_t child;
    int status = 0;
    if (posix_spawn(&child, program, NULL, NULL, arguments, environ) != 0 || waitpid(child, &status, 0) != child)
        return NO;
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "load") == 0)
            return loadOnly();
        [OwnLoopApplication sharedApplication];
        Delegate *delegate = [[Delegate alloc] init];
        [NSApp setDelegate: delegate];
        [NSApp run];
        fflush(stdout);
        expect(runLoadOnly([[[NSBundle mainBundle] executablePath] fileSystemRepresentation]), @"the NSApplicationLoad shape");
        printf(failures ? "appkit-launch-did-finish-after-return: FAILED\n" : "appkit-launch-did-finish-after-return: OK\n");
    }
    return failures ? 1 : 0;
}
