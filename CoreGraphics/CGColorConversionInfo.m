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

// CGColorConversionInfo: the public type that describes a conversion between
// colour spaces. It records the colour spaces it is created with (not the
// transform types or rendering intents) and nothing converts colours with it.

#import <CoreGraphics/CGColorConversionInfo.h>
#import <CoreFoundation/CFRuntime.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

// GUESS: no public source gives this constant's value; the name is the usual convention.
const CFStringRef kCGColorConversionBlackPointCompensation = CFSTR("kCGColorConversionBlackPointCompensation");
// GUESS: no public source gives this constant's value; the name is the usual convention.
const CFStringRef kCGColorConversionTRCSize = CFSTR("kCGColorConversionTRCSize");

struct CGColorConversionInfo {
    CFRuntimeBase base;
    size_t count;
    CGColorSpaceRef spaces[];
};

static CFTypeID infoTypeID;
static CFRuntimeClass infoClass;
static pthread_once_t registerInfoOnce = PTHREAD_ONCE_INIT;

static void finalizeInfo(CFTypeRef cf) {
    struct CGColorConversionInfo *info = (struct CGColorConversionInfo *) cf;
    for (size_t i = 0; i < info->count; i++)
        CGColorSpaceRelease(info->spaces[i]);
}

static void registerInfo(void) {
    memset(&infoClass, 0, sizeof(infoClass));
    infoClass.version = 0;
    infoClass.className = "CGColorConversionInfo";
    infoClass.finalize = finalizeInfo;
    infoTypeID = _CFRuntimeRegisterClass(&infoClass);
}

CFTypeID CGColorConversionInfoGetTypeID(void) {
    pthread_once(&registerInfoOnce, registerInfo);
    return infoTypeID;
}

// The spaces are retained. A step's transform type and rendering intent are accepted by the creators and
// not recorded: nothing reads them.
static CGColorConversionInfoRef createWithSpaces(const CGColorSpaceRef *spaces, size_t count) {
    // GUESS: a NULL colour space gives no info, as a colour space is all an info is made of; not observed.
    if (count == 0)
        return NULL;
    for (size_t i = 0; i < count; i++)
        if (spaces[i] == NULL)
            return NULL;
    struct CGColorConversionInfo *info = (struct CGColorConversionInfo *) _CFRuntimeCreateInstance(
            NULL, CGColorConversionInfoGetTypeID(),
            sizeof(struct CGColorConversionInfo) - sizeof(CFRuntimeBase) + count * sizeof(CGColorSpaceRef), NULL);
    if (info == NULL)
        return NULL;
    info->count = count;
    for (size_t i = 0; i < count; i++)
        info->spaces[i] = CGColorSpaceRetain(spaces[i]);
    return (CGColorConversionInfoRef) info;
}

CGColorConversionInfoRef CGColorConversionInfoCreateWithOptions(CGColorSpaceRef src, CGColorSpaceRef dst,
                                                                CFDictionaryRef options)
{
    (void) options;
    CGColorSpaceRef spaces[2] = {src, dst};
    return createWithSpaces(spaces, 2);
}

CGColorConversionInfoRef CGColorConversionInfoCreate(CGColorSpaceRef src, CGColorSpaceRef dst) {
    return CGColorConversionInfoCreateWithOptions(src, dst, NULL);
}

CGColorConversionInfoRef CGColorConversionInfoCreateFromListWithArguments(
    CFDictionaryRef options, CGColorSpaceRef space, CGColorConversionInfoTransformType transform,
    CGColorRenderingIntent intent, va_list args)
{
    (void) options;
    (void) transform;
    (void) intent;
    // The arguments after the first triple are (colour space, transform type, rendering intent) triples; a
    // NULL colour space ends the list. A first NULL space leaves no spaces.
    size_t count = 0;
    if (space != NULL) {
        va_list counting;
        va_copy(counting, args);
        count = 1;
        while (va_arg(counting, CGColorSpaceRef) != NULL) {
            (void) va_arg(counting, int);
            (void) va_arg(counting, int);
            count++;
        }
        va_end(counting);
    }

    CGColorSpaceRef stackSpaces[8];
    CGColorSpaceRef *spaces = count <= 8 ? stackSpaces : malloc(count * sizeof(CGColorSpaceRef));
    if (spaces == NULL)
        return NULL;
    if (count > 0)
        spaces[0] = space;
    for (size_t i = 1; i < count; i++) {
        spaces[i] = va_arg(args, CGColorSpaceRef);
        (void) va_arg(args, int);
        (void) va_arg(args, int);
    }
    CGColorConversionInfoRef info = createWithSpaces(spaces, count);
    if (spaces != stackSpaces)
        free(spaces);
    return info;
}

CGColorConversionInfoRef CGColorConversionInfoCreateFromList(
    CFDictionaryRef options, CGColorSpaceRef space, CGColorConversionInfoTransformType transform,
    CGColorRenderingIntent intent, ...)
{
    va_list args;
    va_start(args, intent);
    CGColorConversionInfoRef info =
        CGColorConversionInfoCreateFromListWithArguments(options, space, transform, intent, args);
    va_end(args);
    return info;
}
