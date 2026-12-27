// CFLAGS: -framework AppKit
// A view controller with a nil nibName, whose class has no nib, gets an empty view (QUIRK in -[NSViewController loadView]).
// A program built against an SDK older than 10.10 gets an NSInternalInconsistencyException instead; to test that, link
// this file with -Wl,-sdk_version,10.9 (and with 26.0 where the linker would record an old SDK). It makes no window.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures;

static void expect(BOOL ok, const char *controller, const char *what) {
    printf("%s: %s: %s\n", ok ? "ok" : "FAIL", controller, what);
    if (!ok)
        failures++;
}

@interface NoNibController : NSViewController {
@public
    int loads;
}
@end
@implementation NoNibController
- (void) loadView {
    [super loadView];
}
- (void) viewDidLoad {
    [super viewDidLoad];
    loads++;
}
@end

static void checkController(const char *name, NSViewController *controller) {
    NSView *view = nil;
    NSString *raised = nil;
    BOOL old = dyld_get_program_sdk_version() < 0x000a0a00;

    [controller setPreferredContentSize: NSMakeSize(120, 80)];
    @try {
        view = [controller view];
    } @catch (NSException *exception) {
        raised = [exception name];
    }
    if (old) {
        expect([raised isEqual: NSInternalInconsistencyException], name, "raises in a program built for an old SDK");
        expect(![controller isViewLoaded], name, "has no view");
        return;
    }
    expect(raised == nil, name, "does not raise");
    expect([view class] == [NSView class], name, "has a plain NSView");
    expect(NSEqualRects([view frame], NSMakeRect(0, 0, 500, 500)), name, "the view is 500x500");
    expect([view autoresizingMask] == (NSViewWidthSizable | NSViewHeightSizable), name, "the view resizes both ways");
    expect(view != nil && [[view subviews] count] == 0, name, "the view is empty");
    expect(view != nil && [view nextResponder] == controller, name, "the controller follows the view");
    expect([controller isViewLoaded] && [controller view] == view, name, "the view stays");
    expect([controller nibName] == nil, name, "nibName stays nil");
}

int main(void) {
    @autoreleasepool {
        checkController("NSViewController", [[[NSViewController alloc] init] autorelease]);

        NoNibController *subclass = [[[NoNibController alloc] init] autorelease];
        checkController("subclass", subclass);
        expect(subclass->loads == ([subclass isViewLoaded] ? 1 : 0), "subclass", "-viewDidLoad comes with the view");

        Class qualified = objc_allocateClassPair([NSViewController class], "Mod.NoNibController", 0);
        objc_registerClassPair(qualified);
        checkController("Mod.NoNibController", [[[qualified alloc] initWithNibName: nil bundle: [NSBundle mainBundle]] autorelease]);

        printf(failures ? "%d FAILED\n" : "PASSED\n", failures);
    }
    return failures != 0;
}
