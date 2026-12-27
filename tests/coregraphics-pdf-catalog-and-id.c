// CFLAGS: -DDARLING=1 -framework CoreFoundation -framework CoreGraphics
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

// CGPDFDocumentGetCatalog and CGPDFDocumentGetID (ISO 32000-1 sections 7.7.2 and 14.4). The rows outside
// DARLING are what macOS 26.7.3 gives; rows under DARLING were not measured, or use files that macOS does not
// open. Darling builds need -DDARLING=1. Exits non-zero on failure.

// Not in the public headers; NULL for a name the file defines too.
extern const void *CGPDFDocumentGetDestination(CGPDFDocumentRef document, const char *name);

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void append(CFMutableDataRef data, const char *format, ...) {
    char buffer[1024];
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(buffer, sizeof(buffer), format, arguments);
    va_end(arguments);
    CFDataAppendBytes(data, (const UInt8 *)buffer, length);
}

// One page; trailer is what the trailer dictionary holds besides Size.
static CGPDFDocumentRef createDocument(const char *trailer) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CFIndex offsets[3];
    append(data, "%%PDF-1.4\n");
    offsets[0] = CFDataGetLength(data);
    append(data, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R /Lang (en) /Dests << /here [3 0 R /Fit] >> >>\nendobj\n");
    offsets[1] = CFDataGetLength(data);
    append(data, "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");
    offsets[2] = CFDataGetLength(data);
    append(data, "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>\nendobj\n");
    CFIndex xref = CFDataGetLength(data);
    append(data, "xref\n0 4\n0000000000 65535 f \n");
    for (int i = 0; i < 3; i++)
        append(data, "%010ld 00000 n \n", (long)offsets[i]);
    append(data, "trailer\n<< /Size 4 %s >>\nstartxref\n%ld\n%%%%EOF\n", trailer, (long)xref);

    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    CFRelease(data);
    return document;
}

int main(void) {
    CGPDFDocumentRef document = createDocument(
        "/Root 1 0 R /ID [<000102030405060708090A0B0C0D0E0F> <101112131415161718191A1B1C1D1E1F>]");
    if (document == NULL) {
        printf("FAIL: the document did not open\n");
        return 1;
    }

    CGPDFDictionaryRef catalog = CGPDFDocumentGetCatalog(document);
    const char *type = NULL;
    CGPDFStringRef language = NULL;
    CHECK(catalog != NULL && CGPDFDictionaryGetName(catalog, "Type", &type) && strcmp(type, "Catalog") == 0);
    CHECK(catalog != NULL && CGPDFDictionaryGetString(catalog, "Lang", &language)
          && CGPDFStringGetLength(language) == 2 && memcmp(CGPDFStringGetBytePtr(language), "en", 2) == 0);

    CGPDFArrayRef identifier = CGPDFDocumentGetID(document);
    CHECK(identifier != NULL && CGPDFArrayGetCount(identifier) == 2);
    for (size_t i = 0; identifier != NULL && i < 2; i++) {
        CGPDFStringRef string = NULL;
        CHECK(CGPDFArrayGetString(identifier, i, &string) && CGPDFStringGetLength(string) == 16
              && CGPDFStringGetBytePtr(string)[0] == i * 16 && CGPDFStringGetBytePtr(string)[15] == i * 16 + 15);
    }
    CHECK(CGPDFDocumentGetDestination(document, "here") == NULL);
    CHECK(CGPDFDocumentGetDestination(document, "missing") == NULL);
    // both are borrowed from the document: nothing to release
    CGPDFDocumentRelease(document);

    document = createDocument("/Root 1 0 R");
    CHECK(document != NULL && CGPDFDocumentGetCatalog(document) != NULL && CGPDFDocumentGetID(document) == NULL);
    CGPDFDocumentRelease(document);

    document = createDocument("/Root 1 0 R /ID (not an array)");
    CHECK(document != NULL && CGPDFDocumentGetID(document) == NULL);
    CGPDFDocumentRelease(document);

    // the array comes as it is
    static const char *const arrays[] = {"/Root 1 0 R /ID []", "/Root 1 0 R /ID [<00>]"};
    for (size_t i = 0; i < 2; i++) {
        document = createDocument(arrays[i]);
        identifier = document ? CGPDFDocumentGetID(document) : NULL;
        CHECK(identifier != NULL && CGPDFArrayGetCount(identifier) == i);
        CGPDFDocumentRelease(document);
    }

#ifdef DARLING
    static const char *const rootless[] = {"", "/Root [1 0 R]", "/Root 9 0 R"};
    for (size_t i = 0; i < 3; i++) {
        document = createDocument(rootless[i]);
        CHECK(document != NULL && CGPDFDocumentGetCatalog(document) == NULL);
        CGPDFDocumentRelease(document);
    }

    CHECK(CGPDFDocumentGetCatalog(NULL) == NULL);
    CHECK(CGPDFDocumentGetID(NULL) == NULL);
#endif

    if (failures)
        return 1;
    puts("PDF catalog and file identifier passed");
    return 0;
}
