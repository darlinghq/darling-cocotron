// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// Curves in PDF files. PDF has no curve with one control point: a context has to write such a curve as a cubic one. The
// operator "v" is a cubic curve whose first control point is the current point (ISO 32000-1, table 59).
// Usage: coregraphics-pdf-curves
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect(int ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static void expectInk(CFDataRef pdf, int left, int right, const char *what) {
    static unsigned char data[64][64][4];
    int ink[2] = { 0 };
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(pdf);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    memset(data, 0, sizeof(data));
    CGContextRef c = CGBitmapContextCreate(data, 64, 64, 8, 256, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGPDFPageRef page = document ? CGPDFDocumentGetPage(document, 1) : NULL;
    if (page)
        CGContextDrawPDFPage(c, page);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    CGPDFDocumentRelease(document);
    CGDataProviderRelease(provider);
    for (int y = 0; y < 64; y++)
        for (int x = 0; x < 64; x++)
            ink[x / 32] += data[y][x][3] > 127;
    printf("     %d pixels left, %d right\n", ink[0], ink[1]);
    expect(abs(ink[0] - left) <= 12 && abs(ink[1] - right) <= 12, what);
}

// a file with one page of 64 x 64 points and this content
static CFDataRef file(const char *content) {
    char text[2048], objects[4][256];
    int at[4], length = snprintf(text, sizeof(text), "%%PDF-1.4\n");
    snprintf(objects[0], 256, "<< /Type /Catalog /Pages 2 0 R >>");
    snprintf(objects[1], 256, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    snprintf(objects[2], 256, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 64 64] /Resources << >> /Contents 4 0 R >>");
    snprintf(objects[3], 256, "<< /Length %d >>\nstream\n%s\nendstream", (int)strlen(content), content);
    for (int i = 0; i < 4; i++) {
        at[i] = length;
        length += snprintf(text + length, sizeof(text) - length, "%d 0 obj\n%s\nendobj\n", i + 1, objects[i]);
    }
    int xref = length;
    length += snprintf(text + length, sizeof(text) - length, "xref\n0 5\n0000000000 65535 f \n");
    for (int i = 0; i < 4; i++)
        length += snprintf(text + length, sizeof(text) - length, "%010d 00000 n \n", at[i]);
    length += snprintf(text + length, sizeof(text) - length, "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", xref);
    return CFDataCreate(NULL, (const UInt8 *)text, length);
}

static CFDataRef written(int closedFirst) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
    CGRect box = CGRectMake(0, 0, 64, 64);
    CGContextRef c = CGPDFContextCreate(consumer, &box, NULL);
    CGPDFContextBeginPage(c, NULL);
    CGContextScaleCTM(c, 2, 2);
    CGContextMoveToPoint(c, 4, 4);
    if (closedFirst) { // the curve begins where the closed part did
        CGContextAddLineToPoint(c, 4, 2);
        CGContextClosePath(c);
    }
    CGContextAddQuadCurveToPoint(c, 16, 28, 28, 4);
    CGContextFillPath(c);
    CGPDFContextEndPage(c);
    CGPDFContextClose(c);
    CGContextRelease(c);
    CGDataConsumerRelease(consumer);
    return data;
}

int main(void) {
    struct {
        CFDataRef data;
        int left, right;
        const char *what;
    } cases[] = {
        { written(0), 384, 384, "one control point, written by a context" },
        { written(1), 384, 384, "the same after a closed part" },
        { file("8 8 m 32 56 56 8 v f"), 338, 354, "v: the first control point is the current point" },
        { file("8 8 m 8 8 32 56 56 8 c f"), 338, 354, "the same curve with c" },
        { file("2 0 0 2 0 0 cm 4 4 m 16 28 28 4 v f"), 338, 354, "v with a scale" },
        { file("8 8 m 32 56 56 8 y f"), 354, 338, "y: the second control point is the end" },
    };
    for (int i = 0; i < 6; i++) {
        expectInk(cases[i].data, cases[i].left, cases[i].right, cases[i].what);
        CFRelease(cases[i].data);
    }
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
