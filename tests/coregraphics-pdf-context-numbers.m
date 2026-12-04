// A PDF context writes path coordinates as PDF numbers, which have no exponent, at full point precision, so a
// path with tiny or large coordinates reads back with every operand.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static double values[16];
static int count;

static void pop(CGPDFScannerRef scanner) {
    CGPDFReal y, x;
    if (CGPDFScannerPopNumber(scanner, &y) && CGPDFScannerPopNumber(scanner, &x)) {
        values[count++] = x;
        values[count++] = y;
    }
}

static void moveTo(CGPDFScannerRef scanner, void *info) {
    pop(scanner);
}

static void lineTo(CGPDFScannerRef scanner, void *info) {
    pop(scanner);
}

int main(void) {
    @autoreleasepool {
        // 1e9 and not larger: the scanner reads the integer part of a number into an int, 32 bits on i386.
        const double want[] = {1e-5, -0.5, 123456789.25, -2e-5, 1e9, 0.3, -7, 1.0 / 3};

        NSMutableData *data = [NSMutableData data];
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef)data);
        CGRect box = CGRectMake(0, 0, 100, 100);
        CGContextRef context = CGPDFContextCreate(consumer, &box, NULL);
        CGDataConsumerRelease(consumer);
        CGPDFContextBeginPage(context, NULL);
        CGContextMoveToPoint(context, want[0], want[1]);
        CGContextAddLineToPoint(context, want[2], want[3]);
        CGContextMoveToPoint(context, want[4], want[5]);
        CGContextAddLineToPoint(context, want[6], want[7]);
        CGContextStrokePath(context);
        CGPDFContextEndPage(context);
        CGPDFContextClose(context);
        CGContextRelease(context);

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
        CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
        CGDataProviderRelease(provider);
        CGPDFOperatorTableRef table = CGPDFOperatorTableCreate();
        CGPDFOperatorTableSetCallback(table, "m", moveTo);
        CGPDFOperatorTableSetCallback(table, "l", lineTo);
        CGPDFContentStreamRef stream = CGPDFContentStreamCreateWithPage(CGPDFDocumentGetPage(document, 1));
        CGPDFScannerRef scanner = CGPDFScannerCreate(stream, table, NULL);
        CGPDFScannerScan(scanner);
        CGPDFScannerRelease(scanner);
        CGPDFContentStreamRelease(stream);
        CGPDFOperatorTableRelease(table);
        CGPDFDocumentRelease(document);

        if (count != 8) {
            fprintf(stderr, "FAIL read %d of 8 path operands\n", count);
            return 1;
        }
        for (int i = 0; i < 8; i++)
            // CGFloat is a float on 32-bit: allow its relative precision for the large values.
            if (fabs(values[i] - want[i]) > 1e-6 + fabs(want[i]) * 1e-7) {
                fprintf(stderr, "FAIL operand %d: %.10g, want %.10g\n", i, values[i], want[i]);
                return 2;
            }
        puts("PASS");
    }
    return 0;
}
