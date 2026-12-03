// Copyright (C) 2026 fr4nck
//
// -[NSWindow flushBufferedKeyEvents], a private method. An application window class sends it to itself after it has shown an editor; without
// the method the message raised unrecognized selector in the middle of the application's action. The test checks that a window, and an application
// subclass that calls it on itself, answers it without raising. GUESS (not confirmed on a Mac): with no buffered key events it does nothing.
// Build: clang -fobjc-arc -framework AppKit appkit-window-flush-buffered-key-events.m
// Not covered: delivering buffered events, which cocotron does not keep.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface MyWindow : NSWindow
- (void)showEditor;
@end
@implementation MyWindow
- (void)showEditor { [self performSelector:NSSelectorFromString(@"flushBufferedKeyEvents")]; }
@end

int main(void) {
    @autoreleasepool {
        SEL flush = NSSelectorFromString(@"flushBufferedKeyEvents");
        CHECK([NSWindow instancesRespondToSelector:flush]);
        CHECK([MyWindow instancesRespondToSelector:flush]);
        // an allocated window is enough: nothing here needs a window server
        MyWindow *window = [MyWindow alloc];
        @try {
            [window showEditor];
            [window performSelector:flush];
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: raised %s\n", [[e name] UTF8String]);
            failures++;
        }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
