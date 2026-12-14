// CGContextSetFontRenderingStyle is private (Xcode's SourceEditor sets it while drawing a text layer). Before it
// existed dyld aborted the process on the first call. It takes a CGFontRenderingStyle (uint32_t) and keeps it in the
// graphics state (read back through CGGStateGetFontRenderingStyle); a NULL context is ignored. Not observed, GUESS:
// the default 0.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <CoreGraphics/CGContextDelegatePrivate.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 4, 4, 8, 16, space,
                                           kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CHECK(c != NULL, "context");
    if (c == NULL)
        return 1;

    CGContextSetFontRenderingStyle(NULL, 3);
    CHECK(CGGStateGetFontRenderingStyle(CGContextGetGState(c)) == 0, "default style 0");

    CGContextSetFontRenderingStyle(c, 3);
    CHECK(CGGStateGetFontRenderingStyle(CGContextGetGState(c)) == 3, "style 3");

    CGContextSaveGState(c);
    CGContextSetFontRenderingStyle(c, 0x20F);
    CHECK(CGGStateGetFontRenderingStyle(CGContextGetGState(c)) == 0x20F, "style 0x20F");
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 4, 4));

    CGContextRestoreGState(c);
    CHECK(CGGStateGetFontRenderingStyle(CGContextGetGState(c)) == 3, "style restored to 3");
    CGContextFillRect(c, CGRectMake(0, 0, 2, 2));

    CGContextRelease(c);
    CGColorSpaceRelease(space);
    if (failures == 0)
        printf("PASS: CGContextSetFontRenderingStyle\n");
    return failures ? 1 : 0;
}
