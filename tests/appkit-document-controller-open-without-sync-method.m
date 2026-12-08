// Copyright (C) 2026 Lubos Dolezel
//
// The document controller's open entry points do not call the deprecated synchronous
// -openDocumentWithContentsOfURL:display:error: unless a subclass overrides only that one.
//
// Documented: https://developer.apple.com/documentation/appkit/nsdocumentcontroller/opendocument(withcontentsof:display:completionhandler:)
// Special Considerations: "For backward binary compatibility with OS X v10.6 and earlier, the default implementation of this
// method calls [self openDocumentWithContentsOfURL:display:error:] if that method or the even older
// openDocumentWithContentsOfFile:display: method is overridden and this one is not, instead of calling
// makeDocument(withContentsOf:ofType:) and all the rest."
// So, for a controller that overrides the completion-handler method too:
//   - the completion-handler method opens the file without calling the synchronous method;
//   - a file named in the process arguments is opened by an application that declares document types, also without it
//     (the launch order is documented: -application:openFile: comes before -applicationDidFinishLaunching:);
//   - -application:openFile: answers YES for a file that opened, NO for one that did not.
// And for a controller that overrides only the synchronous method (or only -openDocumentWithContentsOfFile:display:), the
// completion-handler method calls it.
// Note: -application:openFile: and argument launches open through the completion-handler method (the helper answers
// YES while an async open is still pending, so that the caller does not treat an in-flight open as failed).
// Darling only: the default completion-handler method calls its handler before it returns, which the case checks
// below rely on; macOS 26.7.3 calls the handler on a later turn of the run loop, and its document controller does not
// answer -application:openFile:. The documented rule about the legacy synchronous methods is the same on both
// (checked there: an override of only the synchronous method or of the 10.3 method is called, an override of the
// completion-handler method too is not subject to it).
//
// The test starts itself once per case from a copy of itself placed in a temporary application bundle with a document
// type, and prints PASS when every child agrees. Needs a display connection.
#import <AppKit/AppKit.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <mach-o/dyld.h>

extern char **environ;

static int documentsRead;   // ProbeDocument instances that read a file
static int syncCalls;       // calls of the synchronous method on the controller under test
static int errorsPresented; // -presentError: of the controller

@interface ProbeDocument : NSDocument {
    NSData *_loadedData;
}
- (NSData *) loadedData;
@end

@implementation ProbeDocument
- (void) dealloc {
    [_loadedData release];
    [super dealloc];
}
- (NSData *) loadedData {
    return _loadedData;
}
- (BOOL) readFromURL: (NSURL *) url ofType: (NSString *) type error: (NSError **) outError {
    NSData *data = [NSData dataWithContentsOfURL: url options: 0 error: outError];
    if (data == nil)
        return NO;
    [_loadedData autorelease];
    _loadedData = [data retain];
    documentsRead++;
    return YES;
}
- (void) makeWindowControllers {
}
- (void) showWindows {
}
@end

// Every file has the one type and its one document class, so neither the lookup of content types nor the registry of the
// bundle's document types is involved.
@interface BaseController : NSDocumentController
@end

@implementation BaseController
- (NSString *) typeForContentsOfURL: (NSURL *) url error: (NSError **) error {
    return @"Probe Text";
}
- (Class) documentClassForType: (NSString *) type {
    return [ProbeDocument class];
}
- (BOOL) presentError: (NSError *) error {
    errorsPresented++;
    return YES;
}
@end

// Overrides both open methods, as an application that has ported to the completion-handler method does; the
// synchronous override is the one the application refuses to be called through.
@interface StrictController : BaseController
@end

@implementation StrictController
- (id) openDocumentWithContentsOfURL: (NSURL *) url display: (BOOL) display error: (NSError **) error {
    syncCalls++;
    return [super openDocumentWithContentsOfURL: url display: display error: error];
}
- (void) openDocumentWithContentsOfURL: (NSURL *) url
                               display: (BOOL) display
                     completionHandler: (void (^)(NSDocument *, BOOL, NSError *)) handler {
    [super openDocumentWithContentsOfURL: url display: display completionHandler: handler];
}
@end

// Overrides only the synchronous method, as a program written for Mac OS X 10.6 does.
@interface LegacyController : BaseController
@end

@implementation LegacyController
- (id) openDocumentWithContentsOfURL: (NSURL *) url display: (BOOL) display error: (NSError **) error {
    syncCalls++;
    return [super openDocumentWithContentsOfURL: url display: display error: error];
}
@end

@interface NoUntitledDelegate : NSObject <NSApplicationDelegate>
@end

@implementation NoUntitledDelegate
- (BOOL) applicationShouldOpenUntitledFile: (NSApplication *) app {
    return NO;
}
@end

// Overrides only the Mac OS 10.3 method, which the documentation puts in the same legacy rule.
static int fileCalls;
@interface FileController : BaseController
@end

@implementation FileController
- (id) openDocumentWithContentsOfFile: (NSString *) path display: (BOOL) display {
    fileCalls++;
    NSDocument *document = [[[ProbeDocument alloc] init] autorelease];
    [self addDocument: document];
    documentsRead++;
    return document;
}
@end

// The same, with the completion-handler method overridden too: that method is then not subject to the legacy rule.
@interface FileStrictController : FileController
@end

@implementation FileStrictController
- (void) openDocumentWithContentsOfURL: (NSURL *) url
                               display: (BOOL) display
                     completionHandler: (void (^)(NSDocument *, BOOL, NSError *)) handler {
    [super openDocumentWithContentsOfURL: url display: display completionHandler: handler];
}
@end

// Calls its handler on a later turn of the run loop, as an override that opens in the background does.
// Inherits StrictController's synchronous-method counter so syncCalls == 0 remains falsifiable.
@interface AsyncController : StrictController
@end

@implementation AsyncController
- (void) openDocumentWithContentsOfURL: (NSURL *) url
                               display: (BOOL) display
                     completionHandler: (void (^)(NSDocument *, BOOL, NSError *)) handler {
    void (^copy)(NSDocument *, BOOL, NSError *) = [handler copy];
    // Not a main-queue block: a run loop spun by the checking code does not drain the main queue while it runs inside it.
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{
      [super openDocumentWithContentsOfURL: url display: display completionHandler: copy];
      [copy release];
    });
}
@end

static int failCase(const char *what) {
    fprintf(stderr, "FAIL: %s (documents read %d, synchronous calls %d, errors presented %d)\n", what, documentsRead,
            syncCalls, errorsPresented);
    return 1;
}

static int checkCase(const char *kind, NSString *file1, NSString *file2) {
    NSDocumentController *controller = [NSDocumentController sharedDocumentController];
    NSData *expected1 = [@"hello" dataUsingEncoding: NSUTF8StringEncoding];
    NSData *expected2 = [@"world" dataUsingEncoding: NSUTF8StringEncoding];
    if (strcmp(kind, "argv") == 0) {
        // Argument launch: the application opens file1 itself.
        if ([[controller documents] count] != 1 || documentsRead != 1)
            return failCase("the file in the process arguments was not opened as one document");
        if (![[[[controller documents] objectAtIndex: 0] loadedData] isEqualToData: expected1])
            return failCase("the argument document did not read the file contents");
        if (syncCalls != 0)
            return failCase("the argument launch called the synchronous method");
        return 0;
    }
    if (strcmp(kind, "async") == 0) {
        // The result is still pending when application:openFile: returns: the file is taken as opened.
        if (![controller application: NSApp openFile: file1] || documentsRead != 0)
            return failCase("application:openFile: did not answer YES for an open that is still pending");
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
        if (documentsRead != 1 || syncCalls != 0 || [[controller documents] count] != 1)
            return failCase("the pending open did not finish");
        if (![[[[controller documents] objectAtIndex: 0] loadedData] isEqualToData: expected1])
            return failCase("the pending open did not read the file contents");
        [controller application: NSApp openFile: @"/nonexistent/argdoc-open"];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
        return documentsRead == 1 && errorsPresented == 1 ? 0 : failCase("the failure of the pending open was not presented once");
    }
    __block NSDocument *got = nil;
    __block NSError *gotError = nil;
    __block int handlerCalls = 0;
    [controller openDocumentWithContentsOfURL: [NSURL fileURLWithPath: file1]
                                      display: NO
                            completionHandler: ^(NSDocument *document, BOOL wasOpen, NSError *error) {
                              got = document;
                              gotError = [error retain];
                              handlerCalls++;
                            }];
    [gotError autorelease];
    if (handlerCalls != 1 || got == nil || gotError != nil || documentsRead != 1)
        return failCase("the completion-handler method did not open the file");
    if (strcmp(kind, "file") != 0 && ![[(ProbeDocument *) got loadedData] isEqualToData: expected1])
        return failCase("the completion-handler method did not read the file contents");
    if (strcmp(kind, "legacy") == 0)
        return syncCalls == 1 ? 0 : failCase("the synchronous override of a legacy controller was not called once");
    if (strcmp(kind, "file") == 0)
        return fileCalls == 1 ? 0 : failCase("the 10.3 override of a legacy controller was not called once");
    if (strcmp(kind, "filestrict") == 0)
        return fileCalls == 0 && documentsRead == 1 ? 0 : failCase("the 10.3 override was called although the completion-handler method is overridden");
    if (syncCalls != 0)
        return failCase("the completion-handler method called the synchronous method");
    if (![controller application: NSApp openFile: file2])
        return failCase("application:openFile: answered NO for a file that opens");
    if (documentsRead != 2 || syncCalls != 0 || [[controller documents] count] != 2)
        return failCase("application:openFile: did not open the second file without the synchronous method");
    if (![[[[controller documents] objectAtIndex: 1] loadedData] isEqualToData: expected2])
        return failCase("application:openFile: did not read the second file contents");
    if ([controller application: NSApp openFile: @"/nonexistent/argdoc-open"] || errorsPresented != 1 || documentsRead != 2)
        return failCase("application:openFile: did not answer NO and present the error for a missing file");
    __block NSDocument *missingDoc = nil;
    __block NSError *missingError = nil;
    [controller openDocumentWithContentsOfURL: [NSURL fileURLWithPath: @"/nonexistent/argdoc-open-2"]
                                      display: NO
                            completionHandler: ^(NSDocument *document, BOOL wasOpen, NSError *error) {
                              missingDoc = document;
                              missingError = [error retain];
                            }];
    [missingError autorelease];
    if (missingDoc != nil || missingError == nil || documentsRead != 2)
        return failCase("the completion-handler method did not report an error for a missing file");
    if (syncCalls != 0)
        return failCase("a failed open called the synchronous method");
    return 0;
}

static int child(void) {
    alarm(60);
    @autoreleasepool {
        const char *kind = getenv("DOCOPEN_KIND");
        NSString *file1 = [NSString stringWithUTF8String: getenv("DOCOPEN_FILE1")];
        NSString *file2 = [NSString stringWithUTF8String: getenv("DOCOPEN_FILE2")];
        // The first instance becomes the shared controller.
        if (strcmp(kind, "legacy") == 0)
            [[LegacyController alloc] init];
        else if (strcmp(kind, "file") == 0)
            [[FileController alloc] init];
        else if (strcmp(kind, "filestrict") == 0)
            [[FileStrictController alloc] init];
        else if (strcmp(kind, "async") == 0)
            [[AsyncController alloc] init];
        else
            [[StrictController alloc] init];
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyAccessory];
        static id delegate;
        delegate = [[NoUntitledDelegate alloc] init];
        [app setDelegate: delegate];
        [[NSNotificationCenter defaultCenter]
                addObserverForName: NSApplicationDidFinishLaunchingNotification
                            object: nil
                             queue: nil
                        usingBlock: ^(NSNotification *n) {
                          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
                            _exit(checkCase(kind, file1, file2));
                          });
                        }];
        [app run];
    }
    return 1;
}

static int spawnChild(const char *exe, const char *kind, NSString *file1, NSString *file2, BOOL withArgument) {
    setenv("DOCOPEN_KIND", kind, 1);
    setenv("DOCOPEN_FILE1", [file1 UTF8String], 1);
    setenv("DOCOPEN_FILE2", [file2 UTF8String], 1);
    char *childArgv[3] = {(char *) exe, withArgument ? (char *) [file1 UTF8String] : NULL, NULL};
    pid_t pid;
    if (posix_spawn(&pid, exe, NULL, NULL, childArgv, environ) != 0) {
        fprintf(stderr, "FAIL: cannot start %s\n", exe);
        return 1;
    }
    int status = 0;
    waitpid(pid, &status, 0);
    if (WIFSIGNALED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "FAIL: case %s status %d\n", kind, status);
        return 1;
    }
    return 0;
}

int main(int argc, char **argv) {
    if (getenv("DOCOPEN_KIND") != NULL)
        return child();

    int failures = 0;
    @autoreleasepool {
        char path[4096];
        uint32_t size = sizeof path;
        if (_NSGetExecutablePath(path, &size) != 0)
            return 1;
        char tmpl[] = "/tmp/docopen.XXXXXX";
        if (mkdtemp(tmpl) == NULL)
            return 1;
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *dir = [NSString stringWithUTF8String: tmpl];
        NSString *file1 = [dir stringByAppendingPathComponent: @"one.txt"];
        NSString *file2 = [dir stringByAppendingPathComponent: @"two.txt"];
        [@"hello" writeToFile: file1 atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [@"world" writeToFile: file2 atomically: NO encoding: NSUTF8StringEncoding error: NULL];

        NSString *macos = [dir stringByAppendingPathComponent: @"Probe.app/Contents/MacOS"];
        [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
        NSString *copy = [macos stringByAppendingPathComponent: @"probe"];
        [fm copyItemAtPath: [NSString stringWithUTF8String: path] toPath: copy error: NULL];
        NSDictionary *type = [NSDictionary dictionaryWithObjectsAndKeys:
                @"Probe Text", @"CFBundleTypeName", @"Editor", @"CFBundleTypeRole",
                [NSArray arrayWithObject: @"public.plain-text"], @"LSItemContentTypes",
                @"ProbeDocument", @"NSDocumentClass", nil];
        NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
                @"probe", @"CFBundleExecutable", @"test.docopen.probe", @"CFBundleIdentifier",
                @"probe", @"CFBundleName", @"APPL", @"CFBundlePackageType", @"1", @"CFBundleVersion",
                @"NSApplication", @"NSPrincipalClass", [NSArray arrayWithObject: type], @"CFBundleDocumentTypes", nil];
        [info writeToFile: [dir stringByAppendingPathComponent: @"Probe.app/Contents/Info.plist"] atomically: NO];

        const char *exe = [copy UTF8String];
        failures += spawnChild(exe, "argv", file1, file2, YES);
        failures += spawnChild(exe, "direct", file1, file2, NO);
        failures += spawnChild(exe, "legacy", file1, file2, NO);
        failures += spawnChild(exe, "file", file1, file2, NO);
        failures += spawnChild(exe, "filestrict", file1, file2, NO);
        failures += spawnChild(exe, "async", file1, file2, NO);
        [fm removeItemAtPath: dir error: NULL];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
