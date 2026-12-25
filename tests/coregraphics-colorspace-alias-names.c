// CFLAGS: -framework CoreFoundation -framework CoreGraphics
//
// Copyright (C) 2026 Darling developers
//
// Four color space names: each has its value, and CGColorSpaceCreateWithName
// gives a space of three components for it. The values are what a public-API
// program printed for each constant on macOS 26.7.3; the component count was not
// measured there.
// Prints OK, or one line per failure with a non-zero exit status.

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

// The names under test are the deprecated ones.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

int main(void) {
    int failures = 0;
    setvbuf(stdout, NULL, _IONBF, 0);

    const struct { const char *name; CFStringRef value; CFStringRef expected; } rows[] = {
        { "kCGColorSpaceDisplayP3_PQ_EOTF", kCGColorSpaceDisplayP3_PQ_EOTF,
          CFSTR("kCGColorSpaceDisplayP3_PQ") },
        { "kCGColorSpaceITUR_2020_HLG", kCGColorSpaceITUR_2020_HLG,
          CFSTR("kCGColorSpaceITUR_2100_HLG") },
        { "kCGColorSpaceITUR_2020_PQ", kCGColorSpaceITUR_2020_PQ,
          CFSTR("kCGColorSpaceITUR_2100_PQ") },
        { "kCGColorSpaceITUR_2020_PQ_EOTF", kCGColorSpaceITUR_2020_PQ_EOTF,
          CFSTR("kCGColorSpaceITUR_2100_PQ") },
    };
    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        if (rows[i].value == NULL || !CFEqual(rows[i].value, rows[i].expected)) {
            printf("FAIL: %s does not have its value\n", rows[i].name);
            failures++;
            continue;
        }
        CGColorSpaceRef space = CGColorSpaceCreateWithName(rows[i].value);
        if (space == NULL) {
            printf("FAIL: %s gives no color space\n", rows[i].name);
            failures++;
            continue;
        }
        if (CGColorSpaceGetNumberOfComponents(space) != 3) {
            printf("FAIL: %s does not have three components\n", rows[i].name);
            failures++;
        }
        CGColorSpaceRelease(space);
    }

    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
