// CFLAGS: -framework Foundation -framework AppKit -framework CoreServices
// Copyright (C) 2026 Lubos Dolezel
//
// The errors NSWorkspace reports for an application bundle whose executable cannot run. QUIRK: the codes are those
// observed with launchApplicationAtURL:options:configuration:error: on macOS 10.14.4, see MacWorkspace.m.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *name, const char *what, NSError *error)
{
    printf("%s: %s: %s (%s %ld)\n", ok ? "PASS" : "FAIL", name, what,
           error != nil ? [[error domain] UTF8String] : "no error", (long) [error code]);
    if (!ok)
        failures++;
}

static NSURL *bundle(NSString *root, NSString *name, NSData *executable, mode_t mode)
{
    NSString *app = [root stringByAppendingFormat: @"/%@.app", name];
    NSString *directory = [app stringByAppendingPathComponent: @"Contents/MacOS"];
    [[NSFileManager defaultManager] createDirectoryAtPath: directory withIntermediateDirectories: YES
                                               attributes: nil error: NULL];
    NSString *identifier = [NSString stringWithFormat: @"org.darlinghq.test.workspaceerrors.%@.%d", name, getpid()];
    [@{@"CFBundleExecutable": @"x", @"CFBundleIdentifier": identifier, @"CFBundlePackageType": @"APPL"}
            writeToFile: [app stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    if (executable != nil) {
        NSString *file = [directory stringByAppendingPathComponent: @"x"];
        [executable writeToFile: file atomically: NO];
        chmod([file fileSystemRepresentation], mode);
    }
    return [NSURL fileURLWithPath: app];
}

static BOOL matches(NSError *error, NSURL *url, NSInteger code, OSStatus status)
{
    NSError *underlying = [[error userInfo] objectForKey: NSUnderlyingErrorKey];
    NSURL *named = [[error userInfo] objectForKey: NSURLErrorKey];

    return [[error domain] isEqualToString: NSCocoaErrorDomain] && [error code] == code &&
           [[underlying domain] isEqualToString: NSOSStatusErrorDomain] && [underlying code] == status &&
           [[named path] isEqualToString: [url path]];
}

static NSData *text(const char *s)
{
    return [NSData dataWithBytes: s length: strlen(s)];
}

int main(void)
{
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"workspaceerrors.%d", getpid()]];
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        const unsigned char junk[64] = { 1, 8, 15, 22, 29, 36, 43, 50 };
        struct {
            const char *name;
            NSData *executable;
            mode_t mode;
            NSInteger code;
            OSStatus status;
        } cases[] = {
            { "badinterpreter", text("#!/nonexistent/interpreter\n"), 0755, NSFileNoSuchFileError, fnfErr },
            { "junk", [NSData dataWithBytes: junk length: sizeof(junk)], 0755,
              NSExecutableNotLoadableError, kLSExecutableIncorrectFormat },
            { "empty", [NSData data], 0755, NSExecutableNotLoadableError, kLSExecutableIncorrectFormat },
            { "missing", nil, 0, NSExecutableNotLoadableError, kLSNoExecutableErr },
        };

        for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            const char *name = cases[i].name;
            NSURL *url = bundle(root, @(name), cases[i].executable, cases[i].mode);
            NSError *error = nil;
            NSRunningApplication *application =
                    [workspace launchApplicationAtURL: url options: NSWorkspaceLaunchWithoutActivation
                                        configuration: @{} error: &error];
            expect(application == nil && matches(error, url, cases[i].code, cases[i].status), name,
                  "launchApplicationAtURL", error);
            expect(![workspace launchApplication: [url path]], name, "launchApplication", nil);
            expect(![workspace openURL: url], name, "openURL", nil);

            NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
            configuration.activates = NO;
            __block BOOL done = NO;
            __block NSError *asynchronous = nil;
            __block BOOL launched = NO;
            [workspace openApplicationAtURL: url configuration: configuration
                          completionHandler: ^(NSRunningApplication *app, NSError *e) {
                asynchronous = [e retain];
                launched = app != nil;
                done = YES;
            }];
            for (int wait = 0; wait < 100 && !done; wait++)
                [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
            expect(done && !launched && matches(asynchronous, url, cases[i].code, cases[i].status), name,
                  "openApplicationAtURL", asynchronous);
            [asynchronous release];
        }
        [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
        printf("%d failures\n", failures);
    }
    return failures != 0;
}
