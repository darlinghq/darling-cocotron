// Standalone AppKit regression: loads the compiled storyboard written by storyboard-window-content-controller.py.
// usage: storyboard-window-content-controller DIRECTORY_CONTAINING_WindowFixture.storyboardc
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdio.h>

static int checks, failures;

static void expect(BOOL ok, const char *what) {
    checks++;
    if (!ok) {
        printf("FAIL %s\n", what);
        failures++;
    }
}

// Records the -windowDidLoad calls and whether the content view controller was in place for each.
@interface FixtureWindowController : NSWindowController {
@public
    int loads;
    BOOL contentWasSet;
}
@end

@implementation FixtureWindowController
- (void) windowDidLoad {
    loads++;
    contentWasSet = [[self window] contentViewController] != nil;
}
@end

// A window that never touches the window server, so the test needs no display.
@interface FixtureWindow : NSWindow {
    NSViewController *_content;
}
@end

@implementation FixtureWindow
// Asking whether the style reserves a menu strip connects to the window server.
+ (BOOL) _reservesMenuStripForStyleMask: (NSUInteger) styleMask {
    return NO;
}
- initWithContentRect: (NSRect) rect styleMask: (NSUInteger) style backing: (NSBackingStoreType) backing defer: (BOOL) defer {
    return [self init];
}
// Skips -[NSWindow init], which creates the platform window.
- init {
    struct objc_super responder = {self, [NSResponder class]};
    return ((id (*)(struct objc_super *, SEL)) objc_msgSendSuper)(&responder, _cmd);
}
- (void) setMinSize: (NSSize) size {
}
- (void) setMaxSize: (NSSize) size {
}
- (void) setTitle: (NSString *) title {
}
- (void) setToolbar: (NSToolbar *) toolbar {
}
- (void) setContentView: (NSView *) view {
}
- (NSViewController *) contentViewController {
    return _content;
}
// Replaces NSWindow's, so this test proves the content view controller was installed, not NSWindow's resizing.
- (void) setContentViewController: (NSViewController *) controller {
    [controller view];
    _content = [controller retain];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) {
            puts("usage: storyboard-window-content-controller DIRECTORY");
            return 2;
        }
        // Decoding a window template asks for the main screen, which connects to the window server.
        method_setImplementation(class_getClassMethod([NSScreen class], @selector(mainScreen)),
                                 imp_implementationWithBlock(^id(id self) { return nil; }));
        NSBundle *bundle = [NSBundle bundleWithPath: [NSString stringWithUTF8String: argv[1]]];
        NSStoryboard *storyboard = [NSStoryboard storyboardWithName: @"WindowFixture" bundle: bundle];
        FixtureWindowController *controller = [storyboard instantiateInitialController];

        expect([controller isWindowLoaded], "the window controller gets its window from the window template");
        expect([[controller window] isMemberOfClass: [FixtureWindow class]], "the window has the template's class");
        expect([[controller window] windowController] == controller, "the window belongs to the controller");
        NSViewController *content = [controller contentViewController];
        expect([content isMemberOfClass: [NSViewController class]], "the window's content view controller is the template's");
        expect([content storyboard] == storyboard, "the content view controller records the storyboard");
        expect(NSEqualSizes([[content view] frame].size, NSMakeSize(240, 120)), "the content view controller's view loaded");

        expect(controller->loads == 1, "windowDidLoad runs once");
        expect(controller->contentWasSet, "windowDidLoad runs after the content view controller is set");

        printf("storyboard window content controller checks=%d failures=%d\n", checks, failures);
        return failures != 0;
    }
}
