// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreServices
// Copyright (C) 2026 Darling contributors
// The Apple event of an NSWorkspaceOpenConfiguration reaches the application, with all its parameters: a new process
// gets it as its first and only event, before applicationDidFinishLaunching:, together with the arguments and the
// environment of the configuration; one that is running gets it in place of a reopen event; items to open follow it.
// The older launchApplicationAtURL:options:configuration:error: takes the event as well.
// The program copies itself into an .app bundle without a Dock icon, which records what it receives. Prints PASS on
// success. Also passes on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <CoreServices/CoreServices.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static const NSUInteger kLargeSize = 1 << 20;

static int failures;

static void expect(BOOL condition, NSString *what) {
    if (!condition) {
        printf("FAIL: %s\n", [what UTF8String]);
        failures++;
    }
}

// --- the application ---

static NSString *logPath;

static void record(NSString *line) {
    FILE *file = fopen([logPath fileSystemRepresentation], "a");
    fprintf(file, "%s\n", [line UTF8String]);
    fclose(file);
}

static NSString *code(OSType type) {
    return [NSString stringWithFormat: @"%c%c%c%c", (int) (type >> 24 & 255), (int) (type >> 16 & 255),
                                       (int) (type >> 8 & 255), (int) (type & 255)];
}

static NSMutableData *largeData(void) {
    NSMutableData *data = [NSMutableData dataWithLength: kLargeSize];
    unsigned char *bytes = [data mutableBytes];
    for (NSUInteger i = 0; i < kLargeSize; i++)
        bytes[i] = i * 31 >> 3;
    return data;
}

// Sees every event that arrives, whoever handles it. Documents are recorded when the delegate gets them.
static OSErr receive(const AppleEvent *received, AppleEvent *reply, SRefCon refcon) {
    @autoreleasepool {
        AppleEvent copy;
        if (AEDuplicateDesc(received, &copy) != noErr)
            return errAEEventNotHandled;
        NSAppleEventDescriptor *event = [[[NSAppleEventDescriptor alloc] initWithAEDescNoCopy: &copy] autorelease];
        NSAppleEventDescriptor *fields = [event paramDescriptorForKeyword: 'Rec '];
        NSMutableString *line = [NSMutableString stringWithFormat: @"%@/%@", code([event eventClass]), code([event eventID])];

        if ([event eventID] == kAEOpenDocuments)
            return errAEEventNotHandled;
        if ([event eventID] == kAEReopenApplication)
            [line appendFormat: @" %@", [[event paramDescriptorForKeyword: keyDirectObject] stringValue]];
        if ([[[event paramDescriptorForKeyword: 'Big '] data] isEqualToData: largeData()])
            [line appendString: @" large"];
        if ([fields descriptorType] == typeAERecord)
            [line appendFormat: @" record %d %@", (int) [[[fields descriptorForKeyword: 'List'] descriptorAtIndex: 2] int32Value],
                                code([[fields descriptorForKeyword: 'Type'] typeCodeValue])];
        record(line);
    }
    return errAEEventNotHandled;
}

@interface Receiver : NSObject <NSApplicationDelegate>
@end

@implementation Receiver
- (void) applicationDidFinishLaunching: (NSNotification *) notification {
    record([NSString stringWithFormat: @"did-finish default=%d",
            [[[notification userInfo] objectForKey: NSApplicationLaunchIsDefaultLaunchKey] boolValue]]);
}
- (BOOL) applicationShouldHandleReopen: (NSApplication *) application hasVisibleWindows: (BOOL) visible {
    return NO;
}
- (void) application: (NSApplication *) application openURLs: (NSArray<NSURL *> *) urls {
    record([[urls lastObject] lastPathComponent]);
}
@end

static int runAsApplication(void) {
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];

    alarm(25);
    record([NSString stringWithFormat: @"start %@ %s parent=%d",
            [[arguments subarrayWithRange: NSMakeRange(1, [arguments count] - 1)] componentsJoinedByString: @","],
            getenv("OPEN_EVENT_TEST") != NULL ? getenv("OPEN_EVENT_TEST") : "-", (int) getppid()]);
    AEInstallSpecialHandler(keyPreDispatch, receive, false);
    [[NSApplication sharedApplication] setDelegate: [[Receiver alloc] init]];
    [NSApp run];
    return 0;
}

// --- the test ---

static NSAppleEventDescriptor *reopenEvent(NSString *text) {
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass: kCoreEventClass
                                                                             eventID: kAEReopenApplication
                                                                    targetDescriptor: nil
                                                                            returnID: kAutoGenerateReturnID
                                                                       transactionID: kAnyTransactionID];
    [event setParamDescriptor: [NSAppleEventDescriptor descriptorWithString: text] forKeyword: keyDirectObject];
    return event;
}

static NSWorkspaceOpenConfiguration *configurationWithEvent(NSAppleEventDescriptor *event) {
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    [configuration setAppleEvent: event];
    [configuration setActivates: NO];
    [configuration setAddsToRecentItems: NO];
    return configuration;
}

// The process that was opened, 0 for none
static pid_t openWith(NSURL *application, NSArray *urls, NSWorkspaceOpenConfiguration *configuration, NSError **error) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block pid_t pid = 0;
    __block NSError *failure = nil;
    void (^handler)(NSRunningApplication *, NSError *) = ^(NSRunningApplication *opened, NSError *openError) {
        pid = [opened processIdentifier];
        failure = [openError retain];
        dispatch_semaphore_signal(done);
    };

    if (urls != nil)
        [[NSWorkspace sharedWorkspace] openURLs: urls withApplicationAtURL: application configuration: configuration
                              completionHandler: handler];
    else
        [[NSWorkspace sharedWorkspace] openApplicationAtURL: application configuration: configuration
                                          completionHandler: handler];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) != 0) {
        printf("FAIL: the completion handler did not run\n");
        exit(1);
    }
    if (error != NULL)
        *error = [failure autorelease];
    return pid;
}

// What the application recorded once it has been quiet for a second; the log starts anew
static NSString *takeLog(void) {
    NSString *text = @"", *last = nil;
    for (int i = 0; i < 12 && ![text isEqualToString: last]; i++) {
        last = [text length] > 0 ? text : nil;
        usleep(1000000);
        text = [NSString stringWithContentsOfFile: logPath encoding: NSUTF8StringEncoding error: NULL];
        if (text == nil)
            text = @"";
    }
    [[NSFileManager defaultManager] removeItemAtPath: logPath error: NULL];
    return text;
}

static void expectLog(NSString *expected, NSString *what) {
    NSString *text = takeLog();
    expect([text isEqualToString: expected], [NSString stringWithFormat: @"%@: got\n%@expected\n%@", what, text, expected]);
}

int main(void) {
    @autoreleasepool {
        logPath = [[[NSBundle mainBundle] objectForInfoDictionaryKey: @"OpenEventLog"] retain];
        if (logPath != nil)
            return runAsApplication();

        char path[PATH_MAX];
        const char *temporary = getenv("TMPDIR");
        snprintf(path, sizeof(path), "%s/open-apple-event.XXXXXX", temporary != NULL ? temporary : "/tmp");
        if (mkdtemp(path) == NULL)
            return 2;
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *directory = [NSString stringWithUTF8String: path];
        NSString *bundle = [directory stringByAppendingPathComponent: @"Receiver.app"];
        NSString *contents = [bundle stringByAppendingPathComponent: @"Contents"];
        logPath = [[directory stringByAppendingPathComponent: @"log.txt"] retain];
        [files createDirectoryAtPath: [contents stringByAppendingPathComponent: @"MacOS"]
                withIntermediateDirectories: YES attributes: nil error: NULL];
        [files copyItemAtPath: [[NSBundle mainBundle] executablePath]
                       toPath: [contents stringByAppendingPathComponent: @"MacOS/Receiver"] error: NULL];
        [[NSDictionary dictionaryWithObjectsAndKeys: @"Receiver", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType",
                @"org.darlinghq.test.open-apple-event", @"CFBundleIdentifier", logPath, @"OpenEventLog",
                [NSNumber numberWithBool: YES], @"LSUIElement", nil]
                writeToFile: [contents stringByAppendingPathComponent: @"Info.plist"] atomically: YES];
        NSURL *application = [NSURL fileURLWithPath: bundle isDirectory: YES];
        NSString *document = [directory stringByAppendingPathComponent: @"document.txt"];
        [@"x" writeToFile: document atomically: YES encoding: NSUTF8StringEncoding error: NULL];
        NSArray *documents = [NSArray arrayWithObject: [NSURL fileURLWithPath: document]];

        NSAppleEventDescriptor *event = reopenEvent(@"first"), *fields = [NSAppleEventDescriptor recordDescriptor];
        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        [list insertDescriptor: [NSAppleEventDescriptor descriptorWithString: @"x"] atIndex: 1];
        [list insertDescriptor: [NSAppleEventDescriptor descriptorWithInt32: 7] atIndex: 2];
        [fields setDescriptor: list forKeyword: 'List'];
        [fields setDescriptor: [NSAppleEventDescriptor descriptorWithTypeCode: 'abcd'] forKeyword: 'Type'];
        [event setParamDescriptor: fields forKeyword: 'Rec '];
        [event setParamDescriptor: [NSAppleEventDescriptor descriptorWithDescriptorType: 'bina' data: largeData()]
                       forKeyword: 'Big '];

        NSError *error = nil;
        NSWorkspaceOpenConfiguration *configuration = configurationWithEvent(event);
        [configuration setArguments: [NSArray arrayWithObjects: @"--one", @"two words", nil]];
        [configuration setEnvironment: [NSDictionary dictionaryWithObject: @"value" forKey: @"OPEN_EVENT_TEST"]];
        pid_t first = openWith(application, nil, configuration, &error);
        expect(first > 0 && error == nil, @"the launch gives the application and no error");
        expectLog(@"start --one,two words value parent=1\naevt/rapp first large record 7 abcd\ndid-finish default=0\n",
                  @"a launch");

        pid_t again = openWith(application, nil, configurationWithEvent(reopenEvent(@"second")), &error);
        expect(again == first && error == nil, @"an application that is running is used");
        expectLog(@"aevt/rapp second\n", @"an application that is running");

        openWith(application, documents, configurationWithEvent(reopenEvent(@"third")), &error);
        expectLog(@"aevt/rapp third\ndocument.txt\n", @"documents for an application that is running");

        configuration = configurationWithEvent(reopenEvent(@"fourth"));
        [configuration setCreatesNewApplicationInstance: YES];
        pid_t second = openWith(application, documents, configuration, &error);
        expect(second > 0 && second != first && error == nil, @"a new instance is another process");
        expectLog(@"start  - parent=1\naevt/rapp fourth\ndid-finish default=0\ndocument.txt\n",
                  @"a new instance with documents");
        if (first > 0)
            kill(first, SIGKILL);
        if (second > 0)
            kill(second, SIGKILL);
        sleep(1);

        NSRunningApplication *launched = [[NSWorkspace sharedWorkspace]
                launchApplicationAtURL: application
                               options: NSWorkspaceLaunchWithoutActivation | NSWorkspaceLaunchWithoutAddingToRecents
                         configuration: [NSDictionary dictionaryWithObject: reopenEvent(@"fifth")
                                                                    forKey: NSWorkspaceLaunchConfigurationAppleEvent]
                                 error: NULL];
        expectLog(@"start  - parent=1\naevt/rapp fifth\ndid-finish default=0\n", @"the older launch");
        if ([launched processIdentifier] > 0)
            kill([launched processIdentifier], SIGKILL);
        sleep(1);

        [files removeItemAtPath: [contents stringByAppendingPathComponent: @"MacOS/Receiver"] error: NULL];
        expect(openWith(application, nil, configurationWithEvent(reopenEvent(@"sixth")), &error) == 0 &&
                       [[error domain] isEqualToString: NSCocoaErrorDomain],
               @"an application without an executable gives an error and no application");
        [files removeItemAtPath: directory error: NULL];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
