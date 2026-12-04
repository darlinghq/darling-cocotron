// Copyright (C) 2026 Lubos Dolezel
//
// CGColorConversionInfo (public CGColorConversionInfo.h): the CF type, the
// creators with their list and va_list forms, the option keys and the
// transform type values. Darling only records what an info is created with, so
// nothing here converts colours. The test runs on macOS 26.7.3 and 10.14.4 too and states what they
// answer: the option key strings, NULL colour spaces and invalid transform types (the quirks below).
// Known gap, not tested: macOS answers NULL for a list whose steps cannot be chained.
#include <CoreGraphics/CoreGraphics.h>
#include <string.h>
#include <stdarg.h>
#include <stdio.h>

// The public header declares the reference as a pointer to const.
_Static_assert(_Generic((CGColorConversionInfoRef) 0, const struct CGColorConversionInfo *: 1, default: 0),
               "CGColorConversionInfoRef is a pointer to const");

// The public header declares the reference as a pointer to const.
_Static_assert(_Generic((CGColorConversionInfoRef) 0, const struct CGColorConversionInfo *: 1, default: 0),
               "CGColorConversionInfoRef is a pointer to const");

static int failures;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

static CGColorConversionInfoRef createWithArguments(CFDictionaryRef options, CGColorSpaceRef space,
                                                    CGColorConversionInfoTransformType transform,
                                                    CGColorRenderingIntent intent, ...)
{
    va_list args;
    va_start(args, intent);
    CGColorConversionInfoRef info =
        CGColorConversionInfoCreateFromListWithArguments(options, space, transform, intent, args);
    va_end(args);
    return info;
}

int main(void) {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef p3 = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);

    CHECK(kCGColorConversionBlackPointCompensation != NULL && kCGColorConversionTRCSize != NULL, "option keys");
    // QUIRK test: the key strings are what macOS holds (the black point one is not spelt like its name).
    char key[128];
    CHECK(CFStringGetCString(kCGColorConversionBlackPointCompensation, key, sizeof(key), kCFStringEncodingUTF8) &&
              strcmp(key, "kCGColorTransformBlackPointCompensation") == 0,
          "the black point compensation key string");
    CHECK(CFStringGetCString(kCGColorConversionTRCSize, key, sizeof(key), kCFStringEncodingUTF8) &&
              strcmp(key, "kCGColorConversionTRCSize") == 0,
          "the TRC size key string");
    CHECK(kCGColorConversionTransformFromSpace == 0 && kCGColorConversionTransformToSpace == 1 &&
              kCGColorConversionTransformApplySpace == 2,
          "transform type values");

    CGColorConversionInfoRef info = CGColorConversionInfoCreate(srgb, p3);
    CHECK(info != NULL && CFGetTypeID(info) == CGColorConversionInfoGetTypeID(), "an info is a CF object");
    CHECK(CGColorConversionInfoGetTypeID() != CGColorSpaceGetTypeID(), "with a type id of its own");
    CFRetain(info);
    CFRelease(info);
    CHECK(CFGetRetainCount(info) == 1, "retain and release balance");

    // test_quirk_null_colour_spaces
    CGColorConversionInfoRef noSource = CGColorConversionInfoCreate(NULL, p3);
    CHECK(noSource == NULL, "a NULL source gives no info");
    CGColorConversionInfoRef noDestination = CGColorConversionInfoCreate(srgb, NULL);
    CHECK(noDestination != NULL, "a NULL destination still gives an info");
    if (noDestination)
        CFRelease(noDestination);
    CHECK(CGColorConversionInfoCreate(NULL, NULL) == NULL, "no colour spaces give no info");
    CGColorConversionInfoRef nullFirst = CGColorConversionInfoCreateFromList(
        NULL, NULL, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault, NULL);
    CHECK(nullFirst == NULL, "a list that starts with a NULL colour space gives no info");

    // test_quirk_invalid_transform_type
    CGColorConversionInfoRef badTransform = CGColorConversionInfoCreateFromList(
        NULL, srgb, (CGColorConversionInfoTransformType)99, kCGRenderingIntentDefault, NULL);
    CHECK(badTransform == NULL, "a transform type out of range gives no info");

    const void *optionKeys[] = {kCGColorConversionBlackPointCompensation, kCGColorConversionTRCSize};
    int size = 1024;
    CFNumberRef trcSize = CFNumberCreate(NULL, kCFNumberIntType, &size);
    const void *optionValues[] = {kCFBooleanTrue, trcSize};
    CFDictionaryRef options = CFDictionaryCreate(NULL, optionKeys, optionValues, 2, &kCFTypeDictionaryKeyCallBacks,
                                                 &kCFTypeDictionaryValueCallBacks);

    // Lists that macOS accepts: from, then any number of apply steps, then to.
    CGColorConversionInfoRef list = CGColorConversionInfoCreateFromList(
        options, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentPerceptual,
        srgb, kCGColorConversionTransformToSpace, kCGRenderingIntentDefault, NULL);
    CHECK(list != NULL && CFGetTypeID(list) == CGColorConversionInfoGetTypeID(), "a list of three steps");
    CGColorConversionInfoRef viaArguments = createWithArguments(
        NULL, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformToSpace, kCGRenderingIntentDefault, NULL);
    CHECK(viaArguments != NULL && CFGetTypeID(viaArguments) == CGColorConversionInfoGetTypeID(),
          "the va_list creator");
    CGColorConversionInfoRef long10 = CGColorConversionInfoCreateFromList(
        NULL, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformToSpace, kCGRenderingIntentDefault, NULL);
    CHECK(long10 != NULL && CFGetTypeID(long10) == CGColorConversionInfoGetTypeID(), "a list of ten steps");
    // A transform type out of range in a later step is found only if the whole list is read.
    CGColorConversionInfoRef badLate = CGColorConversionInfoCreateFromList(
        NULL, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        srgb, kCGColorConversionTransformApplySpace, kCGRenderingIntentDefault,
        p3, (CGColorConversionInfoTransformType)77, kCGRenderingIntentDefault, NULL);
    CHECK(badLate == NULL, "an invalid transform type in the eighth step gives no info");
    CGColorConversionInfoRef single = CGColorConversionInfoCreateFromList(
        NULL, srgb, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault, NULL);
    CHECK(single != NULL, "a list of one step");

    // The infos of the lists are released with the last reference; the colour spaces stay valid.
    CFRelease(single);
    CFRelease(long10);
    CFRelease(viaArguments);
    CFRelease(list);
    CFRelease(trcSize);
    CFRelease(options);
    CFRelease(info);
    CHECK(CGColorSpaceGetNumberOfComponents(srgb) == 3 && CGColorSpaceGetNumberOfComponents(p3) == 3,
          "the colour spaces are still valid after the infos are gone");
    CGColorSpaceRelease(p3);
    CGColorSpaceRelease(srgb);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
