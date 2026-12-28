// Copyright (C) 2026 Darling contributors
// The NSFontWidth constants hold the single-precision values macOS 26.7.3 holds, widened to CGFloat, and are compared bit for bit
// (the kCTFontWidth constants of CoreText are double-precision ones). They are weak imports for a deployment target before macOS 13.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void checkWidth(const char *name, const NSFontWidth *constant, float single)
{
    CGFloat want = single;
    if (constant == NULL)
        printf("FAIL: %s is missing\n", name);
    else if (memcmp(constant, &want, sizeof want) != 0)
        printf("FAIL: %s is %.17g, expected %.17g\n", name, (double) *constant, (double) want);
    else
        return;
    failures++;
}

int main(void)
{
    checkWidth("NSFontWidthCompressed", &NSFontWidthCompressed, -0.3f);
    checkWidth("NSFontWidthCondensed", &NSFontWidthCondensed, -0.2f);
    checkWidth("NSFontWidthStandard", &NSFontWidthStandard, 0.0f);
    checkWidth("NSFontWidthExpanded", &NSFontWidthExpanded, 0.2f);
    printf("appkit-font-width-constants: %s\n", failures == 0 ? "ok" : "failed");
    return failures != 0;
}
