/*
 * CTLineDraw, CTRunDraw and CTFrameDraw paint a run in its kCTForegroundColorAttributeName CGColor unless
 * kCTForegroundColorFromContextAttributeName is true (public CTStringAttributes documentation); a run without a colour
 * keeps using the context's fill colour, as the other drawing tests expect. Syntax coloured text in a source editor
 * depends on it. Before the fix every run used the fill colour.
 * Pixel counts only; no window server needed.
 */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) { fprintf(stderr, "FAIL: %s\n", what); failures++; }
}

static CGColorRef makeColor(CGFloat r, CGFloat g, CGFloat b)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat c[4] = { r, g, b, 1 };
    CGColorRef color = CGColorCreate(cs, c);
    CGColorSpaceRelease(cs);
    return color;
}

static int count(const unsigned char *px, int w, int h, int r, int g, int b)
{
    int n = 0;
    for (int i = 0; i < w * h; i++)
        if (abs(px[i * 4] - r) < 60 && abs(px[i * 4 + 1] - g) < 60 && abs(px[i * 4 + 2] - b) < 60)
            n++;
    return n;
}

// Draws the attributed string through CTLineDraw into a white bitmap whose fill colour is blue, and counts pixels.
static void drawLine(CFAttributedStringRef text, BOOL asFrame, int *red, int *blue, int *green)
{
    int w = 200, h = 60;
    unsigned char *px = calloc(w * h, 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
    CGContextSetRGBFillColor(ctx, 0, 0, 1, 1);
    if (asFrame) {
        CTFramesetterRef fs = CTFramesetterCreateWithAttributedString(text);
        CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, w, h), NULL);
        CTFrameRef frame = CTFramesetterCreateFrame(fs, CFRangeMake(0, 0), path, NULL);
        CTFrameDraw(frame, ctx);
        CFRelease(frame); CGPathRelease(path); CFRelease(fs);
    } else {
        CTLineRef line = CTLineCreateWithAttributedString(text);
        CGContextSetTextPosition(ctx, 5, 20);
        CTLineDraw(line, ctx);
        CFRelease(line);
        // the second draw shows that the run colour did not leak into the context's fill colour
        CGContextSetTextPosition(ctx, 5, 45);
        CFAttributedStringRef plain = CFAttributedStringCreate(NULL, CFSTR("HHH"),
            (CFDictionaryRef) @{ (id) kCTFontAttributeName : (id) CFAttributedStringGetAttribute(text, 0, kCTFontAttributeName, NULL) });
        CTLineRef second = CTLineCreateWithAttributedString(plain);
        CTLineDraw(second, ctx);
        CFRelease(second); CFRelease(plain);
    }
    *red = count(px, w, h, 255, 0, 0);
    *blue = count(px, w, h, 0, 0, 255);
    *green = count(px, w, h, 0, 255, 0);
    CGContextRelease(ctx); CGColorSpaceRelease(cs); free(px);
}

static CFAttributedStringRef makeText(CFStringRef string, CTFontRef font, CGColorRef color, BOOL fromContext)
{
    CFMutableDictionaryRef attrs = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(attrs, kCTFontAttributeName, font);
    if (color != NULL)
        CFDictionarySetValue(attrs, kCTForegroundColorAttributeName, color);
    if (fromContext)
        CFDictionarySetValue(attrs, kCTForegroundColorFromContextAttributeName, kCFBooleanTrue);
    CFAttributedStringRef text = CFAttributedStringCreate(NULL, string, attrs);
    CFRelease(attrs);
    return text;
}

int main(void)
{
    @autoreleasepool {
        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 28, NULL);
        CGColorRef red = makeColor(1, 0, 0);
        CGColorRef green = makeColor(0, 1, 0);
        int r, b, g;

        CFAttributedStringRef text = makeText(CFSTR("HHH"), font, red, NO);
        drawLine(text, NO, &r, &b, &g);
        expect(r > 50, "a run with a foreground colour is drawn in it");
        expect(b > 50, "the next line without a colour is drawn in the fill colour");
        expect(r < 3 * b, "the fill colour was not replaced by the run colour");
        CFRelease(text);

        text = makeText(CFSTR("HHH"), font, red, YES);
        drawLine(text, NO, &r, &b, &g);
        expect(r == 0, "kCTForegroundColorFromContextAttributeName keeps the fill colour");
        CFRelease(text);

        text = makeText(CFSTR("HHH"), font, NULL, NO);
        drawLine(text, NO, &r, &b, &g);
        expect(r == 0 && b > 50, "a run without a colour uses the fill colour");
        CFRelease(text);

        // A value that is not a CGColor is ignored (the fill colour is used), and FromContext false does not suppress the colour.
        CFAttributedStringRef bogus = makeText(CFSTR("HHH"), font, (CGColorRef) CFSTR("red"), NO);
        drawLine(bogus, NO, &r, &b, &g);
        expect(r == 0 && b > 50, "a foreground colour that is not a CGColor is ignored");
        CFRelease(bogus);
        CFMutableDictionaryRef falseAttrs = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFDictionarySetValue(falseAttrs, kCTFontAttributeName, font);
        CFDictionarySetValue(falseAttrs, kCTForegroundColorAttributeName, red);
        CFDictionarySetValue(falseAttrs, kCTForegroundColorFromContextAttributeName, kCFBooleanFalse);
        CFAttributedStringRef notFromContext = CFAttributedStringCreate(NULL, CFSTR("HHH"), falseAttrs);
        drawLine(notFromContext, NO, &r, &b, &g);
        expect(r > 50, "FromContext false still draws the run colour");
        CFRelease(notFromContext); CFRelease(falseAttrs);

        // Two runs in one frame: the first red, the second green.
        CFMutableAttributedStringRef two = CFAttributedStringCreateMutable(NULL, 0);
        CFAttributedStringReplaceString(two, CFRangeMake(0, 0), CFSTR("HHH WWW"));
        CFAttributedStringSetAttribute(two, CFRangeMake(0, 7), kCTFontAttributeName, font);
        CFAttributedStringSetAttribute(two, CFRangeMake(0, 3), kCTForegroundColorAttributeName, red);
        CFAttributedStringSetAttribute(two, CFRangeMake(4, 3), kCTForegroundColorAttributeName, green);
        drawLine(two, YES, &r, &b, &g);
        expect(r > 50 && g > 50 && b == 0, "each run of a frame is drawn in its own colour");
        CFRelease(two);

        CGColorRelease(red); CGColorRelease(green); CFRelease(font);
    }
    return failures ? 1 : 0;
}
