#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <unistd.h>

// Broken files do not raise, crash or keep the reader busy (ISO 32000-1 7.3.8 and
// 7.7.3): a stream with a missing or wrong /Length is read up to endstream, or to the
// end of a file cut off inside it, and a page tree that leads back to itself or shares
// nodes is searched without repeating it. Sound files read as before. An alarm ends a search that does
// not stop. Exits non-zero on failure.

static int failures;
#define CHECK(condition) \
    do { if (!(condition)) { printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

// Object 1 is the catalog, 2 the root of the page tree; the others follow from 3.
static CGPDFDocumentRef openPDF(NSArray *objects) {
    NSMutableData *data = [NSMutableData dataWithData:[@"%PDF-1.4\n" dataUsingEncoding:NSASCIIStringEncoding]];
    NSMutableString *table = [NSMutableString stringWithFormat:@"xref\n0 %lu\n0000000000 65535 f \n",
        (unsigned long)[objects count] + 2];
    NSArray *all = [[NSArray arrayWithObject:@"<< /Type /Catalog /Pages 2 0 R >>"]
        arrayByAddingObjectsFromArray:objects];
    for (NSUInteger i = 0; i < [all count]; i++) {
        [table appendFormat:@"%010lu 00000 n \n", (unsigned long)[data length]];
        [data appendData:[[NSString stringWithFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1,
            [all objectAtIndex:i]] dataUsingEncoding:NSASCIIStringEncoding]];
    }
    NSUInteger xref = [data length];
    [data appendData:[[NSString stringWithFormat:@"%@trailer\n<< /Size %lu /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n",
        table, (unsigned long)[all count] + 1, (unsigned long)xref] dataUsingEncoding:NSASCIIStringEncoding]];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return document;
}

// The data of a page's content stream, which is object 4; object 5 is the number 16.
static NSData *contents(NSString *stream) {
    CGPDFDocumentRef document = openPDF([NSArray arrayWithObjects:
        @"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        @"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /Contents 4 0 R >>",
        stream, @"16", nil]);
    CGPDFStreamRef object = NULL;
    NSData *data = nil;
    CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
    if (page != NULL && CGPDFDictionaryGetStream(CGPDFPageGetDictionary(page), "Contents", &object))
        data = [(NSData *)CGPDFStreamCopyData(object, NULL) autorelease];
    CGPDFDocumentRelease(document);
    return data;
}

static void testStreams(void) {
    NSData *sound = [@"0 0 10 10 re f q" dataUsingEncoding:NSASCIIStringEncoding];
    NSArray *lengths = [NSArray arrayWithObjects:@"/Length 16", @"/Length 5 0 R", @"", @"/Length -5",
        @"/Length 999999999", @"/Length 3", @"/Length 26", @"/Length (x)", @"/Length 9223372036854775807", nil];
    for (NSString *length in lengths) {
        NSData *data = contents([NSString stringWithFormat:@"<< %@ >>\nstream\n0 0 10 10 re f q\nendstream", length]);
        if (![data isEqualToData:sound]) {
            printf("FAIL: stream with \"%s\" gives %lu bytes\n", [length UTF8String], (unsigned long)[data length]);
            failures++;
        }
    }
    // nothing between the keywords
    NSData *empty = contents(@"<< >>\nstream\nendstream");
    CHECK(empty != nil && [empty length] == 0);
    // no endstream: what the file still holds, or nothing without a length
    NSData *cut = contents(@"<< /Length 999999999 >>\nstream\nabc");
    CHECK([cut length] > 3 && memcmp([cut bytes], "abc", 3) == 0);
    NSData *nothing = contents(@"<< >>\nstream\nabc");
    CHECK(nothing != nil && [nothing length] == 0);
    // a right length without endstream does not run into the next stream
    CHECK([contents(@"<< /Length 16 >>\nstream\n0 0 10 10 re f q\nendobj\n6 0 obj\n<< /Length 1 >>\nstream\nx\nendstream")
        isEqualToData:sound]);
}

static void testPageTrees(void) {
    NSString *leaf = @"<< /Type /Page /MediaBox [0 0 %d 10] >>";
    // a sound nested tree: every page is found
    CGPDFDocumentRef document = openPDF([NSArray arrayWithObjects:
        @"<< /Type /Pages /Kids [3 0 R 6 0 R] /Count 3 >>",
        @"<< /Type /Pages /Kids [4 0 R 5 0 R] /Count 2 >>",
        [NSString stringWithFormat:leaf, 1], [NSString stringWithFormat:leaf, 2],
        [NSString stringWithFormat:leaf, 3], nil]);
    CHECK(CGPDFDocumentGetNumberOfPages(document) == 3);
    for (size_t number = 1; number <= 3; number++) {
        CGPDFPageRef page = CGPDFDocumentGetPage(document, number);
        CHECK(page != NULL && CGPDFPageGetBoxRect(page, kCGPDFMediaBox).size.width == number);
    }
    CGPDFDocumentRelease(document);

    // a node listed twice counts twice
    document = openPDF([NSArray arrayWithObjects:
        @"<< /Type /Pages /Kids [3 0 R 3 0 R 6 0 R] /Count 5 >>",
        @"<< /Type /Pages /Kids [4 0 R 5 0 R] /Count 2 >>",
        [NSString stringWithFormat:leaf, 1], [NSString stringWithFormat:leaf, 2],
        [NSString stringWithFormat:leaf, 3], nil]);
    const int widths[] = {1, 2, 1, 2, 3};
    for (size_t number = 1; number <= 5; number++) {
        CGPDFPageRef page = CGPDFDocumentGetPage(document, number);
        CHECK(page != NULL && CGPDFPageGetBoxRect(page, kCGPDFMediaBox).size.width == widths[number - 1]);
    }
    CGPDFDocumentRelease(document);

    // 300 levels that each hold a page and the next level: node i is object 2+2i, its page 3+2i
    NSMutableArray *levels = [NSMutableArray array];
    for (int i = 0; i < 300; i++) {
        [levels addObject:[NSString stringWithFormat:@"<< /Type /Pages /Kids [%d 0 R %@] /Count %d >>", 3 + 2 * i,
            i < 299 ? [NSString stringWithFormat:@"%d 0 R", 4 + 2 * i] : @"", 300 - i]];
        [levels addObject:[NSString stringWithFormat:leaf, i + 1]];
    }
    document = openPDF(levels);
    CGPDFPageRef last = CGPDFDocumentGetPage(document, 300);
    CHECK(last != NULL && CGPDFPageGetBoxRect(last, kCGPDFMediaBox).size.width == 300);
    CGPDFDocumentRelease(document);

    // the root is its own first kid
    document = openPDF([NSArray arrayWithObjects:@"<< /Type /Pages /Kids [2 0 R 3 0 R] /Count 2 >>",
        [NSString stringWithFormat:leaf, 1], nil]);
    CHECK(CGPDFDocumentGetPage(document, 1) != NULL);
    CHECK(CGPDFDocumentGetPage(document, 2) == NULL);
    CGPDFDocumentRelease(document);

    // 30 levels whose two nodes share one /Kids array: 2^30 paths. Level i is the
    // objects 3+3i (the array) and 4+3i, 5+3i (the nodes that use the next array).
    NSMutableArray *objects = [NSMutableArray arrayWithObject:@"<< /Type /Pages /Kids 3 0 R /Count 1 >>"];
    for (int i = 0; i < 30; i++) {
        [objects addObject:[NSString stringWithFormat:@"[%d 0 R %d 0 R]", 4 + 3 * i, 5 + 3 * i]];
        NSString *node = [NSString stringWithFormat:@"<< /Type /Pages /Kids %d 0 R /Count 0 >>", 6 + 3 * i];
        [objects addObject:node];
        [objects addObject:node];
    }
    [objects addObject:@"[]"];
    document = openPDF(objects);
    CHECK(CGPDFDocumentGetPage(document, 1) == NULL);
    CGPDFDocumentRelease(document);

    // counts that are no counts
    NSArray *counts = [NSArray arrayWithObjects:@"-1", @"9223372036854775807", nil];
    for (NSString *count in counts) {
        document = openPDF([NSArray arrayWithObjects:
            [NSString stringWithFormat:@"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count %@ >>", count],
            [NSString stringWithFormat:@"<< /Type /Pages /Kids [] /Count %@ >>", count],
            [NSString stringWithFormat:leaf, 1], nil]);
        size_t pages = CGPDFDocumentGetNumberOfPages(document);
        CHECK(pages == ([count hasPrefix:@"-"] ? 0 : 2147483647));
        CGPDFDocumentGetPage(document, 1);
        CGPDFDocumentGetPage(document, 2);
        CGPDFDocumentRelease(document);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(20);
    testStreams();
    testPageTrees();
    [pool drain];
    if (failures) {
        printf("FAIL: %d checks\n", failures);
        return 1;
    }
    puts("broken PDF streams and page trees passed");
    return 0;
}
