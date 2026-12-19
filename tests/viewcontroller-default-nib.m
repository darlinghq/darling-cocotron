// Standalone AppKit regression: a view controller with a nil nibName loads the nib named after its class, and a
// missing nib, named or not, raises NSInternalInconsistencyException.
// usage: viewcontroller-default-nib DIRECTORY_CONTAINING_DefaultNibViewController.nib
#import <AppKit/AppKit.h>
#include <stdio.h>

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
