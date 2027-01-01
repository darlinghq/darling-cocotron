/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * PDF 32000-1 contract exercised through CGContextDrawPDFPage:
 *  - 8.10.2 / 8.10.1: a form XObject is painted in its own graphics state: its Matrix is concatenated, its BBox
 *    (given by any two opposite corners, 7.9.5) clips it, and its changes to the graphics state do not leak out;
 *  - 11.6.6: a form with a transparency group is composited as a unit, using the alpha constant that was current
 *    when it was painted, while inside the group the alpha constant starts at 1;
 *  - 8.7.4.3 (sh with an axial shading, a stitching function and Extend) filled through a clipping path, whose
 *    function gives the colour components only (opaque), and marked-content operators (BDC/EMC) and compatibility
 *    sections (BX/EX) being ignorable;
 *  - 8.5.2.1: the re operator is a closed four-point path whose direction follows the signs of its width and height.
 */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } else printf("PASS %s\n", #cond); } while (0)

#define MAXOBJ 32
static char *objs[MAXOBJ];
static size_t objlen[MAXOBJ];

static void setobj(int n, const char *dict, const char *stream) {
    char *buf = malloc(strlen(dict) + (stream ? strlen(stream) : 0) + 128);
    int len = 0;
    if (stream) len = sprintf(buf, "%d 0 obj\n%.*s/Length %zu>>\nstream\n%s\nendstream\nendobj\n", n, (int) strlen(dict) - 2, dict, strlen(stream), stream);
    else len = sprintf(buf, "%d 0 obj\n%s\nendobj\n", n, dict);
    objs[n] = buf;
    objlen[n] = len;
}

// One 20x20 page; contents are the page content stream, resources fixed below.
static CFDataRef makePDF(const char *content, const char *formBBox, const char *formContent) {
    setobj(1, "<</Type/Catalog/Pages 2 0 R>>", NULL);
    setobj(2, "<</Type/Pages/Kids[3 0 R]/Count 1>>", NULL);
    setobj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]/Contents 4 0 R/Resources<</ExtGState<</GS0 5 0 R/GS1 6 0 R>>"
              "/Shading<</Sh0 7 0 R>>/XObject<</Fm0 10 0 R>>/Properties<</MC0 11 0 R>>>>>>", NULL);
    setobj(4, "<<>>", content);
    setobj(5, "<</Type/ExtGState/CA 0.5/ca 0.5>>", NULL);
    setobj(6, "<</Type/ExtGState/CA 1/ca 1>>", NULL);
    setobj(7, "<</ShadingType 2/ColorSpace/DeviceRGB/Coords[0 0 1 0]/Domain[0 1]/Extend[true true]/Function 8 0 R>>", NULL);
    setobj(8, "<</FunctionType 3/Domain[0 1]/Bounds[]/Encode[0 1]/Functions[9 0 R]>>", NULL);
    setobj(9, "<</FunctionType 2/Domain[0 1]/C0[1 0 0]/C1[1 0 0]/N 1.07>>", NULL);
    char dict[256];
    snprintf(dict, sizeof dict, "<</Type/XObject/Subtype/Form/BBox%s/Group<</S/Transparency/CS/DeviceRGB>>>>", formBBox);
    setobj(10, dict, formContent);
    setobj(11, "<</Type/OCG/Name(Layer 1)>>", NULL);

    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    const char *header = "%PDF-1.5\n";
    CFDataAppendBytes(data, (const UInt8 *) header, strlen(header));
    size_t offsets[MAXOBJ];
    for (int i = 1; i <= 11; i++) {
        offsets[i] = CFDataGetLength(data);
        CFDataAppendBytes(data, (const UInt8 *) objs[i], objlen[i]);
    }
    size_t xref = CFDataGetLength(data);
    char line[64];
    int n = sprintf(line, "xref\n0 12\n0000000000 65535 f \n");
    CFDataAppendBytes(data, (const UInt8 *) line, n);
    for (int i = 1; i <= 11; i++) {
        n = sprintf(line, "%010zu 00000 n \n", offsets[i]);
        CFDataAppendBytes(data, (const UInt8 *) line, n);
    }
    n = sprintf(line, "trailer\n<</Size 12/Root 1 0 R>>\nstartxref\n%zu\n%%%%EOF\n", xref);
    CFDataAppendBytes(data, (const UInt8 *) line, n);
    return data;
}

static unsigned char px[4];

static void render(const char *content, const char *bbox, const char *formContent) {
    CFDataRef data = makePDF(content, bbox, formContent);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 20, 20, 8, 80, space, kCGImageAlphaPremultipliedLast);
    CHECK(page != NULL);
    if (page != NULL) CGContextDrawPDFPage(context, page);
    static unsigned char saved[20 * 80];
    memcpy(saved, CGBitmapContextGetData(context), sizeof saved);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CGPDFDocumentRelease(document);
    CGDataProviderRelease(provider);
    CFRelease(data);
    memcpy((void *) px, "\0\0\0\0", 4);
    // keep the bitmap for pixel queries
    static unsigned char *keep;
    free(keep);
    keep = malloc(sizeof saved);
    memcpy(keep, saved, sizeof saved);
    extern unsigned char *g_bitmap;
    g_bitmap = keep;
}
unsigned char *g_bitmap;

// x, y with the origin at the lower left, like the page
static const unsigned char *at(int x, int y) { return g_bitmap + (19 - y) * 80 + x * 4; }

int main(void) {
    // A: a clipping path followed by sh, inside a BDC/EMC section and BX/EX: the shading fills only the clip.
    render("/OC /MC0 BDC q 4 4 10 10 re W n q /GS1 gs BX /Sh0 sh EX Q Q EMC", " [0 0 20 20]", "0 0 m");
    const unsigned char *in = at(8, 8), *out = at(1, 1);
    CHECK(in[0] > 240 && in[1] < 10 && in[2] < 10 && in[3] > 240); // shading colour (red), opaque
    CHECK(out[3] == 0);                                           // outside the clip nothing is painted

    // B: a form whose BBox is given by opposite corners (upper y first) clips to the normalised box and is
    // composited as a group with the alpha constant in effect when it was painted (0.5), although its content
    // sets the alpha constant to 1 itself.
    render("/GS0 gs /Fm0 Do", " [14 18 19 3]", "/GS1 gs 0 0 1 rg 0 0 20 20 re f");
    in = at(16, 10);
    out = at(5, 10);
    CHECK(in[2] > 110 && in[2] < 145 && in[3] > 110 && in[3] < 145); // blue at half opacity (premultiplied)
    CHECK(in[0] < 5 && in[1] < 5);
    CHECK(out[3] == 0);                                              // outside the BBox
    CHECK(at(16, 2)[3] == 0 && at(16, 19)[3] == 0);                  // above and below the box

    // C: the form's changes of the graphics state (here the fill colour) do not leak into the page.
    render("/Fm0 Do 1 0 0 rg 0 0 4 4 re f", " [14 3 19 18]", "0 0 1 rg 14 3 5 15 re f");
    in = at(2, 2);
    CHECK(in[0] > 240 && in[1] < 10 && in[2] < 10);
    in = at(16, 10);
    CHECK(in[2] > 240 && in[3] > 240);

    // D: re with one negative dimension runs the other way round (8.5.2.1), so with the non-zero winding rule the
    // second rectangle makes a hole in the first.
    render("0 0 1 rg 2 2 16 16 re 14 6 -8 8 re f", " [0 0 20 20]", "0 0 m");
    CHECK(at(3, 3)[2] > 240 && at(3, 3)[3] > 240);   // the ring is filled
    CHECK(at(10, 10)[3] == 0);                        // the hole is not

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
