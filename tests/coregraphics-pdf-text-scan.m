#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// What reading the text of a page needs from the scanner (ISO 32000-1): literal strings with
// parentheses and backslashes (7.3.4.2), inline images whose data is no tokens (8.9.7), inherited
// resources (7.7.3.4), and resources that still read as before after the page was drawn. Exits
// non-zero on failure.

static int failures;
#define CHECK(condition) \
    do { if (!(condition)) { printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

// A document with one page. Object 1 is the catalog, 2 the page tree, 3 the page, 4 its content
// stream and 5 a font; the resources are on the page or on the page tree.
static CGPDFDocumentRef openPDF(NSString *content, BOOL inherited) {
    NSString *resources = @"/Resources << /Font << /F1 5 0 R >> >>";
    NSArray *objects = [NSArray arrayWithObjects:
        @"<< /Type /Catalog /Pages 2 0 R >>",
        [NSString stringWithFormat:@"<< /Type /Pages /Kids [3 0 R] /Count 1 %@ >>", inherited ? resources : @""],
        [NSString stringWithFormat:@"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /Contents 4 0 R %@ >>",
            inherited ? @"/Resources null" : resources],
        [NSString stringWithFormat:@"<< /Length %lu >>\nstream\n%@\nendstream",
            (unsigned long)[content length], content],
        @"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>", nil];
    NSMutableData *data = [NSMutableData dataWithData:[@"%PDF-1.4\n" dataUsingEncoding:NSASCIIStringEncoding]];
    NSMutableString *table = [NSMutableString stringWithFormat:@"xref\n0 %lu\n0000000000 65535 f \n",
        (unsigned long)[objects count] + 1];
    for (NSUInteger i = 0; i < [objects count]; i++) {
        [table appendFormat:@"%010lu 00000 n \n", (unsigned long)[data length]];
        [data appendData:[[NSString stringWithFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1,
            [objects objectAtIndex:i]] dataUsingEncoding:NSASCIIStringEncoding]];
    }
    NSUInteger xref = [data length];
    [data appendData:[[NSString stringWithFormat:@"%@trailer\n<< /Size %lu /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n",
        table, (unsigned long)[objects count] + 1, (unsigned long)xref] dataUsingEncoding:NSASCIIStringEncoding]];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return document;
}

struct Seen {
    NSMutableArray *strings;
    int images;
};

static void showString(CGPDFScannerRef scanner, void *info) {
    CGPDFStringRef string = NULL;
    if (CGPDFScannerPopString(scanner, &string))
        [((struct Seen *)info)->strings addObject:[[[NSString alloc] initWithBytes:CGPDFStringGetBytePtr(string)
            length:CGPDFStringGetLength(string) encoding:NSISOLatin1StringEncoding] autorelease]];
}

static void endImage(CGPDFScannerRef scanner, void *info) {
    ((struct Seen *)info)->images++;
}

// Scans the page with callbacks for Tj and EI only.
static bool scan(NSString *content, struct Seen *seen) {
    CGPDFDocumentRef document = openPDF(content, NO);
    CGPDFContentStreamRef stream = CGPDFContentStreamCreateWithPage(CGPDFDocumentGetPage(document, 1));
    CGPDFOperatorTableRef table = CGPDFOperatorTableCreate();
    CGPDFOperatorTableSetCallback(table, "Tj", showString);
    CGPDFOperatorTableSetCallback(table, "EI", endImage);
    seen->strings = [NSMutableArray array];
    seen->images = 0;
    CGPDFScannerRef scanner = CGPDFScannerCreate(stream, table, seen);
    bool result = CGPDFScannerScan(scanner);
    CGPDFScannerRelease(scanner);
    CGPDFOperatorTableRelease(table);
    CGPDFContentStreamRelease(stream);
    CGPDFDocumentRelease(document);
    return result;
}

static void testStrings(void) {
    struct Seen seen;
    CHECK(scan(@"(x(y(z))w) Tj (a(b)\\)c) Tj (\\q\\(\\\\) Tj (a\\\r\nb\\\nc\\\rd) Tj (p(q\\)r)s) Tj (\\101(\\102)) Tj",
        &seen));
    NSArray *expected = [NSArray arrayWithObjects:@"x(y(z))w", @"a(b))c", @"q(\\", @"abcd", @"p(q)r)s", @"A(B)", nil];
    if (![seen.strings isEqualToArray:expected]) {
        printf("FAIL: strings are %s\n", [[seen.strings description] UTF8String]);
        failures++;
    }
    CHECK(scan(@"(a\r\nb\rc\n\\)) Tj", &seen));
    CHECK([seen.strings isEqualToArray:[NSArray arrayWithObject:@"a\nb\nc\n)"]]);
    CHECK(!scan(@"(a(b) Tj", &seen));
    CHECK(!scan(@"(a\\n(b) Tj", &seen));
}

static void testInlineImages(void) {
    struct Seen seen;
    // the data holds "(" and an EI that nothing delimits
    CHECK(scan(@"BI /W 1 /H 1 /CS /G /BPC 8 ID ( EIx)( EI (after) Tj", &seen));
    CHECK(seen.images == 1 && [seen.strings isEqualToArray:[NSArray arrayWithObject:@"after"]]);
    CHECK(!scan(@"BI /W 1 /H 1 /CS /G /BPC 8 ID abc (lost) Tj", &seen));
    // the text between two images stays, although only the second EI has white space before it
    CHECK(scan(@"BI /F /A85 /W 1 /H 1 /CS /G /BPC 8 ID z~>EI (between) Tj BI /F /A85 /W 1 /H 1 /CS /G /BPC 8 ID z~> EI", &seen));
    CHECK(seen.images == 2 && [seen.strings isEqualToArray:[NSArray arrayWithObject:@"between"]]);
}

// One image followed by (after) Tj: the scan finds one EI and then the string.
static BOOL scansPast(NSString *image) {
    struct Seen seen;
    return scan([image stringByAppendingString:@" (after) Tj"], &seen) && seen.images == 1 &&
        [seen.strings isEqualToArray:[NSArray arrayWithObject:@"after"]];
}

static void testInlineImageEnds(void) {
    // no white space before EI: the size says where the data ends, or ~> does
    CHECK(scansPast(@"BI /W 1 /H 1 /CS /G /BPC 8 ID xEI"));
    CHECK(scansPast(@"BI /F /A85 /W 1 /H 1 /CS /G /BPC 8 ID z~>EI"));
    // data that holds a delimited EI
    CHECK(scansPast(@"BI /W 6 /H 1 /CS /G /BPC 8 ID a EI ( EI"));
    CHECK(scansPast(@"BI /Width 2 /Height 1 /ColorSpace /DeviceRGB /BitsPerComponent 8 ID a EI ( EI"));
    CHECK(scansPast(@"BI /F /Fl /L 6 /W 1 /H 1 /CS /G /BPC 8 ID a EI ( EI"));
}

// Draws the page on white and tells whether the pixel in the middle is black and the corner white.
static BOOL drawsSquare(CGPDFPageRef page) {
    unsigned char pixels[10 * 10 * 4];
    memset(pixels, 0xFF, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 10, 10, 8, 10 * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    BOOL drawn = NO;
    @try {
        CGContextDrawPDFPage(context, page);
        drawn = pixels[(5 * 10 + 5) * 4] == 0 && pixels[0] == 0xFF;
    } @catch (NSException *exception) {
        printf("FAIL: drawing raised %s\n", [[exception reason] UTF8String]);
    }
    CGContextRelease(context);
    return drawn;
}

// An image that declares far more data than there is, then a square.
static void testDrawingAfterInlineImage(void) {
    CGPDFDocumentRef document = openPDF(@"BI /W 100 /H 100 /CS /G /BPC 8 ID ( EIx EI 0 g 2 2 6 6 re f", NO);
    CHECK(drawsSquare(CGPDFDocumentGetPage(document, 1)));
    CGPDFDocumentRelease(document);
}

static void testDrawingAfterBareEnd(void) {
    CGPDFDocumentRef document = openPDF(@"BI /W 1 /H 1 /CS /G /BPC 8 ID xEI 0 g 2 2 6 6 re f", NO);
    CHECK(drawsSquare(CGPDFDocumentGetPage(document, 1)));
    CGPDFDocumentRelease(document);
}

static void testInheritedResources(void) {
    CGPDFDocumentRef document = openPDF(@"", YES);
    CGPDFContentStreamRef stream = CGPDFContentStreamCreateWithPage(CGPDFDocumentGetPage(document, 1));
    CHECK(CGPDFContentStreamGetResource(stream, "Font", "F1") != NULL);
    CGPDFContentStreamRelease(stream);
    CGPDFDocumentRelease(document);
}

static void testResourcesAfterDrawing(void) {
    CGPDFDocumentRef document = openPDF(@"BT /F1 2 Tf (x) Tj ET 0 g 2 2 6 6 re f", NO);
    CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
    for (int i = 0; i < 2; i++) {
        CHECK(drawsSquare(page));
        CGPDFDictionaryRef resources = NULL, fonts = NULL, font = NULL;
        CHECK(CGPDFDictionaryGetDictionary(CGPDFPageGetDictionary(page), "Resources", &resources) &&
              CGPDFDictionaryGetDictionary(resources, "Font", &fonts) &&
              CGPDFDictionaryGetDictionary(fonts, "F1", &font));
    }
    CGPDFDocumentRelease(document);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(60);
    testStrings();
    testInlineImages();
    testInlineImageEnds();
    testDrawingAfterInlineImage();
    testDrawingAfterBareEnd();
    testInheritedResources();
    testResourcesAfterDrawing();
    [pool drain];
    if (failures) {
        printf("FAIL: %d checks\n", failures);
        return 1;
    }
    puts("PDF text scanning passed");
    return 0;
}
