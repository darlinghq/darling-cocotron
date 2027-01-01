/* Copyright (C) 2026 Lubos Dolezel */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

typedef bool (*contains_wide_t)(CGPDFPageRef);
typedef CGColorSpaceRef (*get_space_t)(CGPDFPageRef);

static int write_profile(const char *name)
{
    CFStringRef space_name = CFStringCreateWithCString(NULL, name, kCFStringEncodingUTF8);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(space_name);
    CFRelease(space_name);
    if (!space)
        return 2;
    CFDataRef profile = CGColorSpaceCopyICCData(space);
    CGColorSpaceRelease(space);
    if (!profile)
        return 2;
    size_t size = (size_t)CFDataGetLength(profile);
    size_t written = fwrite(CFDataGetBytePtr(profile), 1, size, stdout);
    CFRelease(profile);
    return written == size ? 0 : 2;
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "--icc") == 0)
        return write_profile(argv[2]);
    if (argc != 2)
        return 2;

    contains_wide_t contains_wide = (contains_wide_t)dlsym(RTLD_DEFAULT, "CGPDFPageContainsWideGamutContent");
    get_space_t get_space = (get_space_t)dlsym(RTLD_DEFAULT, "CGPDFPageGetColorSpace");
    if (!contains_wide || !get_space) {
        fputs("PDF page color APIs are missing\n", stderr);
        return 1;
    }

    static const struct {
        const char *name;
        bool wide;
        size_t components;
    } tests[] = {
        {"device-rgb-group", false, 3}, {"device-cmyk-group", false, 4},
        {"calrgb-group", false, 3}, {"calgray-group", false, 1},
        {"icc-group", false, 3}, {"unknown-group", false, 0},
        {"wrong-group-type", false, 0}, {"parent-group", false, 0},
        {"wide-resource", true, 0}, {"narrow-resource", false, 0},
        {"adobe-resource", true, 0}, {"nested-form", true, 0},
        {"nested-image", true, 0}, {"inherited-resources", true, 0},
        {"indexed-resource", false, 0}, {"unused-profile", false, 0},
    };

    for (size_t i = 0; i < sizeof(tests) / sizeof(tests[0]); i++) {
        char path[4096];
        int length = snprintf(path, sizeof(path), "%s/%s.pdf", argv[1], tests[i].name);
        if (length < 0 || (size_t)length >= sizeof(path))
            return 2;
        CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, length, false);
        CGPDFDocumentRef document = url ? CGPDFDocumentCreateWithURL(url) : NULL;
        if (url)
            CFRelease(url);
        if (!document) {
            fprintf(stderr, "%s cannot be loaded\n", tests[i].name);
            return 2;
        }

        CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
        CGColorSpaceRef space = page ? get_space(page) : NULL;
        bool wide = page && contains_wide(page);
        size_t components = space ? CGColorSpaceGetNumberOfComponents(space) : 0;
        bool matches = page && wide == tests[i].wide && components == tests[i].components;
        if (matches && strcmp(tests[i].name, "icc-group") == 0) {
            CFDataRef profile = CGColorSpaceCopyICCData(space);
            matches = profile != NULL && CFDataGetLength(profile) > 0;
            if (profile)
                CFRelease(profile);
        }
        CGPDFDocumentRelease(document);
        printf("%s %s wide=%d components=%zu\n", matches ? "PASS" : "FAIL",
               tests[i].name, wide, components);
        if (!matches)
            return 1;
    }
    return 0;
}
