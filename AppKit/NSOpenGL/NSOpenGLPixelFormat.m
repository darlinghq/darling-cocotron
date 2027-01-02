/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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
#import <AppKit/NSOpenGLPixelFormat.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSData.h>
#import <OpenGL/OpenGL.h>
#include <limits.h>
#include <stdlib.h>

@implementation NSOpenGLPixelFormat

// The data form is a list of big-endian attribute words, as in archives.
static CGLPixelFormatObj chooseFormatFromData(NSData *data, GLint *screens) {
    NSUInteger length = [data length];
    if (length % 4 != 0 || length / 4 > SIZE_MAX / sizeof(CGLPixelFormatAttribute) - 2)
        return NULL;

    CGLPixelFormatAttribute *attributes = calloc(length / 4 + 2, sizeof(*attributes));
    if (attributes == NULL)
        return NULL;

    const unsigned char *bytes = [data bytes];
    for (NSUInteger i = 0; i < length; i += 4)
        attributes[i / 4] = ((uint32_t) bytes[i] << 24) | ((uint32_t) bytes[i + 1] << 16) |
                            ((uint32_t) bytes[i + 2] << 8) | bytes[i + 3];

    CGLPixelFormatObj format = NULL;
    if (CGLChoosePixelFormat(attributes, &format, screens) != kCGLNoError)
        format = NULL;
    free(attributes);
    return format;
}

- (instancetype) initWithAttributes: (const NSOpenGLPixelFormatAttribute *) attributes {
    if (attributes == NULL ||
        CGLChoosePixelFormat(attributes, (CGLPixelFormatObj *) &_cglPixelFormat,
                             &_numberOfVirtualScreens) != kCGLNoError || _cglPixelFormat == NULL) {
        [self release];
        return nil;
    }
    return self;
}

- (instancetype) initWithData: (NSData *) data {
    NSData *copy = [data copy];
    _cglPixelFormat = chooseFormatFromData(copy, &_numberOfVirtualScreens);
    if (_cglPixelFormat == NULL) {
        [copy release];
        [self release];
        return nil;
    }
    [copy release];
    return self;
}

- (instancetype) initWithCGLPixelFormatObj: (CGLPixelFormatObj) format {
    if (format == NULL) {
        [self release];
        return nil;
    }

    _cglPixelFormat = CGLRetainPixelFormat(format);
    CGLDescribePixelFormat(format, 0, kCGLPFAVirtualScreenCount, &_numberOfVirtualScreens);
    return self;
}

// QUIRK: nil for every pixel format that was not given its attributes with -setAttributes:, also for one made with
// -initWithData:. Documented as the attributes of the format. Evidence: black-box observation on macOS 10.14.4, 26.7.3 and
// 27.3 (tier 2). Test: test_quirk_pixel_format_attributes in tests/appkit-controls-properties.m
- (NSData *) attributes {
    return NS_EXTRA(NSOpenGLPixelFormat, self)->_attributes;
}

- (void) setAttributes: (NSData *) data {
    GLint screens = 0;
    NSData *copy = [data copy];
    CGLPixelFormatObj format = chooseFormatFromData(copy, &screens);
    if (format == NULL) {
        [copy release];
        return;
    }
    CGLReleasePixelFormat(_cglPixelFormat);
    _cglPixelFormat = format;
    _numberOfVirtualScreens = screens;
    [NS_EXTRA(NSOpenGLPixelFormat, self)->_attributes release];
    NS_EXTRA(NSOpenGLPixelFormat, self)->_attributes = copy;
}

- (void) dealloc {
    if (_cglPixelFormat != NULL)
        CGLReleasePixelFormat(_cglPixelFormat);
    if (NS_EXTRA_ALLOCATED(NSOpenGLPixelFormat, self))
        [NS_EXTRA(NSOpenGLPixelFormat, self)->_attributes release];
    NS_EXTRA_FREE(NSOpenGLPixelFormat, self);
    [super dealloc];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    NSData *data = nil;
    if ([coder allowsKeyedCoding]) {
        data = [coder decodeObjectForKey: @"NSPixelAttributes"];
    } else {
        // NSArchiver (typedstream): the attribute words as big-endian bytes inside an NSData
        // (as in the keyed archive), then three integers (zero in every archive seen). A format
        // that was not created from attribute data is archived with a nil NSData and decodes
        // as the format of an empty attribute list. Layout established by archiving pixel
        // formats with NSArchiver on macOS 10.14.4 (black-box,
        // tests/src/typedstream_appkit.m).
        int reserved[3];
        [coder decodeValuesOfObjCTypes: "@iii", &data, &reserved[0], &reserved[1], &reserved[2]];
    }
    return [self initWithData: data];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSData *data = [self attributes];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: data forKey: @"NSPixelAttributes"];
    } else {
        int zero = 0;
        [coder encodeValuesOfObjCTypes: "@iii", &data, &zero, &zero, &zero];
    }
}

- (void *) CGLPixelFormatObj {
    return _cglPixelFormat;
}

- (GLint) numberOfVirtualScreens {
    return _numberOfVirtualScreens;
}

- (void) getValues: (GLint *) values
            forAttribute: (NSOpenGLPixelFormatAttribute) attribute
        forVirtualScreen: (GLint) screen
{
    GLint glValue = 0;

    if (values != NULL) {
        CGLDescribePixelFormat(_cglPixelFormat, screen, attribute, &glValue);
        *values = glValue;
    }
}

@end
