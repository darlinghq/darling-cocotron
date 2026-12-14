// CGContextSetFontRenderingStyle is private (Xcode's SourceEditor sets it while drawing a text layer). Before it
// existed dyld aborted the process on the first call. It takes a CGFontRenderingStyle (uint32_t) and keeps it in the
// graphics state; a NULL context is ignored.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 4, 4, 8, 16, space,
                                           kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    if (c == NULL) {
        fprintf(stderr, "FAIL: context\n");
        return 1;
    }

    CGContextSetFontRenderingStyle(NULL, 3);
    CGContextSetFontRenderingStyle(c, 3);
    CGContextSaveGState(c);
    CGContextSetFontRenderingStyle(c, 0x20F);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 4, 4));
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 2));

    CGContextRelease(c);
    CGColorSpaceRelease(space);
    printf("PASS: CGContextSetFontRenderingStyle\n");
    return 0;
}
