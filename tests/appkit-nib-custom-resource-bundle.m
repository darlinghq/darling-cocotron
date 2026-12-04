// An image that a nib names and that +[NSImage imageNamed:] does not find (registered names, the main
// bundle, AppKit) is found in the bundle that holds the nib, for a nib loaded by
// -[NSBundle loadNibNamed:owner:topLevelObjects:] and by +[NSBundle loadNibFile:externalNameTable:withZone:]
// (the class method that takes a path, used for the nib of a preference pane). A name that
// +imageNamed: finds resolves as before: a registered name that the bundle has a file for gives the
// registered image, and with AppKit's own bundle as the loading bundle (the nib of an application's
// main menu) an AppKit image keeps its template flag.
//
// Observed on macOS 26.7.3 and 10.14.4 (a plug-in bundle with a nib compiled by ibtool: one image only the
// bundle has, one that AppKit and the bundle both have): the bundle's image is found by
// -loadNibNamed:owner:topLevelObjects: on both and by +loadNibFile:externalNameTable:withZone: on 26.7.3 (10.14.4
// leaves it empty; the lookup is done for that loader too here), and the name that AppKit has resolves to
// AppKit's image. QUIRK: -[NSNib instantiateWithOwner:topLevelObjects:] on a nib made with
// -initWithContentsOfURL: finds the bundle's image on 26.7.3 only; it is not done here (as on 10.14.4).
//
// The bundle and its nib are built here: the nib is an NSKeyedArchiver archive of stand-in classes whose
// class names are then rewritten to the nib classes (see appkit-nib-external-objects.m).
//
// Build: clang -framework AppKit appkit-nib-custom-resource-bundle.m
#import <AppKit/AppKit.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// Stand-ins for NSCustomResource and NSIBObjectData; each encodes the keys the loader reads.
@interface TestResource : NSObject <NSCoding> {
@public
    NSString *resourceName;
}
@end
@implementation TestResource
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: @"NSImage" forKey: @"NSClassName"];
    [coder encodeObject: resourceName forKey: @"NSResourceName"];
}
- (id) initWithCoder: (NSCoder *) coder { return [self init]; }
@end

// Records the bundle that is loading the nib while the nib is decoded.
@interface TestProbe : NSObject <NSCoding>
@end
@implementation TestProbe
- (void) encodeWithCoder: (NSCoder *) coder {}
- (id) initWithCoder: (NSCoder *) coder { return [self init]; }
@end

static NSMutableArray *probedBundles;

@interface NibBundleProbe : NSObject
@end
@implementation NibBundleProbe
- (id) initWithCoder: (NSCoder *) coder {
    NSBundle *bundle = [NSBundle currentNibLoadingBundle];

    [probedBundles addObject: [bundle bundleIdentifier] ?: @"(none)"];
    return [self init];
}
@end

@interface TestObjectData : NSObject <NSCoding> {
@public
    id root;
    NSArray *objects;
}
@end
@implementation TestObjectData
- (void) encodeWithCoder: (NSCoder *) coder {
    NSMutableArray *parents = [NSMutableArray array];
    for (NSUInteger i = 0; i < objects.count; i++)
        [parents addObject: root];
    [coder encodeObject: root forKey: @"NSRoot"];
    [coder encodeObject: objects forKey: @"NSObjectsKeys"];
    [coder encodeObject: parents forKey: @"NSObjectsValues"];
}
- (id) initWithCoder: (NSCoder *) coder { return [self init]; }
@end

static NSData *nibData(NSArray *names) {
    NSMutableArray *resources = [NSMutableArray array];
    for (NSString *name in names) {
        TestResource *resource = [[TestResource new] autorelease];
        resource->resourceName = name;
        [resources addObject: resource];
    }
    [resources addObject: [[TestProbe new] autorelease]];
    TestObjectData *data = [[TestObjectData new] autorelease];
    data->root = [NSMutableArray array];
    data->objects = resources;

    NSMutableData *archive = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: archive] autorelease];
    [archiver encodeObject: data forKey: @"IB.objectdata"];
    [archiver finishEncoding];

    NSMutableDictionary *plist = [NSPropertyListSerialization propertyListWithData: archive
            options: NSPropertyListMutableContainersAndLeaves format: NULL error: NULL];
    NSDictionary *renames = @{@"TestResource": @"NSCustomResource", @"TestProbe": @"NibBundleProbe",
                               @"TestObjectData": @"NSIBObjectData"};
    for (id object in plist[@"$objects"]) {
        if (![object isKindOfClass: [NSMutableDictionary class]] || renames[object[@"$classname"]] == nil)
            continue;
        object[@"$classes"] = @[renames[object[@"$classname"]], @"NSObject"];
        object[@"$classname"] = renames[object[@"$classname"]];
    }
    return [NSPropertyListSerialization dataWithPropertyList: plist
            format: NSPropertyListBinaryFormat_v1_0 options: 0 error: NULL];
}

// A 3 x 2 and a 4 x 1 image, so that each image the nib gives has a size of its own.
static const unsigned char png3x2[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02, 0x08, 0x06, 0x00, 0x00, 0x00, 0x9d, 0x74, 0x66,
    0x1a, 0x00, 0x00, 0x00, 0x11, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x50, 0x70, 0x68, 0xf8,
    0x0f, 0xc3, 0x0c, 0xc8, 0x1c, 0x00, 0x89, 0x75, 0x0b, 0x3b, 0x01, 0x96, 0x5a, 0x66, 0x00, 0x00,
    0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82};
static const unsigned char png4x1[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0xf9, 0x3c, 0x0f,
    0xcd, 0x00, 0x00, 0x00, 0x0e, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x50, 0x70, 0x68, 0xf8,
    0x8f, 0x8c, 0x01, 0x39, 0xf5, 0x07, 0x7d, 0xb7, 0x52, 0xa4, 0xdd, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82};

static void registeredImage(NSString *name, CGFloat side) {
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(side, side)] autorelease];
    [image setName: name];
}

static NSArray *imageNames(void) {
    return @[@"NibBundleOnly", @"NibBundleShared", @"NibRegisteredOnly", NSImageNameAddTemplate, @"NibNowhere"];
}

// The nib gives the image of the bundle for a name only the bundle has (3 x 2), the registered image
// for a name that the bundle has a file for too (7 x 7, not the file's 4 x 1), the registered image
// (9 x 9), AppKit's (18 x 16, a template) and an empty image for a name that exists nowhere. The
// objects of a nib have no order, so the sizes are compared sorted.
static void checkImages(NSArray *top, const char *how) {
    NSMutableArray *sizes = [NSMutableArray array];
    BOOL template = NO;
    NSUInteger probes = 0;
    for (id object in top) {
        if ([object isKindOfClass: [NibBundleProbe class]])
            probes++;
        if (![object isKindOfClass: [NSImage class]])
            continue;
        [sizes addObject: NSStringFromSize([object size])];
        if (NSEqualSizes([object size], NSMakeSize(18, 16)))
            template = [object isTemplate];
    }
    NSArray *expected = [@[NSStringFromSize(NSMakeSize(3, 2)), NSStringFromSize(NSMakeSize(7, 7)),
                           NSStringFromSize(NSMakeSize(9, 9)), NSStringFromSize(NSMakeSize(18, 16)),
                           NSStringFromSize(NSZeroSize)] sortedArrayUsingSelector: @selector(compare:)];
    NSArray *actual = [sizes sortedArrayUsingSelector: @selector(compare:)];
    if (probes != 1 || ![actual isEqualToArray: expected] || !template) {
        fprintf(stderr, "FAIL %s: images %s, template %d, expected %s\n", how,
                [[actual description] UTF8String], template, [[expected description] UTF8String]);
        failures++;
    }
}

// The bundle the nib was loaded from is the current nib loading bundle while it is decoded.
static void checkBundleIdentifier(NSString *expected, const char *how) {
    if (![[probedBundles lastObject] isEqualToString: expected]) {
        fprintf(stderr, "FAIL %s: the nib loading bundle is %s, expected %s\n", how,
                [[[probedBundles lastObject] description] UTF8String], [expected UTF8String]);
        failures++;
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        probedBundles = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"nib-resource-bundle-%d", getpid()]];
        NSString *contents = [root stringByAppendingPathComponent: @"Pane.bundle/Contents"];
        NSString *resources = [contents stringByAppendingPathComponent: @"Resources"];
        NSString *localized = [resources stringByAppendingPathComponent: @"en.lproj"];
        [fm createDirectoryAtPath: localized withIntermediateDirectories: YES attributes: nil error: NULL];

        NSDictionary *info = @{@"CFBundleIdentifier": @"test.nib.resource.pane", @"CFBundleName": @"Pane",
                               @"CFBundlePackageType": @"BNDL"};
        CHECK([info writeToFile: [contents stringByAppendingPathComponent: @"Info.plist"] atomically: NO]);
        NSData *png3 = [NSData dataWithBytes: png3x2 length: sizeof(png3x2)];
        NSData *png4 = [NSData dataWithBytes: png4x1 length: sizeof(png4x1)];
        CHECK([png3 writeToFile: [resources stringByAppendingPathComponent: @"NibBundleOnly.png"] atomically: NO]);
        CHECK([png4 writeToFile: [resources stringByAppendingPathComponent: @"NibBundleShared.png"] atomically: NO]);
        NSData *nib = nibData(imageNames());
        NSString *nibPath = [resources stringByAppendingPathComponent: @"Pane.nib"];
        NSString *localizedNibPath = [localized stringByAppendingPathComponent: @"Pane.nib"];
        CHECK([nib writeToFile: nibPath atomically: NO]);
        CHECK([nib writeToFile: localizedNibPath atomically: NO]);

        NSBundle *bundle = [NSBundle bundleWithPath: [root stringByAppendingPathComponent: @"Pane.bundle"]];
        CHECK(bundle != nil);
        CHECK([bundle imageForResource: @"NibBundleOnly"] != nil);
        CHECK([NSImage imageNamed: @"NibBundleOnly"] == nil);

        // The shared names the nib asks for: one that the bundle has too, and one it has not.
        registeredImage(@"NibBundleShared", 7);
        registeredImage(@"NibRegisteredOnly", 9);
        CHECK([NSBundle currentNibLoadingBundle] == nil);

        NSArray *top = nil;
        CHECK([bundle loadNibNamed: @"Pane" owner: nil topLevelObjects: &top]);
        checkImages(top, "loadNibNamed:owner:topLevelObjects:");
        checkBundleIdentifier(@"test.nib.resource.pane", "loadNibNamed:owner:topLevelObjects:");
        CHECK([NSBundle currentNibLoadingBundle] == nil);

        NSMutableArray *classTop = [NSMutableArray array];
        CHECK([NSBundle loadNibFile: nibPath
                  externalNameTable: [NSDictionary dictionaryWithObject: classTop forKey: NSNibTopLevelObjects]
                           withZone: NULL]);
        checkImages(classTop, "+loadNibFile:externalNameTable:withZone:");
        checkBundleIdentifier(@"test.nib.resource.pane", "+loadNibFile:externalNameTable:withZone:");
        CHECK([NSBundle currentNibLoadingBundle] == nil);

        NSMutableArray *localizedTop = [NSMutableArray array];
        CHECK([NSBundle loadNibFile: localizedNibPath
                  externalNameTable: [NSDictionary dictionaryWithObject: localizedTop forKey: NSNibTopLevelObjects]
                           withZone: NULL]);
        checkImages(localizedTop, "+loadNibFile: of a localized nib");
        checkBundleIdentifier(@"test.nib.resource.pane", "+loadNibFile: of a localized nib");
        CHECK([NSBundle currentNibLoadingBundle] == nil);

        // A nib outside any bundle: the shared names still resolve.
        NSString *loosePath = [root stringByAppendingPathComponent: @"Loose.nib"];
        CHECK([nib writeToFile: loosePath atomically: NO]);
        NSMutableArray *looseTop = [NSMutableArray array];
        CHECK([NSBundle loadNibFile: loosePath
                  externalNameTable: [NSDictionary dictionaryWithObject: looseTop forKey: NSNibTopLevelObjects]
                           withZone: NULL]);
        NSMutableArray *looseSizes = [NSMutableArray array];
        for (id object in looseTop)
            if ([object isKindOfClass: [NSImage class]])
                [looseSizes addObject: NSStringFromSize([object size])];
        // Not the bundle's images: nothing makes the test bundle this nib's bundle.
        CHECK([looseSizes containsObject: NSStringFromSize(NSMakeSize(7, 7))]);
        CHECK(![[probedBundles lastObject] isEqualToString: @"test.nib.resource.pane"]);
        CHECK([looseSizes containsObject: NSStringFromSize(NSMakeSize(9, 9))]);
        CHECK([looseSizes containsObject: NSStringFromSize(NSMakeSize(18, 16))]);
        CHECK(![looseSizes containsObject: NSStringFromSize(NSMakeSize(3, 2))]);
        CHECK([NSBundle currentNibLoadingBundle] == nil);

        // The nib of an application's main menu is loaded with AppKit's own bundle as the loading
        // bundle: names that +imageNamed: finds, a registered one and AppKit's NSMenuCheckmark (a
        // template image), resolve as before.
        NSData *menuNib = nibData(@[@"NibBundleShared", @"NSMenuCheckmark"]);
        NSString *menuNibPath = [root stringByAppendingPathComponent: @"Menu.nib"];
        CHECK([menuNib writeToFile: menuNibPath atomically: NO]);
        NSMutableArray *menuTop = [NSMutableArray array];
        NSNib *menu = [[[NSNib alloc] initWithContentsOfFile: menuNibPath] autorelease];
        [NSBundle pushNibLoadingBundle: [NSBundle bundleForClass: [NSImage class]]];
        CHECK([menu instantiateNibWithExternalNameTable:
                       [NSDictionary dictionaryWithObject: menuTop forKey: NSNibTopLevelObjects]]);
        [NSBundle popNibLoadingBundle];
        NSMutableArray *menuSizes = [NSMutableArray array];
        NSUInteger templates = 0;
        for (id object in menuTop) {
            if (![object isKindOfClass: [NSImage class]])
                continue;
            [menuSizes addObject: NSStringFromSize([object size])];
            if ([object isTemplate])
                templates++;
        }
        CHECK([menuSizes count] == 2);
        CHECK([menuSizes containsObject: NSStringFromSize(NSMakeSize(7, 7))]);
        CHECK(templates == 1);
        CHECK([NSBundle currentNibLoadingBundle] == nil);

        [fm removeItemAtPath: root error: NULL];
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
