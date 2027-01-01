/*
 Copyright (C) 2026 Lubos Dolezel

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

#ifndef CGCOLORCONVERSIONINFOPRIVATE_H
#define CGCOLORCONVERSIONINFOPRIVATE_H

#include <CoreGraphics/CGColorConversionInfo.h>

__BEGIN_DECLS

typedef struct {
    size_t sourceComponents, destinationComponents;
    // Zero when the transform cannot be represented by these stages.
    size_t matrixStages;
    bool sourceExtended;
} CGColorConversionLayout;

typedef struct {
    float matrix[9];  // Row-major; gray occupies the first component.
    float curve[7];   // Breakpoint, slope, scale, bias, power, multiplier, offset.
    uint32_t encode;  // Decode before the matrix, encode after it.
    uint32_t clamp;
    uint32_t srgb;
} CGColorConversionStage;

// Colors are tightly packed, with no alpha. A zero count validates the info and
// can return the layout. To obtain the matrix stages, pass a buffer with the
// number of slots reported by the layout. Input and output must not overlap.
COREGRAPHICS_EXPORT bool _CGColorConversionInfoConvertColors(
    CGColorConversionInfoRef info, size_t count, const float *source, float *destination,
    CGColorConversionLayout *layout, CGColorConversionStage *stages, size_t stageCapacity);

__END_DECLS

#endif
