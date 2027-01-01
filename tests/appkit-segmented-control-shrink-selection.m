// CFLAGS: -framework Foundation -framework AppKit
//
// -selectedSegment is documented as the index of the selected segment, or -1 if none is selected. A segment count that
// removes the selected segment leaves none selected;
// selectedTag and the selectedLabel binding value answer for that. No change is notified, so a bound model keeps its
// value; that is Darling's choice, not measured on macOS.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Observer : NSObject {
@public
    int changes;
}
@end

@implementation Observer
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change context: (void *) context
{
    changes++;
}
@end

@interface Model : NSObject {
    NSInteger _index;
}
- (NSInteger) index;
- (void) setIndex: (NSInteger) index;
@end

@implementation Model
- (NSInteger) index
{
    return _index;
}

- (void) setIndex: (NSInteger) index
{
    _index = index;
}
@end

static NSSegmentedControl *make(NSSegmentSwitchTracking tracking)
{
    NSSegmentedControl *control = [[[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 240, 24)] autorelease];

    [control setSegmentCount: 4];
    [control setTrackingMode: tracking];
    for (NSInteger i = 0; i < 4; i++) {
        [control setTag: 10 + i forSegment: i];
        [control setLabel: [NSString stringWithFormat: @"s%d", (int) i] forSegment: i];
    }
    return control;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = make(NSSegmentSwitchTrackingSelectOne);
        Observer *observer = [[[Observer alloc] init] autorelease];

        [control setSelectedSegment: 1];
        [[control cell] addObserver: observer forKeyPath: @"selectedSegment" options: 0 context: NULL];
        [control setSegmentCount: 3];
        expect([control selectedSegment] == 1 && observer->changes == 0, "a selection that stays is not touched");
        [control setSelectedSegment: 2];
        observer->changes = 0;
        [control setSegmentCount: 2];
        expect([control selectedSegment] == -1, "removing the selected segment leaves no selection");
        expect(observer->changes == 0, "no change is notified");
        [[control cell] removeObserver: observer forKeyPath: @"selectedSegment"];

        @try {
            expect([control selectedTag] == -1, "selectedTag answers -1");
            expect([control valueForKey: @"selectedLabel"] == nil, "selectedLabel answers nil");
        } @catch (NSException *exception) {
            expect(NO, "selectedTag and selectedLabel do not raise");
        }

        control = make(NSSegmentSwitchTrackingSelectOne);
        Model *model = [[[Model alloc] init] autorelease];
        [model setIndex: 3];
        [control bind: NSSelectedIndexBinding toObject: model withKeyPath: @"index" options: nil];
        expect([control selectedSegment] == 3, "the binding selects the model's segment");
        [control setSegmentCount: 0];
        [control setSegmentCount: 4];
        expect([model index] == 3, "the bound model keeps its value");
        expect([control selectedSegment] == -1, "the refilled control has no selection");
        [control unbind: NSSelectedIndexBinding];

        control = make(NSSegmentSwitchTrackingSelectAny);
        [control setSelectedSegment: 3];
        [control setSegmentCount: 2];
        expect([control selectedSegment] == -1, "a select-any control answers -1 too");
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
