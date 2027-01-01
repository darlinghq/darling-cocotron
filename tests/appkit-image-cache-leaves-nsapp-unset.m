// Copyright (C) 2026 Lubos Dolezel
//
// Drawing into an image, or an image of a PDF page, and making a cursor from it does not create the application object (NSApp stays nil, so a
// program can still create its own NSApplication subclass afterwards); the first NSWindow of the program does.
// Build: clang -fno-objc-arc -framework AppKit appkit-image-cache-leaves-nsapp-unset.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        CHECK(NSApp == nil);
        NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
        [image lockFocus];
        [[NSColor redColor] set];
        NSRectFill(NSMakeRect(0, 0, 16, 16));
        [image unlockFocus];
        NSCursor *cursor = [[NSCursor alloc] initWithImage: image hotSpot: NSMakePoint(8, 8)];
        CHECK(cursor != nil);
        CHECK(NSApp == nil);

        // an image of a PDF page is drawn through the image cache
        CFMutableDataRef pdf = CFDataCreateMutable(NULL, 0);
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(pdf);
        CGRect box = CGRectMake(0, 0, 20, 20);
        CGContextRef pdfContext = CGPDFContextCreate(consumer, &box, NULL);
        CGPDFContextBeginPage(pdfContext, NULL);
        CGContextSetRGBFillColor(pdfContext, 0, 0, 1, 1);
        CGContextFillRect(pdfContext, CGRectMake(2, 2, 10, 10));
        CGPDFContextEndPage(pdfContext);
        CGPDFContextClose(pdfContext);
        CGContextRelease(pdfContext);
        CGDataConsumerRelease(consumer);
        NSImage *drawn = [[NSImage alloc] initWithData: (NSData *) pdf];
        CFRelease(pdf);
        CHECK(drawn != nil);
        NSCursor *second = [[NSCursor alloc] initWithImage: drawn hotSpot: NSMakePoint(1, 1)];
        CHECK(second != nil);
        CHECK(NSApp == nil);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        CHECK(window != nil);
        CHECK(NSApp != nil);
        [window release];
        [second release];
        [drawn release];
        [cursor release];
        [image release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
