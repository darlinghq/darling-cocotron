// Text that a PDF context writes reads back unchanged: a title, and the names of destinations, which are in the order
// of their bytes.
// Build: clang coregraphics-pdf-context-text.m -framework Foundation -framework CoreGraphics
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static CGPDFDocumentRef makeDocument(NSString *title, NSArray *destinations)
{
    NSMutableData *data = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef) data);
    CGContextRef context = CGPDFContextCreate(consumer, NULL, (CFDictionaryRef) @{(id) kCGPDFContextTitle : title});
    CGPDFContextBeginPage(context, NULL);
    for (NSString *name in destinations)
        CGPDFContextAddDestinationAtPoint(context, (CFStringRef) name, CGPointMake(1, 1));
    CGPDFContextEndPage(context);
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGDataConsumerRelease(consumer);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return document;
}

int main(void)
{
    @autoreleasepool {
        NSArray *texts = @[
            @"plain", @"back\\slash", @"(a)", @"tab\tline\n", @"\u00e9\u00ff\u00a1", @"no\u00a0break", @"soft\u00adhyphen",
            [NSString stringWithFormat: @"next%Cline", (unichar) 0x85], @"\u00fe\u00ffa", @"\u20ac \u2013", @"\u65e5\u672c", @"\U0001F600",
        ];
        for (NSString *text in texts) {
            CGPDFDocumentRef document = makeDocument(text, nil);
            CGPDFStringRef string = NULL;
            CHECK(CGPDFDictionaryGetString(CGPDFDocumentGetInfo(document), "Title", &string));
            NSString *found = string ? [(id) CGPDFStringCopyTextString(string) autorelease] : nil;
            if (![found isEqual: text]) {
                printf("FAIL title %s is %s\n", [text UTF8String], [found UTF8String]);
                failures++;
            }
            CGPDFDocumentRelease(document);
        }

        CGPDFDocumentRef document = makeDocument(@"", @[ @"b", @"a\u65e5", @"a", @"\u00e9" ]);
        CGPDFDictionaryRef names = NULL, tree = NULL;
        CGPDFArrayRef pairs = NULL;
        // macOS 26 writes no names for this document.
        if (CGPDFDictionaryGetDictionary(CGPDFDocumentGetCatalog(document), "Names", &names) || NSClassFromString(@"O2PDFContext") != Nil)
            CHECK(CGPDFDictionaryGetDictionary(names, "Dests", &tree) && CGPDFDictionaryGetArray(tree, "Names", &pairs) &&
                  CGPDFArrayGetCount(pairs) == 8);
        else
            printf("the document has no named destinations\n");
        CGPDFStringRef last = NULL;
        for (size_t i = 0; i < CGPDFArrayGetCount(pairs); i += 2) {
            CGPDFStringRef name = NULL;
            CHECK(CGPDFArrayGetString(pairs, i, &name));
            if (last != NULL) {
                size_t a = CGPDFStringGetLength(last), b = CGPDFStringGetLength(name);
                int order = memcmp(CGPDFStringGetBytePtr(last), CGPDFStringGetBytePtr(name), a < b ? a : b);
                CHECK(order < 0 || (order == 0 && a < b));
            }
            last = name;
        }
        CGPDFDocumentRelease(document);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
