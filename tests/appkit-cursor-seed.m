// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CGSCurrentCursorSeed() (SPI) changes when another cursor is selected and only then. Observed on
// macOS 26.7.3: it grows by one for each NSCursor that is set and is unchanged by a second set of the
// current one.
#import <AppKit/AppKit.h>
#include <stdio.h>

extern int CGSCurrentCursorSeed(void);

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSCursor *ibeam = [NSCursor IBeamCursor], *cross = [NSCursor crosshairCursor];
        [ibeam set];
        int a = CGSCurrentCursorSeed(), again = CGSCurrentCursorSeed();
        [cross set];
        int b = CGSCurrentCursorSeed();
        [cross set];
        int same = CGSCurrentCursorSeed();
        BOOL ok = again == a && b != a && same == b;
        printf("%s: %d %d %d %d\n", ok ? "OK" : "FAIL", a, again, b, same);
        return ok ? 0 : 1;
    }
}
