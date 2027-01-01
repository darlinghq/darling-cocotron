/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSWorkspace runningApplications]: the processes with an application object, whatever their activation policy, and
// no others. The array changes only while the main run loop runs, by key-value observable insertions and removals.
// NSWorkspaceDidLaunchApplicationNotification and NSWorkspaceDidTerminateApplicationNotification agree with it and are
// posted for regular applications only. The helpers are copies of this program, in bundles made in $TMPDIR (or the
// current directory); they open no windows, do not activate themselves and end with this program. Needs a window
// system session. Prints PASS on success.
// The regular application is only started with the argument "regular", because it appears in the Dock of a Mac.
#import <AppKit/AppKit.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *kind, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s: %s\n", kind, what);
        failures++;
    }
}

static NSUInteger indexOfPid(NSArray *applications, pid_t pid) {
    for (NSUInteger i = 0; i < [applications count]; i++)
        if ([[applications objectAtIndex: i] processIdentifier] == pid)
            return i;
    return NSNotFound;
}

static BOOL listed(pid_t pid) {
    return indexOfPid([[NSWorkspace sharedWorkspace] runningApplications], pid) != NSNotFound;
}

// Counts what is reported about one process; other applications may come and go meanwhile.
@interface Recorder : NSObject {
@public
    pid_t pid;
    int inserted, removed, launched, terminated;
    BOOL listedAtLaunch, endedAtTermination;
    NSString *identifierAtTermination;
}
@end

@implementation Recorder
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object
                         change: (NSDictionary *) change context: (void *) context {
    int kind = [[change objectForKey: NSKeyValueChangeKindKey] intValue];
    NSIndexSet *indexes = [change objectForKey: NSKeyValueChangeIndexesKey];

    expect([NSThread isMainThread], "observer", "the array changes on the main thread");
    if (kind == NSKeyValueChangeInsertion) {
        NSArray *applications = [change objectForKey: NSKeyValueChangeNewKey];
        if (indexOfPid(applications, pid) != NSNotFound) {
            inserted++;
            expect([[[object runningApplications] objectsAtIndexes: indexes] isEqualToArray: applications], "observer",
                   "the inserted applications are at the indexes");
        }
    } else if (kind == NSKeyValueChangeRemoval) {
        expect([indexes count] == [[change objectForKey: NSKeyValueChangeOldKey] count], "observer",
               "a removal has an index for each application");
        if (inserted > removed && !listed(pid)) // not the removal of another application later on
            removed++;
    } else {
        expect(NO, "observer", "a change is an insertion or a removal");
    }
}

- (void) note: (NSNotification *) notification {
    NSRunningApplication *application = [[notification userInfo] objectForKey: NSWorkspaceApplicationKey];

    expect([notification object] == [NSWorkspace sharedWorkspace], "notification", "the workspace posts it");
    if ([application processIdentifier] != pid)
        return;
    if ([[notification name] isEqualToString: NSWorkspaceDidLaunchApplicationNotification]) {
        launched++;
        listedAtLaunch = listed(pid);
    } else {
        terminated++;
        endedAtTermination = [application isTerminated];
        identifierAtTermination = [[application bundleIdentifier] copy];
    }
}
@end

static void runLoopFor(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
}

static BOOL runLoopUntilListed(pid_t pid, BOOL wanted) {
    for (int i = 0; i < 200 && listed(pid) != wanted; i++)
        runLoopFor(0.05);
    runLoopFor(0.5); // for the notifications, and anything that should not come
    return listed(pid) == wanted;
}

// A helper says that it runs with a byte on its standard output, and is killed.
static int runHelper(BOOL application) {
    pid_t parent = getppid();
    void (^endWithParent)(void) = ^{
        while (getppid() == parent)
            usleep(100 * 1000);
        _exit(3);
    };

    if (application) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), endWithParent);
        [NSApplication sharedApplication];
        dispatch_async(dispatch_get_main_queue(), ^{ write(1, "R", 1); });
        [NSApp run];
    } else {
        write(1, "R", 1);
        endWithParent();
    }
    return 3;
}

static pid_t startHelper(NSString *path, const char *mode) {
    int fds[2];
    char ready;

    pipe(fds);
    pid_t pid = fork();
    if (pid == 0) {
        dup2(fds[1], 1);
        close(fds[0]);
        close(fds[1]);
        execl([path fileSystemRepresentation], [path fileSystemRepresentation], "helper", mode, (char *) NULL);
        _exit(127);
    }
    close(fds[1]);
    expect(read(fds[0], &ready, 1) == 1, mode, "the helper runs");
    close(fds[0]);
    return pid;
}

static void checkHelper(const char *kind, NSString *path, NSString *identifier, BOOL application, BOOL regular) {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    NSArray *before = [workspace runningApplications];
    Recorder *recorder = [[Recorder alloc] init];
    NSNotificationCenter *center = [workspace notificationCenter];

    [workspace addObserver: recorder forKeyPath: @"runningApplications"
                   options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];
    [center addObserver: recorder selector: @selector(note:) name: NSWorkspaceDidLaunchApplicationNotification object: nil];
    [center addObserver: recorder selector: @selector(note:) name: NSWorkspaceDidTerminateApplicationNotification object: nil];

    pid_t pid = startHelper(path, application ? "application" : "tool");
    recorder->pid = pid;
    usleep(300 * 1000);
    expect(!listed(pid), kind, "the array does not change before the main run loop runs");
    if (application) {
        expect(runLoopUntilListed(pid, YES), kind, "it is listed");
        NSArray *after = [workspace runningApplications];
        NSUInteger index = indexOfPid(after, pid);
        NSRunningApplication *listedApplication = index != NSNotFound ? [after objectAtIndex: index] : nil;
        expect([listedApplication isEqual: [NSRunningApplication runningApplicationWithProcessIdentifier: pid]], kind,
               "the element is the running application of the process");
        expect(identifier == nil || [[listedApplication bundleIdentifier] isEqualToString: identifier], kind,
               "it has the bundle's identifier");

        NSUInteger last = 0;
        BOOL stable = YES;
        for (NSRunningApplication *each in before) {
            NSUInteger position = indexOfPid(after, [each processIdentifier]);
            if (position != NSNotFound) {
                stable = stable && position >= last;
                last = position;
            }
        }
        expect(stable, kind, "the order of the others does not change");
    } else {
        runLoopFor(1);
        expect(!listed(pid), kind, "a process without an application object is not listed");
    }
    expect(recorder->inserted == application, kind, "observers see one insertion of an application");
    expect(recorder->launched == regular, kind, "the launch of a regular application is announced once");
    expect(!regular || recorder->listedAtLaunch, kind, "it is listed when its launch is announced");

    kill(pid, SIGKILL);
    usleep(300 * 1000);
    expect(listed(pid) == application, kind, "nor does it change when an application ends");
    // The process has not been waited for yet: it ended all the same
    expect(runLoopUntilListed(pid, NO), kind, "it is not listed any more");
    waitpid(pid, NULL, 0);
    expect(recorder->removed == application, kind, "observers see one removal");
    expect(recorder->terminated == regular, kind, "the end of a regular application is announced once");
    if (regular) {
        expect(recorder->endedAtTermination, kind, "it is terminated then");
        expect([recorder->identifierAtTermination isEqualToString: identifier], kind, "and still has its identifier");
    }

    [center removeObserver: recorder];
    [workspace removeObserver: recorder forKeyPath: @"runningApplications"];
    [recorder release];
}

static NSString *makeBundle(NSString *directory, NSString *name, NSString *identifier, NSString *key) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundle = [directory stringByAppendingPathComponent: [name stringByAppendingString: @".app"]];
    NSString *executable = [bundle stringByAppendingPathComponent: @"Contents/MacOS/helper"];
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObjectsAndKeys: identifier, @"CFBundleIdentifier",
        @"helper", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType", name, @"CFBundleName", nil];

    if (key != nil)
        [info setObject: [NSNumber numberWithBool: YES] forKey: key];
    [fm createDirectoryAtPath: [executable stringByDeletingLastPathComponent] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [[NSBundle mainBundle] executablePath] toPath: executable error: NULL];
    [info writeToFile: [bundle stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return executable;
}

@interface Reader : NSObject {
@public
    NSArray *applications;
}
@end

@implementation Reader
- (void) read: (id) unused {
    applications = [[[NSWorkspace sharedWorkspace] runningApplications] copy];
}
@end

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    if (argc > 2 && strcmp(argv[1], "helper") == 0)
        return runHelper(strcmp(argv[2], "application") == 0);

    // An observer that never reads the array sees this process become an application
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    Recorder *recorder = [[Recorder alloc] init];
    recorder->pid = getpid();
    [workspace addObserver: recorder forKeyPath: @"runningApplications" options: NSKeyValueObservingOptionNew context: NULL];
    [NSApplication sharedApplication];
    for (int i = 0; i < 100 && recorder->inserted == 0; i++)
        runLoopFor(0.05);
    expect(recorder->inserted == 1, "this process", "observers see it inserted once it has an application object");
    expect(listed(getpid()), "this process", "it is listed then");
    [workspace removeObserver: recorder forKeyPath: @"runningApplications"];

    Reader *reader = [[Reader alloc] init];
    NSThread *thread = [[NSThread alloc] initWithTarget: reader selector: @selector(read:) object: nil];
    [thread start];
    while (![thread isFinished])
        usleep(1000);
    expect([reader->applications isEqualToArray: [workspace runningApplications]], "thread", "another thread reads the same");

    const char *temporary = getenv("TMPDIR") ?: ".";
    NSString *directory = [[NSString stringWithUTF8String: temporary] stringByAppendingPathComponent:
                                                      [NSString stringWithFormat: @"running-applications-%d", (int) getpid()]];
    NSString *regular = @"org.darlinghq.test.running.regular", *agent = @"org.darlinghq.test.running.agent";
    NSString *background = @"org.darlinghq.test.running.background";
    BOOL withRegular = argc > 1 && strcmp(argv[1], "regular") == 0;
    if (withRegular)
        checkHelper("regular", makeBundle(directory, @"regular", regular, nil), regular, YES, YES);
    checkHelper("agent", makeBundle(directory, @"agent", agent, @"LSUIElement"), agent, YES, NO);
    checkHelper("background", makeBundle(directory, @"background", background, @"LSBackgroundOnly"), background, YES, NO);
    checkHelper("no bundle", [[NSBundle mainBundle] executablePath], nil, YES, NO);
    checkHelper("tool", [[NSBundle mainBundle] executablePath], nil, NO, NO);
    [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];

    if (failures == 0)
        printf(withRegular ? "PASS\n" : "PASS (without a regular application)\n");
    [pool drain];
    return failures == 0 ? 0 : 1;
}
