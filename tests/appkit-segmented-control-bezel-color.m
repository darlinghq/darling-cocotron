// NSSegmentedControl has the public property selectedSegmentBezelColor (macOS 10.12.2, declared @NSCopying and
// optional): it starts out nil, is stored (copied), reads back as set and nil clears it. Nothing draws with it yet;
// not verified on macOS. The property is reached through the runtime (selectors checked, objc_msgSend) so that this
// file also builds and reports FAIL, not a compile error, against an AppKit without it.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef id (*GetFn)(id, SEL);
typedef void (*SetFn)(id, SEL, id);

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        SEL getter = sel_registerName("selectedSegmentBezelColor"), setter = sel_registerName("setSelectedSegmentBezelColor:");

        CHECK([control respondsToSelector: getter]);
        CHECK([control respondsToSelector: setter]);
        if (![control respondsToSelector: getter] || ![control respondsToSelector: setter]) {
            fprintf(stderr, "FAIL: selectedSegmentBezelColor is missing\n");
            return 1;
        }
        CHECK(((GetFn) objc_msgSend)(control, getter) == nil);
        NSColor *red = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
        ((SetFn) objc_msgSend)(control, setter, red);
        id value = ((GetFn) objc_msgSend)(control, getter);
        CHECK([value isEqual: red]);
        CHECK([value isKindOfClass: [NSColor class]]);
        [control setSegmentCount: 3];
        [control setSelectedSegment: 1];
        CHECK([((GetFn) objc_msgSend)(control, getter) isEqual: red]);
        // a second value replaces the first
        NSColor *other = [NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1];
        ((SetFn) objc_msgSend)(control, setter, other);
        CHECK([((GetFn) objc_msgSend)(control, getter) isEqual: other]);
        CHECK(![((GetFn) objc_msgSend)(control, getter) isEqual: red]);
        // key-value coding reaches the same property
        CHECK([[control valueForKey: @"selectedSegmentBezelColor"] isEqual: other]);
        [control setValue: red forKey: @"selectedSegmentBezelColor"];
        CHECK([((GetFn) objc_msgSend)(control, getter) isEqual: red]);
        ((SetFn) objc_msgSend)(control, setter, nil);
        CHECK(((GetFn) objc_msgSend)(control, getter) == nil);
        // another control keeps its own value; releasing a control that holds a color does not disturb the color
        NSSegmentedControl *second = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        ((SetFn) objc_msgSend)(second, setter, red);
        CHECK(((GetFn) objc_msgSend)(control, getter) == nil);
        CHECK([((GetFn) objc_msgSend)(second, getter) isEqual: red]);
        [second release];
        CHECK([red isEqual: [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1]]);
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
