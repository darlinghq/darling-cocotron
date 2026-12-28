// Copyright (C) 2026 Darling contributors
//
// The page numbers of NSPDFImageRep are NSIntegers, and a page that the document does not have is not made the current one.
// Expected values are what macOS 26.7.3 returns for the same calls (black-box observation).
#import <Cocoa/Cocoa.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

// The calls have the types of the macOS SDK, whatever the header declares.
static NSInteger get(id object, SEL selector)
{
    return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

static void set(id object, SEL selector, NSInteger value)
{
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(object, selector, value);
}

static void expect(const char *what, NSInteger got, NSInteger want)
{
    if (got == want)
        return;
    printf("FAIL: %s: got %ld, want %ld\n", what, (long)got, (long)want);
    failures++;
}

int main(void)
{
    @autoreleasepool {
        enum { pages = 3 };
        NSMutableData *data = [NSMutableData data];
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef)data);
        CGRect box = CGRectMake(0, 0, 50, 40);
        CGContextRef context = CGPDFContextCreate(consumer, &box, NULL);
        for (int i = 0; i < pages; i++) {
            box.size.width = 50 + i; // tells the pages apart
            CGContextBeginPage(context, &box);
            CGContextFillRect(context, CGRectMake(1, 1, 5, 5));
            CGContextEndPage(context);
        }
        CGPDFContextClose(context);
        CGContextRelease(context);
        CGDataConsumerRelease(consumer);

        NSPDFImageRep *rep = [[NSPDFImageRep alloc] initWithData:data];
        expect("pages", get(rep, @selector(pageCount)), pages);
        expect("the first page", get(rep, @selector(currentPage)), 0);
        set(rep, @selector(setCurrentPage:), 2);
        expect("the last page", get(rep, @selector(currentPage)), 2);
        const NSInteger none[] = { 3, -1, NSNotFound,
#ifdef __LP64__
            0x100000001, // 1 in the lower 32 bits
#endif
        };
        for (unsigned i = 0; i < sizeof(none) / sizeof(none[0]); i++) {
            char what[60];
            snprintf(what, sizeof(what), "after page %ld, which there is not", (long)none[i]);
            set(rep, @selector(setCurrentPage:), none[i]);
            expect(what, get(rep, @selector(currentPage)), 2);
            expect("the width of that page", (NSInteger)[rep size].width, 52);
        }
        [rep release];
    }
    if (!failures)
        printf("PASS appkit-pdf-image-rep-pages\n");
    return failures != 0;
}
