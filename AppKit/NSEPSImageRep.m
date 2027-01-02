/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <AppKit/NSEPSImageRep.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

static BOOL parseEPSStreamRange(NSData *data, const uint8_t **outStart, NSUInteger *outLen) {
    if (data == nil)
        return NO;

    NSUInteger len = [data length];
    if (len < 2)
        return NO;

    const uint8_t *bytes = (const uint8_t *) [data bytes];
    if (bytes == NULL)
        return NO;

    const uint8_t *streamStart = NULL;
    NSUInteger streamLen = 0;

    if (len >= 30 && bytes[0] == 0xC5 && bytes[1] == 0xD0 && bytes[2] == 0xD3 && bytes[3] == 0xC6) {
        uint32_t psOffset = (uint32_t) bytes[4] | ((uint32_t) bytes[5] << 8) |
                            ((uint32_t) bytes[6] << 16) | ((uint32_t) bytes[7] << 24);
        uint32_t psLength = (uint32_t) bytes[8] | ((uint32_t) bytes[9] << 8) |
                            ((uint32_t) bytes[10] << 16) | ((uint32_t) bytes[11] << 24);
        if (psOffset < 30 || psLength < 2 || psOffset > len || psLength > len - psOffset)
            return NO;
        if (bytes[psOffset] != '%' || bytes[psOffset + 1] != '!')
            return NO;
        streamStart = bytes + psOffset;
        streamLen = psLength;
    } else if (len >= 10 && memcmp(bytes, "%!PS-Adobe", 10) == 0) {
        streamStart = bytes;
        streamLen = len;
    } else {
        return NO;
    }

    if (outStart != NULL)
        *outStart = streamStart;
    if (outLen != NULL)
        *outLen = streamLen;
    return YES;
}

static BOOL parseCDouble(const char *s, const char **outEnd, double *outVal) {
    const char *p = s;
    BOOL neg = NO;
    if (*p == '-') {
        neg = YES;
        p++;
    } else if (*p == '+') {
        p++;
    }

    double val = 0.0;
    BOOL seenDigit = NO;
    while (*p >= '0' && *p <= '9') {
        seenDigit = YES;
        val = val * 10.0 + (double) (*p - '0');
        p++;
    }

    int fracDigits = 0;
    if (*p == '.') {
        p++;
        while (*p >= '0' && *p <= '9') {
            seenDigit = YES;
            val = val * 10.0 + (double) (*p - '0');
            fracDigits++;
            p++;
        }
    }

    if (!seenDigit || !isfinite(val))
        return NO;

    long expVal = -fracDigits;
    if (*p == 'e' || *p == 'E') {
        p++;
        BOOL expNeg = NO;
        if (*p == '-') {
            expNeg = YES;
            p++;
        } else if (*p == '+') {
            p++;
        }
        BOOL seenExpDigit = NO;
        long parsedExp = 0;
        while (*p >= '0' && *p <= '9') {
            seenExpDigit = YES;
            if (parsedExp < 10000)
                parsedExp = parsedExp * 10 + (*p - '0');
            p++;
        }
        if (!seenExpDigit)
            return NO;
        expVal += expNeg ? -parsedExp : parsedExp;
    }

    if (val != 0.0) {
        if (expVal > 308 || expVal < -324)
            return NO;
        val *= pow(10.0, (double) expVal);
        if (!isfinite(val))
            return NO;
    }

    *outVal = neg ? -val : val;
    *outEnd = p;
    return YES;
}

static BOOL isDSCToken(const uint8_t *line, NSUInteger lineLen, const char *token, NSUInteger tokenLen) {
    return lineLen >= tokenLen && memcmp(line, token, tokenLen) == 0 &&
           (lineLen == tokenLen || line[tokenLen] == ' ' || line[tokenLen] == '\t');
}

static BOOL isAtEndValue(const uint8_t *ptr, NSUInteger len) {
    while (len > 0 && (*ptr == ' ' || *ptr == '\t')) {
        ptr++;
        len--;
    }
    while (len > 0 && (ptr[len - 1] == ' ' || ptr[len - 1] == '\t'))
        len--;
    return len == 7 && memcmp(ptr, "(atend)", 7) == 0;
}

static BOOL parseFourRectValues(const uint8_t *ptr, NSUInteger len, NSRect *outBox) {
    while (len > 0 && (*ptr == ' ' || *ptr == '\t')) {
        ptr++;
        len--;
    }
    while (len > 0 && (ptr[len - 1] == ' ' || ptr[len - 1] == '\t'))
        len--;

    if (len == 0 || len >= 256)
        return NO;

    char buf[256];
    memcpy(buf, ptr, len);
    buf[len] = '\0';

    double vals[4];
    const char *cursor = buf;
    for (int i = 0; i < 4; i++) {
        while (*cursor == ' ' || *cursor == '\t')
            cursor++;
        if (*cursor == '\0')
            return NO;
        const char *end = NULL;
        if (!parseCDouble(cursor, &end, &vals[i]))
            return NO;
        if (*end != '\0' && *end != ' ' && *end != '\t')
            return NO;
        cursor = end;
    }

    while (*cursor == ' ' || *cursor == '\t')
        cursor++;
    if (*cursor != '\0')
        return NO;

    if (vals[2] < vals[0] || vals[3] < vals[1])
        return NO;

    double w = vals[2] - vals[0];
    double h = vals[3] - vals[1];
    if (!isfinite(w) || !isfinite(h))
        return NO;

    *outBox = NSMakeRect(vals[0], vals[1], w, h);
    return YES;
}

static BOOL parseEPSBoundingBox(NSData *data, NSRect *outBox) {
    const uint8_t *stream = NULL;
    NSUInteger len = 0;
    if (!parseEPSStreamRange(data, &stream, &len))
        return NO;

    NSUInteger docDepth = 0;
    BOOL inHeader = YES;
    BOOL inTrailer = NO;
    BOOL boxAtEnd = NO;
    BOOL hiResAtEnd = NO;
    BOOL hasBox = NO;
    BOOL hasHiRes = NO;
    NSRect box = NSZeroRect;
    NSRect hiResBox = NSZeroRect;

    NSUInteger pos = 0;
    while (pos < len) {
        NSUInteger lineStart = pos;
        while (pos < len && stream[pos] != '\n' && stream[pos] != '\r')
            pos++;
        const uint8_t *line = stream + lineStart;
        NSUInteger lineLen = pos - lineStart;

        if (pos < len) {
            if (stream[pos] == '\r' && pos + 1 < len && stream[pos + 1] == '\n')
                pos += 2;
            else
                pos++;
        }

        if (lineLen >= 16 && memcmp(line, "%%BeginDocument:", 16) == 0) {
            docDepth++;
            continue;
        }
        if (isDSCToken(line, lineLen, "%%EndDocument", 13)) {
            if (docDepth > 0)
                docDepth--;
            continue;
        }
        if (docDepth > 0)
            continue;

        if (isDSCToken(line, lineLen, "%%EOF", 5))
            break;
        if (isDSCToken(line, lineLen, "%%EndComments", 13)) {
            inHeader = NO;
            continue;
        }
        if (isDSCToken(line, lineLen, "%%Trailer", 9)) {
            inHeader = NO;
            inTrailer = YES;
            continue;
        }

        if (lineLen >= 19 && memcmp(line, "%%HiResBoundingBox:", 19) == 0) {
            const uint8_t *val = line + 19;
            NSUInteger valLen = lineLen - 19;
            if (inHeader && isAtEndValue(val, valLen)) {
                hiResAtEnd = YES;
            } else if ((inHeader && !hasHiRes) || (inTrailer && hiResAtEnd && !hasHiRes)) {
                NSRect parsed;
                if (parseFourRectValues(val, valLen, &parsed)) {
                    hiResBox = parsed;
                    hasHiRes = YES;
                }
            }
        } else if (lineLen >= 14 && memcmp(line, "%%BoundingBox:", 14) == 0) {
            const uint8_t *val = line + 14;
            NSUInteger valLen = lineLen - 14;
            if (inHeader && isAtEndValue(val, valLen)) {
                boxAtEnd = YES;
            } else if ((inHeader && !hasBox) || (inTrailer && boxAtEnd && !hasBox)) {
                NSRect parsed;
                if (parseFourRectValues(val, valLen, &parsed)) {
                    box = parsed;
                    hasBox = YES;
                }
            }
        }
    }

    if (hasHiRes) {
        *outBox = hiResBox;
        return YES;
    }
    if (hasBox) {
        *outBox = box;
        return YES;
    }
    return NO;
}

@implementation NSEPSImageRep

+ (BOOL) canInitWithData: (NSData *) data {
    return parseEPSStreamRange(data, NULL, NULL);
}

+ (NSArray *) imageRepsWithData: (NSData *) data {
    id result = [self imageRepWithData: data];

    if (result == nil)
        return nil;

    return [NSArray arrayWithObject: result];
}

+ imageRepWithData: (NSData *) data {
    return [[[self alloc] initWithData: data] autorelease];
}

- initWithData: (NSData *) data {
    self = [super init];
    if (self == nil)
        return nil;

    if (!parseEPSStreamRange(data, NULL, NULL)) {
        [self release];
        return nil;
    }

    _data = [data copy];
    NSRect box = NSZeroRect;
    if (parseEPSBoundingBox(_data, &box))
        [self setSize: box.size];
    return self;
}

- copyWithZone: (NSZone *) zone {
    NSEPSImageRep *result = [super copyWithZone: zone];

    // -dealloc releases the data; NSCopyObject did not retain it for the copy.
    result->_data = [_data copy];
    return result;
}

- (void) dealloc {
    [_data release];
    [super dealloc];
}

- (NSData *) EPSRepresentation {
    return _data;
}

- (NSRect) boundingBox {
    NSRect box = NSZeroRect;
    if (parseEPSBoundingBox(_data, &box))
        return box;
    return NSZeroRect;
}

- (void) prepareGState {
    // do nothing
}

- (BOOL) draw {
    [self prepareGState];
    NSUnimplementedMethod();
    return NO;
}

@end
