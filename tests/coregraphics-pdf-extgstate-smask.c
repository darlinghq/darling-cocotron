// CFLAGS: -framework CoreFoundation -framework CoreGraphics
// Regression test for PDF ExtGState /SMask soft masks (ISO 32000-1 11.6.5):
// - Case 1: /S /Alpha with partial alpha group on the left half
// - Case 2: /S /Luminosity with default black /BC and /BBox clipping
// - Case 3: /S /Luminosity with white /BC [1 1 1] outside /BBox
// - Case 4: /SMask /None clearing soft mask inside the same q...Q while keeping path clip
// - Case 5: /TR inverting transfer function and q/Q graphics state restore
// - Case 6: Vertically asymmetric /S /Alpha mask (catches vertical-flip bugs)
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

static CFDataRef make_obj(int n, const char *dict, const char *stream) {
    CFMutableDataRef out = CFDataCreateMutable(NULL, 0);
    char hdr[512];
    int hlen;
    if (stream != NULL) {
        size_t slen = strlen(stream);
        hlen = snprintf(hdr, sizeof(hdr), "%d 0 obj\n%.*s/Length %zu>>\nstream\n",
                        n, (int)strlen(dict) - 2, dict, slen);
        CFDataAppendBytes(out, (const UInt8 *)hdr, hlen);
        CFDataAppendBytes(out, (const UInt8 *)stream, slen);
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

static int render_pdf(CFDataRef pdfData, unsigned char bitmap[20 * 20 * 4]) {
    memset(bitmap, 0, 20 * 20 * 4);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(pdfData);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGPDFPageRef page = document ? CGPDFDocumentGetPage(document, 1) : NULL;
    if (!page) {
        if (document) CGPDFDocumentRelease(document);
        if (provider) CGDataProviderRelease(provider);
        return 0;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(bitmap, 20, 20, 8, 20 * 4, space, kCGImageAlphaPremultipliedLast);
    if (context) {
        CGContextDrawPDFPage(context, page);
        CGContextRelease(context);
    }
    CGColorSpaceRelease(space);
    CGPDFDocumentRelease(document);
    CGDataProviderRelease(provider);
    return context != NULL;
}

// x, y with origin at lower-left, matching PDF page coordinates.
static const unsigned char *px(const unsigned char bitmap[20 * 20 * 4], int x, int y) {
    return bitmap + (19 - y) * 20 * 4 + x * 4;
}

int main(void) {
    unsigned char bitmap[20 * 20 * 4];

    // Case 1: /S /Alpha mask at ca=0.5 on left half [0 0 10 20], transparent on right half.
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
        objs[2] = make_obj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
        objs[3] = make_obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R>>>>>>", NULL);
        objs[4] = make_obj(4, "<<>>", "q /GS0 gs 1 0 0 rg 0 0 20 20 re f Q");
        objs[5] = make_obj(5, "<</Type/ExtGState/SMask<</Type/Mask/S/Alpha/G 6 0 R>>>>", NULL);
        objs[6] = make_obj(6, "<</Type/XObject/Subtype/Form/BBox[0 0 20 20]/Group<</S/Transparency/CS/DeviceRGB>>/Resources<</ExtGState<</GA 7 0 R>>>>>>",
                           "/GA gs 1 1 1 rg 0 0 10 20 re f");
        objs[7] = make_obj(7, "<</Type/ExtGState/ca 0.5>>", NULL);

        CFDataRef pdf = build_pdf(objs, 7);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *left = px(bitmap, 5, 10);
        const unsigned char *right = px(bitmap, 15, 10);
        EXPECT(left[0] >= 100 && left[0] <= 155 && left[1] < 10 && left[2] < 10);
        EXPECT(left[3] >= 100 && left[3] <= 155);
        EXPECT(right[3] == 0);
    }

    // Case 2: /S /Luminosity with default black /BC, /BBox [0 0 16 20].
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
        objs[2] = make_obj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
        objs[3] = make_obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R>>>>>>", NULL);
        objs[4] = make_obj(4, "<<>>", "q /GS0 gs 0 0 1 rg 0 0 20 20 re f Q");
        objs[5] = make_obj(5, "<</Type/ExtGState/SMask<</Type/Mask/S/Luminosity/G 6 0 R>>>>", NULL);
        objs[6] = make_obj(6, "<</Type/XObject/Subtype/Form/BBox[0 0 16 20]/Group<</S/Transparency/CS/DeviceRGB>>>>",
                           "1 1 1 rg 0 0 8 20 re f 0.5 0.5 0.5 rg 8 0 8 20 re f");

        CFDataRef pdf = build_pdf(objs, 6);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *whiteArea = px(bitmap, 4, 10);
        const unsigned char *grayArea = px(bitmap, 12, 10);
        const unsigned char *outside = px(bitmap, 18, 10);
        EXPECT(whiteArea[2] > 240 && whiteArea[3] > 240);
        EXPECT(grayArea[2] >= 100 && grayArea[2] <= 155 && grayArea[3] >= 100 && grayArea[3] <= 155);
        EXPECT(outside[3] == 0);
    }

    // Case 3: /S /Luminosity with white /BC [1 1 1]; black inside /BBox [0 0 10 20] hides, outside reveals.
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
        objs[2] = make_obj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
        objs[3] = make_obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R>>>>>>", NULL);
        objs[4] = make_obj(4, "<<>>", "q /GS0 gs 0 1 0 rg 0 0 20 20 re f Q");
        objs[5] = make_obj(5, "<</Type/ExtGState/SMask<</Type/Mask/S/Luminosity/BC[1 1 1]/G 6 0 R>>>>", NULL);
        objs[6] = make_obj(6, "<</Type/XObject/Subtype/Form/BBox[0 0 10 20]/Group<</S/Transparency/CS/DeviceRGB>>>>",
                           "0 0 0 rg 0 0 10 20 re f");

        CFDataRef pdf = build_pdf(objs, 6);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *inside = px(bitmap, 5, 10);
        const unsigned char *outside = px(bitmap, 15, 10);
        EXPECT(inside[3] == 0);
        EXPECT(outside[1] > 240 && outside[3] > 240);
    }

    // Case 4: /SMask /None clears soft mask inside the same q...Q block without dropping the path clip.
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
        objs[2] = make_obj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
        objs[3] = make_obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R/GSN 7 0 R>>>>>>", NULL);
        objs[4] = make_obj(4, "<<>>", "q 2 2 16 16 re W n /GS0 gs 1 0 0 rg 0 0 20 20 re f /GSN gs 0 1 0 rg 12 4 4 12 re f 0 0 1 rg 0 0 2 2 re f Q");
        objs[5] = make_obj(5, "<</Type/ExtGState/SMask<</Type/Mask/S/Alpha/G 6 0 R>>>>", NULL);
        objs[6] = make_obj(6, "<</Type/XObject/Subtype/Form/BBox[0 0 20 20]/Group<</S/Transparency/CS/DeviceRGB>>>>",
                           "1 1 1 rg 0 0 10 20 re f");
        objs[7] = make_obj(7, "<</Type/ExtGState/SMask/None>>", NULL);

        CFDataRef pdf = build_pdf(objs, 7);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *unmasked = px(bitmap, 14, 10);
        const unsigned char *outsideClip = px(bitmap, 1, 1);
        EXPECT(unmasked[1] > 240 && unmasked[3] > 240);
        EXPECT(outsideClip[3] == 0);
    }

    // Case 5: /TR inverting transfer function and q/Q graphics state restore.
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
        objs[2] = make_obj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
        objs[3] = make_obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R>>>>>>", NULL);
        objs[4] = make_obj(4, "<<>>", "q /GS0 gs 1 0 0 rg 0 0 20 20 re f Q 0 0 1 rg 2 2 6 6 re f");
        objs[5] = make_obj(5, "<</Type/ExtGState/SMask<</Type/Mask/S/Alpha/G 6 0 R/TR 7 0 R>>>>", NULL);
        objs[6] = make_obj(6, "<</Type/XObject/Subtype/Form/BBox[0 0 20 20]/Group<</S/Transparency/CS/DeviceRGB>>>>",
                           "1 1 1 rg 0 0 10 20 re f");
        objs[7] = make_obj(7, "<</FunctionType 2/Domain[0 1]/Range[0 1]/C0[1]/C1[0]/N 1>>", NULL);

        CFDataRef pdf = build_pdf(objs, 7);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *maskedOut = px(bitmap, 5, 10);
        const unsigned char *revealed = px(bitmap, 15, 10);
        const unsigned char *afterRestore = px(bitmap, 5, 5);
        EXPECT(maskedOut[3] == 0);
        EXPECT(revealed[0] > 240 && revealed[3] > 240);
        EXPECT(afterRestore[2] > 240 && afterRestore[3] > 240);
    }

    // Case 6: Vertically asymmetric /S /Alpha mask on bottom half [0 0 20 10] in PDF coords.
    {
        CFDataRef objs[MAXOBJ] = {0};
        objs[1] = make_obj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
        objs[2] = make_obj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
        objs[3] = make_obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R>>>>>>", NULL);
        objs[4] = make_obj(4, "<<>>", "q /GS0 gs 1 0 0 rg 0 0 20 20 re f Q");
        objs[5] = make_obj(5, "<</Type/ExtGState/SMask<</Type/Mask/S/Alpha/G 6 0 R>>>>", NULL);
        objs[6] = make_obj(6, "<</Type/XObject/Subtype/Form/BBox[0 0 20 20]/Group<</S/Transparency/CS/DeviceRGB>>>>",
                           "1 1 1 rg 0 0 20 10 re f");

        CFDataRef pdf = build_pdf(objs, 6);
        EXPECT(render_pdf(pdf, bitmap));
        CFRelease(pdf);

        const unsigned char *bottom = px(bitmap, 10, 5);
        const unsigned char *top = px(bitmap, 10, 15);
        EXPECT(bottom[0] > 240 && bottom[3] > 240);
        EXPECT(top[3] == 0);
    }

    if (failures == 0)
        printf("PASS: coregraphics-pdf-extgstate-smask\n");
    return failures != 0;
}
