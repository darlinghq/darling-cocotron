// Compile without ARC to check ownership after the caller releases its view.
#import <AppKit/AppKit.h>
#include <stdio.h>

static unsigned releasedViews;

@interface StatusItemTestView : NSView
@end

@implementation StatusItemTestView
- (void)dealloc {
    releasedViews++;
    [super dealloc];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        NSStatusItem *item = [bar statusItemWithLength: NSVariableStatusItemLength];
        NSView *first = [[StatusItemTestView alloc] initWithFrame: NSZeroRect];
        [item setView: first];
        [first release];
        if (releasedViews != 0 || [item view] != first) {
            puts("FAIL: the item did not retain the supplied view");
            return 1;
        }
        [item setView: [item view]];
        if (releasedViews != 0 || [item view] != first) {
            puts("FAIL: assigning the same view changed it");
            return 1;
        }
        NSView *second = [[StatusItemTestView alloc] initWithFrame: NSZeroRect];
        [item setView: second];
        [second release];
        if (releasedViews != 1 || [item view] != second) {
            puts("FAIL: replacing the view did not transfer ownership");
            return 1;
        }
        [item setView: nil];
        if (releasedViews != 2 || [item view] != nil) {
            puts("FAIL: clearing the view did not release it");
            return 1;
        }
        [bar removeStatusItem: item];
    }
    puts("PASS");
    return 0;
}
