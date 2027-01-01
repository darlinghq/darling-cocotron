// A title bar accessory's view is in the window's title bar view as soon as the controller is added: side accessories
// at the right end leftwards and after the buttons rightwards. It can be constrained to the title bar's own views.
// Checked on macOS 26.7.3.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static NSTitlebarAccessoryViewController *accessory(NSLayoutAttribute side, CGFloat width) {
    NSTitlebarAccessoryViewController *controller = [[[NSTitlebarAccessoryViewController alloc] init] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, 20)] autorelease]];
    [controller setLayoutAttribute: side];
    return controller;
}

static NSRect inWindow(NSViewController *controller) {
    return [[controller view] convertRect: [[controller view] bounds] toView: nil];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                    NSWindowStyleMaskResizable
              backing: NSBackingStoreBuffered defer: NO];
    NSButton *close = [window standardWindowButton: NSWindowCloseButton];
    NSButton *zoom = [window standardWindowButton: NSWindowZoomButton];
    NSView *titlebar = [close superview];

    NSTitlebarAccessoryViewController *right = accessory(NSLayoutAttributeRight, 100);
    NSTitlebarAccessoryViewController *trailing = accessory(NSLayoutAttributeTrailing, 50);
    NSTitlebarAccessoryViewController *left = accessory(NSLayoutAttributeLeft, 40);
    NSTitlebarAccessoryViewController *leading = accessory(NSLayoutAttributeLeading, 30);
    [window addTitlebarAccessoryViewController: right];
    [window addTitlebarAccessoryViewController: trailing];
    [window addTitlebarAccessoryViewController: left];
    [window insertTitlebarAccessoryViewController: leading atIndex: 3];

    EXPECT(titlebar != nil && [[right view] isDescendantOf: titlebar] && [[left view] isDescendantOf: titlebar]);
    EXPECT([[right view] window] == window);
    EXPECT(NSMaxX(inWindow(right)) == NSWidth([window frame]));
    EXPECT(NSMaxX(inWindow(trailing)) == NSMinX(inWindow(right)));
    EXPECT(NSMinX(inWindow(left)) >= NSMaxX([zoom convertRect: [zoom bounds] toView: nil]));
    EXPECT(NSMinX(inWindow(leading)) == NSMaxX(inWindow(left)));
    EXPECT(NSWidth(inWindow(right)) == 100);

    NSLayoutConstraint *constraint = nil;
    @try {
        constraint = [NSLayoutConstraint constraintWithItem: close attribute: NSLayoutAttributeRight
                relatedBy: NSLayoutRelationLessThanOrEqual toItem: [right view] attribute: NSLayoutAttributeLeft
                 multiplier: 1 constant: -8];
        [constraint setActive: YES];
    } @catch (NSException *exception) {
        printf("raised: %s\n", [[exception reason] UTF8String]);
    }
    EXPECT([constraint isActive]);
    [constraint setActive: NO];

    [window removeTitlebarAccessoryViewControllerAtIndex: 0];
    EXPECT([[right view] window] == nil);
    EXPECT(NSMaxX(inWindow(trailing)) == NSWidth([window frame]));

    // The accessory at the bottom, which is the default, is in the title bar view too.
    NSTitlebarAccessoryViewController *bottom = accessory(NSLayoutAttributeBottom, 100);
    [window addTitlebarAccessoryViewController: bottom];
    EXPECT([[bottom view] isDescendantOf: titlebar]);

    if (failures == 0)
        puts("PASS");
    [pool drain];
    return failures != 0;
}
