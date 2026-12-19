#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Onyx2D/O2PDFPage.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>

static NSData *documentData(const char *rootRotate, const char *pageRotate) {
    NSMutableData *data = [NSMutableData dataWithData:[@"%PDF-1.4\n" dataUsingEncoding:NSASCIIStringEncoding]];
    NSString *objects[] = {
        @"<< /Type /Catalog /Pages 2 0 R >>",
        [NSString stringWithFormat:@"<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [10 5 30 17] %s >>", rootRotate],
        [NSString stringWithFormat:@"<< /Type /Page /Parent 2 0 R %s >>", pageRotate]
    };
    NSUInteger offsets[3];
    for (NSUInteger i = 0; i < 3; i++) {
        offsets[i] = [data length];
        NSString *object = [NSString stringWithFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1, objects[i]];
        [data appendData:[object dataUsingEncoding:NSASCIIStringEncoding]];
    }
    NSUInteger xref = [data length];
    [data appendData:[@"xref\n0 4\n0000000000 65535 f \n" dataUsingEncoding:NSASCIIStringEncoding]];
    for (NSUInteger i = 0; i < 3; i++) {
        NSString *entry = [NSString stringWithFormat:@"%010lu 00000 n \n", (unsigned long)offsets[i]];
        [data appendData:[entry dataUsingEncoding:NSASCIIStringEncoding]];
    }
    NSString *trailer = [NSString stringWithFormat:@"trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n", (unsigned long)xref];
    [data appendData:[trailer dataUsingEncoding:NSASCIIStringEncoding]];
    return data;
}

static unsigned checkDrawingTransform(void) {
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)documentData("/Rotate 90", ""));
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
    // Values observed on macOS 26.7.3 for a box with a nonzero origin.
    const struct {
        CGRect target;
        int rotate;
        bool preserve;
        CGAffineTransform expected;
    } cases[] = {
        {{ {0, 0}, {12, 20} }, 0, false, {0, -1, 1, 0, -5, 30}},
        {{ {50, -9}, {60, 50} }, 0, false, {0, -1, 1, 0, 69, 36}},
        {{ {50, -9}, {60, 50} }, 90, false, {-1, 0, 0, -1, 100, 27}},
        {{ {50, -9}, {60, 50} }, 180, false, {0, 1, -1, 0, 91, -4}},
        {{ {50, -9}, {60, 50} }, -90, false, {1, 0, 0, 1, 60, 5}},
        {{ {50, -9}, {60, 50} }, 45, false, {1, 0, 0, 1, 60, 5}},
        {{ {50, -9}, {12, 10} }, 0, false, {0, -0.5, 1, 0, 45, 6}},
        {{ {50, -9}, {12, 10} }, 0, true, {0, -0.5, 0.5, 0, 50.5, 6}},
    };
    unsigned failures = 0;
    for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
        CGAffineTransform actual = CGPDFPageGetDrawingTransform(
            page, kCGPDFMediaBox, cases[i].target, cases[i].rotate, cases[i].preserve);
        CGAffineTransform expected = cases[i].expected;
        if (!(fabs(actual.a - expected.a) < 1e-6 && fabs(actual.b - expected.b) < 1e-6 &&
              fabs(actual.c - expected.c) < 1e-6 && fabs(actual.d - expected.d) < 1e-6 &&
              fabs(actual.tx - expected.tx) < 1e-6 && fabs(actual.ty - expected.ty) < 1e-6)) {
            fprintf(stderr, "PDF drawing transform case %u differed from macOS\n", i);
            ++failures;
        }
    }
    CGPDFDocumentRelease(document);
    return failures;
}

int main(void) {
    @autoreleasepool {
        int (*rotation)(CGPDFPageRef) = dlsym(RTLD_DEFAULT, "CGPDFPageGetRotationAngle");
        unsigned failures = 0;
        if (!rotation) {
            fprintf(stderr, "missing PDF page rotation export\n");
            failures++;
        }
        struct { const char *root; const char *page; int expected; } cases[] = {
            {"", "", 0}, {"/Rotate 90", "", 90}, {"/Rotate 90", "/Rotate 270", 270},
            {"", "/Rotate -90", -90}, {"", "/Rotate 450", 450}
        };
        for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)documentData(cases[i].root, cases[i].page));
            CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
            CGDataProviderRelease(provider);
            CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
            if (!page) return 20 + i;
            int internal = [(O2PDFPage *)page rotationAngle];
            if (internal != cases[i].expected || (rotation && rotation(page) != cases[i].expected)) {
                fprintf(stderr, "parsed page rotation case%u: got%d expected%d\n", i, internal, cases[i].expected);
                failures++;
            }
            CGPDFDocumentRelease(document);
        }
        const char *invalid[] = {"/Rotate 45", "/Rotate /Wrong", "/Rotate 2147483648"};
        for (unsigned i = 0; i < sizeof(invalid) / sizeof(invalid[0]); i++) {
            CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)documentData("/Rotate 90", invalid[i]));
            CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
            CGDataProviderRelease(provider);
            CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
            BOOL rejected = NO;
            @try {
                if (rotation) rotation(page);
                else [(O2PDFPage *)page rotationAngle];
            } @catch (NSException *exception) {
                rejected = [[exception name] isEqualToString:NSInvalidArgumentException];
            }
            if (!rejected) {
                fprintf(stderr, "invalid page rotation accepted: %s\n", invalid[i]);
                failures++;
            }
            CGPDFDocumentRelease(document);
        }
        failures += checkDrawingTransform();
        if (failures) return failures;
        puts("PDF inherited page rotation and drawing transforms passed");
    }
    return 0;
}
