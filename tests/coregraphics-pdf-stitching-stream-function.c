// CFLAGS: -framework CoreFoundation -framework CoreGraphics
// Regression test for PDF stream functions in Type 3 stitching functions and axial shadings
// (ISO 32000-1 7.10.4 / 8.7.4.5).
// Also exercises the Type 3 Encode interpolation at x == bounds[0] and with equal Encode endpoints.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect_cond(int cond, int line, const char *msg) {
    if (!cond) {
        printf("FAIL line %d: %s\n", line, msg);
        failures++;
    }
}

#define EXPECT(cond) expect_cond((cond), __LINE__, #cond)

#define MAXOBJ 16

static CFDataRef make_obj_bytes(int n, const char *dict, const unsigned char *stream, size_t streamLen) {
    CFMutableDataRef out = CFDataCreateMutable(NULL, 0);
    char hdr[512];
    int hlen;
    if (stream != NULL) {
        hlen = snprintf(hdr, sizeof(hdr), "%d 0 obj\n%.*s/Length %zu>>\nstream\n",
                        n, (int)strlen(dict) - 2, dict, streamLen);
        CFDataAppendBytes(out, (const UInt8 *)hdr, hlen);
        CFDataAppendBytes(out, (const UInt8 *)stream, streamLen);
        const char *ftr = "\nendstream\nendobj\n";
        CFDataAppendBytes(out, (const UInt8 *)ftr, strlen(ftr));
    } else {
        hlen = snprintf(hdr, sizeof(hdr), "%d 0 obj\n%s\nendobj\n", n, dict);
        CFDataAppendBytes(out, (const UInt8 *)hdr, hlen);
    }
    return out;
}

static CFDataRef build_pdf(CFDataRef *objs, int count) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    const char *header = "%PDF-1.5\n";
    CFDataAppendBytes(data, (const UInt8 *)header, strlen(header));

    size_t offsets[MAXOBJ];
    for (int i = 1; i <= count; i++) {
        offsets[i] = (size_t)CFDataGetLength(data);
        CFDataAppendBytes(data, CFDataGetBytePtr(objs[i]), CFDataGetLength(objs[i]));
        CFRelease(objs[i]);
    }

    size_t xref = (size_t)CFDataGetLength(data);
    char line[64];
    int n = snprintf(line, sizeof(line), "xref\n0 %d\n0000000000 65535 f \n", count + 1);
    CFDataAppendBytes(data, (const UInt8 *)line, n);
    for (int i = 1; i <= count; i++) {
        n = snprintf(line, sizeof(line), "%010zu 00000 n \n", offsets[i]);
        CFDataAppendBytes(data, (const UInt8 *)line, n);
    }
    n = snprintf(line, sizeof(line), "trailer\n<</Size %d/Root 1 0 R>>\nstartxref\n%zu\n%%%%EOF\n", count + 1, xref);
    CFDataAppendBytes(data, (const UInt8 *)line, n);
    return data;
}

static int render_pdf(CFDataRef pdfData, unsigned char bitmap[4 * 16 * 4]) {
    memset(bitmap, 0, 4 * 16 * 4);
    for (int i = 0; i < 16 * 4; i++)
        bitmap[i * 4 + 3] = 255;

    CGDataProviderRef provider = CGDataProviderCreateWithCFData(pdfData);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGPDFPageRef page = document ? CGPDFDocumentGetPage(document, 1) : NULL;
    if (!page) {
        if (document) CGPDFDocumentRelease(document);
        if (provider) CGDataProviderRelease(provider);
        return 0;
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(bitmap, 16, 4, 8, 16 * 4, space, kCGImageAlphaPremultipliedLast);
    if (context) {
        CGContextDrawPDFPage(context, page);
        CGContextRelease(context);
    }
    CGColorSpaceRelease(space);
    CGPDFDocumentRelease(document);
    CGDataProviderRelease(provider);
    return context != NULL;
}

static const unsigned char *pixel_at(const unsigned char bitmap[4 * 16 * 4], int x, int y) {
    return bitmap + (3 - y) * 16 * 4 + x * 4;
}

int main(void) {
    unsigned char bitmap[4 * 16 * 4];
    const char *drawContent = "q 0 0 16 4 re W n /Sh0 sh Q";
    const unsigned char redSamples[6] = { 0xff, 0x00, 0x00, 0xff, 0x00, 0x00 };
    const unsigned char greenSamples[6] = { 0x00, 0xff, 0x00, 0x00, 0xff, 0x00 };
    const unsigned char redToBlueSamples[6] = { 0xff, 0x00, 0x00, 0x00, 0x00, 0xff };

    // Case 1: Axial shading with a Type 3 stitching function combining a Type 0 stream (solid red)
    // and a Type 2 dictionary (solid blue).
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj_bytes(1, "<</Type/Catalog/Pages 2 0 R>>", NULL, 0);
        objs[2] = make_obj_bytes(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL, 0);
        objs[3] = make_obj_bytes(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 16 4]/Contents 4 0 R/Resources<</Shading<</Sh0 5 0 R>>>>>>", NULL, 0);
        objs[4] = make_obj_bytes(4, "<<>>", (const unsigned char *)drawContent, strlen(drawContent));
        objs[5] = make_obj_bytes(5, "<</ShadingType 2/ColorSpace/DeviceRGB/Coords[0 0 16 0]/Domain[0 1]/Extend[true true]/Function 6 0 R>>", NULL, 0);
        objs[6] = make_obj_bytes(6, "<</FunctionType 3/Domain[0 1]/Bounds[0.5]/Encode[0 1 0 1]/Functions[7 0 R 8 0 R]>>", NULL, 0);
        objs[7] = make_obj_bytes(7, "<</FunctionType 0/Domain[0 1]/Range[0 1 0 1 0 1]/Size[2]/BitsPerSample 8>>", redSamples, sizeof(redSamples));
        objs[8] = make_obj_bytes(8, "<</FunctionType 2/Domain[0 1]/C0[0 0 1]/C1[0 0 1]/N 1>>", NULL, 0);

        CFDataRef pdf = build_pdf(objs, 8);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *p0 = pixel_at(bitmap, 0, 2);
        const unsigned char *p3 = pixel_at(bitmap, 3, 2);
        const unsigned char *p12 = pixel_at(bitmap, 12, 2);
        EXPECT(p0[0] > 200 && p0[1] < 30 && p0[2] < 30);
        EXPECT(p3[0] > 200 && p3[1] < 30 && p3[2] < 30);
        EXPECT(p12[0] < 30 && p12[1] < 30 && p12[2] > 200);
    }

    // Case 2: Axial shading whose /Function is directly a Type 0 sampled stream (solid green).
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj_bytes(1, "<</Type/Catalog/Pages 2 0 R>>", NULL, 0);
        objs[2] = make_obj_bytes(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL, 0);
        objs[3] = make_obj_bytes(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 16 4]/Contents 4 0 R/Resources<</Shading<</Sh0 5 0 R>>>>>>", NULL, 0);
        objs[4] = make_obj_bytes(4, "<<>>", (const unsigned char *)drawContent, strlen(drawContent));
        objs[5] = make_obj_bytes(5, "<</ShadingType 2/ColorSpace/DeviceRGB/Coords[0 0 16 0]/Domain[0 1]/Extend[true true]/Function 6 0 R>>", NULL, 0);
        objs[6] = make_obj_bytes(6, "<</FunctionType 0/Domain[0 1]/Range[0 1 0 1 0 1]/Size[2]/BitsPerSample 8>>", greenSamples, sizeof(greenSamples));

        CFDataRef pdf = build_pdf(objs, 6);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *p8 = pixel_at(bitmap, 8, 2);
        EXPECT(p8[0] < 30 && p8[1] > 200 && p8[2] < 30);
    }

    // Case 3: Single-function Type 3 stitching function with empty Bounds and constant Encode [1 1]
    // over a red-to-blue Type 0 stream. Must map every input cleanly to 1 (blue), never NaN (which falls back to 0/red).
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj_bytes(1, "<</Type/Catalog/Pages 2 0 R>>", NULL, 0);
        objs[2] = make_obj_bytes(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL, 0);
        objs[3] = make_obj_bytes(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 16 4]/Contents 4 0 R/Resources<</Shading<</Sh0 5 0 R>>>>>>", NULL, 0);
        objs[4] = make_obj_bytes(4, "<<>>", (const unsigned char *)drawContent, strlen(drawContent));
        objs[5] = make_obj_bytes(5, "<</ShadingType 2/ColorSpace/DeviceRGB/Coords[0 0 16 0]/Domain[0 1]/Extend[true true]/Function 6 0 R>>", NULL, 0);
        objs[6] = make_obj_bytes(6, "<</FunctionType 3/Domain[0 1]/Bounds[]/Encode[1 1]/Functions[7 0 R]>>", NULL, 0);
        objs[7] = make_obj_bytes(7, "<</FunctionType 0/Domain[0 1]/Range[0 1 0 1 0 1]/Size[2]/BitsPerSample 8>>", redToBlueSamples, sizeof(redToBlueSamples));

        CFDataRef pdf = build_pdf(objs, 7);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *p0 = pixel_at(bitmap, 0, 2);
        const unsigned char *p12 = pixel_at(bitmap, 12, 2);
        EXPECT(p0[0] < 30 && p0[1] < 30 && p0[2] > 200);
        EXPECT(p12[0] < 30 && p12[1] < 30 && p12[2] > 200);
    }

    // Case 4: Single-function Type 3 stitching function with zero-width subdomain (Domain [0.5 0.5]).
    // Exercises boundSpan == 0 without NaN, mapping to encode[0] (1 -> blue, distinct from NaN fallback 0/red).
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj_bytes(1, "<</Type/Catalog/Pages 2 0 R>>", NULL, 0);
        objs[2] = make_obj_bytes(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL, 0);
        objs[3] = make_obj_bytes(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 16 4]/Contents 4 0 R/Resources<</Shading<</Sh0 5 0 R>>>>>>", NULL, 0);
        objs[4] = make_obj_bytes(4, "<<>>", (const unsigned char *)drawContent, strlen(drawContent));
        objs[5] = make_obj_bytes(5, "<</ShadingType 2/ColorSpace/DeviceRGB/Coords[0 0 16 0]/Domain[0 1]/Extend[true true]/Function 6 0 R>>", NULL, 0);
        objs[6] = make_obj_bytes(6, "<</FunctionType 3/Domain[0.5 0.5]/Bounds[]/Encode[1 0]/Functions[7 0 R]>>", NULL, 0);
        objs[7] = make_obj_bytes(7, "<</FunctionType 0/Domain[0 1]/Range[0 1 0 1 0 1]/Size[2]/BitsPerSample 8>>", redToBlueSamples, sizeof(redToBlueSamples));

        CFDataRef pdf = build_pdf(objs, 7);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *p8 = pixel_at(bitmap, 8, 2);
        EXPECT(p8[0] < 30 && p8[1] < 30 && p8[2] > 200);
    }

    if (failures == 0)
        printf("PASS: coregraphics-pdf-stitching-stream-function\n");
    return failures != 0;
}
