// CFLAGS: -fno-objc-arc -framework AppKit -framework Foundation
// An application whose executable is missing or not a program can't be launched: the synchronous and the asynchronous
// call give no application and a Cocoa error, with LaunchServices' status as the underlying error.
// Expected values: black-box observation on macOS 26.7.3, there with a new bundle for each call.
// Needs a LaunchServices that reports these executables (darlinghq/darling#4927).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;

static void expectError(NSString *name, const char *call, NSRunningApplication *app, NSError *error, NSInteger code, NSInteger status) {
    NSError *underlying = [[error userInfo] objectForKey: NSUnderlyingErrorKey];
    BOOL ok = app == nil && [[error domain] isEqualToString: NSCocoaErrorDomain] && [error code] == code &&
              [[underlying domain] isEqualToString: NSOSStatusErrorDomain] && [underlying code] == status;

    printf("%s %s, %s: app=%s error=%s %ld underlying=%s %ld\n", ok ? "ok  " : "FAIL", [name UTF8String], call,
           app != nil ? "object" : "nil", error != nil ? [[error domain] UTF8String] : "none", (long) [error code],
           underlying != nil ? [[underlying domain] UTF8String] : "none", (long) [underlying code]);
    if (!ok)
        failures++;
}

// contents nil: no executable file.
static void testLaunch(NSString *directory, NSString *name, NSData *contents, NSInteger code, NSInteger status) {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *path = [directory stringByAppendingPathComponent: [name stringByAppendingPathExtension: @"app"]];
    NSString *macos = [path stringByAppendingPathComponent: @"Contents/MacOS"];
    NSString *executable = [macos stringByAppendingPathComponent: @"program"];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSString stringWithFormat: @"org.darlinghq.test.launch-error.%@.%d", name, getpid()], @"CFBundleIdentifier",
        @"program", @"CFBundleExecutable", name, @"CFBundleName", @"APPL", @"CFBundlePackageType", nil];

    if (![files createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL] ||
        ![info writeToFile: [path stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES] ||
        (contents != nil && (![contents writeToFile: executable atomically: YES] ||
                             chmod([executable fileSystemRepresentation], 0755) != 0))) {
        printf("FAIL setup of %s\n", [name UTF8String]);
        exit(2);
    }

    NSURL *url = [NSURL fileURLWithPath: path isDirectory: YES];
    NSError *error = nil;
    NSRunningApplication *app = [[NSWorkspace sharedWorkspace] launchApplicationAtURL: url
                                                                              options: NSWorkspaceLaunchDefault
                                                                        configuration: [NSDictionary dictionary]
                                                                                error: &error];
    expectError(name, "synchronous", app, error, code, status);

    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[NSWorkspace sharedWorkspace] openApplicationAtURL: url
                                          configuration: [NSWorkspaceOpenConfiguration configuration]
                                      completionHandler: ^(NSRunningApplication *opened, NSError *openError) {
        expectError(name, "asynchronous", opened, openError, code, status);
        dispatch_semaphore_signal(done);
    }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) != 0) {
        printf("FAIL %s, asynchronous: no answer in 20 s\n", [name UTF8String]);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        char template[] = "/tmp/launch-error-XXXXXX";
        if (mkdtemp(template) == NULL)
            return 2;
        NSString *directory = [NSString stringWithUTF8String: template];

        testLaunch(directory, @"garbage", [NSData dataWithBytes: "\x7f" "BAD" length: 4], NSExecutableNotLoadableError, -10661);
        testLaunch(directory, @"empty", [NSData data], NSExecutableNotLoadableError, -10661);
        testLaunch(directory, @"missing", nil, NSFileReadCorruptFileError, -10827);

        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
        if (failures == 0)
            printf("PASS\n");
    }
    return failures == 0 ? 0 : 1;
}
