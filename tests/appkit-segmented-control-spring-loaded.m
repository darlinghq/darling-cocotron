// NSSegmentedControl has the public property springLoaded (getter isSpringLoaded, macOS 10.10.3): the documentation
// gives the default NO and the setter turns it on and off. A segment-count change keeps it, KVC reaches it, and a
// second control keeps its own value. Nothing acts on it (no spring-loaded highlighting); not verified on macOS.
// The property is reached through the runtime (selectors checked, objc_msgSend) so that this file also builds and
// reports FAIL, not a compile error, against an AppKit without it.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef BOOL (*GetFn)(id, SEL);
typedef void (*SetFn)(id, SEL, BOOL);

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        SEL getter = sel_registerName("isSpringLoaded"), setter = sel_registerName("setSpringLoaded:");

        CHECK([control respondsToSelector: getter]);
        CHECK([control respondsToSelector: setter]);
        if (![control respondsToSelector: getter] || ![control respondsToSelector: setter]) {
            fprintf(stderr, "FAIL: springLoaded is missing\n");
            return 1;
        }
        CHECK(((GetFn) objc_msgSend)(control, getter) == NO);
        ((SetFn) objc_msgSend)(control, setter, YES);
        CHECK(((GetFn) objc_msgSend)(control, getter) == YES);
        [control setSegmentCount: 3];
        [control setSegmentCount: 5];
        CHECK(((GetFn) objc_msgSend)(control, getter) == YES);
        ((SetFn) objc_msgSend)(control, setter, NO);
        CHECK(((GetFn) objc_msgSend)(control, getter) == NO);
        // key-value coding reaches the same property
        [control setValue: [NSNumber numberWithBool: YES] forKey: @"springLoaded"];
        CHECK(((GetFn) objc_msgSend)(control, getter) == YES);
        CHECK([[control valueForKey: @"springLoaded"] boolValue] == YES);
        // the other control properties are untouched by it
        CHECK([control isEnabled]);
        CHECK([control segmentCount] == 5);
        // another control keeps its own value
        NSSegmentedControl *other = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        CHECK(((GetFn) objc_msgSend)(other, getter) == NO);
        ((SetFn) objc_msgSend)(other, setter, YES);
        ((SetFn) objc_msgSend)(control, setter, NO);
        CHECK(((GetFn) objc_msgSend)(other, getter) == YES);
        CHECK(((GetFn) objc_msgSend)(control, getter) == NO);
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
