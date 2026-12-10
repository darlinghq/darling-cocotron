// Standalone regression test for NSWorkspace isFilePackageAtPath: fallback
// on standard package extensions, main bundle Info.plist declarations,
// symlinks (including trailing slashes), and malformed plist entries.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int failures = 0;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, (msg));            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static NSDictionary *gInfoDict = nil;
static IMP gOrigInfoIMP = NULL;

static id SwizzledInfoDictionary(id self, SEL _cmd) {
    if (self == [NSBundle mainBundle] && gInfoDict != nil)
        return gInfoDict;
    return ((id (*)(id, SEL)) gOrigInfoIMP)(self, _cmd);
}

int main(void) {
    @autoreleasepool {
        Method m = class_getInstanceMethod([NSBundle class], @selector(infoDictionary));
        gOrigInfoIMP = method_getImplementation(m);
        method_setImplementation(m, (IMP) SwizzledInfoDictionary);

        NSFileManager *fm = [NSFileManager defaultManager];
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        NSString *root = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
                stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"ws-pkg-test-%d", getpid()]];
        [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];

        gInfoDict = [@{
            @"CFBundleDocumentTypes" : @[
                @{
                    @"CFBundleTypeName" : @"My Package",
                    @"CFBundleTypeExtensions" : @[ @"mydocpkg" ],
                    @"LSTypeIsPackage" : @YES,
                },
                @{
                    @"CFBundleTypeName" : @"Tagged Package",
                    @"LSItemContentTypes" : @[ @"com.example.tagpkg" ],
                    @"LSTypeIsPackage" : @YES,
                },
                @{
                    @"CFBundleTypeName" : @"NonPackage Dir",
                    @"CFBundleTypeExtensions" : @[ @"notapkg" ],
                    @"LSTypeIsPackage" : @NO,
                },
            ],
            @"UTExportedTypeDeclarations" : @[
                @{
                    @"UTTypeIdentifier" : @"com.example.exppkg",
                    @"UTTypeConformsTo" : @"com.apple.package",
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @"exppkg" },
                },
                @{
                    @"UTTypeIdentifier" : @"com.example.tagpkg",
                    @"UTTypeConformsTo" : @[ @"public.directory" ],
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @[ @"tagpkg" ] },
                },
                @{
                    @"UTTypeIdentifier" : @"com.example.basepkg",
                    @"UTTypeConformsTo" : @[ @"com.apple.package" ],
                },
                @{
                    @"UTTypeIdentifier" : @"COM.EXAMPLE.ChildPkg",
                    @"UTTypeConformsTo" : @[ @"com.example.basepkg" ],
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @[ @"childpkg" ] },
                },
            ],
            @"UTImportedTypeDeclarations" : @[
                @{
                    // Declared as Xcode declares its project type: conforming to several types, with several extensions.
                    @"UTTypeIdentifier" : @"com.example.xcodeproject",
                    @"UTTypeConformsTo" : @[ @"public.composite-content", @"com.apple.package" ],
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @[ @"xcodeproj", @"xcode" ] },
                },
                @{
                    @"UTTypeIdentifier" : @"com.example.imppkg",
                    @"UTTypeConformsTo" : @[ @"com.apple.bundle" ],
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @[ @"imppkg" ] },
                },
            ],
        } retain];

        NSString *stdBundle = [root stringByAppendingPathComponent: @"Std.bundle"];
        NSString *stdRtfd = [root stringByAppendingPathComponent: @"Note.rtfd"];
        NSString *frameworkDir = [root stringByAppendingPathComponent: @"Lib.framework"];
        NSString *plainDir = [root stringByAppendingPathComponent: @"PlainFolder"];
        NSString *nonPkgDir = [root stringByAppendingPathComponent: @"Dir.notapkg"];
        NSString *myPkg = [root stringByAppendingPathComponent: @"Doc.mydocpkg"];
        NSString *expPkg = [root stringByAppendingPathComponent: @"Exp.exppkg"];
        NSString *impPkg = [root stringByAppendingPathComponent: @"Imp.imppkg"];
        NSString *tagPkg = [root stringByAppendingPathComponent: @"Tag.tagpkg"];
        NSString *childPkg = [root stringByAppendingPathComponent: @"Child.childpkg"];
        NSString *xcodeProject = [root stringByAppendingPathComponent: @"App.xcodeproj"];
        NSString *regFile = [root stringByAppendingPathComponent: @"Regular.mydocpkg"];
        NSString *linkStd = [root stringByAppendingPathComponent: @"Link.bundle"];
        NSString *linkCustom = [root stringByAppendingPathComponent: @"Link.mydocpkg"];
        NSString *missing = [root stringByAppendingPathComponent: @"Missing.mydocpkg"];

        for (NSString *dir in @[ stdBundle, stdRtfd, frameworkDir, plainDir, nonPkgDir,
                                myPkg, expPkg, impPkg, tagPkg, childPkg, xcodeProject ]) {
            [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
        }
        [@"x" writeToFile: regFile atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [fm createSymbolicLinkAtPath: linkStd withDestinationPath: stdBundle error: NULL];
        [fm createSymbolicLinkAtPath: linkCustom withDestinationPath: myPkg error: NULL];

        CHECK([ws isFilePackageAtPath: stdBundle], "standard .bundle is a package");
        CHECK([ws isFilePackageAtPath: stdRtfd], "standard .rtfd is a package");
        CHECK(![ws isFilePackageAtPath: frameworkDir], ".framework is not a package");
        CHECK(![ws isFilePackageAtPath: plainDir], "plain directory is not a package");
        CHECK(![ws isFilePackageAtPath: nonPkgDir], "LSTypeIsPackage=NO dir is not a package");
        CHECK([ws isFilePackageAtPath: myPkg], "CFBundleDocumentTypes LSTypeIsPackage dir is a package");
        CHECK([ws isFilePackageAtPath: expPkg], "UTExportedTypeDeclarations com.apple.package is a package");
        CHECK([ws isFilePackageAtPath: impPkg], "UTImportedTypeDeclarations com.apple.bundle is a package");
        CHECK([ws isFilePackageAtPath: tagPkg], "LSTypeIsPackage via LSItemContentTypes is a package");
        CHECK([ws isFilePackageAtPath: childPkg], "multi-hop UTI inheritance resolves package");
        CHECK([ws isFilePackageAtPath: xcodeProject], "a type conforming to several types, one of them com.apple.package, is a package");
        CHECK(![ws isFilePackageAtPath: regFile], "regular file with package extension is not a package");
        CHECK(![ws isFilePackageAtPath: linkStd], "symlink to .bundle is not a package");
        CHECK(![ws isFilePackageAtPath: [linkStd stringByAppendingString: @"//"]],
              "symlink to .bundle with multiple trailing slashes is not a package");
        CHECK(![ws isFilePackageAtPath: linkCustom], "symlink to custom package is not a package");
        CHECK(![ws isFilePackageAtPath: [linkCustom stringByAppendingString: @"/"]],
              "symlink to custom package with trailing slash is not a package");
        CHECK(![ws isFilePackageAtPath: [linkCustom stringByAppendingString: @"//"]],
              "symlink to custom package with multiple trailing slashes is not a package");
        CHECK(![ws isFilePackageAtPath: missing], "missing path is not a package");
        CHECK(![ws isFilePackageAtPath: @""], "empty path is not a package");
        id nilPath = nil;
        CHECK(![ws isFilePackageAtPath: nilPath], "nil path is not a package");

        NSString *dynPkg = [root stringByAppendingPathComponent: @"Dyn.dynpkg"];
        [fm createDirectoryAtPath: dynPkg withIntermediateDirectories: YES attributes: nil error: NULL];
        [gInfoDict release];
        gInfoDict = [@{
            @"CFBundleDocumentTypes" : @"not-an-array",
            @"UTExportedTypeDeclarations" : @[
                @"not-a-dict",
                @{
                    @"UTTypeIdentifier" : @"com.example.dynpkg",
                    @"UTTypeConformsTo" : @"com.apple.package",
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @"dynpkg" },
                },
            ],
            @"UTImportedTypeDeclarations" : @123,
        } retain];
        CHECK([ws isFilePackageAtPath: dynPkg], "cache invalidates and malformed plist does not crash");
        CHECK(![ws isFilePackageAtPath: myPkg], "evicted custom package extension is no longer a package");
        CHECK([ws isFilePackageAtPath: stdBundle], "standard .bundle still works with malformed plist");

        [fm removeItemAtPath: root error: NULL];
        [gInfoDict release];
        gInfoDict = nil;
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
