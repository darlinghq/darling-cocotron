#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Inline images of a page (ISO 32000-1 8.9.7) drawn into a bitmap: abbreviated keys and values, the
// colour spaces, image masks, Decode, the filters, and images that cannot be drawn. After each one a
// blue inline image is drawn beside it, which shows that the rest of the page is still there. Exits
// non-zero on failure.

static int failures;

#define BYTES(literal) [NSData dataWithBytes:literal length:sizeof(literal) - 1]

static NSData *join(NSArray *parts) {
    NSMutableData *data = [NSMutableData data];
    for (id part in parts)
        [data appendData:[part isKindOfClass:[NSData class]] ? part
            : [(NSString *)part dataUsingEncoding:NSASCIIStringEncoding]];
    return data;
}

static NSData *stream(NSString *entries, NSData *data) {
    return join([NSArray arrayWithObjects:[NSString stringWithFormat:@"<< %@ /Length %lu >>\nstream\n", entries,
        (unsigned long)[data length]], data, @"\nendstream", nil]);
}

// One page of 20 by 10. Object 4 is its content, object 5 the extra one that the resources may name.
static CGPDFDocumentRef openPDF(NSData *content, NSString *resources, NSData *extra) {
    NSArray *objects = [NSArray arrayWithObjects:
        BYTES("<< /Type /Catalog /Pages 2 0 R >>"),
        BYTES("<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
        join([NSArray arrayWithObject:[NSString stringWithFormat:
            @"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 20 10] /Contents 4 0 R /Resources << %@ >> >>", resources]]),
        stream(@"", content),
        extra != nil ? extra : BYTES("null"), nil];
    NSMutableData *data = [NSMutableData dataWithData:BYTES("%PDF-1.5\n")];
    NSMutableString *table = [NSMutableString stringWithFormat:@"xref\n0 %lu\n0000000000 65535 f \n",
        (unsigned long)[objects count] + 1];
    for (NSUInteger i = 0; i < [objects count]; i++) {
        [table appendFormat:@"%010lu 00000 n \n", (unsigned long)[data length]];
        [data appendData:join([NSArray arrayWithObjects:[NSString stringWithFormat:@"%lu 0 obj\n", (unsigned long)i + 1],
            [objects objectAtIndex:i], @"\nendobj\n", nil])];
    }
    NSUInteger xref = [data length];
    [data appendData:join([NSArray arrayWithObject:[NSString stringWithFormat:
        @"%@trailer\n<< /Size %lu /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n",
        table, (unsigned long)[objects count] + 1, (unsigned long)xref]])];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return document;
}

// The colours in the middle of the four quarters of the left half of the page (top row first), or
// "no neighbour" when the blue image after them is missing.
static NSString *draw(NSData *content, NSString *resources, NSData *extra) {
    unsigned char pixels[10 * 20 * 4];
    memset(pixels, 0xFF, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 20, 10, 8, 20 * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGPDFDocumentRef document = openPDF(join([NSArray arrayWithObjects:content,
        BYTES(" q 6 0 0 6 12 2 cm BI /W 1 /H 1 /CS /RGB /BPC 8 ID \x00\x00\xff\nEI Q"), nil]),
        resources, extra);
    NSString *result = nil;
    @try {
        CGContextDrawPDFPage(context, CGPDFDocumentGetPage(document, 1));
    } @catch (NSException *exception) {
        result = [NSString stringWithFormat:@"raised %@", [exception reason]];
    }
    CGPDFDocumentRelease(document);
    CGContextRelease(context);
    if (result != nil)
        return result;
    const unsigned char *blue = pixels + (5 * 20 + 15) * 4;
    if (blue[0] != 0 || blue[1] != 0 || blue[2] != 0xFF)
        return @"no neighbour";
    static const int at[4][2] = {{2, 2}, {7, 2}, {2, 7}, {7, 7}};
    NSMutableArray *colors = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        const unsigned char *p = pixels + (at[i][1] * 20 + at[i][0]) * 4;
        [colors addObject:[NSString stringWithFormat:@"%02x%02x%02x", p[0], p[1], p[2]]];
    }
    return [colors componentsJoinedByString:@" "];
}

// An inline image over the left half of the page.
static NSData *image(NSString *dictionary, NSData *data) {
    return join([NSArray arrayWithObjects:
        [NSString stringWithFormat:@"q 10 0 0 10 0 0 cm BI %@ ID ", dictionary], data, @"\nEI Q", nil]);
}

// An image XObject as object 5, drawn over the left half of the page.
#define XOBJECT text(@"q 10 0 0 10 0 0 cm /Im Do Q")
#define XOBJECTS @"/XObject << /Im 5 0 R >>"
#define GRAY_XOBJECT @"/Width 2 /Height 2 /ColorSpace /DeviceGray /BitsPerComponent 8"

static NSData *xobject(NSString *entries, NSData *data) {
    return stream([@"/Type /XObject /Subtype /Image " stringByAppendingString:entries], data);
}

static NSData *text(NSString *string) {
    return [string dataUsingEncoding:NSASCIIStringEncoding];
}

static void expect(int line, NSString *got, NSString *expected) {
    if (![got isEqualToString:expected]) {
        printf("FAIL line %d: %s, expected %s\n", line, [got UTF8String], [expected UTF8String]);
        failures++;
    }
}
#define DRAWS(content, expected) expect(__LINE__, draw(content, @"", nil), expected)
#define DRAWS_WITH(content, resources, extra, expected) expect(__LINE__, draw(content, resources, extra), expected)

#define K @"000000"
#define W @"ffffff"
#define COLORS(a, b, c, d) [NSString stringWithFormat:@"%@ %@ %@ %@", a, b, c, d]
#define NOTHING COLORS(W, W, W, W)
#define CHECKERS COLORS(K, W, W, K)
#define FOUR COLORS(@"ff0000", @"00ff00", @"0000ff", @"ffff00")
#define GRAY @"/W 2 /H 2 /CS /G /BPC 8"
// CHECKERS as gray samples
#define SAMPLES BYTES("\x00\xff\xff\x00")

// A black JPEG of 8 by 8 gray samples, in hexadecimal.
#define GRAY_JPEG \
    @"ffd8 ffdb004300 0101010101010101 0101010101010101 0101010101010101 0101010101010101 " \
    @"0101010101010101 0101010101010101 0101010101010101 0101010101010101 ffc0000b080008000801011100 " \
    @"ffc4001400 01000000000000000000000000000000 0b ffc4001410 01000000000000000000000000000000 00 " \
    @"ffda0008010100003f00 3ff7 ffd9>"
// A cyan JPEG of 8 by 8 CMYK samples stored inverted, as Adobe programs do.
#define CMYK_JPEG \
    @"ffd8ffee000e41646f626500640000000000ffdb00430001010101010101010101010101010101010101010101010101" \
    @"010101010101010101010101010101010101010101010101010101010101010101010101010101ffc000140800080008" \
    @"04011100021100031100041100ffc4001500010100000000000000000000000000000a0bffc400141001000000000000" \
    @"00000000000000000000ffda000e040100020003000400003f009ff9fc1fc1fc3fffd9>"

static void testColorSpaces(void) {
    DRAWS(image(GRAY, SAMPLES), CHECKERS);
    DRAWS(image(@"/Width 2 /Height 2 /ColorSpace /DeviceRGB /BitsPerComponent 8",
        BYTES("\xff\x00\x00\x00\xff\x00\x00\x00\xff\xff\xff\x00")), FOUR);
    DRAWS(image(@"/W 2 /H 2 /CS /RGB /BPC 8", BYTES("\xff\x00\x00\x00\xff\x00\x00\x00\xff\xff\xff\x00")), FOUR);
    DRAWS(image(@"/W 2 /H 2 /CS /CMYK /BPC 8",
        BYTES("\x00\x00\x00\xff\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xff")), CHECKERS);
    // a name of the page's ColorSpace resources
    DRAWS_WITH(image(@"/W 2 /H 2 /CS /CS0 /BPC 8", BYTES("\x00\x01\x02\x03")),
        @"/ColorSpace << /CS0 [/Indexed /DeviceRGB 3 <ff0000 00ff00 0000ff ffff00>] >>", nil, FOUR);
    DRAWS_WITH(image(@"/W 2 /H 2 /CS /CS0 /BPC 8", BYTES("\x00\x01\x02\x03")), @"/ColorSpace << /CS0 5 0 R >>",
        text(@"[/Indexed /DeviceRGB 3 <ff0000 00ff00 0000ff ffff00>]"), FOUR);
    // a table that is a stream
    DRAWS_WITH(image(@"/W 2 /H 2 /CS /CS0 /BPC 8", BYTES("\x00\x01\x02\x03")),
        @"/ColorSpace << /CS0 [/Indexed /DeviceRGB 3 5 0 R] >>",
        stream(@"", BYTES("\xff\x00\x00\x00\xff\x00\x00\x00\xff\xff\xff\x00")), FOUR);
    DRAWS(image(@"/W 2 /H 2 /CS [/I /RGB 3 <ff0000 00ff00 0000ff ffff00>] /BPC 8", BYTES("\x00\x01\x02\x03")), FOUR);
    // a name of the resources of a form
    DRAWS_WITH(text(@"q /Fm Do Q"), @"/XObject << /Fm 5 0 R >>",
        stream(@"/Type /XObject /Subtype /Form /BBox [0 0 20 10] "
            @"/Resources << /ColorSpace << /CS0 [/Indexed /DeviceRGB 3 <ff0000 00ff00 0000ff ffff00>] >> >>",
            image(@"/W 2 /H 2 /CS /CS0 /BPC 8", BYTES("\x00\x01\x02\x03"))), FOUR);
    // packed samples of image XObjects
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(@"/Width 2 /Height 2 /BitsPerComponent 2 "
        @"/ColorSpace [/Indexed /DeviceRGB 3 <ff0000 00ff00 0000ff ffff00>]", BYTES("\x10\xb0")), FOUR);
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(@"/Width 2 /Height 2 /BitsPerComponent 4 /ColorSpace /DeviceRGB",
        BYTES("\xf0\x00\xf0\x00\xff\xf0")), FOUR);
    // packed indexes, two to a row
    DRAWS(image(@"/W 2 /H 2 /CS [/Indexed /DeviceRGB 3 <ff0000 00ff00 0000ff ffff00>] /BPC 2", BYTES("\x10\xb0")), FOUR);
}

static void testMasksAndDecode(void) {
    // a sample 0 paints with the fill colour
    NSData *mask = image(@"/IM true /W 2 /H 2", BYTES("\x40\x80"));
    DRAWS(join([NSArray arrayWithObjects:@"1 0 0 rg ", mask, nil]), COLORS(@"ff0000", W, W, @"ff0000"));
    DRAWS(join([NSArray arrayWithObjects:@"1 0 0 rg ", image(@"/ImageMask true /W 2 /H 2 /BPC 1 /D [1 0]",
        BYTES("\x40\x80")), nil]), COLORS(W, @"ff0000", @"ff0000", W));
    DRAWS(image(GRAY @" /D [1 0]", SAMPLES), COLORS(W, K, K, W));
    DRAWS(image(GRAY @" /Decode [0 1]", SAMPLES), CHECKERS);
    DRAWS(image(@"/W 2 /H 2 /CS [/I /RGB 3 <ff0000 00ff00 0000ff ffff00>] /BPC 8 /D [3 -252]",
        BYTES("\x00\x01\x02\x03")), COLORS(@"ffff00", @"0000ff", @"00ff00", @"ff0000"));
    // an image XObject takes the same Decode
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(GRAY_XOBJECT @" /Decode [1 0]", SAMPLES), COLORS(W, K, K, W));
    DRAWS(image(@"/W 2 /H 2 /CS /G /BPC 16 /D [1 0]", BYTES("\x00\x00\xff\xff\xff\xff\x00\x00")),
        COLORS(W, K, K, W));
    // of two entries with one key the last one counts
    DRAWS(image(@"/W 2 /H 9 /H 2 /CS /G /BPC 8 /D [0 1] /D [1 0]", SAMPLES), COLORS(W, K, K, W));
}

#define CYAN @"00ffff"

// The JPEG decoder converts four components to RGB itself.
static void testCMYKJPEG(void) {
    NSString *cyan = COLORS(CYAN, CYAN, CYAN, CYAN);
    DRAWS(image(@"/W 8 /H 8 /CS /CMYK /BPC 8 /F [/AHx /DCT] /D [1 0 1 0 1 0 1 0]", text(CMYK_JPEG)), cyan);
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(@"/Width 8 /Height 8 /BitsPerComponent 8 /ColorSpace /DeviceCMYK "
        @"/Filter [/ASCIIHexDecode /DCTDecode] /Decode [1 0 1 0 1 0 1 0]", text(CMYK_JPEG)), cyan);
}

static void testFilters(void) {
    DRAWS(image(GRAY @" /F /AHx", text(@"00 FF\nff 0>")), CHECKERS);
    DRAWS(image(GRAY @" /Filter /ASCIIHexDecode", text(@"00ffff00>")), CHECKERS);
    DRAWS(image(GRAY @" /F /A85", text(@"!<<'!~>")), CHECKERS);
    DRAWS(image(GRAY @" /F /RL", BYTES("\x00\x00\xff\xff\x00\x00\x80")), CHECKERS);
    DRAWS(image(GRAY @" /F /Fl", BYTES("\x78\x9c\x63\xf8\xff\x9f\x01\x00\x04\xff\x01\xff")), CHECKERS);
    DRAWS(image(GRAY @" /F [/AHx /Fl]", text(@"789c63f8ff9f010004ff01ff>")), CHECKERS);
    DRAWS(image(GRAY @" /F [/AHx /LZW]", text(@"80001feff00404>")), CHECKERS);
    DRAWS(image(GRAY @" /F [/AHx /Fl] /DP [null << /Predictor 12 /Columns 2 >>]",
        text(@"789c6362f8cff49f110006130204>")), CHECKERS);
    DRAWS(image(GRAY @" /Filter /FlateDecode /DecodeParms << /Predictor 12 /Columns 2 >>",
        BYTES("\x78\x9c\x63\x62\xf8\xcf\xf4\x9f\x11\x00\x06\x13\x02\x04")), CHECKERS);
    // 10000 zeros in 161 bytes
    DRAWS(image(@"/W 100 /H 100 /CS /G /BPC 8 /F [/AHx /LZW]", text(
        @"800020503824160d0784426150b864361d0f8844625138a4562d178c466351b8e4763d1f904864523924964d27944a65"
        @"52b964b65d2f984c665339a4d66d379c4e6753b9e4f67d3fa05068543a25168d47a4526954ba65369d4fa8546a553aa5"
        @"56ad57ac566b55bae576bd5fb0586c563b2596cd67b45a6d56bb65b6dd6fb85c6e573ba5d6ed77bc5e6f57bbe5f6fd7f"
        @"c06070583c26170d87c4627158bc660a02>")), COLORS(K, K, K, K));
    // a black JPEG of 8 by 8 gray samples
    DRAWS(image(@"/W 8 /H 8 /CS /G /BPC 8 /F [/AHx /DCT]", text(GRAY_JPEG)), COLORS(K, K, K, K));
}

// Sizes that wrap when they are multiplied.
static void testHugeImages(void) {
    DRAWS(image(@"/W 4 /H 4611686018427387904 /CS /G /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 8 /H 4611686018427387904 /CS /G /BPC 8 /F [/AHx /DCT]", text(GRAY_JPEG)), NOTHING);
    DRAWS(image(@"/W 8 /H 1073741824 /CS /G /BPC 8 /F [/AHx /DCT]", text(GRAY_JPEG)), NOTHING);
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(@"/Width 4 /Height 4611686018427387904 /BitsPerComponent 8 "
        @"/ColorSpace /DeviceGray /Decode [1 0]", SAMPLES), NOTHING);
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(@"/Width 4611686018427387904 /Height 4 /BitsPerComponent 8 "
        @"/ColorSpace /DeviceGray /Decode [1 0]", SAMPLES), NOTHING);
    // samples that are missing are zeros, unless more than half of them are
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(GRAY_XOBJECT, BYTES("\xff\x00\xff")), COLORS(W, K, W, K));
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(GRAY_XOBJECT, BYTES("\xff\x00")), COLORS(W, K, K, K));
    DRAWS_WITH(XOBJECT, XOBJECTS, xobject(GRAY_XOBJECT, BYTES("\x00")), NOTHING);
}

static void testImagesLeftOut(void) {
    DRAWS(image(@"/H 2 /CS /G /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /CS /G /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 1000000000 /H 1000000000 /CS /G /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W -2 /H 2 /CS /G /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /H 2 /CS /G /BPC 0", SAMPLES), NOTHING);
    DRAWS(image(@"/IM true /W 100000 /H 100000", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /H 8 /CS /G /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /H 2 /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /H 2 /CS /Nothing /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /H 2 /CS [/I /RGB -1 <>] /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(@"/W 2 /H 2 /CS [/I /RGB 3 <ff>] /BPC 8", SAMPLES), NOTHING);
    DRAWS(image(GRAY @" /F /Nothing", SAMPLES), NOTHING);
    DRAWS(image(GRAY @" /F [/Nothing /LZW]", SAMPLES), NOTHING);
    DRAWS(image(GRAY @" /F /CCF", SAMPLES), NOTHING);
    DRAWS(image(GRAY @" /F /Fl", SAMPLES), NOTHING);
    DRAWS(image(GRAY @" /F /AHx", text(@"xx>")), NOTHING);
    DRAWS(image(GRAY @" /F /A85", text(@"{}~>")), NOTHING);
    DRAWS(image(@"/W 2 /H 8 /CS /G /BPC 8 /F /RL", BYTES("\xff")), NOTHING);
    DRAWS(image(GRAY @" /F /DCT", SAMPLES), NOTHING);
    DRAWS(text(@"BI ID EI"), NOTHING);
    // predictor rows too long to count
    DRAWS(image(GRAY @" /F /Fl /DP << /Predictor 2 /Columns 2305843009213693952 >>",
        BYTES("\x78\x9c\x63\xf8\xff\x9f\x01\x00\x04\xff\x01\xff")), NOTHING);
    DRAWS(image(GRAY @" /F /Fl /DP << /Predictor 12 /Columns 0 >>",
        BYTES("\x78\x9c\x63\xf8\xff\x9f\x01\x00\x04\xff\x01\xff")), NOTHING);
}

// What a client scanner is told about an inline image does not change.
struct Seen {
    int pairs, ends;
    BOOL lastIsBits;
};

static void imageData(CGPDFScannerRef scanner, void *info) {
    struct Seen *seen = info;
    CGPDFObjectRef value = NULL;
    const char *key = NULL;
    while (CGPDFScannerPopObject(scanner, &value) && CGPDFScannerPopName(scanner, &key))
        if (seen->pairs++ == 0)
            seen->lastIsBits = strcmp(key, "BPC") == 0;
}

static void imageEnd(CGPDFScannerRef scanner, void *info) {
    ((struct Seen *)info)->ends++;
}

static void testClientScanner(void) {
    CGPDFDocumentRef document = openPDF(image(GRAY, SAMPLES), @"", nil);
    CGPDFContentStreamRef content = CGPDFContentStreamCreateWithPage(CGPDFDocumentGetPage(document, 1));
    CGPDFOperatorTableRef table = CGPDFOperatorTableCreate();
    CGPDFOperatorTableSetCallback(table, "ID", imageData);
    CGPDFOperatorTableSetCallback(table, "EI", imageEnd);
    struct Seen seen = {0, 0, NO};
    CGPDFScannerRef scanner = CGPDFScannerCreate(content, table, &seen);
    bool scanned = CGPDFScannerScan(scanner);
    if (!scanned || seen.pairs != 4 || !seen.lastIsBits || seen.ends != 1) {
        printf("FAIL: client scanner: %d %d %d %d\n", scanned, seen.pairs, seen.lastIsBits, seen.ends);
        failures++;
    }
    CGPDFScannerRelease(scanner);
    CGPDFOperatorTableRelease(table);
    CGPDFContentStreamRelease(content);
    CGPDFDocumentRelease(document);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(60);
    testColorSpaces();
    testMasksAndDecode();
    testFilters();
    testCMYKJPEG();
    testHugeImages();
    testImagesLeftOut();
    testClientScanner();
    [pool drain];
    if (failures) {
        printf("FAIL: %d checks\n", failures);
        return 1;
    }
    puts("PDF inline images passed");
    return 0;
}
