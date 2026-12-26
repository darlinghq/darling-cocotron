// Copyright (C) 2026 Lubos Dolezel
//
// The window's isResizable, isMiniaturizable, hasCloseBox and hasTitleBar follow its style mask (the values are those of
// macOS 26.7.3, black-box observation). Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSWindow (StyleAccessors)
- (BOOL) isResizable;
- (BOOL) isMiniaturizable;
- (BOOL) hasCloseBox;
- (BOOL) hasTitleBar;
@end

int main(void) {
    int failures = 0;

    @autoreleasepool {
        [NSApplication sharedApplication];
        static const NSUInteger masks[] = {0, 1, 3, 5, 9, 11, 15};

        for (size_t i = 0; i < sizeof(masks) / sizeof(masks[0]); i++) {
            NSUInteger mask = masks[i];
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                           styleMask: mask
                                                             backing: NSBackingStoreBuffered
                                                               defer: YES];
            if ([window isResizable] != ((mask & 8) != 0) || [window isMiniaturizable] != ((mask & 4) != 0) ||
                [window hasCloseBox] != ((mask & 2) != 0) || [window hasTitleBar] != ((mask & 1) != 0)) {
                printf("FAIL mask %lu\n", (unsigned long) mask);
                failures++;
            }
        }
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
