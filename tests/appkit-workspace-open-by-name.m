// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreServices
/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSWorkspace by name: fullPathForApplication:, launchApplication:, openFile:withApplication:,
// absolutePathForAppBundleWithIdentifier:, getInfoForFile:application:type:, launchedApplications and
// activeApplication. The programs launched are copies of this one, in bundles made in a temporary folder: one notes
// the document it was given (or none) and ends, the other waits in its event loop and is ended here. Needs a window
// system session (X11 or Wayland). The registrations it makes stay, as there is no call that removes one; lookups skip
// them once the bundles are gone. Prints PASS on success.
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static BOOL samePath(NSString *a, NSString *b) {
    return a != nil && [[a stringByResolvingSymlinksInPath] isEqualToString: [b stringByResolvingSymlinksInPath]];
}

// The program that notes the document it was opened with, in the file at its mark path.
@interface Marker : NSObject {
@public
    NSString *mark;
}
@end

@implementation Marker
- (void) note: (NSString *) document {
    [document writeToFile: mark atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    exit(0);
}

- (BOOL) application: (NSApplication *) application openFile: (NSString *) path {
    [self note: path];
    return YES;
}

- (void) applicationDidFinishLaunching: (NSNotification *) notification {
    // A document may come after this: without one, the mark is empty.
    [self performSelector: @selector(note:) withObject: @"" afterDelay: 3];
}
@end

// A bundle whose program is a copy of this one; with a mark path it notes its document, without one it keeps running.
static NSString *makeApplication(NSString *directory, NSString *name, NSString *mark, NSString *extension) {
    NSString *app = [directory stringByAppendingPathComponent: [name stringByAppendingPathExtension: @"app"]];
    NSString *macos = [app stringByAppendingPathComponent: @"Contents/MacOS"];
    NSFileManager *files = [NSFileManager defaultManager];
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            [@"org.darlinghq.test.by-name." stringByAppendingString: name], @"CFBundleIdentifier",
            name, @"CFBundleName", @"helper", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType",
            mark != nil ? mark : @"", @"OpenByNameMark", nil];

    if (extension != nil)
        [info setObject: [NSArray arrayWithObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                 [NSArray arrayWithObject: extension], @"CFBundleTypeExtensions",
                                 @"Viewer", @"CFBundleTypeRole", nil]]
                 forKey: @"CFBundleDocumentTypes"];
    if (![files createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL] ||
        ![files copyItemAtPath: [[NSBundle mainBundle] executablePath]
                        toPath: [macos stringByAppendingPathComponent: @"helper"] error: NULL] ||
        ![info writeToFile: [app stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES]) {
        fprintf(stderr, "FAIL: setup\n");
        exit(2);
    }
    return app;
}

// Waits for the mark, removes it and returns its text (nil: there was none); then gives the program time to end, so
// that the next launch is a new one.
static NSString *ran(NSString *mark, int tenths) {
    for (int i = 0; i < tenths && ![[NSFileManager defaultManager] fileExistsAtPath: mark]; i++)
        usleep(100 * 1000);
    NSString *text = [NSString stringWithContentsOfFile: mark encoding: NSUTF8StringEncoding error: NULL];
    if ([[NSFileManager defaultManager] removeItemAtPath: mark error: NULL])
        sleep(1);
    return text;
}

int main(void) {
    @autoreleasepool {
        NSString *helperMark = [[NSBundle mainBundle] objectForInfoDictionaryKey: @"OpenByNameMark"];
        if (helperMark != nil) {
            alarm(60);
            [NSApplication sharedApplication];
            if ([helperMark length] > 0) {
                Marker *marker = [[Marker alloc] init];
                marker->mark = helperMark;
                [NSApp setDelegate: (id) marker];
            }
            [NSApp run];
            return 0;
        }

        char template[] = "/tmp/open-by-name-XXXXXX";
        if (mkdtemp(template) == NULL)
            return 2;
        NSString *directory = [NSString stringWithUTF8String: template];
        NSFileManager *files = [NSFileManager defaultManager];
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        NSString *suffix = [NSString stringWithFormat: @"ByName%d", getpid()];
        NSString *extension = [suffix lowercaseString];
        NSString *mark = [directory stringByAppendingPathComponent: @"mark"];
        NSString *decoyMark = [directory stringByAppendingPathComponent: @"decoy-mark"];
        NSString *name = [@"Marker" stringByAppendingString: suffix];
        NSString *app = makeApplication(directory, name, mark, extension);
        NSString *waiterName = [@"Waiter" stringByAppendingString: suffix];
        NSString *waiter = makeApplication(directory, waiterName, nil, nil);
        expect(LSRegisterURL((CFURLRef) [NSURL fileURLWithPath: app], true) == noErr, "register the application");

        // Names and full paths
        expect(samePath([workspace fullPathForApplication: name], app), "a name");
        expect(samePath([workspace fullPathForApplication: [name stringByAppendingString: @".app"]], app), "a name.app");
        expect(samePath([workspace fullPathForApplication: app], app), "a full path");
        expect(samePath([workspace fullPathForApplication: [app stringByDeletingPathExtension]], app),
               "a full path without .app");
        expect([workspace fullPathForApplication: [name substringFromIndex: 1]] == nil, "the end of a name");
        expect([workspace fullPathForApplication: @""] == nil, "an empty name");
        expect([workspace fullPathForApplication: [@"../" stringByAppendingString: name]] == nil, "a relative path");
        NSString *sibling = [app stringByAppendingFormat: @"/../%@.app", name];
        expect(samePath([workspace fullPathForApplication: sibling], app), "a full path with ..");
        NSString *plain = [app stringByDeletingPathExtension];
        [[NSData data] writeToFile: plain atomically: YES];
        expect(samePath([workspace fullPathForApplication: plain], plain), "a file wins over its sibling with .app");
        [files removeItemAtPath: plain error: NULL];

        // Launching
        expect([workspace launchApplication: name] && ran(mark, 200) != nil, "launchApplication: by name");
        expect([workspace launchApplication: app showIcon: YES autolaunch: NO] && ran(mark, 200) != nil,
               "launchApplication:showIcon:autolaunch: by path");
        NSString *document = [directory stringByAppendingPathComponent: [@"document." stringByAppendingString: extension]];
        [[NSData data] writeToFile: document atomically: YES];
        expect([workspace openFile: document withApplication: name] && samePath(ran(mark, 200), document),
               "openFile:withApplication: by name gives it the document");

        // An application that is only in the current folder is not found by its name
        NSString *decoyName = [@"Decoy" stringByAppendingString: suffix];
        makeApplication(directory, decoyName, decoyMark, nil);
        expect([files changeCurrentDirectoryPath: directory], "enter the folder");
        expect(![workspace launchApplication: [decoyName stringByAppendingString: @".app"]],
               "no launch from the current folder");
        expect(![workspace openFile: document withApplication: [decoyName stringByAppendingString: @".app"]],
               "no opening with an application of the current folder");
        expect(ran(decoyMark, 60) == nil, "nothing was launched");

        // Bundle identifier
        NSString *identifier = [[NSBundle bundleWithPath: app] bundleIdentifier];
        expect(samePath([workspace absolutePathForAppBundleWithIdentifier: identifier], app), "a bundle identifier");
        expect([workspace absolutePathForAppBundleWithIdentifier: [identifier stringByAppendingString: @".none"]] == nil,
               "an unknown identifier");
        expect([workspace absolutePathForAppBundleWithIdentifier: @""] == nil, "an empty identifier");

        // File information
        NSString *opener = nil, *type = nil;
        expect([workspace getInfoForFile: app application: &opener type: &type] && samePath(opener, app) &&
                       [type isEqualToString: NSApplicationFileType], "information on an application");
        expect([workspace getInfoForFile: document application: &opener type: &type] && samePath(opener, app) &&
                       [type isEqualToString: extension], "information on a document");
        expect([workspace getInfoForFile: directory application: NULL type: &type] &&
                       [type isEqualToString: NSDirectoryFileType], "information on a folder");
        expect([workspace getInfoForFile: @"/" application: NULL type: &type] &&
                       [type isEqualToString: NSFilesystemFileType], "information on a mount point");
        expect(![workspace getInfoForFile: [document stringByAppendingString: @".none"] application: NULL type: NULL],
               "no information on a missing file");
        expect(![workspace getInfoForFile: [document lastPathComponent] application: NULL type: NULL],
               "no information for a relative path");

        // Running applications
        NSRunningApplication *running = [workspace launchApplicationAtURL: [NSURL fileURLWithPath: waiter]
                                                                  options: NSWorkspaceLaunchWithoutActivation
                                                            configuration: [NSDictionary dictionary]
                                                                    error: NULL];
        pid_t pid = [running processIdentifier];
        expect(pid > 0, "launch the waiting application");
        NSDictionary *entry = nil;
        for (int i = 0; i < 300 && entry == nil && pid > 0; i++) {
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
            for (NSDictionary *each in [workspace launchedApplications])
                if ([[each objectForKey: @"NSApplicationProcessIdentifier"] intValue] == pid)
                    entry = each;
        }
        expect(entry != nil, "launchedApplications lists it");
        expect(samePath([entry objectForKey: @"NSApplicationPath"], waiter), "its path");
        expect([[entry objectForKey: @"NSApplicationName"] isEqualToString: waiterName], "its name");
        expect([[entry objectForKey: @"NSApplicationBundleIdentifier"]
                       isEqualToString: [[NSBundle bundleWithPath: waiter] bundleIdentifier]], "its identifier");
        NSRunningApplication *front = [workspace frontmostApplication];
        expect([[[workspace activeApplication] objectForKey: @"NSApplicationProcessIdentifier"] intValue] ==
                       (front != nil ? [front processIdentifier] : 0), "activeApplication is the front application");
        if (pid > 0)
            kill(pid, SIGKILL);

        [files changeCurrentDirectoryPath: @"/"];
        if (failures == 0) {
            [files removeItemAtPath: directory error: NULL];
            printf("PASS\n");
        }
    }
    return failures == 0 ? 0 : 1;
}
