// The {Exif} dictionary of a JPEG: the version, date and subsecond entries are
// labelled with the strings of kCGImagePropertyExif*. The key strings are
// written out so the test does not depend on the ImageIO constants. Only the
// keys and the string values are checked.
#include <ImageIO/ImageIO.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

typedef struct {
    int tag, type;
    const char *value;
    const char *key;
} Entry;

static size_t put(unsigned char *out, size_t at, unsigned long value, int bytes) {
    for (int i = bytes - 1; i >= 0; i--)
        out[at++] = (value >> (8 * i)) & 0xff;
    return at;
}

// An APP1 Exif segment (big-endian) whose IFD0 holds only the Exif IFD pointer.
static size_t makeApp1(const Entry *entries, int n, unsigned char *out) {
    unsigned char *tiff = out + 10;
    size_t at = 0;
    at = put(tiff, at, 0x4d4d, 2);
    at = put(tiff, at, 42, 2);
    at = put(tiff, at, 8, 4);
    at = put(tiff, at, 1, 2);
    at = put(tiff, at, 0x8769, 2);
    at = put(tiff, at, 4, 2);
    at = put(tiff, at, 1, 4);
    at = put(tiff, at, 26, 4);
    at = put(tiff, at, 0, 4);
    at = put(tiff, at, n, 2);
    size_t data = at + n * 12 + 4;
    for (int i = 0; i < n; i++) {
        const Entry *e = &entries[i];
        // ASCII (type 2) counts its terminator, UNDEFINED (type 7) does not.
        size_t size = strlen(e->value) + (e->type == 2);
        at = put(tiff, at, e->tag, 2);
        at = put(tiff, at, e->type, 2);
        at = put(tiff, at, size, 4);
        if (size <= 4) {
            memset(tiff + at, 0, 4);
            memcpy(tiff + at, e->value, size);
            at += 4;
        } else {
            at = put(tiff, at, data, 4);
            memcpy(tiff + data, e->value, size);
            data += size;
        }
    }
    at = put(tiff, at, 0, 4);
    put(out, 0, 0xffe1, 2);
    put(out, 2, 2 + 6 + data, 2);
    memcpy(out + 4, "Exif\0\0", 6);
    return 10 + data;
}

static CFTypeRef at(CFDictionaryRef d, const char *key) {
    CFStringRef k = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
    CFTypeRef v = CFDictionaryGetValue(d, k);
    CFRelease(k);
    return v;
}

static int isString(CFTypeRef v, const char *expected) {
    char buffer[32];
    return v != NULL && CFGetTypeID(v) == CFStringGetTypeID() &&
           CFStringGetCString(v, buffer, sizeof buffer, kCFStringEncodingUTF8) && strcmp(buffer, expected) == 0;
}

int main(void) {
    static const Entry entries[] = {
        { 0x9000, 7, "0232", "ExifVersion" },
        { 0x9003, 2, "2020:01:02 03:04:05", "DateTimeOriginal" },
        { 0x9004, 2, "2021:06:07 08:09:10", "DateTimeDigitized" },
        { 0x9290, 2, "11", "SubsecTime" },
        { 0x9291, 2, "22", "SubsecTimeOriginal" },
        { 0x9292, 2, "33", "SubsecTimeDigitized" },
    };
    static const char *const oldKeys[] = {
        "EXIFVersion", "DatetimeOriginal", "DatetimeDigitized",
        "SubSecTime", "SubSecTimeOriginal", "SubSecTimeDigitized",
    };
    const int n = sizeof entries / sizeof entries[0];

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 8, 8, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 8, 8));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CFMutableDataRef plain = CFDataCreateMutable(NULL, 0);
    CGImageDestinationRef destination = CGImageDestinationCreateWithData(plain, CFSTR("public.jpeg"), 1, NULL);
    if (destination == NULL) {
        fprintf(stderr, "FAIL: no JPEG destination\n");
        return 1;
    }
    CGImageDestinationAddImage(destination, image, NULL);
    CHECK(CGImageDestinationFinalize(destination), "the JPEG is encoded");
    CFRelease(destination);

    // SOI, the Exif segment, then the rest of the encoded JPEG.
    unsigned char app1[1024];
    size_t length = makeApp1(entries, n, app1);
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CFDataAppendBytes(data, CFDataGetBytePtr(plain), 2);
    CFDataAppendBytes(data, app1, length);
    CFDataAppendBytes(data, CFDataGetBytePtr(plain) + 2, CFDataGetLength(plain) - 2);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    if (source == NULL) {
        fprintf(stderr, "FAIL: no image source\n");
        return 1;
    }
    CFDictionaryRef properties = CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    CFDictionaryRef exif = properties ? CFDictionaryGetValue(properties, CFSTR("{Exif}")) : NULL;
    if (exif == NULL) {
        fprintf(stderr, "FAIL: no {Exif} dictionary\n");
        return 1;
    }

    CHECK(at(exif, "ExifVersion") != NULL, "ExifVersion");
    for (int i = 1; i < n; i++)
        CHECK(isString(at(exif, entries[i].key), entries[i].value), entries[i].key);
    for (int i = 0; i < n; i++)
        CHECK(at(exif, oldKeys[i]) == NULL, oldKeys[i]);

    if (failures == 0)
        printf("PASS: JPEG Exif version, date and subsecond keys\n");
    return failures ? 1 : 0;
}
