// Copyright (C) 2026 Lubos Dolezel
// guest test: CGPDFPageGetDocument returns the document a page came from, also
// while only the page is retained, and NULL for a NULL page.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int g_failures;

static void expect(const char *name, bool ok) {
    if (!ok) {
        printf("FAIL: %s\n", name);
        g_failures++;
    }
}

int main(void) {
    @autoreleasepool {
        NSMutableData *data = [NSMutableData data];
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef)data);
        CGRect box = CGRectMake(0, 0, 100, 100);
        CGContextRef context = CGPDFContextCreate(consumer, &box, NULL);
        CGPDFContextBeginPage(context, NULL);
        CGPDFContextEndPage(context);
        CGPDFContextClose(context);
        CGContextRelease(context);
        CGDataConsumerRelease(consumer);

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
        CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
        CGDataProviderRelease(provider);
        CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
        expect("a page", page != NULL);
        expect("the page's document", CGPDFPageGetDocument(page) == document);

        CGPDFPageRetain(page);
        CGPDFDocumentRelease(document);
        expect("the document outlives its release while the page lives",
               CGPDFDocumentGetNumberOfPages(CGPDFPageGetDocument(page)) == 1);
        CGPDFPageRelease(page);

        expect("NULL page", CGPDFPageGetDocument(NULL) == NULL);
    }
    if (g_failures == 0)
        printf("OK\n");
    return g_failures != 0;
}
