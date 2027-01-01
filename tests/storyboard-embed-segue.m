// Standalone AppKit regression: loads the compiled storyboard written by storyboard-embed-segue.py.
// usage: storyboard-embed-segue DIRECTORY_CONTAINING_EmbedFixture.storyboardc
#import <AppKit/AppKit.h>
#include <stdio.h>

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
            puts("usage: storyboard-embed-segue DIRECTORY");
            return 2;
        }
        NSBundle *bundle = [NSBundle bundleWithPath: [NSString stringWithUTF8String: argv[1]]];
        NSStoryboard *storyboard = [NSStoryboard storyboardWithName: @"EmbedFixture" bundle: bundle];

        NSViewController *container = nil;
        @try {
            container = [storyboard instantiateInitialController];
        } @catch (NSException *exception) {
            printf("FAIL the scene with a segue template loads: %s\n", [[exception reason] UTF8String]);
            return 1;
        }
        expect([container isMemberOfClass: [NSViewController class]], "initial controller is the view controller");
        expect([[container childViewControllers] count] == 0, "the embed segue waits for the view to load");

        NSView *view = [container view];
        NSViewController *leaf = [[container childViewControllers] firstObject];
        expect([[container childViewControllers] count] == 1, "loading the view performs the embed segue");
        expect([leaf storyboard] == storyboard, "the destination comes from the same storyboard");
        NSView *host = [[leaf view] superview];
        expect(host != nil && host != view && [host superview] == view,
               "the child's view is embedded in the container view the view nib connected");
        // The subviews array and the segue template each own the container view; the nib outlet that gave it to the
        // template does not retain it.
        expect([host retainCount] >= 2, "the template retains the container view the view nib connected");
        expect(NSEqualRects([[leaf view] frame], NSMakeRect(0, 0, 120, 60)), "the embedded view fills the container view");

        printf("storyboard embed segue checks=%d failures=%d\n", checks, failures);
        return failures != 0;
    }
}
