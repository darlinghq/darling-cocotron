/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <Foundation/Foundation.h>
#import <QuartzCore/LegacyIvarLayout.h>
#import <QuartzCore/CABase.h>

CA_EXPORT NSString *const kCAFilterAlphaThreshold;
CA_EXPORT NSString *const kCAFilterAverageColor;
CA_EXPORT NSString *const kCAFilterColorBrightness;
CA_EXPORT NSString *const kCAFilterColorContrast;
CA_EXPORT NSString *const kCAFilterColorHueRotate;
CA_EXPORT NSString *const kCAFilterColorInvert;
CA_EXPORT NSString *const kCAFilterColorMatrix;
CA_EXPORT NSString *const kCAFilterColorMonochrome;
CA_EXPORT NSString *const kCAFilterColorSaturate;
CA_EXPORT NSString *const kCAFilterCurves;
CA_EXPORT NSString *const kCAFilterGaussianBlur;
CA_EXPORT NSString *const kCAFilterLuminanceCurveMap;
CA_EXPORT NSString *const kCAFilterLuminanceToAlpha;
CA_EXPORT NSString *const kCAFilterMultiplyBlendMode;
CA_EXPORT NSString *const kCAFilterMultiplyColor;
CA_EXPORT NSString *const kCAFilterPageCurl;
CA_EXPORT NSString *const kCAFilterVariableBlur;
CA_EXPORT NSString *const kCAFilterVibrantColorMatrix;

// Blend modes, also valid as a CALayer compositingFilter string.
CA_EXPORT NSString *const kCAFilterColorBlendMode;
CA_EXPORT NSString *const kCAFilterColorBurnBlendMode;
CA_EXPORT NSString *const kCAFilterColorDodgeBlendMode;
CA_EXPORT NSString *const kCAFilterDarkenBlendMode;
CA_EXPORT NSString *const kCAFilterDifferenceBlendMode;
CA_EXPORT NSString *const kCAFilterExclusionBlendMode;
CA_EXPORT NSString *const kCAFilterHardLightBlendMode;
CA_EXPORT NSString *const kCAFilterHueBlendMode;
CA_EXPORT NSString *const kCAFilterLightenBlendMode;
CA_EXPORT NSString *const kCAFilterLuminosityBlendMode;
CA_EXPORT NSString *const kCAFilterDarkenSourceOver;
CA_EXPORT NSString *const kCAFilterDestOut;
CA_EXPORT NSString *const kCAFilterDivideBlendMode;
CA_EXPORT NSString *const kCAFilterLightenSourceOver;
CA_EXPORT NSString *const kCAFilterLinearBurnBlendMode;
CA_EXPORT NSString *const kCAFilterLinearDodgeBlendMode;
CA_EXPORT NSString *const kCAFilterLinearLightBlendMode;
CA_EXPORT NSString *const kCAFilterMaximum;
CA_EXPORT NSString *const kCAFilterMinimum;
CA_EXPORT NSString *const kCAFilterMultiply;
CA_EXPORT NSString *const kCAFilterNormalBlendMode;
CA_EXPORT NSString *const kCAFilterPinLightBlendMode;
CA_EXPORT NSString *const kCAFilterSubtractBlendMode;
CA_EXPORT NSString *const kCAFilterSubtractD;
CA_EXPORT NSString *const kCAFilterSubtractS;
CA_EXPORT NSString *const kCAFilterOverlayBlendMode;
CA_EXPORT NSString *const kCAFilterSaturationBlendMode;
CA_EXPORT NSString *const kCAFilterScreenBlendMode;
CA_EXPORT NSString *const kCAFilterSoftLightBlendMode;
CA_EXPORT NSString *const kCAFilterPlusD;
CA_EXPORT NSString *const kCAFilterPlusL;

CA_EXPORT NSString *const kCAFilterInputAlphaValues;
CA_EXPORT NSString *const kCAFilterInputAmount;
CA_EXPORT NSString *const kCAFilterInputAngle;
CA_EXPORT NSString *const kCAFilterInputBias;
CA_EXPORT NSString *const kCAFilterInputBlueValues;
CA_EXPORT NSString *const kCAFilterInputColor;
CA_EXPORT NSString *const kCAFilterInputColorMatrix;
CA_EXPORT NSString *const kCAFilterInputDither;
CA_EXPORT NSString *const kCAFilterInputGreenValues;
CA_EXPORT NSString *const kCAFilterInputHardEdges;
CA_EXPORT NSString *const kCAFilterInputNormalizeEdges;
CA_EXPORT NSString *const kCAFilterInputPremultipliedValues;
CA_EXPORT NSString *const kCAFilterInputRadius;
CA_EXPORT NSString *const kCAFilterInputRedValues;
CA_EXPORT NSString *const kCAFilterInputValues;

// Private SPI, kept out of the public headers as on macOS: clients declare
// these types themselves.

// Named struct tag so @encode(CAColorMatrix) is "{CAColorMatrix=ffffffffffffffffffff}".
struct CAColorMatrix {
    float m11, m12, m13, m14, m15;
    float m21, m22, m23, m24, m25;
    float m31, m32, m33, m34, m35;
    float m41, m42, m43, m44, m45;
};
typedef struct CAColorMatrix CAColorMatrix;

@interface NSValue (CAColorMatrixAdditions)
+ (NSValue *) valueWithCAColorMatrix: (CAColorMatrix) m;
- (CAColorMatrix) CAColorMatrixValue;
@end

// Inputs are stored with key-value coding under their input keys.
@interface CAFilter : NSObject <NSCopying, NSSecureCoding> {
    NS_LEGACY_IVAR_PAD(_legacyPadCAFilter, 16)
    NS_EXTRA_IVARS_BEGIN(CAFilter)
        NSString *_type;
        NSString *_name;
        BOOL _enabled;
        NSMutableDictionary *_inputs;
    NS_EXTRA_IVARS_END(CAFilter)
}

+ (instancetype) filterWithType: (NSString *) type;
+ (instancetype) filterWithName: (NSString *) name;
- (instancetype) initWithType: (NSString *) type;
- (instancetype) initWithName: (NSString *) name;

@property(readonly, copy) NSString *type;
@property(copy) NSString *name;
@property(getter=isEnabled) BOOL enabled;

@end
