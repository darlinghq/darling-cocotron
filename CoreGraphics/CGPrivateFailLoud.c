/*
 This file is part of Darling.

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

#include <CoreGraphics/CoreGraphicsExport.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

// Private functions that stock applications import at launch. No permitted source documents their arguments or
// results, so a call prints the name and aborts instead of answering with an invented value. They have no
// prototype anywhere: a caller built against the macOS SDK brings its own.
#define CG_FAIL_LOUD(name) \
    COREGRAPHICS_EXPORT void name(void) { \
        fprintf(stderr, "CoreGraphics: " #name " is not implemented\n"); \
        abort(); \
    }

// Releasing NULL does nothing, as with the public release functions.
#define CG_FAIL_LOUD_RELEASE(name) \
    COREGRAPHICS_EXPORT void name(const void *object) { \
        if (object == NULL) return; \
        fprintf(stderr, "CoreGraphics: " #name " is not implemented\n"); \
        abort(); \
    }

CG_FAIL_LOUD(CGBitmapContextCreateWithDictionary)  // ColorSync Utility
CG_FAIL_LOUD(CGSCopySpaces)                        // QuickTime Player
CG_FAIL_LOUD(CGPSContextCreate)                    // ColorSync Utility
CG_FAIL_LOUD(CGPSConverterConvertFromURLToURL)     // ColorSync Utility

// The window server (CGS) calls QuickTime Player, TV and ColorSync Utility import.
CG_FAIL_LOUD(CGSSpaceCreate)
CG_FAIL_LOUD(CGSSpaceDestroy)
CG_FAIL_LOUD(CGSSpaceSetAbsoluteLevel)
CG_FAIL_LOUD(CGSShowSpaces)
CG_FAIL_LOUD(CGSHideSpaces)
CG_FAIL_LOUD(CGSRemoveWindowsFromSpaces)
CG_FAIL_LOUD(CGSIsZoomed)
CG_FAIL_LOUD(CGSUnionRegion)
CG_FAIL_LOUD(CGSOffsetRegion)
CG_FAIL_LOUD(CGSGetRegionBounds)
CG_FAIL_LOUD(CGSCopySpecifiedWindowShape)
CG_FAIL_LOUD(CGSInputModifierKeyState)
CG_FAIL_LOUD(CGSSetCursorFromData)
CG_FAIL_LOUD(CGSSetSystemDefinedCursor)
CG_FAIL_LOUD(CGSSetEventCapture)
CG_FAIL_LOUD(CGSCaptureWindowsContentsToRectWithOptions)

// Other private or SPI functions ColorSync Utility, TV, Freeform, Photos and iPhone Mirroring import.
CG_FAIL_LOUD(CGImageGetData)
CG_FAIL_LOUD(CGContextGetAlpha)
CG_FAIL_LOUD(CGContextGetInterpolationQualityRange)
CG_FAIL_LOUD(CGContextSetInterpolationQualityRange)
CG_FAIL_LOUD(CGContextDrawPDFPageInRect2)
CG_FAIL_LOUD(CGColorTransformRelease)
CG_FAIL_LOUD(CGColorTransformGetColorSpace)
CG_FAIL_LOUD(CGColorTransformConvertImage)
CG_FAIL_LOUD(CGColorTransformCreateCodeFragment)
CG_FAIL_LOUD(CGColorCodeFragmentRelease)
CG_FAIL_LOUD(CGColorCodeFragmentGetTextureData)
CG_FAIL_LOUD(CGColorSpaceCopyColorSyncProfile)
CG_FAIL_LOUD(CGColorSpaceGetProcessColorModel)
CG_FAIL_LOUD(CGColorSpaceConcatenate)
CG_FAIL_LOUD(CGImageCreateCopyWithRenderingIntent)
CG_FAIL_LOUD(CGPDFDocumentCopyOutputIntents)

// Stubs. GUESS from the names and from our runtime's stack in a start without Apple's cache (menu validation): they
// pause and resume screen updates, which Darling cannot. Type and meaning of the result are unknown: 0, no argument used.
#define CG_UPDATE_TOKEN_STUB(name) \
    COREGRAPHICS_EXPORT intptr_t name(void) { \
        static int logged; \
        if (!logged) { \
            logged = 1; \
            fprintf(stderr, "CoreGraphics: STUB: " #name " does nothing and returns 0\n"); \
        } \
        return 0; \
    }

CG_UPDATE_TOKEN_STUB(CGSDisableUpdateToken)
CG_UPDATE_TOKEN_STUB(CGSReenableUpdateToken)

// Private font-rasterizer functions that Xcode imports. No permitted source documents their arguments or results
// (probe X80 could only guess them), so a call aborts instead of answering with an invented value.
CG_FAIL_LOUD(CGFontGetGlyphIdentifiers)            // Xcode (Ganache)
CG_FAIL_LOUD(CGGlyphBuilderCreate)
CG_FAIL_LOUD(CGGlyphBuilderLockBitmaps)
CG_FAIL_LOUD(CGGlyphBuilderUnlockBitmaps)
CG_FAIL_LOUD(CGGlyphBuilderRelease)
CG_FAIL_LOUD(CGFontRenderingGetCustomAntialiasingStyle)

// Private color and image functions that Xcode imports.
CG_FAIL_LOUD(CGColorConversionInfoIterateFunctionsWithCallbacks)
CG_FAIL_LOUD(CGColorMatrixGetMatrix)
CG_FAIL_LOUD(CGColorTRCGetFunction)
CG_FAIL_LOUD(CGColorTRCGetGammaID)
CG_FAIL_LOUD(CGColorTransformConvertData)
CG_FAIL_LOUD(CGImageGetImageProvider)
CG_FAIL_LOUD(CGImageProviderCopyIOSurface)

// Private functions that Xcode's CoreRE imports.
CG_FAIL_LOUD(CGClipGetMask)
CG_FAIL_LOUD(CGClipGetMode)
CG_FAIL_LOUD(CGClipGetPath)
CG_FAIL_LOUD(CGClipGetRect)
CG_FAIL_LOUD(CGClipGetTextClipping)
CG_FAIL_LOUD(CGClipGetType)
CG_FAIL_LOUD(CGClipMaskGetBounds)
CG_FAIL_LOUD(CGClipMaskGetImage)
CG_FAIL_LOUD(CGClipMaskGetMatrix)
CG_FAIL_LOUD(CGClipMaskGetRect)
CG_FAIL_LOUD(CGClipStackCreateMutableCopy)
CG_FAIL_LOUD(CGClipStackGetClipAtIndex)
CG_FAIL_LOUD(CGClipStackGetCount)
CG_FAIL_LOUD(CGClipStackGetIdentifier)
CG_FAIL_LOUD(CGClipStackGetRect)
CG_FAIL_LOUD_RELEASE(CGClipStackRelease)
CG_FAIL_LOUD(CGColorCurveGetGamma)
CG_FAIL_LOUD_RELEASE(CGColorCurveRelease)
CG_FAIL_LOUD(CGColorSpaceCreateConversionCurve)
CG_FAIL_LOUD(CGColorSpaceGetAlternateColorSpace)
CG_FAIL_LOUD(CGContextClear)
CG_FAIL_LOUD(CGContextDrawPatternCell)
CG_FAIL_LOUD(CGContextSetStrokeAdjust)
CG_FAIL_LOUD(CGDashGetPattern)
CG_FAIL_LOUD(CGFontCreateGlyphPath)
CG_FAIL_LOUD(CGFontGetIdentifier)
CG_FAIL_LOUD(CGFunctionEvaluate)
CG_FAIL_LOUD(CGFunctionIsIdentity)
CG_FAIL_LOUD(CGGradientApplyWithBlock)
CG_FAIL_LOUD(CGGradientGetColorSpace)
CG_FAIL_LOUD(CGGradientGetLocationCount)
CG_FAIL_LOUD(CGGradientUsesPremultipliedInterpolation)
CG_FAIL_LOUD(CGGStateGetLineWidthThreshold)
CG_FAIL_LOUD(CGImageBlockGetBytesPerRow)
CG_FAIL_LOUD(CGImageBlockGetData)
CG_FAIL_LOUD(CGImageBlockGetRect)
CG_FAIL_LOUD(CGImageBlockSetGetColorSpace)
CG_FAIL_LOUD(CGImageBlockSetGetComponentType)
CG_FAIL_LOUD(CGImageBlockSetGetCount)
CG_FAIL_LOUD(CGImageBlockSetGetImageBlock)
CG_FAIL_LOUD(CGImageBlockSetGetPixelSize)
CG_FAIL_LOUD(CGImageBlockSetGetSize)
CG_FAIL_LOUD(CGImageNotificationCenter)
CG_FAIL_LOUD(CGImageProviderCopyImageBlockSetWithOptions)
CG_FAIL_LOUD(CGImageProviderGetBitmapInfo)
CG_FAIL_LOUD(CGMetalContextCreate)
CG_FAIL_LOUD(CGNotificationCenterAddCallback)
CG_FAIL_LOUD(CGNotificationCenterRemoveCallback)
CG_FAIL_LOUD(CGPathCreateEncodedData)
CG_FAIL_LOUD(CGPathCreateWithData)
CG_FAIL_LOUD(CGPatternGetShading)
CG_FAIL_LOUD(CGPatternGetStep)
CG_FAIL_LOUD(CGPatternGetType)
CG_FAIL_LOUD(CGRegionCreateUnionWithRegion)
CG_FAIL_LOUD(CGRegionEnumeratorCreate)
CG_FAIL_LOUD(CGRegionEnumeratorGetNextRect)
CG_FAIL_LOUD_RELEASE(CGRegionEnumeratorRelease)
CG_FAIL_LOUD(CGRegionIsEmpty)
CG_FAIL_LOUD(CGRegionIsValid)
CG_FAIL_LOUD(CGRegionRetain)
CG_FAIL_LOUD(CGSoftMaskCreate)
CG_FAIL_LOUD(CGSoftMaskDelegateDrawSoftMask)
CG_FAIL_LOUD(CGSoftMaskGetBackground)
CG_FAIL_LOUD(CGSoftMaskGetBounds)
CG_FAIL_LOUD(CGSoftMaskGetIdentifier)
CG_FAIL_LOUD(CGSoftMaskGetMatrix)
CG_FAIL_LOUD(CGSoftMaskGetTransfer)
CG_FAIL_LOUD_RELEASE(CGSoftMaskRelease)
CG_FAIL_LOUD(CGStyleCreateShadowWithColor)
CG_FAIL_LOUD(CGTextClippingCreatePath)
CG_FAIL_LOUD(shape_alloc_bounds)
CG_FAIL_LOUD(shape_bounds)
CG_FAIL_LOUD(shape_copy)
CG_FAIL_LOUD(shape_count)
CG_FAIL_LOUD(shape_empty)
CG_FAIL_LOUD(shape_enum_alloc)
CG_FAIL_LOUD_RELEASE(shape_enum_free)
CG_FAIL_LOUD(shape_enum_next)
CG_FAIL_LOUD_RELEASE(shape_free)
CG_FAIL_LOUD(shape_is_empty)
CG_FAIL_LOUD(shape_union)

// Private CGS/CPS functions imported by Terminal at launch.
CG_FAIL_LOUD(CGSSetSecureEventInput)
CG_FAIL_LOUD(CPSStealKeyFocus)
CG_FAIL_LOUD(CPSReleaseKeyFocus)

// Private window capture function imported by Bean at launch.
CG_FAIL_LOUD(CGContextCopyWindowCaptureContentsToRect)

// Private. Probe X80: for the styles 0 to 4 on a font it returned the 64-bit value 0x100000001, which reads as two
// 32-bit values, 1 and 1. GUESS: any other style, and a NULL font, give the same.
typedef struct { uint32_t x, y; } CGFontQuantizationLevel;
COREGRAPHICS_EXPORT CGFontQuantizationLevel CGFontGetQuantizationLevelWithStyle(void *font, uint32_t style) {
    return (CGFontQuantizationLevel) { 1, 1 };
}
