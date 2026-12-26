// CFLAGS: -mmacosx-version-min=12.0 -fno-objc-arc -framework Foundation -framework AppKit -framework CoreServices -framework UniformTypeIdentifiers
// NSWorkspace URLForApplicationToOpenContentType: gives the default application for a content type, the same one as
// LSCopyDefaultApplicationURLForContentType, and nil when no application can open the type
// (https://developer.apple.com/documentation/appkit/nsworkspace/urlforapplication(toopen:)-95cvp). Registers an
// application that claims a content type of its own, and removes it again. Prints PASS on success.
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        if (![workspace respondsToSelector: @selector(URLForApplicationToOpenContentType:)]) {
            fprintf(stderr, "FAIL: URLForApplicationToOpenContentType: is implemented\n");
            return 1;
        }

        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *identifier = [NSString stringWithFormat: @"org.darlinghq.test.contenttype%d", (int) getpid()];
        NSString *typeIdentifier = [identifier stringByAppendingString: @".document"];
        NSString *bundle = [[NSHomeDirectory() stringByAppendingPathComponent: @"Applications"]
                stringByAppendingPathComponent: [identifier stringByAppendingPathExtension: @"app"]];
        NSString *macos = [bundle stringByAppendingPathComponent: @"Contents/MacOS"];
        NSURL *bundleURL = [NSURL fileURLWithPath: bundle isDirectory: YES];

        [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
        [fm copyItemAtPath: [[NSBundle mainBundle] executablePath]
                    toPath: [macos stringByAppendingPathComponent: @"helper"]
                     error: NULL];
        [@{
            @"CFBundleIdentifier" : identifier,
            @"CFBundleExecutable" : @"helper",
            @"CFBundlePackageType" : @"APPL",
            @"CFBundleName" : @"helper",
            @"CFBundleVersion" : @"1",
            @"UTExportedTypeDeclarations" : @[ @{
                @"UTTypeIdentifier" : typeIdentifier,
                @"UTTypeConformsTo" : @[ @"public.data" ],
            } ],
            @"CFBundleDocumentTypes" : @[ @{
                @"CFBundleTypeName" : @"Test",
                @"CFBundleTypeRole" : @"Editor",
                @"LSHandlerRank" : @"Owner",
                @"LSItemContentTypes" : @[ typeIdentifier ],
            } ],
        } writeToFile: [bundle stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
        expect(LSRegisterURL((CFURLRef) bundleURL, true) == noErr, "the application is registered");

        // A type that an application claims.
        UTType *type = [UTType exportedTypeWithIdentifier: typeIdentifier];
        NSURL *application = [workspace URLForApplicationToOpenContentType: type];
        CFURLRef expected = LSCopyDefaultApplicationURLForContentType((CFStringRef) typeIdentifier, kLSRolesAll, NULL);
        expect(type != nil, "a content type for the identifier");
        expect([[[application path] stringByResolvingSymlinksInPath]
                       isEqualToString: [bundle stringByResolvingSymlinksInPath]],
               "the application that claims the type opens it");
        expect(expected != NULL && [application isEqual: (NSURL *) expected], "LaunchServices gives the same application");
        if (expected != NULL)
            CFRelease(expected);

        // A type that no application claims.
        NSString *unclaimedIdentifier = [identifier stringByAppendingString: @".unclaimed"];
        UTType *unclaimed = [UTType exportedTypeWithIdentifier: unclaimedIdentifier];
        expected = LSCopyDefaultApplicationURLForContentType((CFStringRef) unclaimedIdentifier, kLSRolesAll, NULL);
        expect(unclaimed != nil, "a content type for the unclaimed identifier");
        expect([workspace URLForApplicationToOpenContentType: unclaimed] == nil, "no application opens an unclaimed type");
        expect(expected == NULL, "LaunchServices has no application for it either");
        if (expected != NULL)
            CFRelease(expected);

        [fm removeItemAtPath: bundle error: NULL];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures == 0 ? 0 : 1;
}
