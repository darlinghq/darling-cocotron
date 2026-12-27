#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#include <stdio.h>

// Mac Catalyst clients send +[CATransaction activate] (not in the public documentation) and abort on an unrecognized
// selector. Darling accepts it without side effects: an explicitly begun transaction stays open, with its values.
// GUESS: that pins the stand-in, not a known contract; a real implementation may change it.
int main(void) {
    @autoreleasepool {
        SEL selector = NSSelectorFromString(@"activate");
        BOOL responds = [CATransaction respondsToSelector: selector];
        BOOL passed = responds;
        if (responds) {
            [CATransaction begin];
            [CATransaction setDisableActions: YES];
            ((void (*)(id, SEL)) objc_msgSend)([CATransaction class], selector);
            passed &= [CATransaction disableActions];
            [CATransaction commit];
            passed &= ![CATransaction disableActions];
        }
        printf("transaction activate: responds=%d %s\n", responds, passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}
