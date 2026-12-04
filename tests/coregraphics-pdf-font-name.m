// Copyright (C) 2026 Lubos Dolezel
// guest test: text drawn into a PDF context with a font whose name is not
// Latin-1 (here Japanese, with a space) writes a valid PDF. The font's name reaches the font's
// dictionary as a name object of its UTF-8 bytes, and reading the PDF back gives those bytes.
// Before, the name's Latin-1 conversion returned NULL and drawing crashed. Darling finds a fallback
// font for the unknown name and keeps the name it was given, which the PDF then carries.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static const char *g_found;

static void findBaseFont(const char *key, CGPDFObjectRef object, void *info) {
    CGPDFDictionaryRef font;
    const char *name;
    if (CGPDFObjectGetValue(object, kCGPDFObjectTypeDictionary, &font) &&
        CGPDFDictionaryGetName(font, "BaseFont", &name))
        g_found = strdup(name);
}

int main(void)
{
    @autoreleasepool {
        CGFontRef font = CGFontCreateWithFontName(CFSTR("日本語 Sans"));
        CHECK(font != NULL);

        NSMutableData *data = [NSMutableData data];
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef) data);
        CGRect box = CGRectMake(0, 0, 200, 100);
        CGContextRef context = CGPDFContextCreate(consumer, &box, NULL);
        CGPDFContextBeginPage(context, NULL);
        CGContextSetFont(context, font);
        CGContextSetFontSize(context, 12);
        CGGlyph glyphs[2] = { 1, 2 };
        CGPoint positions[2] = { { 10, 10 }, { 20, 10 } };
        CGContextShowGlyphsAtPositions(context, glyphs, positions, 2);
        CGPDFContextEndPage(context);
        CGPDFContextClose(context);
        CGContextRelease(context);
        CGDataConsumerRelease(consumer);

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
        CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
        CHECK(document != NULL && CGPDFDocumentGetNumberOfPages(document) == 1);
        CGPDFDictionaryRef page = CGPDFPageGetDictionary(CGPDFDocumentGetPage(document, 1));
        CGPDFDictionaryRef resources, fonts;
        CHECK(page != NULL && CGPDFDictionaryGetDictionary(page, "Resources", &resources) &&
              CGPDFDictionaryGetDictionary(resources, "Font", &fonts));
        if (page != NULL && CGPDFDictionaryGetDictionary(page, "Resources", &resources) &&
            CGPDFDictionaryGetDictionary(resources, "Font", &fonts))
            CGPDFDictionaryApplyFunction(fonts, findBaseFont, NULL);
        CHECK(g_found != NULL && strcmp(g_found, "日本語,Sans") == 0);
        CGPDFDocumentRelease(document);
        CGDataProviderRelease(provider);
        CGFontRelease(font);
    }
    if (g_failures == 0)
        printf("PASS\n");
    return g_failures != 0;
}
