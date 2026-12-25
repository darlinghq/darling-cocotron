// CFLAGS: -framework AppKit
// Standalone AppKit regression: a view controller with a nil nibName loads the nib named after its class (for a
// module-qualified Swift-style class name "Mod.Foo", the nib "Foo"), and a missing nib, named or not, raises
// NSInternalInconsistencyException.
// usage: viewcontroller-default-nib [DIRECTORY_CONTAINING_DefaultNibViewController.nib]
// Without an argument, builds DefaultNibViewController.nib in a temporary directory and removes it on exit.
#import <AppKit/AppKit.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#import <objc/runtime.h>

@interface DefaultNibViewController : NSViewController
@end
@implementation DefaultNibViewController
@end

@interface NoNibViewController : NSViewController
@end
@implementation NoNibViewController
@end

static int checks, failures;

static void expect(BOOL ok, const char *what) {
    checks++;
    if (!ok) {
        printf("FAIL %s\n", what);
        failures++;
    }
}

// Stand-in classes archived with NSKeyedArchiver and renamed to AppKit's nib classes
// (same approach as tests/appkit-nib-archived-nib.m; keys match NSIBObjectData.m and tests/nibfixture.py).
@interface VCNibPlaceholder : NSObject <NSCoding>
@end
@implementation VCNibPlaceholder
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject: @"NSObject" forKey: @"NSClassName"]; }
- (id)initWithCoder:(NSCoder *)coder { return [self init]; }
@end

@interface VCNibView : NSObject <NSCoding> {
@public
    NSRect frame;
}
@end
@implementation VCNibView
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeRect: frame forKey: @"NSFrame"]; }
- (id)initWithCoder:(NSCoder *)coder { return [self init]; }
@end

@interface VCNibOutlet : NSObject <NSCoding> {
@public
    id source;
    id destination;
    NSString *label;
}
@end
@implementation VCNibOutlet
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject: source forKey: @"NSSource"];
    [coder encodeObject: destination forKey: @"NSDestination"];
    [coder encodeObject: label forKey: @"NSLabel"];
}
- (id)initWithCoder:(NSCoder *)coder { return [self init]; }
@end

@interface VCNibObjectData : NSObject <NSCoding> {
@public
    id root;
    NSArray *top;
    NSArray *connections;
}
@end
@implementation VCNibObjectData
- (void)encodeWithCoder:(NSCoder *)coder {
    NSMutableArray *values = [NSMutableArray arrayWithCapacity: [top count]];
    for (NSUInteger i = 0; i < [top count]; i++)
        [values addObject: root];
    [coder encodeObject: root forKey: @"NSRoot"];
    [coder encodeObject: top forKey: @"NSObjectsKeys"];
    [coder encodeObject: values forKey: @"NSObjectsValues"];
    [coder encodeObject: [NSArray arrayWithObject: root] forKey: @"NSNamesKeys"];
    [coder encodeObject: [NSArray arrayWithObject: @"File's Owner"] forKey: @"NSNamesValues"];
    [coder encodeObject: connections forKey: @"NSConnections"];
    [coder encodeObject: [NSSet set] forKey: @"NSVisibleWindows"];
}
- (id)initWithCoder:(NSCoder *)coder { return [self init]; }
@end

static NSData *renameClasses(NSData *archive, NSDictionary *renames, NSUInteger expected) {
    NSMutableDictionary *plist = [NSPropertyListSerialization propertyListWithData: archive
        options: NSPropertyListMutableContainersAndLeaves format: NULL error: NULL];
    if (plist == nil) {
        expect(NO, "archived nib decoded as a property list");
        return nil;
    }
    NSUInteger renamed = 0;
    for (id object in plist[@"$objects"]) {
        if (![object isKindOfClass: [NSMutableDictionary class]])
            continue;
        NSArray *classes = renames[object[@"$classname"]];
        if (classes == nil)
            continue;
        object[@"$classname"] = classes[0];
        object[@"$classes"] = classes;
        renamed++;
    }
    expect(renamed == expected, "the stand-in classes were renamed");
    return [NSPropertyListSerialization dataWithPropertyList: plist
        format: NSPropertyListBinaryFormat_v1_0 options: 0 error: NULL];
}

static NSData *buildDefaultNibData(void) {
    VCNibPlaceholder *owner = [[VCNibPlaceholder new] autorelease];
    VCNibView *view = [[VCNibView new] autorelease];
    view->frame = NSMakeRect(0, 0, 320, 200);
    VCNibOutlet *outlet = [[VCNibOutlet new] autorelease];
    outlet->source = owner;
    outlet->destination = view;
    outlet->label = @"view";

    VCNibObjectData *objectData = [[VCNibObjectData new] autorelease];
    objectData->root = owner;
    objectData->top = [NSArray arrayWithObject: view];
    objectData->connections = [NSArray arrayWithObject: outlet];

    NSMutableData *archive = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: archive] autorelease];
    [archiver encodeObject: objectData forKey: @"IB.objectdata"];
    [archiver finishEncoding];
    return renameClasses(archive, @{
        @"VCNibPlaceholder": @[@"NSCustomObject", @"NSObject"],
        @"VCNibView": @[@"NSView", @"NSResponder", @"NSObject"],
        @"VCNibOutlet": @[@"NSNibOutletConnector", @"NSNibConnector", @"NSObject"],
        @"VCNibObjectData": @[@"NSIBObjectData", @"NSObject"],
    }, 4);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *tempDir = nil;
        NSString *dir = nil;
        if (argc == 1) {
            NSString *baseTmp = NSTemporaryDirectory();
            if ([baseTmp length] == 0)
                baseTmp = @"/tmp";
            NSString *tmplStr = [baseTmp stringByAppendingPathComponent: @"vc-default-nib-XXXXXX"];
            char tmpl[PATH_MAX];
            if (![tmplStr getFileSystemRepresentation: tmpl maxLength: sizeof(tmpl)]) {
                puts("FAIL tmp path too long");
                return 1;
            }
            char *made = mkdtemp(tmpl);
            if (made == NULL) {
                puts("FAIL mkdtemp");
                return 1;
            }
            tempDir = [NSString stringWithUTF8String: made];
            dir = tempDir;
        } else if (argc == 2) {
            dir = [NSString stringWithUTF8String: argv[1]];
        } else {
            puts("usage: viewcontroller-default-nib [DIRECTORY]");
            return 2;
        }

        @try {
            if (tempDir != nil) {
                NSString *nibPath = [tempDir stringByAppendingPathComponent: @"DefaultNibViewController.nib"];
                NSData *nibData = buildDefaultNibData();
                BOOL wrote = nibData != nil && [nibData writeToFile: nibPath atomically: YES];
                expect(wrote, "wrote temporary DefaultNibViewController.nib");
                if (!wrote) {
                    printf("default nib checks=%d failures=%d\n", checks, failures);
                    return 1;
                }
            }
            NSBundle *bundle = [NSBundle bundleWithPath: dir];

        DefaultNibViewController *controller =
                [[DefaultNibViewController alloc] initWithNibName: nil bundle: bundle];
        expect([controller nibName] == nil, "nibName stays nil");
        expect([controller view] != nil && NSEqualSizes([[controller view] frame].size, NSMakeSize(320, 200)),
               "view loads from DefaultNibViewController.nib");

        // A Swift-style module-qualified class name looks up the nib named after the class alone.
        Class qualified = objc_allocateClassPair([NSViewController class], "Mod.DefaultNibViewController", 0);
        objc_registerClassPair(qualified);
        NSViewController *swiftLike = [[qualified alloc] initWithNibName: nil bundle: bundle];
        expect([swiftLike nibName] == nil, "nibName stays nil for the module-qualified class");
        NSView *swiftView = nil;
        @try {
            swiftView = [swiftLike view];
        } @catch (NSException *exception) {
            printf("exception: %s\n", [[exception reason] UTF8String]);
        }
        expect(swiftView != nil && NSEqualSizes([swiftView frame].size, NSMakeSize(320, 200)),
               "Mod.DefaultNibViewController loads DefaultNibViewController.nib");

        // Guard for unchanged behaviour: an explicit nibName is used as given, whatever the class is called.
        NoNibViewController *explicit = [[NoNibViewController alloc] initWithNibName: @"DefaultNibViewController"
                                                                              bundle: bundle];
        expect([explicit view] != nil && NSEqualSizes([[explicit view] frame].size, NSMakeSize(320, 200)),
               "an explicit nibName loads that nib");

        Class qualifiedMissing = objc_allocateClassPair([NSViewController class], "Mod.NoNibViewController", 0);
        objc_registerClassPair(qualifiedMissing);
        NSString *qraised = nil, *qreason = nil;
        @try {
            [[[qualifiedMissing alloc] initWithNibName: nil bundle: bundle] view];
        } @catch (NSException *exception) {
            qraised = [exception name];
            qreason = [exception reason];
        }
        expect([qraised isEqual: NSInternalInconsistencyException], "Mod.NoNibViewController with no nib raises");
        // The reason prints [self class], which is the full "Mod.NoNibViewController" either way, so this cannot
        // tell a stripped lookup from an unstripped one; it only checks the message still names the class.
        expect([qreason rangeOfString: @"NoNibViewController"].location != NSNotFound,
               "the reason names NoNibViewController");

        NoNibViewController *missing = [[NoNibViewController alloc] initWithNibName: nil bundle: bundle];
        NSString *raised = nil, *reason = nil;
        @try {
            [missing view];
        } @catch (NSException *exception) {
            raised = [exception name];
            reason = [exception reason];
        }
        expect([raised isEqual: NSInternalInconsistencyException],
               "no class-named nib raises NSInternalInconsistencyException");
        expect([reason isEqual: @"-[NoNibViewController loadView] could not load the \"(null)\" nib."],
               "the reason names the class and the nil nib");

        NoNibViewController *namedMissing = [[NoNibViewController alloc] initWithNibName: @"NoSuchNib" bundle: bundle];
        raised = nil;
        reason = nil;
        @try {
            [namedMissing view];
        } @catch (NSException *exception) {
            raised = [exception name];
            reason = [exception reason];
        }
        expect([raised isEqual: NSInternalInconsistencyException],
               "an explicit nib name with no such nib raises NSInternalInconsistencyException");
        expect([reason hasPrefix: @"-[NSNib _initWithNibNamed:bundle:options:] could not load the nib 'NoSuchNib' in bundle "],
               "the reason names the missing nib");

        } @finally {
            if (tempDir != nil)
                [[NSFileManager defaultManager] removeItemAtPath: tempDir error: NULL];
        }
        printf("default nib checks=%d failures=%d\n", checks, failures);
        return failures != 0;
    }
}
