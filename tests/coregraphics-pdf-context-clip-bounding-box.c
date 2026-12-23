// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* Guest test: a PDF context with no clip has the media box of its page as its clip bounding box, and
 * outside a page an empty one. The results are those of macOS 26.7.3 and 15.8.3. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int check(const char *name, CGContextRef context, CGRect want) {
    CGRect box = CGContextGetClipBoundingBox(context);
    int bad = !CGRectEqualToRect(box, want);
    printf("%s %s: (%g %g %g %g)\n", bad ? "FAIL" : "PASS", name, box.origin.x, box.origin.y, box.size.width,
           box.size.height);
    return bad;
}

int main(void) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
    CGRect first = CGRectMake(-10, -20, 200, 100), second = CGRectMake(0, 0, 50, 60);
    CGContextRef context = CGPDFContextCreate(consumer, &first, NULL);

    int failures = check("before the first page", context, CGRectZero);
    CGPDFContextBeginPage(context, NULL);
    failures += check("default media box", context, first);
    CGContextSaveGState(context);
    CGContextScaleCTM(context, 2, 4);
    failures += check("scaled", context, CGRectMake(-5, -5, 100, 25));
    CGContextRestoreGState(context);
    CGContextSaveGState(context);
    CGContextClipToRect(context, CGRectMake(100, 0, 1000, 1000));
    failures += check("clip past the edge", context, CGRectMake(100, 0, 90, 80));
    CGContextClipToRect(context, CGRectMake(1000, 1000, 5, 5));
    failures += check("clip outside", context, CGRectNull);
    CGContextRestoreGState(context);
    CGPDFContextEndPage(context);
    failures += check("between pages", context, CGRectZero);
    CGContextBeginPage(context, &second);
    failures += check("media box of the page", context, second);
    CGContextEndPage(context);
    CGRect negative = CGRectMake(50, 60, -50, -60);
    CGContextBeginPage(context, &negative);
    failures += check("media box of negative size", context, second);
    CGContextEndPage(context);
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGDataConsumerRelease(consumer);
    CFRelease(data);
    return failures != 0;
}
