// Copyright (C) 2026 Lubos Dolezel

// CGPSConverter: the public converter type exists, keeps its info until released, and does not claim to convert.
#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int released;
static void releaseInfo(void *info) { released += *(int *) info; }

int main(void) {
    CHECK(dlsym(RTLD_DEFAULT, "CGPSConverterCreate") != NULL);
    CHECK(dlsym(RTLD_DEFAULT, "CGPSConverterConvert") != NULL);
    CHECK(dlsym(RTLD_DEFAULT, "CGPSConverterAbort") != NULL);
    CHECK(dlsym(RTLD_DEFAULT, "CGPSConverterIsConverting") != NULL);
    CHECK(dlsym(RTLD_DEFAULT, "CGPSConverterGetTypeID") != NULL);
    if (failures)
        return 1;

    int token = 7;
    CGPSConverterCallbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.releaseInfo = releaseInfo;

    CGPSConverterRef converter = CGPSConverterCreate(&token, &callbacks, NULL);
    CHECK(converter != NULL);
    if (converter == NULL)
        return 1;
    CHECK(CFGetTypeID(converter) == CGPSConverterGetTypeID());
    CHECK(!CGPSConverterIsConverting(converter));
    CHECK(!CGPSConverterAbort(converter));

    CFMutableDataRef out = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(out);
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, "%!PS\n", 5, NULL);
    CHECK(!CGPSConverterConvert(converter, NULL, consumer, NULL));
    CHECK(!CGPSConverterConvert(converter, provider, NULL, NULL));
    CHECK(!CGPSConverterConvert(NULL, provider, consumer, NULL));
    CHECK(!CGPSConverterIsConverting(converter));
    CGDataProviderRelease(provider);
    CGDataConsumerRelease(consumer);
    CFRelease(out);

    CHECK(released == 0);
    CFRelease(converter);
    CHECK(released == 7);

    CHECK(CGPSConverterCreate(&token, NULL, NULL) == NULL);

    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
