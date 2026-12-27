// Copyright (C) 2026 Darling contributors
// appkit-launch-own-event-handlers: an application that handles the event it is launched with itself (documents, a URL
// or open-application) finishes launching once its handler returned: applicationDidFinishLaunching: follows within 3 s,
// NSApplicationLaunchIsDefaultLaunchKey tells whether the event was open-application, and no untitled document is asked
// for. A pre-dispatch handler of the program sees the event and stays installed.
// The program copies its own executable into a throw-away application bundle, which records its callbacks in log.txt
// next to the bundle. Run with no arguments. Prints "FAIL: ..." for each check that does not hold and exits 1 if any
// did. Link with -framework AppKit -framework CoreServices. Also passes on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <CoreServices/CoreServices.h>
#include <mach-o/dyld.h>
#include <stdlib.h>
#include <unistd.h>

#define BUNDLE_ID "org.darlinghq.test.launch-own-event-handlers"

static int failures;

static void expect(BOOL ok, NSString *what) {
    if (!ok) {
        printf("FAIL: %s\n", [what UTF8String]);
        failures++;
    }
}

static void record(NSString *line) {
    NSString *directory = [[[NSBundle mainBundle] bundlePath] stringByDeletingLastPathComponent];
    FILE *file = fopen([[directory stringByAppendingPathComponent: @"log.txt"] fileSystemRepresentation], "a");

    fprintf(file, "%s\n", [line UTF8String]);
    fclose(file);
}

static OSErr preDispatch(const AppleEvent *event, AppleEvent *reply, SRefCon refcon) {
    record(@"pre-dispatch");
    return errAEEventNotHandled;
}

@interface Recorder : NSObject <NSApplicationDelegate> {
    CFAbsoluteTime _start;
}
@end

@implementation Recorder
- (void) handleEvent: (NSAppleEventDescriptor *) event withReplyEvent: (NSAppleEventDescriptor *) reply {
    AEEventID eventID = [event eventID];

    record(eventID == kAEGetURL ? @"URL" : eventID == kAEOpenDocuments ? @"documents" : @"open");
}

- (void) applicationWillFinishLaunching: (NSNotification *) notification {
    NSAppleEventManager *manager = [NSAppleEventManager sharedAppleEventManager];
    SEL selector = @selector(handleEvent:withReplyEvent:);

    [manager setEventHandler: self andSelector: selector forEventClass: kInternetEventClass andEventID: kAEGetURL];
    [manager setEventHandler: self andSelector: selector forEventClass: kCoreEventClass andEventID: kAEOpenDocuments];
    [manager setEventHandler: self andSelector: selector forEventClass: kCoreEventClass andEventID: kAEOpenApplication];
    AEInstallSpecialHandler(keyPreDispatch, preDispatch, false);
    _start = CFAbsoluteTimeGetCurrent();
    record(@"will-finish");
}

- (void) applicationDidFinishLaunching: (NSNotification *) notification {
    AEEventHandlerUPP handler = NULL;

    AEGetSpecialHandler(keyPreDispatch, &handler, false);
    record([NSString stringWithFormat: @"did-finish default=%d late=%d pre-dispatch-kept=%d",
            [[[notification userInfo] objectForKey: NSApplicationLaunchIsDefaultLaunchKey] boolValue],
            CFAbsoluteTimeGetCurrent() - _start > 3, handler == preDispatch]);
    exit(0);
}

- (BOOL) applicationShouldOpenUntitledFile: (NSApplication *) application {
    record(@"untitled");
    return NO;
}
@end

static void expectLaunch(NSString *directory, NSString *name, NSAppleEventDescriptor *event, int isDefault) {
    NSString *log = [directory stringByAppendingPathComponent: @"log.txt"], *text = nil;
    NSString *expected = [NSString stringWithFormat:
            @"will-finish\npre-dispatch\n%@\ndid-finish default=%d late=0 pre-dispatch-kept=1\n", name, isDefault];
    FSRef application;

    [[NSFileManager defaultManager] removeItemAtPath: log error: NULL];
    FSPathMakeRef((const UInt8 *) [[directory stringByAppendingPathComponent: @"Own.app"] fileSystemRepresentation],
                  &application, NULL);
    LSApplicationParameters parameters = {
        .flags = kLSLaunchNewInstance | kLSLaunchDontSwitch | kLSLaunchDontAddToRecents,
        .application = &application,
        .initialEvent = (AppleEvent *) [event aeDesc],
    };
    expect(LSOpenApplication(&parameters, NULL) == noErr, [name stringByAppendingString: @": the launch failed"]);
    for (int i = 0; i < 80 && [text rangeOfString: @"did-finish"].length == 0; i++) {
        usleep(100000);
        text = [NSString stringWithContentsOfFile: log encoding: NSUTF8StringEncoding error: NULL];
        if (text == nil)
            text = @"";
    }
    expect([text isEqualToString: expected], [NSString stringWithFormat: @"%@: got\n%@", name, text]);
}

static NSAppleEventDescriptor *event(AEEventClass eventClass, AEEventID eventID, NSAppleEventDescriptor *object) {
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass: eventClass
                                                                             eventID: eventID
                                                                    targetDescriptor: nil
                                                                            returnID: kAutoGenerateReturnID
                                                                       transactionID: kAnyTransactionID];
    [event setParamDescriptor: object forKeyword: keyDirectObject];
    return event;
}

int main(void) {
    @autoreleasepool {
        if ([[[NSBundle mainBundle] bundlePath] hasSuffix: @".app"]) {
            alarm(20);
            [[NSApplication sharedApplication] setDelegate: [[Recorder alloc] init]];
            [NSApp run];
            return 0;
        }

        char path[PATH_MAX], executable[PATH_MAX];
        uint32_t size = sizeof(executable);
        const char *temporary = getenv("TMPDIR");
        snprintf(path, sizeof(path), "%s/launch-own-handlers.XXXXXX", temporary != NULL ? temporary : "/tmp");
        if (_NSGetExecutablePath(executable, &size) != 0 || mkdtemp(path) == NULL)
            return 2;
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *directory = [NSString stringWithUTF8String: path];
        NSString *contents = [directory stringByAppendingPathComponent: @"Own.app/Contents"];
        [files createDirectoryAtPath: [contents stringByAppendingPathComponent: @"MacOS"]
                withIntermediateDirectories: YES attributes: nil error: NULL];
        [files copyItemAtPath: [NSString stringWithUTF8String: executable]
                       toPath: [contents stringByAppendingPathComponent: @"MacOS/Own"] error: NULL];
        [[NSDictionary dictionaryWithObjectsAndKeys: @"Own", @"CFBundleExecutable", @BUNDLE_ID, @"CFBundleIdentifier",
                @"APPL", @"CFBundlePackageType", [NSNumber numberWithBool: YES], @"LSUIElement", nil]
                writeToFile: [contents stringByAppendingPathComponent: @"Info.plist"] atomically: YES];

        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        [list insertDescriptor: [NSAppleEventDescriptor descriptorWithDescriptorType: typeFileURL
                data: [@"file:///etc/hosts" dataUsingEncoding: NSUTF8StringEncoding]] atIndex: 1];
        expectLaunch(directory, @"documents", event(kCoreEventClass, kAEOpenDocuments, list), 0);
        expectLaunch(directory, @"URL", event(kInternetEventClass, kAEGetURL,
                [NSAppleEventDescriptor descriptorWithString: @"darlingtest://url"]), 0);
        expectLaunch(directory, @"open", nil, 1);
        [files removeItemAtPath: directory error: NULL];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
