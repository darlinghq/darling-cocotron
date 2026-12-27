// Copyright (C) 2026 Darling contributors
#import "NSSVGDocumentImageRep.h"
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#include <math.h>
#include <string.h>

// A larger drawing (16 million pixels, 64 MB) is drawn from a raster of this many and is less sharp.
static const double maxRasterPixels = 4096.0 * 4096.0;
// CoreSVG draws nothing with more pixels on a side.
static const double maxRasterSide = 32767;

// Keeps other data away from the XML parser: a document starts with a tag, after white space or a byte order mark.
static BOOL mayBeXML(NSData *data) {
    const unsigned char *bytes = [data bytes];
    NSUInteger length = [data length], i = 0;

    if (length >= 2 && ((bytes[0] == 0xFE && bytes[1] == 0xFF) || (bytes[0] == 0xFF && bytes[1] == 0xFE)))
        return YES;
    if (length >= 3 && memcmp(bytes, "\xEF\xBB\xBF", 3) == 0)
        i = 3;
    while (i < length && strchr(" \t\r\n", bytes[i]) != NULL && bytes[i] != 0)
        i++;
    return i < length && bytes[i] == '<';
}

// A scale that makes length no more than pixels long. A rounding error above it would add a pixel.
static CGFloat scaleToPixels(size_t pixels, CGFloat length) {
    CGFloat scale = pixels / length;
    if ((double) scale * length > pixels)
        scale *= 1 - (sizeof(CGFloat) == sizeof(double) ? 0x1p-52 : 0x1p-23);
    return scale;
}

@implementation NSSVGDocumentImageRep

+ (NSArray *) imageUnfilteredFileTypes {
    return [NSArray arrayWithObject: @"svg"];
}

+ (BOOL) canInitWithData: (NSData *) data {
    return [self imageRepWithData: data] != nil;
}

+ (NSArray *) imageRepsWithContentsOfFile: (NSString *) path {
    return [self imageRepsWithData: [NSData dataWithContentsOfFile: path]];
}

+ (NSArray *) imageRepsWithData: (NSData *) data {
    id rep = [self imageRepWithData: data];
    return rep != nil ? [NSArray arrayWithObject: rep] : nil;
}

+ (id) imageRepWithData: (NSData *) data {
    return [[[self alloc] initWithData: data] autorelease];
}

- (id) initWithData: (NSData *) data {
    if ((self = [super init]) == nil)
        return nil;
    if (mayBeXML(data))
        _document = CGSVGDocumentCreateFromData((CFDataRef) data, NULL);
    CGSize canvas = CGSVGDocumentGetCanvasSize(_document);
    if (!(canvas.width > 0 && canvas.height > 0)) {
        [self release];
        return nil;
    }
    _size = NSMakeSize(canvas.width, canvas.height);
    // As on macOS 26.7.3, which also says that the representation has no alpha.
    [self setColorSpaceName: NSCalibratedRGBColorSpace];
    return self;
}

- (id) copyWithZone: (NSZone *) zone {
    NSSVGDocumentImageRep *result = [super copyWithZone: zone];
    CGSVGDocumentRetain(_document);
    @synchronized(self) {
        result->_raster = CGImageRetain(_raster);
    }
    return result;
}

- (void) dealloc {
    CGSVGDocumentRelease(_document);
    CGImageRelease(_raster);
    [super dealloc];
}

- (CGImageRef) _newRasterWithWidth: (size_t) width height: (size_t) height {
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    // An explicit byte order: Onyx2D stores the default order as ABGR, unlike Apple's RGBA.
    CGContextRef bitmap = CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (bitmap == NULL)
        return NULL;

    CGSize canvas = CGSVGDocumentGetCanvasSize(_document);
    CGContextClearRect(bitmap, CGRectMake(0, 0, width, height));
    CGContextScaleCTM(bitmap, scaleToPixels(width, canvas.width), scaleToPixels(height, canvas.height));
    CGContextDrawSVGDocument(bitmap, _document);
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    return image;
}

// The transform has the size of the destination: see -[NSImageRep drawInRect:].
- (BOOL) draw {
    CGContextRef context = NSCurrentGraphicsPort();
    CGAffineTransform toDevice = CGContextGetUserSpaceToDeviceSpaceTransform(context);
    double width = _size.width * hypot(toDevice.a, toDevice.b);
    double height = _size.height * hypot(toDevice.c, toDevice.d);
    if (!(width > 0 && height > 0 && isfinite(width) && isfinite(height)))
        return NO;
    if (width * height > maxRasterPixels) {
        double reduction = sqrt(maxRasterPixels / (width * height));
        width *= reduction;
        height *= reduction;
    }
    width = MIN(width, maxRasterSide);
    height = MIN(height, maxRasterSide);
    size_t pixelsWide = ceil(width - 1e-6), pixelsHigh = ceil(height - 1e-6);

    CGImageRef raster;
    @synchronized(self) {
        if (_raster == NULL || CGImageGetWidth(_raster) != pixelsWide || CGImageGetHeight(_raster) != pixelsHigh) {
            CGImageRelease(_raster);
            _raster = [self _newRasterWithWidth: pixelsWide height: pixelsHigh];
        }
        raster = CGImageRetain(_raster);
    }
    if (raster == NULL)
        return NO;
    CGContextDrawImage(context, CGRectMake(0, 0, _size.width, _size.height), raster);
    CGImageRelease(raster);
    return YES;
}

@end
