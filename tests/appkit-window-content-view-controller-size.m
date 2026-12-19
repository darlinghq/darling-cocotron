// Standalone AppKit regression: setting a window's content view controller makes the window's content the size of
// the controller's view frame, keeping the content's top edge; setting a content view alone does not.
// Expected values observed on macOS 26.1.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int checks, failures;

static void expect(BOOL ok, const char *what) {
    checks++;
    if (!ok) {
        failures++;
        printf("FAIL: %s\n", what);
    }
}

static NSViewController *controllerWithViewSize(NSSize size) {
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)] autorelease]];
    return controller;
}

static NSRect contentRect(NSWindow *window) {
    return [window contentRectForFrameRect: [window frame]];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *initWindow = [[[NSWindow alloc] init] autorelease];
    NSRect before = contentRect(initWindow);
    expect(NSEqualSizes(before.size, NSMakeSize(100, 100)), "-[NSWindow init] makes a 100x100 content");
    [initWindow setContentViewController: controllerWithViewSize(NSMakeSize(744, 568))];
    NSRect after = contentRect(initWindow);
    expect(NSEqualSizes(after.size, NSMakeSize(744, 568)), "the content takes the controller's view frame size");
    expect(after.origin.x == before.origin.x && NSMaxY(after) == NSMaxY(before),
           "the content keeps its top-left corner");
    expect(NSEqualSizes([[initWindow contentView] frame].size, NSMakeSize(744, 568)),
           "the controller's view keeps its frame size as the content view");

    NSWindow *sized = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES] autorelease];
    [sized setContentViewController: controllerWithViewSize(NSMakeSize(744, 568))];
    expect(NSEqualSizes(contentRect(sized).size, NSMakeSize(744, 568)), "a 300x200 window also takes the view's size");

    NSViewController *preferring = controllerWithViewSize(NSMakeSize(744, 568));
    [preferring setPreferredContentSize: NSMakeSize(200, 150)];
    NSWindow *preferred = [[[NSWindow alloc] init] autorelease];
    [preferred setContentViewController: preferring];
    expect(NSEqualSizes(contentRect(preferred).size, NSMakeSize(744, 568)), "a preferred content size does not win");

    NSWindow *zero = [[[NSWindow alloc] init] autorelease];
    [zero setContentViewController: controllerWithViewSize(NSZeroSize)];
    expect(NSEqualSizes(contentRect(zero).size, NSZeroSize), "a zero-size view makes the content 0x0");

    NSWindow *plain = [[[NSWindow alloc] init] autorelease];
    [plain setContentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 744, 568)] autorelease]];
    expect(NSEqualSizes(contentRect(plain).size, NSMakeSize(100, 100)), "-setContentView: keeps the window's size");
    expect(NSEqualSizes([[plain contentView] frame].size, NSMakeSize(100, 100)), "-setContentView: resizes the view");

    NSWindow *made = [NSWindow windowWithContentViewController: controllerWithViewSize(NSMakeSize(744, 568))];
    NSWindow *centred = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 744, 568)
                                                     styleMask: [made styleMask]
                                                       backing: NSBackingStoreBuffered
                                                         defer: YES] autorelease];
    [centred center];
    expect(NSEqualRects([made frame], [centred frame]), "+windowWithContentViewController: centres the window");

    printf("window content view controller size checks=%d failures=%d\n", checks, failures);
    [pool release];
    return failures != 0;
}
