// CGPDFContextBeginTag and CGPDFContextEndTag: the structure tree of the file and the marks around the drawing.
// Build: clang coregraphics-pdf-context-tags.m -framework Foundation -framework CoreGraphics
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static CGPDFDocumentRef makeDocument(void (^draw)(CGContextRef))
{
    NSMutableData *data = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef) data);
    CGRect box = CGRectMake(0, 0, 200, 200);
    CGContextRef context = CGPDFContextCreate(consumer, &box, NULL);
    draw(context);
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGDataConsumerRelease(consumer);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return document;
}

static NSString *text(CGPDFDictionaryRef element, const char *key)
{
    CGPDFStringRef string = NULL;
    return CGPDFDictionaryGetString(element, key, &string) ? [(id) CGPDFStringCopyTextString(string) autorelease] : nil;
}

// An element as its type and either its mark or its children, such as "Document(P1 Span2)".
static NSString *describe(CGPDFDictionaryRef element)
{
    const char *type = NULL;
    CGPDFInteger mark;
    CGPDFArrayRef children = NULL;
    CHECK(CGPDFDictionaryGetName(element, "S", &type));
    NSString *name = [NSString stringWithUTF8String: type ? type : "?"];
    if (CGPDFDictionaryGetInteger(element, "K", &mark))
        return [name stringByAppendingFormat: @"%ld", (long) mark];
    if (!CGPDFDictionaryGetArray(element, "K", &children))
        return name;
    NSMutableArray *parts = [NSMutableArray array];
    CGPDFArrayApplyBlock(children, ^bool(size_t index, CGPDFObjectRef value, void *info) {
        CGPDFDictionaryRef child = NULL, parent = NULL, page = NULL;
        CGPDFInteger pageMark;
        CHECK(info == element && index == [parts count]);
        CHECK(CGPDFObjectGetValue(value, kCGPDFObjectTypeDictionary, &child));
        CHECK(CGPDFDictionaryGetDictionary(child, "P", &parent));
        // Only an element with a mark has a page.
        CHECK(CGPDFDictionaryGetDictionary(child, "Pg", &page) == CGPDFDictionaryGetInteger(child, "K", &pageMark));
        [parts addObject: describe(child)];
        return true;
    }, (void *) element);
    return [name stringByAppendingFormat: @"(%@)", [parts componentsJoinedByString: @" "]];
}

static CGPDFDictionaryRef structure(CGPDFDocumentRef document)
{
    CGPDFDictionaryRef root = NULL, element = NULL;
    CGPDFDictionaryGetDictionary(CGPDFDocumentGetCatalog(document), "StructTreeRoot", &root);
    CGPDFDictionaryGetDictionary(root, "K", &element);
    return element;
}

// The marks of a page: "[" and the number for BDC, "]" for EMC, "#" for a filled path.
static NSString *marks(CGPDFDocumentRef document, size_t page)
{
    CGPDFStreamRef stream = NULL;
    CGPDFDataFormat format;
    CGPDFDictionaryGetStream(CGPDFPageGetDictionary(CGPDFDocumentGetPage(document, page)), "Contents", &stream);
    NSData *data = [(id) CGPDFStreamCopyData(stream, &format) autorelease];
    NSString *content = [[[NSString alloc] initWithData: data encoding: NSISOLatin1StringEncoding] autorelease];
    NSMutableString *result = [NSMutableString string], *number = nil;
    content = [[content stringByReplacingOccurrencesOfString: @"/MCID" withString: @" /MCID "] stringByReplacingOccurrencesOfString: @">>" withString: @" >> "];
    for (NSString *word in [content componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([word length] == 0)
            continue;
        if ([word isEqual: @"/MCID"])
            number = [NSMutableString string];
        else if (number != nil && [number length] == 0)
            [number appendString: word];
        else if ([word isEqual: @"BDC"])
            [result appendFormat: @"[%@", number];
        else if ([word isEqual: @"EMC"])
            [result appendString: @"]"];
        else if ([word isEqual: @"f"])
            [result appendString: @"#"];
    }
    return result;
}

int main(void)
{
    @autoreleasepool {
        CGPDFDocumentRef document = makeDocument(^(CGContextRef context) {
            CGPDFContextBeginPage(context, NULL);
            CGContextFillRect(context, CGRectMake(1, 1, 5, 5));
            CGPDFContextEndPage(context);
        });
        CHECK(structure(document) == NULL);
        CHECK([marks(document, 1) isEqual: @"#"]);
        CGPDFDocumentRelease(document);

        document = makeDocument(^(CGContextRef context) {
            CGPDFContextBeginTag(context, CGPDFTagTypeDocument, NULL); // not in a page, so nothing
            CGPDFContextBeginPage(context, NULL);
            CGPDFContextEndTag(context);
            CGContextFillRect(context, CGRectMake(1, 1, 5, 5));
            CGPDFContextBeginTag(context, CGPDFTagTypeList, NULL);
            CGPDFContextBeginTag(context, CGPDFTagTypeListItem, NULL);
            CGContextFillRect(context, CGRectMake(11, 1, 5, 5));
            CGPDFContextEndTag(context);
            CGPDFContextBeginTag(context, CGPDFTagTypeListItem, NULL);
            CGPDFContextEndTag(context);
            CGPDFContextEndTag(context);
            CGPDFContextEndPage(context);
            CGPDFContextBeginPage(context, NULL);
            CGPDFContextBeginTag(context, CGPDFTagTypeHeader2, NULL);
            CGContextFillRect(context, CGRectMake(21, 1, 5, 5));
            CGPDFContextEndTag(context);
            CGPDFContextEndPage(context);
        });
        CHECK([describe(structure(document)) isEqual: @"Document(L(LI2 LI3) H24)"]);
        CHECK([marks(document, 1) isEqual: @"#[1[2#][3]]"]);
        CHECK([marks(document, 2) isEqual: @"[4#]"]);
        CGPDFDictionaryRef markInfo = NULL;
        CGPDFBoolean marked = false;
        CHECK(CGPDFDictionaryGetDictionary(CGPDFDocumentGetCatalog(document), "MarkInfo", &markInfo));
        CHECK(CGPDFDictionaryGetBoolean(markInfo, "Marked", &marked) && marked);
        CGPDFDocumentRelease(document);

        // A tag that is still open ends with its page.
        document = makeDocument(^(CGContextRef context) {
            for (int i = 0; i < 2; i++) {
                CGPDFContextBeginPage(context, NULL);
                CGPDFContextBeginTag(context, CGPDFTagTypeParagraph, NULL);
                CGPDFContextEndPage(context);
            }
        });
        CHECK([describe(structure(document)) isEqual: @"Document(P1 P2)"]);
        BOOL darling = NSClassFromString(@"O2PDFContext") != nil; // macOS leaves the end of the mark out
        CHECK([marks(document, 1) isEqual: darling ? @"[1]" : @"[1"]);
        CHECK([marks(document, 2) isEqual: darling ? @"[2]" : @"[2"]);
        CGPDFDocumentRelease(document);

        if (darling) { // macOS writes a null element for an unknown type
            document = makeDocument(^(CGContextRef context) {
                CGPDFContextBeginPage(context, NULL);
                CGPDFContextBeginTag(context, (CGPDFTagType) 5555, NULL);
                CGPDFContextEndTag(context);
                CGPDFContextEndPage(context);
            });
            CHECK([describe(structure(document)) isEqual: @"Document(NonStruct1)"]);
            CGPDFDocumentRelease(document);
        }

        document = makeDocument(^(CGContextRef context) {
            NSDictionary *properties = @{
                (id) kCGPDFTagPropertyActualText : @"actual \u00e9",
                (id) kCGPDFTagPropertyAlternativeText : @"a \\ b",
                (id) kCGPDFTagPropertyTitleText : @"\u65e5\u672c",
                (id) kCGPDFTagPropertyLanguageText : @"en",
            };
            CGPDFContextBeginPage(context, NULL);
            CGPDFContextBeginTag(context, CGPDFTagTypeFigure, (CFDictionaryRef) properties);
            CGPDFContextEndTag(context);
            CGPDFContextEndPage(context);
        });
        CGPDFArrayRef children = NULL;
        CGPDFDictionaryRef figure = NULL;
        CHECK(CGPDFDictionaryGetArray(structure(document), "K", &children) && CGPDFArrayGetDictionary(children, 0, &figure));
        CHECK([text(figure, "ActualText") isEqual: @"actual \u00e9"]);
        CHECK([text(figure, "Alt") isEqual: @"a \\ b"]);
        CHECK([text(figure, "T") isEqual: @"\u65e5\u672c"]);
        CHECK([text(figure, "Lang") isEqual: @"en"]);
        CGPDFDocumentRelease(document);

        __block int calls = 0;
        document = makeDocument(^(CGContextRef context) {
            CGPDFContextBeginPage(context, NULL);
            for (int i = 0; i < 3; i++) {
                CGPDFContextBeginTag(context, CGPDFTagTypeSpan, NULL);
                CGPDFContextEndTag(context);
            }
            CGPDFContextEndPage(context);
        });
        CHECK(CGPDFDictionaryGetArray(structure(document), "K", &children) && CGPDFArrayGetCount(children) == 3);
        CGPDFArrayApplyBlock(children, ^bool(size_t index, CGPDFObjectRef value, void *info) {
            calls++;
            return index < 1;
        }, NULL);
        CHECK(calls == 2);
        CGPDFDocumentRelease(document);

        const struct { CGPDFTagType type; const char *name; } names[] = {
            {CGPDFTagTypeDocument, "/Document"}, {CGPDFTagTypeSection, "/Sect"}, {CGPDFTagTypePrivate, "/Private"},
            {CGPDFTagTypeParagraph, "/P"}, {CGPDFTagTypeHeader6, "/H6"}, {CGPDFTagTypeListBody, "/LBody"},
            {CGPDFTagTypeTableRow, "/TR"}, {CGPDFTagTypeTableHeaderCell, "/TH"}, {CGPDFTagTypeTableDataCell, "/TD"},
            {CGPDFTagTypeTableHeader, "/THead"}, {CGPDFTagTypeTableFooter, "/TFoot"}, {CGPDFTagTypeBibliography, "/BibEntry"},
            {CGPDFTagTypeAnnotation, "/Annot"}, {CGPDFTagTypeRubyPunctuation, "/RP"}, {CGPDFTagTypeWarichuPunctiation, "/WP"},
            {CGPDFTagTypeForm, "/Form"}, {CGPDFTagTypeObject, "/OBJR"},
        };
        for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
            const char *name = CGPDFTagTypeGetName(names[i].type);
            CHECK(name != NULL && strcmp(name, names[i].name) == 0);
        }
        CHECK(CGPDFTagTypeGetName((CGPDFTagType) 0) == NULL && CGPDFTagTypeGetName((CGPDFTagType) 900) == NULL);

        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef bitmap = CGBitmapContextCreate(NULL, 4, 4, 8, 0, space, kCGImageAlphaPremultipliedLast);
        CGPDFContextBeginTag(bitmap, CGPDFTagTypeParagraph, NULL);
        CGPDFContextEndTag(bitmap);
        CGContextRelease(bitmap);
        CGColorSpaceRelease(space);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
