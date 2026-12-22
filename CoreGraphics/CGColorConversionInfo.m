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
// Known gap: macOS answers NULL for a list whose steps cannot be chained (for
// instance two "to space" steps in a row); here every well formed list gives an info.

#import <CoreGraphics/CGColorConversionInfo.h>
#import <CoreFoundation/CFRuntime.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

// The values of the option keys are what macOS 26.7.3 and 10.14.4 (x86_64 and i386) hold: the black point key's
// string is not spelt like its name.
const CFStringRef kCGColorConversionBlackPointCompensation = CFSTR("kCGColorTransformBlackPointCompensation");
const CFStringRef kCGColorConversionTRCSize = CFSTR("kCGColorConversionTRCSize");
// Not in Apple's public headers: exported because applications import it. The same string as the black point
// option key above; nothing here reads either.
const CFStringRef kCGColorTransformBlackPointCompensation = CFSTR("kCGColorTransformBlackPointCompensation");

struct CGColorConversionInfo {
    CFRuntimeBase base;
    size_t count;
    CGColorSpaceRef spaces[];
};

static bool validTransform(int transform) {
    return transform >= kCGColorConversionTransformFromSpace && transform <= kCGColorConversionTransformApplySpace;
}

static CFTypeID infoTypeID;
static CFRuntimeClass infoClass;
static pthread_once_t registerInfoOnce = PTHREAD_ONCE_INIT;

static void finalizeInfo(CFTypeRef cf) {
    struct CGColorConversionInfo *info = (struct CGColorConversionInfo *) cf;
    for (size_t i = 0; i < info->count; i++)
        if (info->spaces[i] != NULL)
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
// QUIRK: the first colour space must not be NULL, a later one of a plain src/dst creation may be (the info then has
// no destination). Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2):
// CGColorConversionInfoCreate(NULL, space) gives NULL, CGColorConversionInfoCreate(space, NULL) gives an info.
// Test: tests/cg-color-conversion-info.c (test_quirk_null_colour_spaces)
static CGColorConversionInfoRef createWithSpaces(const CGColorSpaceRef *spaces, size_t count) {
    if (count == 0 || spaces[0] == NULL)
        return NULL;
    struct CGColorConversionInfo *info = (struct CGColorConversionInfo *) _CFRuntimeCreateInstance(
            NULL, CGColorConversionInfoGetTypeID(),
            sizeof(struct CGColorConversionInfo) - sizeof(CFRuntimeBase) + count * sizeof(CGColorSpaceRef), NULL);
    if (info == NULL)
        return NULL;
    info->count = count;
    for (size_t i = 0; i < count; i++)
        info->spaces[i] = spaces[i] != NULL ? CGColorSpaceRetain(spaces[i]) : NULL;
    return (CGColorConversionInfoRef) info;
}

CGColorConversionInfoRef CGColorConversionInfoCreateWithOptions(CGColorSpaceRef src, CGColorSpaceRef dst,
                                                                CFDictionaryRef options)
{
    (void) options;
    // A NULL destination is accepted, see createWithSpaces.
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
    (void) intent;
    // QUIRK: a transform type that is not one of the three values gives NULL; a rendering intent is not checked.
    // Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2).
    // Test: tests/cg-color-conversion-info.c (test_quirk_invalid_transform_type)
    if (!validTransform(transform))
        return NULL;
    // The arguments after the first triple are (colour space, transform type, rendering intent) triples; a
    // NULL colour space ends the list. A first NULL space leaves no spaces.
    size_t count = 0;
    if (space != NULL) {
        va_list counting;
        va_copy(counting, args);
        count = 1;
        while (va_arg(counting, CGColorSpaceRef) != NULL) {
            int stepTransform = va_arg(counting, int);
            (void) va_arg(counting, int);
            if (!validTransform(stepTransform)) {
                va_end(counting);
                return NULL;
            }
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
