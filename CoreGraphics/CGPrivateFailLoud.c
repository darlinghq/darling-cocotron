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
CG_FAIL_LOUD(CGEventSetWindowLocation)
CG_FAIL_LOUD(CGPDFDocumentCopyOutputIntents)
CG_FAIL_LOUD(CGSDisableUpdateToken)                // Calendar
CG_FAIL_LOUD(CGSReenableUpdateToken)               // Calendar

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

// Private CGS/CPS functions imported by Terminal at launch.
CG_FAIL_LOUD(CGSSetSecureEventInput)
CG_FAIL_LOUD(CGSSetWindowBackgroundBlurRadiusWithOpacityHint)
CG_FAIL_LOUD(CPSStealKeyFocus)
CG_FAIL_LOUD(CPSReleaseKeyFocus)

// Private. Probe X80: for the styles 0 to 4 on a font it returned the 64-bit value 0x100000001, which reads as two
// 32-bit values, 1 and 1. GUESS: any other style, and a NULL font, give the same.
typedef struct { uint32_t x, y; } CGFontQuantizationLevel;
COREGRAPHICS_EXPORT CGFontQuantizationLevel CGFontGetQuantizationLevelWithStyle(void *font, uint32_t style) {
    return (CGFontQuantizationLevel) { 1, 1 };
}
