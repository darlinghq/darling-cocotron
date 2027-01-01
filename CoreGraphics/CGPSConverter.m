/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// CGPSConverter: the public type that converts PostScript data to PDF. There is no PostScript interpreter
// here, so a conversion is never started: CGPSConverterConvert reports failure, which is its documented
// answer for a conversion that did not complete. The converter object itself is complete: it keeps the
// callbacks and the info pointer, releases the info when it goes away, and reports that it is not converting.

#import <CoreGraphics/CGPSConverter.h>
#import <CoreFoundation/CFRuntime.h>
#include <pthread.h>
#include <stdbool.h>
#include <string.h>

struct CGPSConverter {
    CFRuntimeBase base;
    void *info;
    CGPSConverterCallbacks callbacks;
};

static CFTypeID converterTypeID;
static CFRuntimeClass converterClass;
static pthread_once_t registerConverterOnce = PTHREAD_ONCE_INIT;

static void finalizeConverter(CFTypeRef cf) {
    struct CGPSConverter *converter = (struct CGPSConverter *) cf;
    if (converter->callbacks.releaseInfo != NULL)
        converter->callbacks.releaseInfo(converter->info);
}

static void registerConverter(void) {
    memset(&converterClass, 0, sizeof(converterClass));
    converterClass.version = 0;
    converterClass.className = "CGPSConverter";
    converterClass.finalize = finalizeConverter;
    converterTypeID = _CFRuntimeRegisterClass(&converterClass);
}

CFTypeID CGPSConverterGetTypeID(void) {
    pthread_once(&registerConverterOnce, registerConverter);
    return converterTypeID;
}

CGPSConverterRef CGPSConverterCreate(void *info, const CGPSConverterCallbacks *callbacks, CFDictionaryRef options) {
    (void) options;
    if (callbacks == NULL)
        return NULL;
    struct CGPSConverter *converter = (struct CGPSConverter *) _CFRuntimeCreateInstance(
            NULL, CGPSConverterGetTypeID(), sizeof(struct CGPSConverter) - sizeof(CFRuntimeBase), NULL);
    if (converter == NULL)
        return NULL;
    converter->info = info;
    converter->callbacks = *callbacks;
    return (CGPSConverterRef) converter;
}

bool CGPSConverterConvert(CGPSConverterRef converter, CGDataProviderRef provider, CGDataConsumerRef consumer,
                          CFDictionaryRef options)
{
    (void) options;
    if (converter == NULL || provider == NULL || consumer == NULL)
        return false;
    return false;
}

bool CGPSConverterAbort(CGPSConverterRef converter) {
    (void) converter;
    return false;
}

bool CGPSConverterIsConverting(CGPSConverterRef converter) {
    (void) converter;
    return false;
}
