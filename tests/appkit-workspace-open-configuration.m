// Copyright (C) 2026 Darling developers
//
// Verify -[NSWorkspace openApplicationAtURL:configuration:completionHandler:],
// -[NSWorkspace openURLs:withApplicationAtURL:configuration:completionHandler:], and
// -[NSWorkspace openURL:configuration:completionHandler:] forward configuration.arguments
// and configuration.environment, keep launchd session environment when configuration.environment
// is empty, merge a non-empty configuration.environment into the launching and launchd
// environment, and report non-string entries as an error without launching.
#import <AppKit/AppKit.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;

static void check_result(const char *label, BOOL ok) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

static NSString *createProbeApp(NSString *dir, NSString *outFile) {
    NSString *appPath = [dir stringByAppendingPathComponent: @"Probe.app"];
    NSString *contents = [appPath stringByAppendingPathComponent: @"Contents"];
    NSString *macos = [contents stringByAppendingPathComponent: @"MacOS"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];

    NSString *plist =
        @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        @"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        @"<plist version=\"1.0\"><dict>\n"
        @"  <key>CFBundleIdentifier</key><string>org.darlinghq.test.WorkspaceOpenProbe</string>\n"
        @"  <key>CFBundleExecutable</key><string>Probe</string>\n"
        @"  <key>CFBundlePackageType</key><string>APPL</string>\n"
        @"</dict></plist>\n";
    [plist writeToFile: [contents stringByAppendingPathComponent: @"Info.plist"]
            atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    NSString *exe = [macos stringByAppendingPathComponent: @"Probe"];
    NSString *script = [NSString stringWithFormat:
        @"#!/bin/sh\n"
        @"{\n"
        @"  echo \"ENV=$WS_OPEN_TEST_KEY\"\n"
        @"  echo \"PATH_SET=$(test -n \"$PATH\" && echo yes || echo no)\"\n"
        @"  echo \"HOME_SET=$(test -n \"$HOME\" && echo yes || echo no)\"\n"
        @"  for a in \"$@\"; do\n"
        @"    echo \"ARG=$a\"\n"
        @"  done\n"
        @"  env\n"
        @"  echo END\n"
        @"} > \"%@\"\n", outFile];
    [script writeToFile: exe atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    chmod([exe fileSystemRepresentation], 0755);
    return appPath;
}

static NSString *waitForOutput(NSString *outFile) {
    for (int i = 0; i < 100; i++) {
        NSString *contents = [NSString stringWithContentsOfFile: outFile encoding: NSUTF8StringEncoding error: NULL];
        if ([contents containsString: @"\nEND\n"])
            return contents;
        usleep(50 * 1000);
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        char tmpl[] = "/tmp/ws-open-cfg-XXXXXX";
        char *rawDir = mkdtemp(tmpl);
        if (rawDir == NULL) {
            fprintf(stderr, "mkdtemp failed\n");
            return 1;
        }
        NSString *dir = [[NSFileManager defaultManager] stringWithFileSystemRepresentation: rawDir length: strlen(rawDir)];
        NSString *outFile = [dir stringByAppendingPathComponent: @"probe.out"];
        NSString *appPath = createProbeApp(dir, outFile);
        NSURL *appURL = [NSURL fileURLWithPath: appPath];
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        BOOL allWaitsSucceeded = YES;

        // 1. openApplicationAtURL:configuration:completionHandler: forwards arguments & environment
        {
            [[NSFileManager defaultManager] removeItemAtPath: outFile error: NULL];
            NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
            cfg.arguments = @[@"--alpha", @"beta"];
            cfg.environment = @{@"WS_OPEN_TEST_KEY": @"hello_world"};
            // LaunchServices passes the caller's window system variables on unless requested.
            const char *savedDisplay = getenv("DISPLAY");
            char *originalDisplay = savedDisplay ? strdup(savedDisplay) : NULL;
            setenv("DISPLAY", "ws-open-test:9", 1);

            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block NSError *gotError = nil;
            [ws openApplicationAtURL: appURL configuration: cfg completionHandler: ^(NSRunningApplication *app, NSError *error) {
                (void)app;
                gotError = [error retain];
                dispatch_semaphore_signal(sem);
            }];
            long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            dispatch_release(sem);
            check_result("case1 completion fires", waited == 0);
            if (waited == 0) {
                check_result("case1 no error", gotError == nil);
                [gotError release];
                NSString *out = waitForOutput(outFile);
                check_result("case1 forwards environment", [out containsString: @"ENV=hello_world"]);
                check_result("case1 forwards arg 1", [out containsString: @"ARG=--alpha"]);
                check_result("case1 forwards arg 2", [out containsString: @"ARG=beta"]);
                check_result("case1 merges launchd PATH", [out containsString: @"PATH_SET=yes"]);
                check_result("case1 merges launchd HOME", [out containsString: @"HOME_SET=yes"]);
                check_result("case1 merges caller DISPLAY", [out containsString: @"\nDISPLAY=ws-open-test:9\n"]);
            } else {
                allWaitsSucceeded = NO;
            }
            if (originalDisplay) {
                setenv("DISPLAY", originalDisplay, 1);
                free(originalDisplay);
            } else {
                unsetenv("DISPLAY");
            }
        }

        // 2. openURLs:withApplicationAtURL:configuration:completionHandler: forwards arguments & environment
        {
            [[NSFileManager defaultManager] removeItemAtPath: outFile error: NULL];
            NSString *docPath = [dir stringByAppendingPathComponent: @"doc.txt"];
            [@"hi" writeToFile: docPath atomically: YES encoding: NSUTF8StringEncoding error: NULL];
            NSURL *docURL = [NSURL fileURLWithPath: docPath];

            NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
            cfg.createsNewApplicationInstance = YES;
            cfg.arguments = @[@"--url-mode"];
            cfg.environment = @{@"WS_OPEN_TEST_KEY": @"with_urls"};

            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block NSError *gotError = nil;
            [ws openURLs: @[docURL] withApplicationAtURL: appURL configuration: cfg completionHandler: ^(NSRunningApplication *app, NSError *error) {
                (void)app;
                gotError = [error retain];
                dispatch_semaphore_signal(sem);
            }];
            long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            dispatch_release(sem);
            check_result("case2 completion fires", waited == 0);
            if (waited == 0) {
                check_result("case2 no error", gotError == nil);
                [gotError release];
                NSString *out = waitForOutput(outFile);
                check_result("case2 forwards environment", [out containsString: @"ENV=with_urls"]);
                check_result("case2 forwards argument", [out containsString: @"ARG=--url-mode"]);
            } else {
                allWaitsSucceeded = NO;
            }
        }

        // 3. Default empty configuration preserves launchd session environment (PATH, HOME)
        {
            [[NSFileManager defaultManager] removeItemAtPath: outFile error: NULL];
            NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
            cfg.createsNewApplicationInstance = YES;

            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block NSError *gotError = nil;
            [ws openApplicationAtURL: appURL configuration: cfg completionHandler: ^(NSRunningApplication *app, NSError *error) {
                (void)app;
                gotError = [error retain];
                dispatch_semaphore_signal(sem);
            }];
            long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            dispatch_release(sem);
            check_result("case3 completion fires", waited == 0);
            if (waited == 0) {
                check_result("case3 no error", gotError == nil);
                [gotError release];
                NSString *out = waitForOutput(outFile);
                check_result("case3 preserves PATH", [out containsString: @"PATH_SET=yes"]);
                check_result("case3 preserves HOME", [out containsString: @"HOME_SET=yes"]);
            } else {
                allWaitsSucceeded = NO;
            }
        }

        // 4. Non-string entries in arguments / environment fail the launch with paramErr
        {
            NSArray *badArgs = @[@"--valid-arg", @123];
            NSDictionary *badKey = @{@"WS_OPEN_TEST_KEY": @"clean_val", @42: @"bad_key"};
            NSDictionary *badValue = @{@"WS_OPEN_TEST_KEY": @"clean_val", @"BAD_VAL": @99};
            for (int variant = 0; variant < 3; variant++) {
                const char *what = variant == 0 ? "argument" : variant == 1 ? "key" : "value";
                [[NSFileManager defaultManager] removeItemAtPath: outFile error: NULL];
                NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
                cfg.createsNewApplicationInstance = YES;
                if (variant == 0) cfg.arguments = badArgs;
                if (variant == 1) cfg.environment = badKey;
                if (variant == 2) cfg.environment = badValue;

                dispatch_semaphore_t sem = dispatch_semaphore_create(0);
                __block NSError *gotError = nil;
                [ws openApplicationAtURL: appURL configuration: cfg completionHandler: ^(NSRunningApplication *app, NSError *error) {
                    (void)app;
                    gotError = [error retain];
                    dispatch_semaphore_signal(sem);
                }];
                long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
                dispatch_release(sem);
                char label[96];
                snprintf(label, sizeof(label), "case4 non-string %s completion fires", what);
                check_result(label, waited == 0);
                if (waited == 0) {
                    snprintf(label, sizeof(label), "case4 non-string %s reports paramErr", what);
                    check_result(label, [[gotError domain] isEqualToString: NSOSStatusErrorDomain] &&
                                        [gotError code] == paramErr);
                    [gotError release];
                    usleep(500 * 1000);
                    snprintf(label, sizeof(label), "case4 non-string %s does not launch", what);
                    check_result(label, ![[NSFileManager defaultManager] fileExistsAtPath: outFile]);
                } else {
                    allWaitsSucceeded = NO;
                }
            }
        }

        // 5. openURL:configuration:completionHandler: (appURL == nil path) forwards arguments & environment
        {
            [[NSFileManager defaultManager] removeItemAtPath: outFile error: NULL];
            NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
            cfg.createsNewApplicationInstance = YES;
            cfg.arguments = @[@"--open-url"];
            cfg.environment = @{@"WS_OPEN_TEST_KEY": @"open_url_ok"};

            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block NSError *gotError = nil;
            [ws openURL: appURL configuration: cfg completionHandler: ^(NSRunningApplication *app, NSError *error) {
                (void)app;
                gotError = [error retain];
                dispatch_semaphore_signal(sem);
            }];
            long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            dispatch_release(sem);
            check_result("case5 openURL completion fires", waited == 0);
            if (waited == 0) {
                check_result("case5 openURL no error", gotError == nil);
                [gotError release];
                NSString *out = waitForOutput(outFile);
                check_result("case5 openURL forwards environment", [out containsString: @"ENV=open_url_ok"]);
                check_result("case5 openURL forwards argument", [out containsString: @"ARG=--open-url"]);
            } else {
                allWaitsSucceeded = NO;
            }
        }

        // 6. Missing application URL returns Cocoa no-such-file error
        {
            NSURL *missing = [NSURL fileURLWithPath: [dir stringByAppendingPathComponent: @"Missing.app"]];
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block NSError *gotError = nil;
            [ws openApplicationAtURL: missing configuration: [NSWorkspaceOpenConfiguration configuration]
                   completionHandler: ^(NSRunningApplication *app, NSError *error) {
                (void)app;
                gotError = [error retain];
                dispatch_semaphore_signal(sem);
            }];
            long waited = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            dispatch_release(sem);
            check_result("case6 missing app completion fires", waited == 0);
            if (waited == 0) {
                check_result("case6 missing app reports NSCocoaErrorDomain / NSFileReadNoSuchFileError",
                             [[gotError domain] isEqualToString: NSCocoaErrorDomain] &&
                             [gotError code] == NSFileReadNoSuchFileError);
                [gotError release];
            } else {
                allWaitsSucceeded = NO;
            }
        }

        if (allWaitsSucceeded)
            [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    }
    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
