// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int g_failures = 0;
static NSMutableArray *g_openedURLs = nil;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

@interface NSWorkspace (HelpTestCapture)
- (BOOL) _helpTest_openURL: (NSURL *) url;
@end

@implementation NSWorkspace (HelpTestCapture)
- (BOOL) _helpTest_openURL: (NSURL *) url {
    if (url != nil)
        [g_openedURLs addObject: url];
    return YES;
}
@end

@interface HelpModeObserver : NSObject {
    int _activateCount;
    int _deactivateCount;
    id _lastObject;
}
- (int) activateCount;
- (int) deactivateCount;
- (id) lastObject;
- (void) onActivate: (NSNotification *) note;
- (void) onDeactivate: (NSNotification *) note;
@end

@implementation HelpModeObserver
- (int) activateCount { return _activateCount; }
- (int) deactivateCount { return _deactivateCount; }
- (id) lastObject { return _lastObject; }
- (void) onActivate: (NSNotification *) note {
    _activateCount++;
    _lastObject = [note object];
}
- (void) onDeactivate: (NSNotification *) note {
    _deactivateCount++;
    _lastObject = [note object];
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSApplication *app = [NSApplication sharedApplication];
    NSHelpManager *hm = [NSHelpManager sharedHelpManager];
    check(hm != nil, "sharedHelpManager returns non-nil");

    // 1. Context help mode & notifications
    HelpModeObserver *obs = [[HelpModeObserver alloc] init];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver: obs selector: @selector(onActivate:) name: NSContextHelpModeDidActivateNotification object: nil];
    [nc addObserver: obs selector: @selector(onDeactivate:) name: NSContextHelpModeDidDeactivateNotification object: nil];

    check(![NSHelpManager isContextHelpModeActive], "context help mode starts inactive");
    [app activateContextHelpMode: nil];
    check([NSHelpManager isContextHelpModeActive], "activateContextHelpMode: sets active");
    check([obs activateCount] == 1 && [obs lastObject] == hm,
          "activate posts NSContextHelpModeDidActivateNotification once with sharedHelpManager");

    [NSHelpManager setContextHelpModeActive: YES];
    check([obs activateCount] == 1, "setting active when already active posts no duplicate");

    [NSHelpManager setContextHelpModeActive: NO];
    check(![NSHelpManager isContextHelpModeActive], "setContextHelpModeActive:NO clears active");
    check([obs deactivateCount] == 1 && [obs lastObject] == hm,
          "deactivate posts NSContextHelpModeDidDeactivateNotification once");

    [NSHelpManager setContextHelpModeActive: NO];
    check([obs deactivateCount] == 1, "setting inactive when already inactive posts no duplicate");

    [nc removeObserver: obs];
    [obs release];

    // 2. Context help storage, UAF safety, nil removal & showContextHelpForObject:locationHint:
    NSObject *target = [[NSObject alloc] init];
    NSMutableAttributedString *helpStr = [[NSMutableAttributedString alloc] initWithString: @"Original help text"];
    check([hm contextHelpForObject: nil] == nil, "contextHelpForObject:nil returns nil");
    check(![hm showContextHelpForObject: target locationHint: NSMakePoint(100, 100)],
          "showContextHelpForObject: returns NO when no help registered");

    [hm setContextHelp: helpStr forObject: target];
    [[helpStr mutableString] setString: @"Mutated"];
    NSAttributedString *stored = [hm contextHelpForObject: target];
    check([[stored string] isEqualToString: @"Original help text"], "setContextHelp: copies attributed string");

    check([hm showContextHelpForObject: target locationHint: NSMakePoint(120, 140)],
          "showContextHelpForObject: returns YES when help registered");

    // Returning retained+autoreleased value must stay alive after removal
    [hm removeContextHelpForObject: target];
    check([[stored string] isEqualToString: @"Original help text"],
          "contextHelpForObject: return value remains valid after removal");
    check([hm contextHelpForObject: target] == nil, "removeContextHelpForObject: clears entry");
    check(![hm showContextHelpForObject: target locationHint: NSMakePoint(120, 140)],
          "showContextHelpForObject: returns NO after removal");

    // setContextHelp:nil removes existing entry
    [hm setContextHelp: helpStr forObject: target];
    check([hm contextHelpForObject: target] != nil, "re-added context help");
    [hm setContextHelp: nil forObject: target];
    check([hm contextHelpForObject: target] == nil, "setContextHelp:nil removes entry");

    [helpStr release];
    [target release];

    // 3. Help book registration, openHelpAnchor:inBook:, findString:inBook:, showHelp:, NSBundle contextHelpForKey:
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmpRoot = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"darling-help-test-%d", (int) getpid()]];
    NSString *bundleDir = [tmpRoot stringByAppendingPathComponent: @"TestHelp.bundle"];
    NSString *contentsDir = [bundleDir stringByAppendingPathComponent: @"Contents"];
    NSString *resDir = [contentsDir stringByAppendingPathComponent: @"Resources"];
    NSString *bookDir = [resDir stringByAppendingPathComponent: @"TestBook.help"];
    NSString *bookResDir = [[bookDir stringByAppendingPathComponent: @"Contents"]
            stringByAppendingPathComponent: @"Resources"];

    [fm removeItemAtPath: tmpRoot error: NULL];
    [fm createDirectoryAtPath: bookResDir withIntermediateDirectories: YES attributes: nil error: NULL];

    NSDictionary *bundleInfo = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.testhelp", @"CFBundleIdentifier",
            @"TestBook.help", @"CFBundleHelpBookFolder",
            @"TestHelpBook", @"CFBundleHelpBookName",
            nil];
    [bundleInfo writeToFile: [contentsDir stringByAppendingPathComponent: @"Info.plist"] atomically: YES];

    NSDictionary *helpInfo = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.testhelp.book", @"CFBundleIdentifier",
            @"index.html", @"CFBundleHelpTOCFile",
            nil];
    [helpInfo writeToFile: [[bookDir stringByAppendingPathComponent: @"Contents"]
            stringByAppendingPathComponent: @"Info.plist"] atomically: YES];

    [@"<html><body><div filename=\"prefsAnchor\" data-id=\"prefsAnchor\">Index</div></body></html>"
            writeToFile: [bookResDir stringByAppendingPathComponent: @"index.html"]
             atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    [@"<html><body><a name=\"PrefsAnchor\"></a><a NAME = \"prefsAnchor\"></a><p>Contains uniqueSearchPhrase here.</p></body></html>"
            writeToFile: [bookResDir stringByAppendingPathComponent: @"prefs.html"]
             atomically: YES encoding: NSUTF8StringEncoding error: NULL];

    NSData *rtfData = [@"{\\rtf1\\ansi RTF help text}" dataUsingEncoding: NSASCIIStringEncoding];
    NSDictionary *ctxHelpPlist = [NSDictionary dictionaryWithObjectsAndKeys:
            @"Plain string help", @"plainKey",
            rtfData, @"rtfKey",
            nil];
    [ctxHelpPlist writeToFile: [resDir stringByAppendingPathComponent: @"ContextHelp.plist"] atomically: YES];

    // Path traversal bundle must be rejected
    NSString *badBundleDir = [tmpRoot stringByAppendingPathComponent: @"BadHelp.bundle"];
    NSString *badContents = [badBundleDir stringByAppendingPathComponent: @"Contents"];
    [fm createDirectoryAtPath: [badContents stringByAppendingPathComponent: @"Resources"]
            withIntermediateDirectories: YES attributes: nil error: NULL];
    NSDictionary *badInfo = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.badhelp", @"CFBundleIdentifier",
            @"../../../..", @"CFBundleHelpBookFolder",
            @"BadBook", @"CFBundleHelpBookName",
            nil];
    [badInfo writeToFile: [badContents stringByAppendingPathComponent: @"Info.plist"] atomically: YES];
    NSBundle *badBundle = [NSBundle bundleWithPath: badBundleDir];
    check(![hm registerBooksInBundle: badBundle], "registerBooksInBundle: rejects path traversal outside bundle");

    NSBundle *testBundle = [NSBundle bundleWithPath: bundleDir];
    check(testBundle != nil, "created test bundle with help book");
    check(![hm registerBooksInBundle: nil], "registerBooksInBundle:nil returns NO");
    check([hm registerBooksInBundle: testBundle], "registerBooksInBundle: returns YES for valid help book");

    // NSBundle -contextHelpForKey:
    NSAttributedString *bundleHelp = [testBundle contextHelpForKey: @"plainKey"];
    check([[bundleHelp string] isEqualToString: @"Plain string help"], "NSBundle contextHelpForKey: reads string entry");
    NSAttributedString *rtfHelp = [testBundle contextHelpForKey: @"rtfKey"];
    check(rtfHelp != nil && [[rtfHelp string] rangeOfString: @"RTF help text"].location != NSNotFound,
          "NSBundle contextHelpForKey: decodes RTF NSData entry");
    check([testBundle contextHelpForKey: @"missingKey"] == nil, "NSBundle contextHelpForKey: returns nil for missing key");

    // Capture NSWorkspace openURL: calls on the actual sharedWorkspace class (e.g. MacWorkspace)
    g_openedURLs = [[NSMutableArray alloc] init];
    Class wsClass = [[NSWorkspace sharedWorkspace] class];
    Method origM = class_getInstanceMethod(wsClass, @selector(openURL:));
    Method mockM = class_getInstanceMethod([NSWorkspace class], @selector(_helpTest_openURL:));
    method_exchangeImplementations(origM, mockM);

    // Anchor matching skips filename=/data-id= in index.html and wrong-case PrefsAnchor before matching prefsAnchor
    [hm openHelpAnchor: @"prefsAnchor" inBook: @"TestHelpBook"];
    check([g_openedURLs count] == 1, "openHelpAnchor: opens one URL");
    if ([g_openedURLs count] == 1) {
        NSURL *u = [g_openedURLs objectAtIndex: 0];
        check([[u path] hasSuffix: @"/prefs.html"] && [[u fragment] isEqualToString: @"prefsAnchor"],
              "openHelpAnchor: resolves prefs.html#prefsAnchor ignoring filename=/data-id= and wrong-case match");
    }

    // inBook:nil searches all registered books (not only mainBundle)
    [g_openedURLs removeAllObjects];
    [hm openHelpAnchor: @"prefsAnchor" inBook: nil];
    check([g_openedURLs count] == 1 &&
          [[[g_openedURLs objectAtIndex: 0] path] hasSuffix: @"/prefs.html"] &&
          [[[g_openedURLs objectAtIndex: 0] fragment] isEqualToString: @"prefsAnchor"],
          "openHelpAnchor:inBook:nil searches all registered books");

    [g_openedURLs removeAllObjects];
    [hm openHelpAnchor: @"noSuchAnchor" inBook: @"TestHelpBook"];
    check([g_openedURLs count] == 1 && [[[g_openedURLs objectAtIndex: 0] path] hasSuffix: @"/index.html"],
          "openHelpAnchor: falls back to index.html for unknown anchor");

    [g_openedURLs removeAllObjects];
    [hm findString: @"UNIQUESEARCHPHRASE" inBook: @"TestHelpBook"];
    check([g_openedURLs count] == 1 && [[[g_openedURLs objectAtIndex: 0] path] hasSuffix: @"/prefs.html"],
          "findString:inBook: locates matching HTML page case-insensitively");

    [g_openedURLs removeAllObjects];
    [hm findString: @"absentTermXYZ" inBook: @"TestHelpBook"];
    check([g_openedURLs count] == 1 && [[[g_openedURLs objectAtIndex: 0] path] hasSuffix: @"/index.html"],
          "findString:inBook: falls back to index.html when term not found");

    // NSApplication -showHelp: opens registered help book via NSWorkspace openURL: instead of modal alert
    [g_openedURLs removeAllObjects];
    [app showHelp: nil];
    check([g_openedURLs count] == 1 && [[[g_openedURLs objectAtIndex: 0] path] hasSuffix: @"/index.html"],
          "NSApplication showHelp: opens help book index.html via NSWorkspace");

    method_exchangeImplementations(origM, mockM);
    [g_openedURLs release];
    [fm removeItemAtPath: tmpRoot error: NULL];

    [pool drain];
    if (g_failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    fprintf(stderr, "TOTAL FAILURES: %d\n", g_failures);
    return 1;
}
