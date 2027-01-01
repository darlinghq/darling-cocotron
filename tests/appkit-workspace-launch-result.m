// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
// What NSWorkspace returns for an application that starts but does not become a window system client (soon).
// launchApplicationAtURL:options:configuration:error: returns the application at once, without an error.
// openApplicationAtURL:configuration:completionHandler: reports it once it connected or ended, or after 30 s.
// Expected values: black-box observation on macOS 15.8.3 and 26.7.3; the times there were under 1 s for every
// synchronous launch, and 8 s and 20 s for an open of an application that connects or exits after that time.
// An open of an application that keeps running without connecting completed after 30 s on macOS 26.7.3.
//
// The program copies itself into .app bundles; the LaunchResultMode key of a bundle says how its copy behaves.
// Needs a window system session. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static const unsigned kDelay = 7; // longer than the 5 s that a launch used to wait
static const unsigned kForever = 60; // longer than the 30 s limit of an open

static int failures;

static void expect(BOOL condition, NSString *mode, const char *what) {
    if (!condition) {
        printf("FAIL %s: %s\n", [mode UTF8String], what);
        failures++;
    }
}

static int runAsApplication(NSString *mode) {
    alarm(90);
    if ([mode isEqualToString: @"exits"])
        return 3;
    sleep([mode isEqualToString: @"forever"] ? kForever : kDelay);
    if ([mode isEqualToString: @"never"] || [mode isEqualToString: @"forever"])
        return 0;
    [NSApplication sharedApplication];
    [NSApp run];
    return 0;
}

static NSURL *makeApplication(NSString *directory, NSString *name, NSString *mode) {
    NSString *app = [directory stringByAppendingPathComponent: [name stringByAppendingPathExtension: @"app"]];
    NSString *macos = [app stringByAppendingPathComponent: @"Contents/MacOS"];
    NSFileManager *files = [NSFileManager defaultManager];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            [@"org.darlinghq.test.launch-result." stringByAppendingString: name], @"CFBundleIdentifier",
            @"helper", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType", mode, @"LaunchResultMode", nil];

    if (![files createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL] ||
        ![files copyItemAtPath: [[NSBundle mainBundle] executablePath]
                        toPath: [macos stringByAppendingPathComponent: @"helper"] error: NULL] ||
        ![info writeToFile: [app stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES]) {
        printf("FAIL setup\n");
        exit(2);
    }
    return [NSURL fileURLWithPath: app isDirectory: YES];
}

static void end(NSRunningApplication *app) {
    if (app != nil && [app processIdentifier] > 0 && ![app isTerminated])
        kill([app processIdentifier], SIGKILL);
}

int main(void) {
    @autoreleasepool {
        NSString *helperMode = [[NSBundle mainBundle] objectForInfoDictionaryKey: @"LaunchResultMode"];
        if (helperMode != nil)
            return runAsApplication(helperMode);

        char template[] = "/tmp/launch-result-XXXXXX";
        if (mkdtemp(template) == NULL)
            return 2;
        NSString *directory = [NSString stringWithUTF8String: template];
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];

        for (NSString *mode in [NSArray arrayWithObjects: @"exits", @"late", @"never", nil]) {
            BOOL exits = [mode isEqualToString: @"exits"], late = [mode isEqualToString: @"late"];
            NSURL *url = makeApplication(directory, [mode stringByAppendingString: @"-launch"], mode);
            NSError *error = nil;
            NSDate *start = [NSDate date];
            NSRunningApplication *app = [workspace launchApplicationAtURL: url
                                                                  options: NSWorkspaceLaunchDefault
                                                            configuration: [NSDictionary dictionary]
                                                                    error: &error];

            expect(app != nil, mode, "the launch returns the application");
            expect(error == nil, mode, "the launch gives no error");
            expect(-[start timeIntervalSinceNow] < 4, mode, "the launch does not wait for the application");
            if (!exits) {
                expect([app processIdentifier] > 0 && ![app isTerminated], mode, "the application runs");
                expect([[app bundleIdentifier] isEqualToString: [[NSBundle bundleWithURL: url] bundleIdentifier]] &&
                               [app bundleURL] != nil,
                       mode, "the identifier and URL are known at once");
                expect(![app isFinishedLaunching], mode, "an application that did not connect has not finished launching");
            }
            end(app);

            url = makeApplication(directory, [mode stringByAppendingString: @"-open"], mode);
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            __block NSRunningApplication *opened = nil;
            __block NSError *openError = nil;
            start = [NSDate date];
            [workspace openApplicationAtURL: url
                              configuration: [NSWorkspaceOpenConfiguration configuration]
                          completionHandler: ^(NSRunningApplication *application, NSError *failure) {
                opened = [application retain];
                openError = [failure retain];
                dispatch_semaphore_signal(done);
            }];
            BOOL completed = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC)) == 0;
            NSTimeInterval seconds = -[start timeIntervalSinceNow];

            expect(completed, mode, "the open completes");
            if (!completed)
                continue; // the handler may still run, so nothing it uses is released
            expect(opened != nil, mode, "the open gives the application");
            expect(openError == nil, mode, "the open gives no error");
            if (!exits)
                expect(seconds > kDelay - 1, mode, "the open waits until the application connected or ended");
            expect([opened isTerminated] == !late, mode, "the application is terminated unless it connected");
            if (!late)
                expect(![opened isFinishedLaunching], mode, "an application that ended has not finished launching");
            end(opened);
            [opened release];
            [openError release];
            dispatch_release(done);
        }
        // An application that neither connects nor ends is reported after 30 s, still running.
        NSURL *url = makeApplication(directory, @"forever-open", @"forever");
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block NSRunningApplication *opened = nil;
        __block NSError *openError = nil;
        NSDate *start = [NSDate date];
        [workspace openApplicationAtURL: url
                          configuration: [NSWorkspaceOpenConfiguration configuration]
                      completionHandler: ^(NSRunningApplication *application, NSError *failure) {
            opened = [application retain];
            openError = [failure retain];
            dispatch_semaphore_signal(done);
        }];
        BOOL completed = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC)) == 0;
        NSTimeInterval seconds = -[start timeIntervalSinceNow];

        expect(completed, @"forever", "the open completes");
        if (completed) {
            expect(opened != nil && openError == nil, @"forever", "the open gives the application and no error");
            expect(seconds > 28, @"forever", "the open waits for 30 s");
            expect(![opened isTerminated] && ![opened isFinishedLaunching], @"forever",
                   "the application still runs and has not connected");
            end(opened);
            [opened release];
            [openError release];
            dispatch_release(done);
        }
        if (failures == 0) {
            [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
            printf("PASS\n");
        }
    }
    return failures == 0 ? 0 : 1;
}
