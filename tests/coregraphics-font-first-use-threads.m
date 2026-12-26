/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A process whose first fonts are made on many threads at once must not crash.
// No display needed. No ARC.
#include <CoreGraphics/CoreGraphics.h>
#include <dispatch/dispatch.h>
#include <stdatomic.h>
#include <stdio.h>

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    static atomic_int missing;
    dispatch_apply(64, dispatch_get_global_queue(0, 0), ^(size_t i) {
        CGFontRef font = CGFontCreateWithFontName(
                i % 2 ? CFSTR("Helvetica") : CFSTR("Courier"));
        if (font == NULL)
            atomic_fetch_add(&missing, 1);
        CGFontRelease(font);
    });
    printf("%s fonts made first on many threads (%d missing)\n", missing ? "FAIL" : "PASS", missing);
    return missing != 0;
}
