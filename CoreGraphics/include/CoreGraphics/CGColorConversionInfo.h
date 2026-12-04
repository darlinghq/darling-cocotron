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

#ifndef CGCOLORCONVERSIONINFO_H
#define CGCOLORCONVERSIONINFO_H

#include <stdarg.h>
#include <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CGColorSpace.h>

CF_IMPLICIT_BRIDGING_ENABLED

// A description of a conversion of colours between colour spaces. Retain and
// release it with CFRetain and CFRelease. Darling only records what it is
// created with: conversion is not provided, and nothing converts colours with it.
// Only the colour spaces are recorded, not the transform types or rendering intents.
// (macOS declares the pointer to const; Accelerate's vImage.h still has its own non-const typedef of this type, which
// the two have to agree on until that one is removed.)
typedef struct CF_BRIDGED_TYPE(id) CGColorConversionInfo *CGColorConversionInfoRef;

// What a colour space in a list passed to CGColorConversionInfoCreateFromList
// does: convert from it, convert to it, or apply its transform.
typedef CF_ENUM(uint32_t, CGColorConversionInfoTransformType) {
    kCGColorConversionTransformFromSpace,
    kCGColorConversionTransformToSpace,
    kCGColorConversionTransformApplySpace,
};

// Options for the Create functions. They are accepted and not applied.
// A CFBoolean:
COREGRAPHICS_EXPORT const CFStringRef kCGColorConversionBlackPointCompensation;
// A CFNumber, the number of samples of a tone curve:
COREGRAPHICS_EXPORT const CFStringRef kCGColorConversionTRCSize;

COREGRAPHICS_EXPORT CFTypeID CGColorConversionInfoGetTypeID(void);

// Describes the conversion from src to dst.
COREGRAPHICS_EXPORT CGColorConversionInfoRef CGColorConversionInfoCreate(CGColorSpaceRef src, CGColorSpaceRef dst);

COREGRAPHICS_EXPORT CGColorConversionInfoRef CGColorConversionInfoCreateWithOptions(
    CGColorSpaceRef src, CGColorSpaceRef dst, CFDictionaryRef options);

// The conversion described by a list of (colour space, transform type,
// rendering intent) triples that ends with NULL in place of a colour space.
// The first triple is the colour space, transform type and intent arguments.
COREGRAPHICS_EXPORT CGColorConversionInfoRef CGColorConversionInfoCreateFromList(
    CFDictionaryRef options, CGColorSpaceRef space, CGColorConversionInfoTransformType transform,
    CGColorRenderingIntent intent, ...);

COREGRAPHICS_EXPORT CGColorConversionInfoRef CGColorConversionInfoCreateFromListWithArguments(
    CFDictionaryRef options, CGColorSpaceRef space, CGColorConversionInfoTransformType transform,
    CGColorRenderingIntent intent, va_list args);

CF_IMPLICIT_BRIDGING_DISABLED

#endif /* CGCOLORCONVERSIONINFO_H */
