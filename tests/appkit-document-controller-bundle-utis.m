// Standalone regression test for NSDocumentController openable types,
// bundle-declared UTIs, package typeForContentsOfURL:, and plist hardening.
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

@interface NSDocumentController (TestAccess)
- (NSArray *) _allOpenableTypes;
- (NSOpenPanel *) _runOpenPanel;
@end

static NSDictionary *gInfoDict = nil;
static IMP gOrigInfoIMP = NULL;

static id SwizzledInfoDictionary(id self, SEL _cmd) {
    if (self == [NSBundle mainBundle] && gInfoDict != nil)
        return gInfoDict;
    return ((id (*)(id, SEL)) gOrigInfoIMP)(self, _cmd);
}

@interface PkgDocController : NSDocumentController
- (void) setTypes: (NSArray *) types;
@end

@implementation PkgDocController
- (void) setTypes: (NSArray *) types {
    [_fileTypes release];
    _fileTypes = [types copy];
}
@end

@interface RunOpenPanelController : PkgDocController {
@public
    NSArray *capturedTypes;
    NSInteger modalResult;
}
@end

@implementation RunOpenPanelController
- (void) dealloc {
    [capturedTypes release];
    [super dealloc];
}
- (int) runModalOpenPanel: (NSOpenPanel *) openPanel forTypes: (NSArray *) extensions {
    [capturedTypes release];
    capturedTypes = [extensions copy];
    return (int) modalResult;
}
@end

int main(void) {
    @autoreleasepool {
        Method m = class_getInstanceMethod([NSBundle class], @selector(infoDictionary));
        gOrigInfoIMP = method_getImplementation(m);
        method_setImplementation(m, (IMP) SwizzledInfoDictionary);

        [NSApplication sharedApplication];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *root = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
                stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"doc-pkg-test-%d", getpid()]];
        NSString *pkg = [root stringByAppendingPathComponent: @"Proj.samplepkg"];
        NSString *unlistedPkg = [root stringByAppendingPathComponent: @"Extra.extrapkg"];
        NSString *plainDir = [root stringByAppendingPathComponent: @"JustAFolder"];
        [fm createDirectoryAtPath: pkg withIntermediateDirectories: YES attributes: nil error: NULL];
        [fm createDirectoryAtPath: unlistedPkg withIntermediateDirectories: YES attributes: nil error: NULL];
        [fm createDirectoryAtPath: plainDir withIntermediateDirectories: YES attributes: nil error: NULL];

        gInfoDict = [@{
            @"UTExportedTypeDeclarations" : @[
                @{
                    @"UTTypeIdentifier" : @"com.example.samplepkg",
                    @"UTTypeConformsTo" : @"com.apple.package",
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @"samplepkg" },
                },
                @{
                    @"UTTypeIdentifier" : @"com.example.extrapkg",
                    @"UTTypeConformsTo" : @"com.apple.package",
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @"extrapkg" },
                },
            ],
            @"UTImportedTypeDeclarations" : @[
                @{
                    @"UTTypeIdentifier" : @"com.example.imppkg",
                    @"UTTypeConformsTo" : @"com.apple.bundle",
                    @"UTTypeTagSpecification" : @{ @"public.filename-extension" : @"imppkg" },
                },
            ],
        } retain];

        RunOpenPanelController *controller = [[RunOpenPanelController new] autorelease];
        [controller setTypes: @[
            @{
                @"CFBundleTypeName" : @"Sample Package",
                @"CFBundleTypeRole" : @"Editor",
                @"LSItemContentTypes" : @[ @"com.example.samplepkg" ],
            },
            @{
                @"CFBundleTypeName" : @"Imported Package",
                @"CFBundleTypeRole" : @"Viewer",
                @"LSItemContentTypes" : @[ @"com.example.imppkg" ],
            },
        ]];

        NSArray *openable = [controller _allOpenableTypes];
        CHECK([openable containsObject: @"com.example.samplepkg"] &&
              [openable containsObject: @"com.example.imppkg"],
              "_allOpenableTypes includes LSItemContentTypes");

        controller->modalResult = NSModalResponseOK;
        [controller _runOpenPanel];
        CHECK([controller->capturedTypes isEqualToArray: openable],
              "_runOpenPanel passes _allOpenableTypes");

        CHECK([[controller typeFromFileExtension: @"samplepkg"] isEqualToString: @"com.example.samplepkg"],
              "typeFromFileExtension resolves UTExportedTypeDeclarations");
        CHECK([[controller typeFromFileExtension: @"SAMPLEPKG"] isEqualToString: @"com.example.samplepkg"],
              "typeFromFileExtension is case-insensitive");
        CHECK([[controller typeFromFileExtension: @"imppkg"] isEqualToString: @"com.example.imppkg"],
              "typeFromFileExtension resolves UTImportedTypeDeclarations");
        CHECK([[controller fileExtensionsFromType: @"com.example.samplepkg"] isEqualToArray: @[ @"samplepkg" ]],
              "fileExtensionsFromType falls back to UTExportedTypeDeclarations");

        NSError *err = nil;
        NSString *resolved = [controller typeForContentsOfURL: [NSURL fileURLWithPath: pkg] error: &err];
        CHECK([resolved isEqualToString: @"com.example.samplepkg"] && err == nil,
              "typeForContentsOfURL resolves declared package UTI");
        NSString *unlistedResolved = [controller typeForContentsOfURL: [NSURL fileURLWithPath: unlistedPkg] error: &err];
        CHECK([unlistedResolved isEqualToString: @"com.example.extrapkg"] && err == nil,
              "typeForContentsOfURL falls back to bundle-declared UTI for package");
        NSString *dirType = [controller typeForContentsOfURL: [NSURL fileURLWithPath: plainDir] error: &err];
        CHECK([dirType isEqualToString: @"public.folder"] && err == nil,
              "typeForContentsOfURL keeps plain directory as public.folder");

        [controller setTypes: @[
            @{
                @"CFBundleTypeName" : @"Mixed Case",
                @"CFBundleTypeExtensions" : @[ @"spkg" ],
                @"LSItemContentTypes" : @[ @"COM.EXAMPLE.SamplePkg" ],
                @"NSDocumentClass" : @"NSDocument",
            },
        ]];
        CHECK([[controller typeFromFileExtension: @"samplepkg"] isEqualToString: @"COM.EXAMPLE.SamplePkg"],
              "typeFromFileExtension matches UTIs case-insensitively");
        CHECK([[controller fileExtensionsFromType: @"COM.EXAMPLE.SAMPLEPKG"] isEqualToArray: @[ @"spkg" ]],
              "fileExtensionsFromType finds _infoForType: case-insensitively");
        CHECK([[controller displayNameForType: @"com.example.samplepkg"] isEqualToString: @"Mixed Case"],
              "displayNameForType matches UTIs case-insensitively");
        CHECK([controller documentClassForType: @"com.example.samplepkg"] == [NSDocument class],
              "documentClassForType matches UTIs case-insensitively");

        [controller setTypes: (id) @"not-an-array"];
        CHECK([controller _allOpenableTypes] == nil, "malformed non-array _fileTypes does not crash");
        CHECK([controller typeFromFileExtension: @"samplepkg"] == nil, "malformed _fileTypes returns nil");
        [controller setTypes: @[
            @"not-a-dict",
            @{
                @"CFBundleTypeName" : @789,
                @"CFBundleTypeRole" : @"Editor",
                @"LSItemContentTypes" : @[ @123 ],
                @"NSDocumentClass" : @456,
            },
            @{
                @"CFBundleTypeName" : @"Bad Fields",
                @"CFBundleTypeRole" : @"Editor",
                @"CFBundleTypeExtensions" : @"not-an-array",
                @"LSItemContentTypes" : @"not-an-array",
                @"NSDocumentClass" : @456,
            },
        ]];
        CHECK([[controller defaultType] isEqualToString: @"Bad Fields"], "defaultType handles malformed fields safely");
        CHECK([controller documentClassForType: @"Bad Fields"] == nil, "documentClassForType ignores non-string class name");
        CHECK([[controller displayNameForType: @"Bad Fields"] isEqualToString: @"Bad Fields"], "displayNameForType handles non-string safely");
        CHECK([controller _allOpenableTypes] == nil, "_allOpenableTypes handles malformed fields safely");
        CHECK([controller typeFromFileExtension: @"samplepkg"] == nil, "typeFromFileExtension handles malformed fields safely");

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
