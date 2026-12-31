// -[NSView _setCornerRadius:] is private; Xcode 26 sends it when it opens the New Project assistant. It must be
// accepted, with and without a layer, and a layer takes the radius and masks to its bounds (observed on macOS 27.3).
// How the corners look is not checked here.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)];
        SEL sel = sel_registerName("_setCornerRadius:");
        if (![view respondsToSelector: sel]) {
            fprintf(stderr, "FAIL: _setCornerRadius: is missing\n");
            return 1;
        }
        ((void (*)(id, SEL, CGFloat)) objc_msgSend)(view, sel, 8);
        [view setWantsLayer: YES];
        if ([[view layer] cornerRadius] != 8 || ![[view layer] masksToBounds]) {
            fprintf(stderr, "FAIL: a new layer has radius %g, masksToBounds %d\n", [[view layer] cornerRadius],
                    [[view layer] masksToBounds]);
            return 1;
        }
        ((void (*)(id, SEL, CGFloat)) objc_msgSend)(view, sel, 6);
        if ([[view layer] cornerRadius] != 6) {
            fprintf(stderr, "FAIL: the layer has radius %g\n", [[view layer] cornerRadius]);
            return 1;
        }
        ((void (*)(id, SEL, CGFloat)) objc_msgSend)(view, sel, 0);
    }
    printf("PASS\n");
    return 0;
}
