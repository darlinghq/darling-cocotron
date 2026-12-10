// Copyright (C) 2026 Lubos Dolezel
//
// An application bundle whose executable is run directly (not opened through LaunchServices) is
// registered with LaunchServices when it creates NSApp, as observed on macOS 26.7.3 (see the QUIRK
// comment at registerApplicationBundle in NSApplication.m). Its exported package type is then a
// package for every process: NSURLIsPackageKey and -[NSWorkspace isFilePackageAtPath:] are true for
// a directory with its extension, and an open panel in another application offers that directory as
// a file to open instead of navigating into it.
//
// The program builds a throw-away app bundle from its own executable, exporting a type that conforms
// to com.apple.package with a new extension each run, runs the bundle's executable, and checks from
// its own process (which declares nothing). Needs a display (X11 or Wayland). Run with no arguments.
#import <AppKit/AppKit.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#define ID_PREFIX @"org.darlinghq.test.appkitlaunchreg."

static int failures = 0;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("FAIL line %d: %s\n", __LINE__, (msg));                     \
            failures++;                                                        \
        } else                                                                 \
            printf("ok   %s\n", (msg));                                        \
    } while (0)

@interface _NSSavePanelNavigation : NSObject
+ (_NSSavePanelNavigation *) navigationForPanel: (NSSavePanel *) panel;
- (NSURL *) selectedFolderToOpen;
@end

@interface NSSavePanel (TestAccess)
- (IBAction) _selectFile: (id) sender;
@end

static BOOL IsPackage(NSString *path) {
    NSURL *url = [NSURL fileURLWithPath: path isDirectory: YES];
    NSNumber *value = nil;
    return [url getResourceValue: &value forKey: NSURLIsPackageKey error: NULL] && [value boolValue];
}

// A registration made by another process is seen after a moment: asks for up to 5 seconds.
static BOOL BecomesPackage(NSString *path) {
    for (int i = 0; i < 50; i++) {
        if (IsPackage(path))
            return YES;
        usleep(100000);
    }
    return NO;
}

static void SpinRunLoop(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSOutlineView *FindOutlineView(NSView *root) {
    if ([root isKindOfClass: [NSOutlineView class]])
        return (NSOutlineView *) root;
    for (NSView *sub in [root subviews]) {
        NSOutlineView *found = FindOutlineView(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSInteger RowNamed(NSOutlineView *list, NSString *name) {
    for (NSInteger i = 0; i < [list numberOfRows]; i++)
        if ([[[list itemAtRow: i] lastPathComponent] isEqualToString: name])
            return i;
    return -1;
}

static NSString *MakeBundle(NSString *root, NSString *bundleID, NSString *extension, NSString *exe) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *app = [root stringByAppendingPathComponent: @"Declarer.app"];
    NSString *macos = [app stringByAppendingPathComponent: @"Contents/MacOS"];
    [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm copyItemAtPath: exe toPath: [macos stringByAppendingPathComponent: @"Declarer"] error: NULL];

    NSDictionary *tags = [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: extension]
                                                     forKey: @"public.filename-extension"];
    NSDictionary *type = [NSDictionary dictionaryWithObjectsAndKeys:
            [bundleID stringByAppendingString: @".package"], @"UTTypeIdentifier",
            [NSArray arrayWithObject: @"com.apple.package"], @"UTTypeConformsTo",
            @"Test package", @"UTTypeDescription",
            tags, @"UTTypeTagSpecification", nil];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            bundleID, @"CFBundleIdentifier",
            @"Declarer", @"CFBundleName",
            @"Declarer", @"CFBundleExecutable",
            @"APPL", @"CFBundlePackageType",
            @"1", @"CFBundleVersion",
            [NSNumber numberWithBool: YES], @"LSUIElement",
            [NSArray arrayWithObject: type], @"UTExportedTypeDeclarations", nil];
    [info writeToFile: [app stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return app;
}

static void RunDirectly(NSString *app) {
    NSString *exe = [app stringByAppendingPathComponent: @"Contents/MacOS/Declarer"];
    char *argv[] = {(char *) [exe fileSystemRepresentation], NULL};
    pid_t pid;
    int status;
    if (posix_spawn(&pid, argv[0], NULL, NULL, argv, environ) == 0)
        waitpid(pid, &status, 0);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    // The declaring application: it only starts.
    if ([[[NSBundle mainBundle] bundleIdentifier] hasPrefix: ID_PREFIX]) {
        [NSApplication sharedApplication];
        [pool drain];
        return 0;
    }

    char path[4096];
    uint32_t len = sizeof(path);
    _NSGetExecutablePath(path, &len);
    NSString *exe = [[NSString stringWithUTF8String: path] stringByResolvingSymlinksInPath];
    char tmpl[] = "/tmp/appkitlaunchreg.XXXXXX";
    NSString *root = [NSString stringWithUTF8String: mkdtemp(tmpl)];
    chmod(tmpl, 0755);

    NSString *extension = [NSString stringWithFormat: @"alr%08x", arc4random()];
    NSString *bundleID = [ID_PREFIX stringByAppendingString: extension];
    NSString *pkgName = [@"Sample." stringByAppendingString: extension];
    NSString *pkg = [root stringByAppendingPathComponent: pkgName];
    NSString *folder = [root stringByAppendingPathComponent: @"Folder"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath: pkg withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    NSString *app = MakeBundle(root, bundleID, extension, exe);

    CHECK(!IsPackage(pkg), "not a package before the declaring application ran");
    RunDirectly(app);
    CHECK(BecomesPackage(pkg), "NSURLIsPackageKey is true after the declaring application ran");

    [NSApplication sharedApplication];
    CHECK([[NSWorkspace sharedWorkspace] isFilePackageAtPath: pkg], "NSWorkspace isFilePackageAtPath: is true");
    CHECK(![[NSWorkspace sharedWorkspace] isFilePackageAtPath: folder], "a plain folder is no package");

    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setDirectoryURL: [NSURL fileURLWithPath: root isDirectory: YES]];
    [panel setCanChooseFiles: YES];
    [panel setCanChooseDirectories: NO];
    __block NSInteger result = -1;
    [panel beginWithCompletionHandler: ^(NSModalResponse r) {
        result = r;
    }];
    SpinRunLoop(0.5);

    NSOutlineView *list = FindOutlineView([panel contentView]);
    _NSSavePanelNavigation *nav = [_NSSavePanelNavigation navigationForPanel: panel];
    NSInteger pkgRow = list != nil ? RowNamed(list, pkgName) : -1;
    NSInteger folderRow = list != nil ? RowNamed(list, @"Folder") : -1;
    CHECK(nav != nil && pkgRow >= 0 && folderRow >= 0, "the panel lists the package and the folder");
    if (nav != nil && pkgRow >= 0 && folderRow >= 0) {
        [list selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger) folderRow] byExtendingSelection: NO];
        CHECK([[[nav selectedFolderToOpen] path] isEqualToString: folder], "a selected folder is opened as a folder");
        [list selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger) pkgRow] byExtendingSelection: NO];
        CHECK([nav selectedFolderToOpen] == nil, "a selected package is not opened as a folder");
        [panel _selectFile: nil];
        SpinRunLoop(0.3);
        CHECK(result == NSModalResponseOK, "Open chooses the package");
        CHECK([[[[panel URL] path] stringByStandardizingPath] isEqualToString: [pkg stringByStandardizingPath]],
              "the panel's URL is the package");
    }
    if (result == -1)
        [panel cancel: nil];

    [fm removeItemAtPath: root error: NULL];
    printf(failures ? "FAILED (%d)\n" : "PASS\n", failures);
    [pool drain];
    return failures != 0;
}
