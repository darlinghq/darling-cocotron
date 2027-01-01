// The deprecated document calls CGContextDrawPDFDocument, CGPDFDocumentGetMediaBox and CGPDFDocumentGetRotationAngle
// (CGContext.h and CGPDFDocument.h of the 10.x SDKs; pages count from 1). Observed on Mac OS X 10.14.4 (i386): drawing maps
// the media box onto the rectangle, each axis on its own, and leaves /Rotate out; a page the document does not have has a
// null media box and a rotation angle of 0, and draws nothing.
// Build: clang -framework CoreGraphics -framework CoreFoundation coregraphics-pdf-document-draw.c
// Exit code 0: passed.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

extern void CGContextDrawPDFDocument(CGContextRef, CGRect, CGPDFDocumentRef, int) __attribute__((weak_import));
extern CGRect CGPDFDocumentGetMediaBox(CGPDFDocumentRef, int) __attribute__((weak_import));
extern int CGPDFDocumentGetRotationAngle(CGPDFDocumentRef, int) __attribute__((weak_import));

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); failures++; } } while (0)

// One page: a red 20x40 rectangle at the media box's (0, 0) and a blue one at (80, 160)
static CGPDFDocumentRef makeDocument(const char *mediaBox, int rotate)
{
	static char pdf[2048];
	char objects[4][400];
	const char *content = "1 0 0 rg 0 0 20 40 re f 0 0 1 rg 80 160 20 40 re f";
	int offsets[4], n;

	snprintf(objects[0], 400, "<< /Type /Catalog /Pages 2 0 R >>");
	snprintf(objects[1], 400, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
	snprintf(objects[2], 400, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Rotate %d /Contents 4 0 R >>", mediaBox, rotate);
	snprintf(objects[3], 400, "<< /Length %d >>\nstream\n%s\nendstream", (int) strlen(content), content);
	n = sprintf(pdf, "%%PDF-1.4\n");
	for (int i = 0; i < 4; i++) {
		offsets[i] = n;
		n += sprintf(pdf + n, "%d 0 obj\n%s\nendobj\n", i + 1, objects[i]);
	}
	int xref = n;
	n += sprintf(pdf + n, "xref\n0 5\n0000000000 65535 f \n");
	for (int i = 0; i < 4; i++)
		n += sprintf(pdf + n, "%010d 00000 n \n", offsets[i]);
	n += sprintf(pdf + n, "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", xref);

	CFDataRef data = CFDataCreate(NULL, (const UInt8 *) pdf, n);
	CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
	CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);

	CGDataProviderRelease(provider);
	CFRelease(data);
	return document;
}

static unsigned char pixels[200 * 200 * 4];

// 'R', 'B' or '.' at (x, y) with y counted from the bottom
static char colorAt(int x, int y)
{
	const unsigned char *p = pixels + (199 - y) * 800 + x * 4;

	return p[0] > 128 && p[2] < 128 ? 'R' : p[2] > 128 && p[0] < 128 ? 'B' : '.';
}

static void draw(CGPDFDocumentRef document, CGRect rect, int page)
{
	memset(pixels, 255, sizeof(pixels));
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, 200, 200, 8, 800, space, kCGImageAlphaNoneSkipLast);

	CGContextDrawPDFDocument(context, rect, document, page);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
}

int main(void)
{
	if (!CGContextDrawPDFDocument || !CGPDFDocumentGetMediaBox || !CGPDFDocumentGetRotationAngle) {
		puts("FAIL: missing function");
		return 1;
	}
	CGPDFDocumentRef document = makeDocument("[0 0 100 200]", 90);

	CHECK(document != NULL);
	CHECK(CGRectEqualToRect(CGPDFDocumentGetMediaBox(document, 1), CGRectMake(0, 0, 100, 200)));
	CHECK(CGPDFDocumentGetRotationAngle(document, 1) == 90);
	CHECK(CGRectIsNull(CGPDFDocumentGetMediaBox(document, 0)) && CGRectIsNull(CGPDFDocumentGetMediaBox(document, 2)));
	CHECK(CGPDFDocumentGetRotationAngle(document, 0) == 0 && CGPDFDocumentGetRotationAngle(document, 2) == 0);

	// 100x200 onto 200x200: x doubled, y unchanged, not turned
	draw(document, CGRectMake(0, 0, 200, 200), 1);
	CHECK(colorAt(5, 5) == 'R' && colorAt(35, 35) == 'R' && colorAt(45, 5) == '.' && colorAt(5, 45) == '.');
	CHECK(colorAt(165, 165) == 'B' && colorAt(195, 195) == 'B' && colorAt(155, 195) == '.');
	// onto (50, 0, 50, 100): both halved
	draw(document, CGRectMake(50, 0, 50, 100), 1);
	CHECK(colorAt(55, 5) == 'R' && colorAt(95, 85) == 'B' && colorAt(45, 5) == '.');
	draw(document, CGRectMake(0, 0, 200, 200), 2);
	CHECK(colorAt(5, 5) == '.');
	CGPDFDocumentRelease(document);

	// a media box whose origin is not (0, 0): the page's (10, 20) goes to the rectangle's origin
	document = makeDocument("[10 20 110 220]", 0);
	CHECK(CGRectEqualToRect(CGPDFDocumentGetMediaBox(document, 1), CGRectMake(10, 20, 100, 200)));
	draw(document, CGRectMake(0, 0, 200, 200), 1);
	CHECK(colorAt(145, 145) == 'B' && colorAt(175, 175) == 'B' && colorAt(185, 165) == '.');
	CHECK(colorAt(5, 5) == 'R' && colorAt(25, 5) == '.');
	CGPDFDocumentRelease(document);
	puts(failures ? "FAILED" : "PASSED");
	return failures != 0;
}
