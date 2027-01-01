/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSFont objects are documented as usable from any thread. Many threads that make,
// use and release the same few fonts at once must neither crash nor get a font of
// another name or size. No display needed. No ARC.
#import <AppKit/AppKit.h>
#include <dispatch/dispatch.h>
#include <stdatomic.h>
#include <stdio.h>

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    static atomic_int wrong;
    @autoreleasepool {
        // The first font of the process is made here, on one thread.
        [NSFont fontWithName: @"Helvetica" size: 12];
        NSString *names[] = {@"Helvetica", @"Helvetica-Bold", @"Courier"};
        CGFloat sizes[] = {9, 12, 18, 24};
        NSString **namesp = names;
        CGFloat *sizesp = sizes;
        for (int round = 0; round < 20; round++) {
            dispatch_apply(64, dispatch_get_global_queue(0, 0), ^(size_t i) {
                for (int j = 0; j < 100; j++) {
                    // A pool per font, so fonts die while other threads ask for them.
                    @autoreleasepool {
                        NSString *name = namesp[(i + j) % 3];
                        CGFloat size = sizesp[j % 4];
                        NSFont *font = [NSFont fontWithName: name size: size];
                        if (![[font fontName] isEqualToString: name] || [font pointSize] != size)
                            atomic_fetch_add(&wrong, 1);
                    }
                }
            });
        }
    }
    printf("%s concurrent fontWithName:size: (%d wrong)\n", wrong ? "FAIL" : "PASS", wrong);
    return wrong != 0;
}
