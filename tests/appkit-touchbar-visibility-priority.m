#import <AppKit/NSTouchBarItem.h>
#import <AppKit/NSCustomTouchBarItem.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSTouchBarItem *first = [[NSTouchBarItem alloc] initWithIdentifier:@"first"];
        NSCustomTouchBarItem *second = [[NSCustomTouchBarItem alloc] initWithIdentifier:@"second"];
        if (![first respondsToSelector:@selector(visibilityPriority)] ||
            ![second respondsToSelector:@selector(setVisibilityPriority:)]) {
            fprintf(stderr, "The public priority accessors are missing\n");
            return 1;
        }

        first.visibilityPriority = NSTouchBarItemPriorityLow;
        second.visibilityPriority = 32.5f;
        BOOL independent = first.visibilityPriority == NSTouchBarItemPriorityLow &&
                           second.visibilityPriority == 32.5f;
        first.visibilityPriority = NSTouchBarItemPriorityHigh;
        second.visibilityPriority = NSTouchBarItemPriorityNormal;
        BOOL updated = first.visibilityPriority == NSTouchBarItemPriorityHigh &&
                       second.visibilityPriority == NSTouchBarItemPriorityNormal;
        [first release];
        [second release];
        if (!independent || !updated) {
            fprintf(stderr, "Touch Bar items did not preserve their individual priorities\n");
            return 1;
        }
    }
    return 0;
}
