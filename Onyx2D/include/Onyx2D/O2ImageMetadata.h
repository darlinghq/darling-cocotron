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
/* The metadata of image properties as TIFF 6.0 image file directories, with
 * the tags of Exif 2.3, for the JPEG, PNG and TIFF encoders. */
#import <Foundation/Foundation.h>

/* One directory entry. The values are big-endian; a subdirectory entry has
 * none, its value is the offset of the directory of those entries. */
@interface O2TIFFEntry : NSObject {
  @public
    uint16_t _tag, _type;
    uint32_t _count;
    NSData *_value;
    NSArray *_subEntries;
}
+ (O2TIFFEntry *) entryWithTag: (uint16_t) tag type: (uint16_t) type count: (uint32_t) count value: (NSData *) value;
+ (O2TIFFEntry *) shortEntryWithTag: (uint16_t) tag value: (uint16_t) value;
+ (O2TIFFEntry *) longsEntryWithTag: (uint16_t) tag values: (const uint32_t *) values count: (uint32_t) count;
+ (O2TIFFEntry *) rationalEntryWithTag: (uint16_t) tag value: (double) value;
@end

/* The directory to be found at `offset` of a big-endian TIFF stream, followed
 * by the values that do not fit in an entry and by its subdirectories. The
 * length does not depend on `offset`, `nextOffset` or the values. */
NSData *O2TIFFDirectoryData(NSArray *entries, uint32_t offset, uint32_t nextOffset);

/* The metadata entries of the first directory (the TIFF tags, the orientation
 * and the Exif and GPS directories), without the resolution. */
NSMutableArray *O2ImageMetadataEntries(NSDictionary *properties, size_t width, size_t height,
                                       BOOL useTIFFOrientation);

/* The resolution the properties ask for: the pair DPIWidth and DPIHeight, else,
 * when useTIFFDictionary, XResolution and YResolution of the TIFF dictionary.
 * NO when there is none. unit is the TIFF ResolutionUnit (2 inch, 3 cm). */
BOOL O2ImageMetadataResolution(NSDictionary *properties, BOOL useTIFFDictionary, double *x, double *y,
                               uint16_t *unit);

/* A TIFF stream (header and directories) for a JPEG APP1 or PNG eXIf block,
 * nil when the properties hold nothing to write. */
NSData *O2ImageMetadataExifData(NSDictionary *properties, size_t width, size_t height);

/* png_write_info, with the pHYs and eXIf chunks (PNG 1.5) the properties ask
 * for. The arguments are a png_structp and a png_infop. */
void O2PNGWriteInfo(void *png, void *info, CFDictionaryRef properties, size_t width, size_t height);
