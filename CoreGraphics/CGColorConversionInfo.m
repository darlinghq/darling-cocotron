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

#import <CoreGraphics/CGColorConversionInfoPrivate.h>
#import <CoreGraphics/CGColor.h>
#import <Onyx2D/O2ColorSpace.h>
#import <CoreFoundation/CFRuntime.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

// The values of the option keys are what macOS 26.7.3 and 10.14.4 (x86_64 and i386) hold: the black point key's
// string is not spelt like its name.
const CFStringRef kCGColorConversionBlackPointCompensation = CFSTR("kCGColorTransformBlackPointCompensation");
const CFStringRef kCGColorConversionTRCSize = CFSTR("kCGColorConversionTRCSize");
// Not in Apple's public headers: exported because applications import it. The same string as the black point
// option key above.
const CFStringRef kCGColorTransformBlackPointCompensation = CFSTR("kCGColorTransformBlackPointCompensation");

typedef struct {
    CGColorSpaceRef space;
    CGColorConversionInfoTransformType transform;
    CGColorRenderingIntent intent;
} ConversionStep;

struct CGColorConversionInfo {
    CFRuntimeBase base;
    size_t count;
    CFDictionaryRef options;
    ConversionStep steps[];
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
        if (info->steps[i].space != NULL)
            CGColorSpaceRelease(info->steps[i].space);
    if (info->options != NULL)
        CFRelease(info->options);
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

// QUIRK: the first colour space must not be NULL, a later one of a plain src/dst creation may be (the info then has
// no destination). Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2):
// CGColorConversionInfoCreate(NULL, space) gives NULL, CGColorConversionInfoCreate(space, NULL) gives an info.
// Test: tests/cg-color-conversion-info.c (test_quirk_null_colour_spaces)
static CGColorConversionInfoRef createWithSteps(const ConversionStep *steps, size_t count, CFDictionaryRef options) {
    const size_t extra = sizeof(struct CGColorConversionInfo) - sizeof(CFRuntimeBase);
    if (count == 0 || steps[0].space == NULL || count > (LONG_MAX - extra) / sizeof(*steps))
        return NULL;
    struct CGColorConversionInfo *info = (struct CGColorConversionInfo *) _CFRuntimeCreateInstance(
            NULL, CGColorConversionInfoGetTypeID(), extra + count * sizeof(*steps), NULL);
    if (info == NULL)
        return NULL;
    info->count = 0;
    info->options = options != NULL ? CFDictionaryCreateCopy(NULL, options) : NULL;
    if (options != NULL && info->options == NULL) {
        CFRelease(info);
        return NULL;
    }
    for (size_t i = 0; i < count; i++) {
        info->steps[i] = steps[i];
        if (steps[i].space != NULL)
            CGColorSpaceRetain(steps[i].space);
        info->count++;
    }
    return info;
}

CGColorConversionInfoRef CGColorConversionInfoCreateWithOptions(CGColorSpaceRef src, CGColorSpaceRef dst,
                                                                CFDictionaryRef options)
{
    const ConversionStep steps[] = {
        {src, kCGColorConversionTransformFromSpace, kCGRenderingIntentDefault},
        {dst, kCGColorConversionTransformToSpace, kCGRenderingIntentDefault}
    };
    return createWithSteps(steps, 2, options);
}

CGColorConversionInfoRef CGColorConversionInfoCreate(CGColorSpaceRef src, CGColorSpaceRef dst) {
    return CGColorConversionInfoCreateWithOptions(src, dst, NULL);
}

CGColorConversionInfoRef CGColorConversionInfoCreateFromListWithArguments(
    CFDictionaryRef options, CGColorSpaceRef space, CGColorConversionInfoTransformType transform,
    CGColorRenderingIntent intent, va_list args)
{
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

    if (count > SIZE_MAX / sizeof(ConversionStep))
        return NULL;
    ConversionStep stackSteps[8];
    ConversionStep *steps = count <= 8 ? stackSteps : malloc(count * sizeof(*steps));
    if (steps == NULL)
        return NULL;
    if (count > 0)
        steps[0] = (ConversionStep){space, transform, intent};
    for (size_t i = 1; i < count; i++) {
        steps[i].space = va_arg(args, CGColorSpaceRef);
        steps[i].transform = va_arg(args, int);
        steps[i].intent = va_arg(args, int);
    }
    CGColorConversionInfoRef info = createWithSteps(steps, count, options);
    if (steps != stackSteps)
        free(steps);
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

typedef struct {
    O2ColorProfile profile;
    bool matrix;
} PreparedStep;

static bool prepareStep(const ConversionStep *step, PreparedStep *prepared) {
    // These profiles have a relative PCS transform. Absolute matching also
    // needs the unadapted media white point.
    if (step->space == NULL || step->intent == kCGRenderingIntentAbsoluteColorimetric ||
        (unsigned)step->intent > kCGRenderingIntentSaturation)
        return false;

    prepared->matrix = O2ColorSpaceGetColorProfile((O2ColorSpaceRef)step->space, &prepared->profile);
    CFStringRef name = CGColorSpaceGetName(step->space);
    if (prepared->matrix) {
        // GUESS: use the published BT signal curves for conversion infos.
        // Leave the observed named-color matching behavior in Onyx2D intact.
        char asciiName[64];
        if (name && CFStringGetCString(name, asciiName, sizeof(asciiName), kCFStringEncodingASCII))
            O2ColorProfileUseStandardTransfer(asciiName, &prepared->profile);
        return true;
    }

    // The device-color path has no transform for an arbitrary ICC or
    // calibrated space. Its same-model copy would lose the profile.
    CGColorSpaceModel model = CGColorSpaceGetModel(step->space);
    if (name != NULL || O2ColorSpaceIsCalibrated((O2ColorSpaceRef)step->space) ||
        (model != kCGColorSpaceModelRGB && model != kCGColorSpaceModelMonochrome &&
         model != kCGColorSpaceModelCMYK))
        return false;
    CFDataRef icc = CGColorSpaceCopyICCData(step->space);
    if (icc != NULL) {
        CFRelease(icc);
        return false;
    }
    return true;
}

static void writeStage(const O2ColorProfile *profile, bool encode, CGColorConversionStage *stage) {
    double matrix[9];
    O2ColorProfileMatrix(profile, encode, matrix);
    for (size_t i = 0; i < 9; i++)
        stage->matrix[i] = matrix[i];
    O2ColorCurve curve = O2ColorProfileCurve(profile, encode);
    const float parameters[] = {curve.breakpoint, curve.slope, curve.scale, curve.bias,
                                curve.power, curve.multiplier, curve.offset};
    memcpy(stage->curve, parameters, sizeof(parameters));
    stage->encode = encode;
    stage->clamp = !profile->isExtended;
    stage->srgb = profile->transfer == O2ColorTransferSRGB;
}

static bool matchDeviceColor(CGColorSpaceRef source, CGColorSpaceRef destination, CGColorRenderingIntent intent,
                             const double *in, double *out) {
    size_t count = CGColorSpaceGetNumberOfComponents(source);
    size_t dstCount = CGColorSpaceGetNumberOfComponents(destination);
    CGFloat components[5];
    for (size_t i = 0; i < count; i++)
        components[i] = in[i];
    components[count] = 1;
    CGColorRef color = CGColorCreate(source, components);
    if (color == NULL)
        return false;
    CGColorRef converted = CGColorCreateCopyByMatchingToColorSpace(destination, intent, color, NULL);
    CGColorRelease(color);
    if (converted == NULL)
        return false;
    const CGFloat *result = CGColorGetComponents(converted);
    for (size_t i = 0; i < dstCount; i++)
        out[i] = result[i];
    CGColorRelease(converted);
    return true;
}

static bool runConversion(CGColorConversionInfoRef info, const PreparedStep *prepared,
                          const CGColorConversionLayout *layout, size_t count,
                          const float *source, float *destination) {
    // GUESS: untagged device colors enter and leave the PCS through sRGB,
    // using the same device-color matching as CoreGraphics colors.
    CGColorSpaceRef bridge = layout->matrixStages ? NULL : CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    O2ColorProfile bridgeProfile;
    if (!layout->matrixStages && !O2ColorSpaceGetColorProfile((O2ColorSpaceRef)bridge, &bridgeProfile)) {
        if (bridge != NULL)
            CGColorSpaceRelease(bridge);
        return false;
    }
    bool ok = true;
    for (size_t pixel = 0; pixel < count && ok; pixel++) {
        double xyz[3], color[4];
        for (size_t j = 0; j < layout->sourceComponents; j++)
            color[j] = source[j];
        source += layout->sourceComponents;

        for (size_t i = 0; i < info->count && ok; i++) {
            const ConversionStep *step = &info->steps[i];
            const O2ColorProfile *profile = prepared[i].matrix ? &prepared[i].profile : &bridgeProfile;
            double rgb[3];
            if (i != 0) {
                O2ColorProfileFromXYZ(profile, xyz, prepared[i].matrix ? color : rgb);
                if (!prepared[i].matrix)
                    ok = matchDeviceColor(bridge, step->space, step->intent, rgb, color);
            }
            if (ok && i + 1 != info->count) {
                if (!prepared[i].matrix)
                    ok = matchDeviceColor(step->space, bridge, step->intent, color, rgb);
                if (ok)
                    O2ColorProfileToXYZ(profile, prepared[i].matrix ? color : rgb, xyz);
            }
        }
        if (ok) {
            for (size_t j = 0; j < layout->destinationComponents; j++)
                destination[j] = color[j];
            destination += layout->destinationComponents;
        }
    }
    if (bridge != NULL)
        CGColorSpaceRelease(bridge);
    return ok;
}

bool _CGColorConversionInfoConvertColors(CGColorConversionInfoRef info, size_t count,
                                       const float *source, float *destination, CGColorConversionLayout *layout,
                                       CGColorConversionStage *stages, size_t stageCapacity) {
    if (info == NULL || CFGetTypeID(info) != CGColorConversionInfoGetTypeID() ||
        info->count < 2 || (count != 0 && (source == NULL || destination == NULL)))
        return false;

    PreparedStep local[8];
    PreparedStep *prepared = info->count <= 8 ? local : calloc(info->count, sizeof(*prepared));
    if (prepared == NULL)
        return false;
    bool ok = true;
    bool matrix = true;
    for (size_t i = 0; i < info->count; i++) {
        CGColorConversionInfoTransformType expected = i == 0 ? kCGColorConversionTransformFromSpace :
            (i + 1 == info->count ? kCGColorConversionTransformToSpace : kCGColorConversionTransformApplySpace);
        if (info->steps[i].transform != expected || !prepareStep(&info->steps[i], &prepared[i])) {
            ok = false;
            break;
        }
        matrix = matrix && prepared[i].matrix;
    }
    if (ok && info->options != NULL) {
        // The named profiles map black to zero already. A device space has
        // no defined black point for compensation.
        CFTypeRef blackPoint = CFDictionaryGetValue(info->options, kCGColorConversionBlackPointCompensation);
        ok = blackPoint == NULL || blackPoint == kCFBooleanFalse || (matrix && blackPoint == kCFBooleanTrue);
    }
    if (ok) {
        CGColorConversionLayout details = {
            CGColorSpaceGetNumberOfComponents(info->steps[0].space),
            CGColorSpaceGetNumberOfComponents(info->steps[info->count - 1].space),
            matrix ? 2 * (info->count - 1) : 0,
            prepared[0].matrix && prepared[0].profile.isExtended
        };
        if (layout != NULL)
            *layout = details;
        if (stages != NULL) {
            ok = details.matrixStages != 0 && stageCapacity >= details.matrixStages;
            if (ok) {
                size_t stage = 0;
                for (size_t i = 0; i < info->count; i++) {
                    if (i != 0)
                        writeStage(&prepared[i].profile, true, &stages[stage++]);
                    if (i + 1 != info->count)
                        writeStage(&prepared[i].profile, false, &stages[stage++]);
                }
            }
        }
        if (ok && count != 0)
            ok = runConversion(info, prepared, &details, count, source, destination);
    }
    if (prepared != local)
        free(prepared);
    return ok;
}
