// -[NSSegmentedCell setAccessibilityLabel:forSegment:] is not in the public headers; a SwiftUI segmented Picker sends it to
// the cell of the NSSegmentedControl it creates (observed at run time in the guest). It stores one label per segment; this
// test reaches it through the runtime and reads it back through -accessibilityLabelForSegment: (both are methods of NSSegmentedCell on macOS 26.7.3 and 10.14.4). The label is copied, one segment's
// label does not touch another's, a segment added later has none, an index out of range raises NSRangeException, and
// setting it does not change the segment's visible label or tool tip. Meaning inferred from the name; not verified on macOS.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef void (*SetFn)(id, SEL, id, NSInteger);
typedef id (*GetFn)(id, SEL, NSInteger);

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        [control setSegmentCount: 3];
        [control setLabel: @"One" forSegment: 0];
        [control setToolTip: @"tip" forSegment: 0];
        id cell = [control cell];
        SEL setter = sel_registerName("setAccessibilityLabel:forSegment:"), getter = sel_registerName("accessibilityLabelForSegment:");

        CHECK([cell respondsToSelector: setter]);
        if (![cell respondsToSelector: setter] || ![cell respondsToSelector: getter]) {
            fprintf(stderr, "FAIL: setAccessibilityLabel:forSegment: is missing\n");
            return 1;
        }
        CHECK(((GetFn) objc_msgSend)(cell, getter, 0) == nil);
        NSMutableString *label = [NSMutableString stringWithString: @"First"];
        ((SetFn) objc_msgSend)(cell, setter, label, 0);
        [label appendString: @" changed"];
        CHECK([((GetFn) objc_msgSend)(cell, getter, 0) isEqual: @"First"]);
        CHECK(((GetFn) objc_msgSend)(cell, getter, 1) == nil);
        ((SetFn) objc_msgSend)(cell, setter, @"Second", 1);
        CHECK([((GetFn) objc_msgSend)(cell, getter, 1) isEqual: @"Second"]);
        CHECK([((GetFn) objc_msgSend)(cell, getter, 0) isEqual: @"First"]);
        CHECK([[control labelForSegment: 0] isEqual: @"One"]);
        CHECK([[control toolTipForSegment: 0] isEqual: @"tip"]);
        ((SetFn) objc_msgSend)(cell, setter, nil, 0);
        CHECK(((GetFn) objc_msgSend)(cell, getter, 0) == nil);
        [control setSegmentCount: 4];
        CHECK(((GetFn) objc_msgSend)(cell, getter, 3) == nil);
        CHECK([((GetFn) objc_msgSend)(cell, getter, 1) isEqual: @"Second"]);
        BOOL raised = NO;
        @try { ((SetFn) objc_msgSend)(cell, setter, @"x", 9); } @catch (NSException *e) { raised = [[e name] isEqual: NSRangeException]; }
        CHECK(raised);
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
