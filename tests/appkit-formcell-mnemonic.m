// Tests -[NSFormCell setTitleWithMnemonic:].
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

@interface RecordingControlView : NSView {
@public
    NSInteger needsDisplayCount;
}
@end

@implementation RecordingControlView
- (void) setNeedsDisplay: (BOOL) flag {
    if (flag)
        needsDisplayCount++;
    [super setNeedsDisplay: flag];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        RecordingControlView *view = [[[RecordingControlView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)] autorelease];
        NSFormCell *cell = [[[NSFormCell alloc] initTextCell: @"Initial"] autorelease];
        [cell setControlView: view];

        view->needsDisplayCount = 0;
        [cell setTitleWithMnemonic: @"Plain Title"];
        check([[cell title] isEqualToString: @"Plain Title"], "plain title preserved");
        check(view->needsDisplayCount > 0, "setTitleWithMnemonic: marks controlView needing display");

        view->needsDisplayCount = 0;
        [cell setTitleWithMnemonic: @"&Open"];
        check([[cell title] isEqualToString: @"Open"], "leading & stripped");
        check(view->needsDisplayCount > 0, "leading & marks controlView needing display");

        [cell setTitleWithMnemonic: @"Save &As"];
        check([[cell title] isEqualToString: @"Save As"], "mid-string & stripped");

        [cell setTitleWithMnemonic: @"Help&"];
        check([[cell title] isEqualToString: @"Help"], "trailing & stripped");

        [cell setTitleWithMnemonic: @"A&B&C"];
        check([[cell title] isEqualToString: @"AB&C"], "only first & stripped");

        [cell setTitleWithMnemonic: @""];
        check([[cell title] isEqualToString: @""], "empty string preserved");

        [cell setTitleWithMnemonic: @"BeforeNil"];
        [cell setTitleWithMnemonic: nil];
        check([[cell title] length] == 0, "nil clears title cleanly");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
