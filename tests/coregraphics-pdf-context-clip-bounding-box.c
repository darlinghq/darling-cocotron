// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* Guest test: a PDF context with no clip has the media box of its page as its clip bounding box. */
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

    CGPDFContextBeginPage(context, NULL);
    int failures = check("default media box", context, first);
    CGPDFContextEndPage(context);
    CGContextBeginPage(context, &second);
    failures += check("media box of the page", context, second);
    CGContextEndPage(context);
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGDataConsumerRelease(consumer);
    CFRelease(data);
    return failures != 0;
}
