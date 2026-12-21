// Standalone AppKit regression: a view controller with a nil nibName loads the nib named after its class (for a
// module-qualified Swift-style class name "Mod.Foo", the nib "Foo"), and a missing nib, named or not, raises
// NSInternalInconsistencyException.
// usage: viewcontroller-default-nib DIRECTORY_CONTAINING_DefaultNibViewController.nib
#import <AppKit/AppKit.h>
#include <stdio.h>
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

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) {
            puts("usage: viewcontroller-default-nib DIRECTORY");
            return 2;
        }
        NSBundle *bundle = [NSBundle bundleWithPath: [NSString stringWithUTF8String: argv[1]]];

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

        printf("default nib checks=%d failures=%d\n", checks, failures);
        return failures != 0;
    }
}
