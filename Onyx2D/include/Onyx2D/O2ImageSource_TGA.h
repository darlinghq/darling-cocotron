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

#import <Onyx2D/O2ImageSource.h>

// Reads Truevision TGA files (TGA File Format Specification 2.0): colormapped
// (8 bit indices), true color (15, 16, 24 and 32 bits) and gray (8 bits)
// pictures, stored raw or run length encoded.
@interface O2ImageSource_TGA : O2ImageSource {
    NSData *_data;
    O2Image *_image;
    BOOL _parsed;
}

- (NSUInteger) count;

- (O2Image *) createImageAtIndex: (NSUInteger) index
                         options: (NSDictionary *) options;

@end
