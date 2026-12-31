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
/* The property names are those of ImageIO (CGImageProperties.h), the tag
 * numbers and types those of TIFF 6.0 and Exif 2.3. No literals or Blocks
 * here: the ppc slice is built without them.
 * Tests: darling tests/src/imageio_write_properties.c */
#import <Onyx2D/O2ImageMetadata.h>
#import <Onyx2D/O2Defines_libpng.h>
#import <math.h>

#ifdef LIBPNG_PRESENT
#include <png.h>
#endif

enum {
    kByte = 1,
    kASCII = 2,
    kShort = 3,
    kLong = 4,
    kRational = 5,
    kUndefined = 7,
    kSRational = 10,
    /* not TIFF types: how to make the value */
    kUserComment = 100,
    kShorts = 101,
    kCoordinate = 102,
    kTime = 103,
};

typedef struct {
    NSString *name;
    uint16_t tag;
    uint8_t kind;
} O2TagName;

static void put16(NSMutableData *data, uint16_t value) {
    uint8_t bytes[2] = { value >> 8, value };
    [data appendBytes: bytes length: 2];
}

static void put32(NSMutableData *data, uint32_t value) {
    uint8_t bytes[4] = { value >> 24, value >> 16, value >> 8, value };
    [data appendBytes: bytes length: 4];
}

/* The nearest fraction with a power of ten below the line. */
static void putRational(NSMutableData *data, double value, BOOL isSigned) {
    double limit = isSigned ? 2147483647.0 : 4294967295.0;
    double magnitude = fabs(value);
    uint32_t denominator = 1;

    if (!(magnitude <= limit))
        magnitude = 0;
    while (denominator < 1000000 && magnitude * denominator * 10 <= limit &&
           fabs(magnitude * denominator - floor(magnitude * denominator + 0.5)) > 1e-7)
        denominator *= 10;

    uint32_t numerator = (uint32_t) floor(magnitude * denominator + 0.5);
    put32(data, (isSigned && value < 0) ? (uint32_t) -(int32_t) numerator : numerator);
    put32(data, denominator);
}

@implementation O2TIFFEntry

+ (O2TIFFEntry *) entryWithTag: (uint16_t) tag type: (uint16_t) type count: (uint32_t) count value: (NSData *) value {
    O2TIFFEntry *entry = [[[O2TIFFEntry alloc] init] autorelease];
    entry->_tag = tag;
    entry->_type = type;
    entry->_count = count;
    entry->_value = [value retain];
    return entry;
}

+ (O2TIFFEntry *) shortEntryWithTag: (uint16_t) tag value: (uint16_t) value {
    NSMutableData *data = [NSMutableData data];
    put16(data, value);
    return [self entryWithTag: tag type: kShort count: 1 value: data];
}

+ (O2TIFFEntry *) longsEntryWithTag: (uint16_t) tag values: (const uint32_t *) values count: (uint32_t) count {
    NSMutableData *data = [NSMutableData data];
    for (uint32_t i = 0; i < count; i++)
        put32(data, values[i]);
    return [self entryWithTag: tag type: kLong count: count value: data];
}

+ (O2TIFFEntry *) rationalEntryWithTag: (uint16_t) tag value: (double) value {
    NSMutableData *data = [NSMutableData data];
    putRational(data, value, NO);
    return [self entryWithTag: tag type: kRational count: 1 value: data];
}

- (void) dealloc {
    [_value release];
    [_subEntries release];
    [super dealloc];
}

- (NSComparisonResult) compareTags: (O2TIFFEntry *) other {
    return _tag < other->_tag ? NSOrderedAscending : (_tag > other->_tag ? NSOrderedDescending : NSOrderedSame);
}

@end

NSData *O2TIFFDirectoryData(NSArray *entries, uint32_t offset, uint32_t nextOffset) {
    NSArray *sorted = [entries sortedArrayUsingSelector: @selector(compareTags:)];
    NSUInteger count = [sorted count];
    NSMutableData *directory = [NSMutableData data];
    NSMutableData *values = [NSMutableData data];
    uint32_t valuesOffset = offset + 2 + 12 * count + 4;

    put16(directory, count);
    for (NSUInteger i = 0; i < count; i++) {
        O2TIFFEntry *entry = [sorted objectAtIndex: i];
        NSData *value = entry->_value;

        put16(directory, entry->_tag);
        put16(directory, entry->_type);
        put32(directory, entry->_count);
        if (entry->_subEntries != nil) {
            uint32_t where = valuesOffset + [values length];
            put32(directory, where);
            [values appendData: O2TIFFDirectoryData(entry->_subEntries, where, 0)];
        } else if ([value length] <= 4) {
            uint8_t inlined[4] = { 0, 0, 0, 0 };
            [value getBytes: inlined length: [value length]];
            [directory appendBytes: inlined length: 4];
        } else {
            put32(directory, valuesOffset + [values length]);
            [values appendData: value];
        }
        // Values and directories start on a word boundary (TIFF 6.0, section 2)
        if ([values length] & 1)
            [values increaseLengthBy: 1];
    }
    put32(directory, nextOffset);
    [directory appendData: values];
    return directory;
}

static NSDictionary *dictionaryValue(NSDictionary *properties, NSString *key) {
    id value = [properties objectForKey: key];
    return [value isKindOfClass: [NSDictionary class]] ? value : nil;
}

/* A number, or a string holding one. */
static BOOL numberValue(id value, double *result) {
    if ([value isKindOfClass: [NSNumber class]]) {
        *result = [value doubleValue];
        return YES;
    }
    if ([value isKindOfClass: [NSString class]]) {
        NSScanner *scanner = [NSScanner scannerWithString: value];
        return [scanner scanDouble: result] && [scanner isAtEnd];
    }
    return NO;
}

/* Three rationals: whole, minutes and seconds. */
static void putSexagesimal(NSMutableData *data, double first, double second, double third) {
    putRational(data, first, NO);
    putRational(data, second, NO);
    putRational(data, third, NO);
}

static O2TIFFEntry *entryForValue(const O2TagName *tag, id value) {
    NSMutableData *data = [NSMutableData data];
    double number = 0;

    switch (tag->kind) {
    case kASCII: {
        if (![value isKindOfClass: [NSString class]])
            return nil;
        [data appendData: [value dataUsingEncoding: NSUTF8StringEncoding]];
        [data increaseLengthBy: 1];
        return [O2TIFFEntry entryWithTag: tag->tag type: kASCII count: [data length] value: data];
    }
    case kUserComment: {
        if (![value isKindOfClass: [NSString class]])
            return nil;
        NSData *text = [value dataUsingEncoding: NSASCIIStringEncoding];
        if (text != nil) {
            [data appendBytes: "ASCII\0\0\0" length: 8];
        } else {
            [data appendBytes: "UNICODE\0" length: 8];
            text = [value dataUsingEncoding: NSUTF16BigEndianStringEncoding];
        }
        [data appendData: text];
        return [O2TIFFEntry entryWithTag: tag->tag type: kUndefined count: [data length] value: data];
    }
    case kByte: {
        if (!numberValue(value, &number) || !(number >= 0 && number <= 255))
            return nil;
        uint8_t byte = number;
        [data appendBytes: &byte length: 1];
        return [O2TIFFEntry entryWithTag: tag->tag type: kByte count: 1 value: data];
    }
    case kShort:
    case kShorts: {
        NSArray *values = [value isKindOfClass: [NSArray class]] ? value : [NSArray arrayWithObject: value];
        for (NSUInteger i = 0; i < [values count]; i++) {
            if (!numberValue([values objectAtIndex: i], &number) || !(number >= 0 && number <= 65535))
                return nil;
            put16(data, number);
        }
        if ([values count] == 0 || (tag->kind == kShort && [values count] != 1))
            return nil;
        return [O2TIFFEntry entryWithTag: tag->tag type: kShort count: [values count] value: data];
    }
    case kRational:
    case kSRational:
        if (!numberValue(value, &number) || (tag->kind == kRational && number < 0))
            return nil;
        putRational(data, number, tag->kind == kSRational);
        return [O2TIFFEntry entryWithTag: tag->tag type: tag->kind count: 1 value: data];
    case kCoordinate: {
        // The sign is in the reference, see coordinateReference()
        if (!numberValue(value, &number))
            return nil;
        number = fabs(number);
        double degrees = floor(number);
        double minutes = floor((number - degrees) * 60);
        double seconds = (number - degrees) * 3600 - minutes * 60;
        putSexagesimal(data, degrees, minutes, seconds < 0 ? 0 : seconds);
        return [O2TIFFEntry entryWithTag: tag->tag type: kRational count: 3 value: data];
    }
    case kTime: {
        if (![value isKindOfClass: [NSString class]])
            return nil;
        NSArray *parts = [value componentsSeparatedByString: @":"];
        double hours, minutes, seconds;
        if ([parts count] != 3 || !numberValue([parts objectAtIndex: 0], &hours) ||
            !numberValue([parts objectAtIndex: 1], &minutes) || !numberValue([parts objectAtIndex: 2], &seconds))
            return nil;
        putSexagesimal(data, hours, minutes, seconds);
        return [O2TIFFEntry entryWithTag: tag->tag type: kRational count: 3 value: data];
    }
    }
    return nil;
}

static void addEntries(NSMutableArray *entries, NSDictionary *values, const O2TagName *tags, size_t count) {
    for (size_t i = 0; i < count; i++) {
        id value = [values objectForKey: tags[i].name];
        O2TIFFEntry *entry = value != nil ? entryForValue(&tags[i], value) : nil;
        if (entry != nil)
            [entries addObject: entry];
    }
}

static O2TIFFEntry *directoryEntry(uint16_t tag, NSArray *subEntries) {
    O2TIFFEntry *entry = [O2TIFFEntry entryWithTag: tag type: kLong count: 1 value: nil];
    entry->_subEntries = [subEntries retain];
    return entry;
}

static const O2TagName tiffTags[] = {
    { @"ImageDescription", 0x010E, kASCII },
    { @"Make", 0x010F, kASCII },
    { @"Model", 0x0110, kASCII },
    { @"Software", 0x0131, kASCII },
    { @"DateTime", 0x0132, kASCII },
    { @"Artist", 0x013B, kASCII },
    { @"HostComputer", 0x013C, kASCII },
    { @"Copyright", 0x8298, kASCII },
};

static const O2TagName exifTags[] = {
    { @"ExposureTime", 0x829A, kRational },
    { @"FNumber", 0x829D, kRational },
    { @"ExposureProgram", 0x8822, kShort },
    { @"ISOSpeedRatings", 0x8827, kShorts },
    { @"DateTimeOriginal", 0x9003, kASCII },
    { @"DateTimeDigitized", 0x9004, kASCII },
    { @"OffsetTime", 0x9010, kASCII },
    { @"OffsetTimeOriginal", 0x9011, kASCII },
    { @"OffsetTimeDigitized", 0x9012, kASCII },
    { @"ShutterSpeedValue", 0x9201, kSRational },
    { @"ApertureValue", 0x9202, kRational },
    { @"BrightnessValue", 0x9203, kSRational },
    { @"ExposureBiasValue", 0x9204, kSRational },
    { @"MaxApertureValue", 0x9205, kRational },
    { @"SubjectDistance", 0x9206, kRational },
    { @"MeteringMode", 0x9207, kShort },
    { @"LightSource", 0x9208, kShort },
    { @"Flash", 0x9209, kShort },
    { @"FocalLength", 0x920A, kRational },
    { @"UserComment", 0x9286, kUserComment },
    { @"SubsecTime", 0x9290, kASCII },
    { @"SubsecTimeOriginal", 0x9291, kASCII },
    { @"SubsecTimeDigitized", 0x9292, kASCII },
    { @"ColorSpace", 0xA001, kShort },
    { @"ExposureMode", 0xA402, kShort },
    { @"WhiteBalance", 0xA403, kShort },
    { @"DigitalZoomRatio", 0xA404, kRational },
    { @"FocalLenIn35mmFilm", 0xA405, kShort },
    { @"SceneCaptureType", 0xA406, kShort },
    { @"LensMake", 0xA433, kASCII },
    { @"LensModel", 0xA434, kASCII },
};

static const O2TagName gpsTags[] = {
    { @"LatitudeRef", 0x01, kASCII },
    { @"Latitude", 0x02, kCoordinate },
    { @"LongitudeRef", 0x03, kASCII },
    { @"Longitude", 0x04, kCoordinate },
    { @"AltitudeRef", 0x05, kByte },
    { @"Altitude", 0x06, kRational },
    { @"TimeStamp", 0x07, kTime },
    { @"Satellites", 0x08, kASCII },
    { @"Status", 0x09, kASCII },
    { @"MeasureMode", 0x0A, kASCII },
    { @"DOP", 0x0B, kRational },
    { @"SpeedRef", 0x0C, kASCII },
    { @"Speed", 0x0D, kRational },
    { @"TrackRef", 0x0E, kASCII },
    { @"Track", 0x0F, kRational },
    { @"ImgDirectionRef", 0x10, kASCII },
    { @"ImgDirection", 0x11, kRational },
    { @"MapDatum", 0x12, kASCII },
    { @"DestLatitudeRef", 0x13, kASCII },
    { @"DestLatitude", 0x14, kCoordinate },
    { @"DestLongitudeRef", 0x15, kASCII },
    { @"DestLongitude", 0x16, kCoordinate },
    { @"DestBearingRef", 0x17, kASCII },
    { @"DestBearing", 0x18, kRational },
    { @"DestDistanceRef", 0x19, kASCII },
    { @"DestDistance", 0x1A, kRational },
    { @"DateStamp", 0x1D, kASCII },
};

/* A negative coordinate given without its reference names the other
 * hemisphere. macOS 26.7.3 writes a broken value for it. */
static void addReference(NSMutableArray *entries, NSDictionary *gps, NSString *name, uint16_t tag,
                         const char *negative) {
    double number;
    if ([gps objectForKey: [name stringByAppendingString: @"Ref"]] == nil &&
        numberValue([gps objectForKey: name], &number) && number < 0)
        [entries addObject: [O2TIFFEntry entryWithTag: tag
                                                 type: kASCII
                                                count: 2
                                                value: [NSData dataWithBytes: negative length: 2]]];
}

/* The orientation to store: 1 for a value that is not one of the eight, 0 when
 * the properties name none. */
static int orientationValue(NSDictionary *properties, BOOL useTIFFOrientation) {
    id value = [properties objectForKey: @"Orientation"];
    if (value == nil && useTIFFOrientation)
        value = [dictionaryValue(properties, @"{TIFF}") objectForKey: @"Orientation"];
    double number;
    if (value == nil || !numberValue(value, &number))
        return 0;
    return number >= 1 && number <= 8 ? (int) number : 1;
}

NSMutableArray *O2ImageMetadataEntries(NSDictionary *properties, size_t width, size_t height,
                                       BOOL useTIFFOrientation)
{
    NSMutableArray *entries = [NSMutableArray array];

    int orientation = orientationValue(properties, useTIFFOrientation);
    if (orientation != 0)
        [entries addObject: [O2TIFFEntry shortEntryWithTag: 0x0112 value: orientation]];

    addEntries(entries, dictionaryValue(properties, @"{TIFF}"), tiffTags, sizeof(tiffTags) / sizeof(tiffTags[0]));

    NSMutableArray *exif = [NSMutableArray array];
    addEntries(exif, dictionaryValue(properties, @"{Exif}"), exifTags, sizeof(exifTags) / sizeof(exifTags[0]));
    if ([exif count] != 0) {
        // The dimensions are those of the image written, whatever the dictionary says
        uint32_t size[2] = { width, height };
        [exif addObject: [O2TIFFEntry longsEntryWithTag: 0xA002 values: &size[0] count: 1]];
        [exif addObject: [O2TIFFEntry longsEntryWithTag: 0xA003 values: &size[1] count: 1]];
        [entries addObject: directoryEntry(0x8769, exif)];
    }

    NSDictionary *gpsProperties = dictionaryValue(properties, @"{GPS}");
    NSMutableArray *gps = [NSMutableArray array];
    addEntries(gps, gpsProperties, gpsTags, sizeof(gpsTags) / sizeof(gpsTags[0]));
    if ([gps count] != 0) {
        addReference(gps, gpsProperties, @"Latitude", 0x01, "S");
        addReference(gps, gpsProperties, @"Longitude", 0x03, "W");
        addReference(gps, gpsProperties, @"DestLatitude", 0x13, "S");
        addReference(gps, gpsProperties, @"DestLongitude", 0x15, "W");
        [entries addObject: directoryEntry(0x8825, gps)];
    }

    return entries;
}

BOOL O2ImageMetadataResolution(NSDictionary *properties, BOOL useTIFFDictionary, double *x, double *y,
                               uint16_t *unit)
{
    double xValue, yValue, unitValue = 2;

    // Only as a pair, as on macOS 26.7.3
    if (numberValue([properties objectForKey: @"DPIWidth"], &xValue) &&
        numberValue([properties objectForKey: @"DPIHeight"], &yValue) && xValue > 0 && yValue > 0) {
        *x = xValue;
        *y = yValue;
        *unit = 2;
        return YES;
    }
    NSDictionary *tiff = useTIFFDictionary ? dictionaryValue(properties, @"{TIFF}") : nil;
    if (numberValue([tiff objectForKey: @"XResolution"], &xValue) &&
        numberValue([tiff objectForKey: @"YResolution"], &yValue) && xValue > 0 && yValue > 0) {
        numberValue([tiff objectForKey: @"ResolutionUnit"], &unitValue);
        *x = xValue;
        *y = yValue;
        *unit = unitValue == 3 ? 3 : 2;
        return YES;
    }
    return NO;
}

NSData *O2ImageMetadataExifData(NSDictionary *properties, size_t width, size_t height) {
    NSMutableArray *entries = O2ImageMetadataEntries(properties, width, height, YES);
    double x, y;
    uint16_t unit;

    if (O2ImageMetadataResolution(properties, YES, &x, &y, &unit)) {
        [entries addObject: [O2TIFFEntry rationalEntryWithTag: 0x011A value: x]];
        [entries addObject: [O2TIFFEntry rationalEntryWithTag: 0x011B value: y]];
        [entries addObject: [O2TIFFEntry shortEntryWithTag: 0x0128 value: unit]];
    }
    if ([entries count] == 0)
        return nil;

    NSMutableData *data = [NSMutableData dataWithBytes: "MM\0*\0\0\0\10" length: 8];
    [data appendData: O2TIFFDirectoryData(entries, 8, 0)];
    return data;
}

#ifdef LIBPNG_PRESENT
void O2PNGWriteInfo(void *png, void *info, CFDictionaryRef properties, size_t width, size_t height) {
    NSDictionary *dictionary = (NSDictionary *) properties;
    double x, y;
    uint16_t unit;

    if (O2ImageMetadataResolution(dictionary, YES, &x, &y, &unit)) {
        // pHYs counts pixels per metre
        double perMetre = unit == 3 ? 100 : 1 / 0.0254;
        if (x * perMetre < 4294967295.0 && y * perMetre < 4294967295.0)
            png_set_pHYs(png, info, x * perMetre + 0.5, y * perMetre + 0.5, PNG_RESOLUTION_METER);
    }
    png_write_info(png, info);

    NSData *exif = O2ImageMetadataExifData(dictionary, width, height);
    if (exif != nil)
        png_write_chunk(png, (png_const_bytep) "eXIf", [exif bytes], [exif length]);
}
#endif
