// -[NSView _setCornerRadius:] is private; Xcode 26 sends it when it opens the New Project assistant. It must be
// accepted, with and without a layer. How the corners look is not checked here.
#import <AppKit/AppKit.h>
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
        ((void (*)(id, SEL, CGFloat)) objc_msgSend)(view, sel, 6);
        ((void (*)(id, SEL, CGFloat)) objc_msgSend)(view, sel, 0);
    }
    printf("PASS\n");
    return 0;
}
