/*
  This file is part of Darling.

  Copyright (C) 2025 Darling Developers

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

#import <CoreGraphics/CGBitmapContext.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <CoreGraphics/CGImage.h>
#import <CoreGraphics/CGSWindow.h>
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#include <errno.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <mach/mach_time.h>
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
#include <screen_capture_backend.h>
extern CGRect CGSCaptureFrameRect(const struct darling_screen_capture_frame *frame, CGRect rect, CGRect bounds);
extern bool CGSCaptureShownRect(struct darling_screen_capture_stream *stream, CGRect bounds, CGRect *shown);
extern bool CGSCaptureFrameFits(const struct darling_screen_capture_frame *frame, CGRect shown);
#endif

// Where the window system lets the screen be read (see CGDirectDisplay.m), a stream reads it at its frame
// interval. Elsewhere its frames come from a ScreenCast portal through PipeWire.
extern CGImageRef CGSCopyFilteredScreenImage(CGRect rect, bool showsCursor, CFDictionaryRef filter, bool again);
extern CGRect CGSDesktopRect(CGRect rect);

const CFStringRef _kCGSDisplayStreamWindow = CFSTR("_kCGSDisplayStreamWindow");
const CFStringRef _kCGSDisplayStreamExcludedProcesses = CFSTR("_kCGSDisplayStreamExcludedProcesses");
const CFStringRef _kCGSDisplayStreamExceptedWindows = CFSTR("_kCGSDisplayStreamExceptedWindows");

const CFStringRef kCGDisplayStreamShowCursor = CFSTR("kCGDisplayStreamShowCursor");
const CFStringRef kCGDisplayStreamSourceRect = CFSTR("kCGDisplayStreamSourceRect");
const CFStringRef kCGDisplayStreamDestinationRect = CFSTR("kCGDisplayStreamDestinationRect");
const CFStringRef kCGDisplayStreamPreserveAspectRatio = CFSTR("kCGDisplayStreamPreserveAspectRatio");
const CFStringRef kCGDisplayStreamColorSpace = CFSTR("kCGDisplayStreamColorSpace");
const CFStringRef kCGDisplayStreamMinimumFrameTime = CFSTR("kCGDisplayStreamMinimumFrameTime");
const CFStringRef kCGDisplayStreamQueueDepth = CFSTR("kCGDisplayStreamQueueDepth");
const CFStringRef kCGDisplayStreamYCbCrMatrix = CFSTR("kCGDisplayStreamYCbCrMatrix");
const CFStringRef kCGDisplayStreamYCbCrMatrix_ITU_R_601_4 = CFSTR("ITU_R_601_4");
const CFStringRef kCGDisplayStreamYCbCrMatrix_ITU_R_709_2 = CFSTR("ITU_R_709_2");
const CFStringRef kCGDisplayStreamYCbCrMatrix_SMPTE_240M_1995 = CFSTR("SMPTE_240M_1995");

enum {
    kDarlingPixelFormatARGB = 0x00000020,
    kDarlingPixelFormatBGRA = 'BGRA',
    kDarlingPixelFormatABGR = 'ABGR',
    kDarlingPixelFormatRGBA = 'RGBA',
    // One 32-bit little-endian word per pixel: 2 bits of alpha, then 10 each of red, green and blue.
    kDarlingPixelFormatARGB2101010 = 'l10r',
    kDarlingPixelFormat420v = '420v',
    kDarlingPixelFormat420f = '420f',
};

static BOOL isYCbCr(uint32_t format) {
    return format == kDarlingPixelFormat420v || format == kDarlingPixelFormat420f;
}

@interface CGDisplayStreamUpdate : NSObject {
@public
    CGRect _rect;
    size_t _count;
    size_t _dropCount;
}
- initWithRect: (CGRect) rect dropCount: (size_t) dropCount;
@end

@interface DarlingDisplayFrame : NSObject {
@public
    IOSurfaceRef surface;
    CGDisplayStreamUpdate *update;
    uint64_t displayTime;
}
@end

@interface CGDisplayStream : NSObject {
@public
    CGDisplayStreamFrameAvailableHandler _handler;
    dispatch_queue_t _queue;
    CFRunLoopSourceRef _runLoopSource;
    NSMutableArray *_pending;
    CGDirectDisplayID _display;
    size_t _outputWidth;
    size_t _outputHeight;
    int32_t _pixelFormat;
    CGRect _sourceRect;
    CGRect _destinationRect;
    BOOL _hasSourceRect;
    BOOL _hasDestinationRect;
    BOOL _preserveAspectRatio;
    BOOL _showCursor;
    BOOL _running;
    BOOL _stopPending;
    BOOL _stopDelivered;
    size_t _queueDepth;
    size_t _inFlight;
    size_t _pendingDrops;
    uint64_t _minimumFrameIntervalNs;
    uint64_t _lastFrameTimeNs;
    uint64_t _lastDisplayTime;
    IOSurfaceRef *_surfaces;
    uint8_t **_surfaceBases;
    uint32_t *_surfaceStrides;
    size_t _surfaceCount;
    size_t _nextSurface;
    // For the YCbCr formats: the frame in BGRA, drawn before it is converted, and the matrix (see makeMatrix()).
    uint8_t *_frame;
    int32_t _matrix[9];
    // Reading the window system: the timer, its queue and the pixels of the last frame.
    dispatch_queue_t _pollQueue;
    dispatch_source_t _pollTimer;
    CFDataRef _previousPixels;
    // The properties that choose the windows in the frames, NULL for the whole screen.
    CFDictionaryRef _filter;
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
    struct darling_screen_capture_stream *_capture;
    CGRect _shown; // of the desktop when the capture shows all of it, else CGRectNull
#endif
}
- initWithDisplay: (CGDirectDisplayID) display width: (size_t) width height: (size_t) height pixelFormat: (int32_t) pixelFormat properties: (CFDictionaryRef) properties handler: (CGDisplayStreamFrameAvailableHandler) handler queue: (dispatch_queue_t) queue;
- (CFRunLoopSourceRef) runLoopSource;
- (CGError) start;
- (void) stopFromBackend;
- (CGError) stop;
- (void) deliverStop;
- (void) markRunning;
- (void) deliverPendingFrame;
- (BOOL) reserveSurface: (size_t *) slot time: (uint64_t *) time drops: (size_t *) drops;
- (void) deliverSurface: (IOSurfaceRef) surface rect: (CGRect) rect time: (uint64_t) time drops: (size_t) drops;
- (CGRect) capturedRect;
- (CGRect) outputRectForSource: (CGRect) source;
- (void) pollScreen: (CGRect) source;
- (void) stopCapture;
- (uint8_t *) pixelsForSurface: (size_t) slot stride: (uint32_t *) stride;
- (void) finishSurface: (size_t) slot rect: (CGRect) rect;
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
- (void) receiveFrame: (const struct darling_screen_capture_frame *) frame;
#endif
@end

@implementation DarlingDisplayFrame
- (void) dealloc {
    if (surface != NULL) {
        IOSurfaceDecrementUseCount(surface);
        CFRelease(surface);
    }
    [update release];
    [super dealloc];
}
@end

static void performStreamSource(void *info) {
    CGDisplayStream *stream = (CGDisplayStream *) info;
    if (stream->_stopPending)
        [stream deliverStop];
    else
        [stream deliverPendingFrame];
}

static BOOL propertyBool(CFDictionaryRef properties, CFStringRef key, BOOL fallback) {
    CFBooleanRef value;
    if (properties == NULL)
        return fallback;
    value = (CFBooleanRef) CFDictionaryGetValue(properties, key);
    if (value == NULL || CFGetTypeID(value) != CFBooleanGetTypeID())
        return fallback;
    return CFBooleanGetValue(value) ? YES : NO;
}

static double propertyNumber(CFDictionaryRef properties, CFStringRef key, double fallback) {
    CFNumberRef value;
    double result = fallback;
    if (properties == NULL)
        return fallback;
    value = (CFNumberRef) CFDictionaryGetValue(properties, key);
    if (value == NULL || CFGetTypeID(value) != CFNumberGetTypeID())
        return fallback;
    if (!CFNumberGetValue(value, kCFNumberDoubleType, &result))
        return fallback;
    return result;
}

static CGRect propertyRect(CFDictionaryRef properties, CFStringRef key, BOOL *hasValue) {
    CFTypeRef value;
    CGRect result = CGRectZero;
    *hasValue = NO;
    if (properties == NULL)
        return result;
    value = CFDictionaryGetValue(properties, key);
    if (value == NULL)
        return result;
    if (CFGetTypeID(value) == CFDictionaryGetTypeID()) {
        CFDictionaryRef dictionary = (CFDictionaryRef) value;
        CFNumberRef number;
        CGFloat x = 0, y = 0, width = 0, height = 0;
        CFDictionaryRef origin = (CFDictionaryRef) CFDictionaryGetValue(dictionary, CFSTR("origin"));
        CFDictionaryRef size = (CFDictionaryRef) CFDictionaryGetValue(dictionary, CFSTR("size"));
        number = (CFNumberRef) CFDictionaryGetValue(dictionary, CFSTR("X"));
        if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &x)) *hasValue = YES;
        number = (CFNumberRef) CFDictionaryGetValue(dictionary, CFSTR("Y"));
        if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &y)) *hasValue = YES;
        number = (CFNumberRef) CFDictionaryGetValue(dictionary, CFSTR("Width"));
        if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &width)) *hasValue = YES;
        number = (CFNumberRef) CFDictionaryGetValue(dictionary, CFSTR("Height"));
        if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &height)) *hasValue = YES;
        if (origin != NULL && CFGetTypeID(origin) == CFDictionaryGetTypeID()) {
            number = (CFNumberRef) CFDictionaryGetValue(origin, CFSTR("X"));
            if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &x)) *hasValue = YES;
            number = (CFNumberRef) CFDictionaryGetValue(origin, CFSTR("Y"));
            if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &y)) *hasValue = YES;
        }
        if (size != NULL && CFGetTypeID(size) == CFDictionaryGetTypeID()) {
            number = (CFNumberRef) CFDictionaryGetValue(size, CFSTR("Width"));
            if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &width)) *hasValue = YES;
            number = (CFNumberRef) CFDictionaryGetValue(size, CFSTR("Height"));
            if (number != NULL && CFNumberGetValue(number, kCFNumberCGFloatType, &height)) *hasValue = YES;
        }
        result = CGRectMake(x, y, width, height);
    } else if ([(id) value isKindOfClass: [NSValue class]]) {
        result = [(NSValue *) value rectValue];
        *hasValue = YES;
    }
    return result;
}

static uint32_t ioSurfacePixelFormat(int32_t format) {
    switch (format) {
        case kDarlingPixelFormatBGRA:
        case kDarlingPixelFormatARGB:
        case kDarlingPixelFormatABGR:
        case kDarlingPixelFormatRGBA:
        case kDarlingPixelFormatARGB2101010:
        case kDarlingPixelFormat420v:
        case kDarlingPixelFormat420f:
            return (uint32_t) format;
        default:
            return 0;
    }
}
static void swizzleBGRA(uint8_t *row, uint32_t width, uint32_t format) {
    uint32_t x;
    for (x = 0; x < width; x++) {
        uint8_t *p = row + x * 4;
        uint8_t blue = p[0], green = p[1], red = p[2], alpha = p[3];
        switch (format) {
            case kDarlingPixelFormatRGBA: p[0]=red; p[1]=green; p[2]=blue; p[3]=alpha; break;
            case kDarlingPixelFormatARGB: p[0]=alpha; p[1]=red; p[2]=green; p[3]=blue; break;
            case kDarlingPixelFormatABGR: p[0]=alpha; p[1]=blue; p[2]=green; p[3]=red; break;
            case kDarlingPixelFormatARGB2101010: {
                uint32_t word = (uint32_t) (alpha >> 6) << 30 | (uint32_t) (red << 2 | red >> 6) << 20
                    | (uint32_t) (green << 2 | green >> 6) << 10 | (uint32_t) (blue << 2 | blue >> 6);
                p[0]=word; p[1]=word >> 8; p[2]=word >> 16; p[3]=word >> 24;
                break;
            }
            default: break;
        }
    }
}

// The coefficients of red, green and blue in Y, Cb and Cr in units of 1 / 65536, from the weights of red and blue in the
// luma of ITU-R BT.601, BT.709 or SMPTE 240M. Each row of the chroma adds up to 0, and that of the luma to its whole range.
static void makeMatrix(int32_t matrix[9], double red, double blue, BOOL fullRange) {
    double luma = 65536 * (fullRange ? 1 : 219 / 255.0), chroma = 65536 * (fullRange ? 1 : 224 / 255.0) / 2;
    matrix[0] = lround(luma * red);
    matrix[2] = lround(luma * blue);
    matrix[1] = lround(luma) - matrix[0] - matrix[2];
    matrix[3] = lround(-chroma * red / (1 - blue));
    matrix[5] = lround(chroma);
    matrix[4] = -matrix[3] - matrix[5];
    matrix[6] = lround(chroma);
    matrix[8] = lround(-chroma * blue / (1 - red));
    matrix[7] = -matrix[6] - matrix[8];
}

// Converts BGRA pixels into a plane of Y and one of a Cb and a Cr for the average of each four pixels. Those at the edge of
// an odd size count twice.
static void convertYCbCr(const uint8_t *pixels, size_t width, size_t height, const int32_t m[9], int32_t black,
        uint8_t *luma, size_t lumaStride, uint8_t *chroma, size_t chromaStride) {
    for (size_t y = 0; y < height; y++) {
        const uint8_t *p = pixels + y * width * 4;
        uint8_t *out = luma + y * lumaStride;
        for (size_t x = 0; x < width; x++)
            out[x] = (m[0] * p[4 * x + 2] + m[1] * p[4 * x + 1] + m[2] * p[4 * x] + (black << 16) + 32768) >> 16;
    }
    for (size_t y = 0; y < (height + 1) / 2; y++) {
        const uint8_t *p = pixels + 2 * y * width * 4, *below = 2 * y + 1 < height ? p + width * 4 : p;
        uint8_t *out = chroma + y * chromaStride;
        for (size_t x = 0; x < (width + 1) / 2; x++) {
            size_t left = 8 * x, right = 2 * x + 1 < width ? left + 4 : left;
            int32_t blue = p[left] + p[right] + below[left] + below[right];
            int32_t green = p[left + 1] + p[right + 1] + below[left + 1] + below[right + 1];
            int32_t red = p[left + 2] + p[right + 2] + below[left + 2] + below[right + 2];
            int32_t cb = (m[3] * red + m[4] * green + m[5] * blue + (128 << 18) + 131072) >> 18;
            int32_t cr = (m[6] * red + m[7] * green + m[8] * blue + (128 << 18) + 131072) >> 18;
            out[2 * x] = cb > 255 ? 255 : cb;
            out[2 * x + 1] = cr > 255 ? 255 : cr;
        }
    }
}

static CGRect fittedRect(CGRect source, CGRect destination, BOOL preserveAspectRatio) {
    CGFloat scaleX, scaleY, scale, width, height;
    if (!preserveAspectRatio || CGRectIsEmpty(source) || CGRectIsEmpty(destination))
        return destination;
    scaleX = destination.size.width / source.size.width;
    scaleY = destination.size.height / source.size.height;
    scale = scaleX < scaleY ? scaleX : scaleY;
    width = source.size.width * scale;
    height = source.size.height * scale;
    return CGRectMake(destination.origin.x + (destination.size.width - width) / 2,
                      destination.origin.y + (destination.size.height - height) / 2,
                      width, height);
}
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
static void receivePipeWireFrame(const struct darling_screen_capture_frame *frame, void *userData) {
    [(CGDisplayStream *) userData receiveFrame: frame];
}
static void receivePipeWireError(int error, void *userData) {
    (void) error;
    /* The backend ended the stream: it is reported like a stop, with the Stopped status. */
    [(CGDisplayStream *) userData stopFromBackend];
}
#endif
// Display times are mach times; frame intervals and the capture's buffer times are nanoseconds. The two units differ
// where the timebase is not 1:1 (arm64, PowerPC). The whole and the rest are scaled apart, so that nothing overflows.
static uint64_t scaleTime(uint64_t time, uint64_t numer, uint64_t denom) {
    return time / denom * numer + time % denom * numer / denom;
}
static uint64_t nanosecondsFromMachTime(uint64_t time) {
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    return scaleTime(time, base.numer, base.denom);
}
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
static uint64_t machTimeFromNanoseconds(uint64_t ns) {
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    return scaleTime(ns, base.denom, base.numer);
}
#endif
static IOSurfaceRef createSurface(size_t width, size_t height, uint32_t pixelFormat, uint8_t **baseOut, uint32_t *strideOut) {
    CFMutableDictionaryRef properties;
    CFNumberRef number;
    IOSurfaceRef surface;
    int64_t dimension;
    int32_t format;
    size_t stride, size;
    if (isYCbCr(pixelFormat)) {
        size_t lumaStride = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width);
        size_t chromaStride = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, (width + 1) / 2 * 2);
        size_t lumaSize = lumaStride * height;
        surface = IOSurfaceCreate((CFDictionaryRef) @{
            (id) kIOSurfaceWidth: @(width), (id) kIOSurfaceHeight: @(height), (id) kIOSurfacePixelFormat: @(pixelFormat),
            (id) kIOSurfaceAllocSize: @(IOSurfaceAlignProperty(kIOSurfaceAllocSize, lumaSize + chromaStride * ((height + 1) / 2))),
            (id) kIOSurfacePlaneInfo: @[
                @{ (id) kIOSurfacePlaneWidth: @(width), (id) kIOSurfacePlaneHeight: @(height),
                   (id) kIOSurfacePlaneBytesPerElement: @1, (id) kIOSurfacePlaneBytesPerRow: @(lumaStride),
                   (id) kIOSurfacePlaneOffset: @0, (id) kIOSurfacePlaneSize: @(lumaSize) },
                @{ (id) kIOSurfacePlaneWidth: @((width + 1) / 2), (id) kIOSurfacePlaneHeight: @((height + 1) / 2),
                   (id) kIOSurfacePlaneBytesPerElement: @2, (id) kIOSurfacePlaneBytesPerRow: @(chromaStride),
                   (id) kIOSurfacePlaneOffset: @(lumaSize), (id) kIOSurfacePlaneSize: @(chromaStride * ((height + 1) / 2)) },
            ],
        });
        return surface;
    }
    properties = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (properties == NULL) return NULL;
    stride = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4);
    size = IOSurfaceAlignProperty(kIOSurfaceAllocSize, stride * height);
    dimension = (int64_t) width; number = CFNumberCreate(NULL, kCFNumberSInt64Type, &dimension); CFDictionarySetValue(properties, kIOSurfaceWidth, number); CFRelease(number);
    dimension = (int64_t) height; number = CFNumberCreate(NULL, kCFNumberSInt64Type, &dimension); CFDictionarySetValue(properties, kIOSurfaceHeight, number); CFRelease(number);
    /* Every stream format is 4 bytes per pixel. A surface without kIOSurfaceBytesPerElement has 1 byte per element. */
    dimension = 4; number = CFNumberCreate(NULL, kCFNumberSInt64Type, &dimension); CFDictionarySetValue(properties, kIOSurfaceBytesPerElement, number); CFRelease(number);
    dimension = (int64_t) stride; number = CFNumberCreate(NULL, kCFNumberSInt64Type, &dimension); CFDictionarySetValue(properties, kIOSurfaceBytesPerRow, number); CFRelease(number);
    dimension = (int64_t) size; number = CFNumberCreate(NULL, kCFNumberSInt64Type, &dimension); CFDictionarySetValue(properties, kIOSurfaceAllocSize, number); CFRelease(number);
    format = (int32_t) pixelFormat; number = CFNumberCreate(NULL, kCFNumberSInt32Type, &format); CFDictionarySetValue(properties, kIOSurfacePixelFormat, number); CFRelease(number);
    surface = IOSurfaceCreate(properties);
    CFRelease(properties);
    if (surface == NULL) return NULL;
    IOSurfaceLock(surface, 0, NULL);
    memset(IOSurfaceGetBaseAddress(surface), 0, IOSurfaceGetAllocSize(surface));
    IOSurfaceUnlock(surface, 0, NULL);
    *baseOut = (uint8_t *) IOSurfaceGetBaseAddress(surface);
    *strideOut = (uint32_t) IOSurfaceGetBytesPerRow(surface);
    return surface;
}

@implementation CGDisplayStreamUpdate
- initWithRect: (CGRect) rect dropCount: (size_t) dropCount {
    self = [super init];
    if (self != nil) { _rect = rect; _count = CGRectIsEmpty(rect) ? 0 : 1; _dropCount = dropCount; }
    return self;
}
- (CFTypeID) _cfTypeID { return CGDisplayStreamUpdateGetTypeID(); }
@end

@implementation CGDisplayStream
- initWithDisplay: (CGDirectDisplayID) display width: (size_t) width height: (size_t) height pixelFormat: (int32_t) pixelFormat properties: (CFDictionaryRef) properties handler: (CGDisplayStreamFrameAvailableHandler) handler queue: (dispatch_queue_t) queue
{
    self = [super init];
    if (self == nil) return nil;
    _handler = [handler copy];
    if (queue != NULL) { dispatch_retain(queue); _queue = queue; }
    _pending = [[NSMutableArray alloc] init];
    _display = display; _outputWidth = width; _outputHeight = height; _pixelFormat = pixelFormat;
    {
        double depth = propertyNumber(properties, kCGDisplayStreamQueueDepth, 3);
        double interval = propertyNumber(properties, kCGDisplayStreamMinimumFrameTime, 0);
        /* Apple WWDC 2012 session 506 documents a default depth of 3 and
         * recommends no more than 8 queued frames. */
        if (depth < 1)
            depth = 3;
        if (depth > 8)
            depth = 8;
        _queueDepth = (size_t) depth;
        _minimumFrameIntervalNs = (interval > 0 && interval < 3600) ? (uint64_t) (interval * 1000000000.0) : 0;
    }
    _showCursor = propertyBool(properties, kCGDisplayStreamShowCursor, NO);
    _preserveAspectRatio = propertyBool(properties, kCGDisplayStreamPreserveAspectRatio, NO);
    _sourceRect = propertyRect(properties, kCGDisplayStreamSourceRect, &_hasSourceRect);
    _destinationRect = propertyRect(properties, kCGDisplayStreamDestinationRect, &_hasDestinationRect);
    if (properties != NULL && (CFDictionaryContainsKey(properties, _kCGSDisplayStreamWindow) ||
            CFDictionaryContainsKey(properties, _kCGSDisplayStreamExcludedProcesses) ||
            CFDictionaryContainsKey(properties, _kCGSDisplayStreamExceptedWindows)))
        _filter = CFDictionaryCreateCopy(NULL, properties);
    if (isYCbCr(pixelFormat)) {
        CFTypeRef name = properties != NULL ? CFDictionaryGetValue(properties, kCGDisplayStreamYCbCrMatrix) : NULL;
        BOOL is601 = name != NULL && CFEqual(name, kCGDisplayStreamYCbCrMatrix_ITU_R_601_4);
        BOOL is240M = name != NULL && CFEqual(name, kCGDisplayStreamYCbCrMatrix_SMPTE_240M_1995);
        makeMatrix(_matrix, is601 ? 0.299 : is240M ? 0.212 : 0.2126, is601 ? 0.114 : is240M ? 0.087 : 0.0722,
            pixelFormat == kDarlingPixelFormat420f);
        _frame = calloc(width * 4, height);
        if (_frame == NULL) { [self release]; return nil; }
    }
    {
        size_t i, count = _queueDepth;
        _surfaces = calloc(count, sizeof(IOSurfaceRef));
        _surfaceBases = calloc(count, sizeof(uint8_t *));
        _surfaceStrides = calloc(count, sizeof(uint32_t));
        if (_surfaces != NULL && _surfaceBases != NULL && _surfaceStrides != NULL) {
            for (i = 0; i < count; i++) {
                _surfaces[i] = createSurface(width, height, ioSurfacePixelFormat(pixelFormat),
                                             &_surfaceBases[i], &_surfaceStrides[i]);
                if (_surfaces[i] == NULL)
                    break;
            }
            _surfaceCount = i;
            if (i != count) {
                for (i = 0; i < _surfaceCount; i++)
                    CFRelease(_surfaces[i]);
                _surfaceCount = 0;
            }
        }
        if (_surfaceCount == 0) {
            free(_surfaces); free(_surfaceBases); free(_surfaceStrides);
            _surfaces = NULL; _surfaceBases = NULL; _surfaceStrides = NULL;
        }
    }
    return self;
}
- (void) dealloc {
    [self stopCapture];
    {
        size_t i;
        for (i = 0; i < _surfaceCount; i++)
            CFRelease(_surfaces[i]);
        free(_surfaces); free(_surfaceBases); free(_surfaceStrides);
        free(_frame);
    }
    if (_runLoopSource != NULL) { CFRunLoopSourceInvalidate(_runLoopSource); CFRelease(_runLoopSource); }
    if (_queue != NULL) dispatch_release(_queue);
    if (_filter != NULL) CFRelease(_filter);
    [_pending release];
    [_handler release];
    [super dealloc];
}
- (CFTypeID) _cfTypeID { return CGDisplayStreamGetTypeID(); }
- (CFRunLoopSourceRef) runLoopSource {
    if (_queue != NULL) return NULL;
    if (_runLoopSource == NULL) {
        CFRunLoopSourceContext context = { 0 };
        context.info = self;
        context.perform = performStreamSource;
        _runLoopSource = CFRunLoopSourceCreate(NULL, 0, &context);
    }
    return _runLoopSource;
}
- (void) markRunning {
    @synchronized (self) {
        _running = YES;
        _stopPending = NO;
        _stopDelivered = NO;
        _inFlight = 0;
        _pendingDrops = 0;
        _lastFrameTimeNs = 0;
        _lastDisplayTime = 0;
    }
}
- (CGRect) capturedRect {
    CGRect bounds = CGDisplayBounds(_display);
    // A single window is not cut at the display's edge.
    if (_filter != NULL && CFDictionaryContainsKey(_filter, _kCGSDisplayStreamWindow))
        return _hasSourceRect ? _sourceRect : CGRectNull;
    return _hasSourceRect ? CGRectIntersection(_sourceRect, bounds) : bounds;
}
- (CGRect) outputRectForSource: (CGRect) source {
    CGRect full = CGRectMake(0, 0, _outputWidth, _outputHeight);
    CGRect destination = _hasDestinationRect ? _destinationRect : full;
    return CGRectIntersection(fittedRect(source, destination, _preserveAspectRatio), full);
}
// Where a frame for the surface is drawn in BGRA, with this many bytes in a row.
- (uint8_t *) pixelsForSurface: (size_t) slot stride: (uint32_t *) stride {
    *stride = _frame != NULL ? (uint32_t) _outputWidth * 4 : _surfaceStrides[slot];
    return _frame != NULL ? _frame : _surfaceBases[slot];
}
// Makes the pixels that were drawn in the rectangle ones of the stream's format.
- (void) finishSurface: (size_t) slot rect: (CGRect) rect {
    IOSurfaceRef surface = _surfaces[slot];
    if (_frame != NULL) {
        convertYCbCr(_frame, _outputWidth, _outputHeight, _matrix, _pixelFormat == kDarlingPixelFormat420f ? 0 : 16,
            IOSurfaceGetBaseAddressOfPlane(surface, 0), IOSurfaceGetBytesPerRowOfPlane(surface, 0),
            IOSurfaceGetBaseAddressOfPlane(surface, 1), IOSurfaceGetBytesPerRowOfPlane(surface, 1));
        return;
    }
    for (uint32_t y = 0; y < (uint32_t) rect.size.height; y++)
        swizzleBGRA(_surfaceBases[slot] + ((uint32_t) rect.origin.y + y) * _surfaceStrides[slot]
            + (uint32_t) rect.origin.x * 4, (uint32_t) rect.size.width, _pixelFormat);
}
// The surface the next frame goes into and its display time; NO when the frame is not to be delivered.
- (BOOL) reserveSurface: (size_t *) slot time: (uint64_t *) time drops: (size_t *) drops {
    uint64_t now = mach_absolute_time();
    @synchronized (self) {
        size_t i;
        if (!_running) return NO;
        /* The display time is the source's time when it advances, otherwise the arrival time. */
        if (*time <= _lastDisplayTime)
            *time = now > _lastDisplayTime ? now : _lastDisplayTime + 1;
        _lastFrameTimeNs = nanosecondsFromMachTime(now);
        _lastDisplayTime = *time;
        if (_inFlight >= _queueDepth) { _pendingDrops++; return NO; }
        for (i = 0; i < _surfaceCount; i++) {
            size_t candidate = (_nextSurface + i) % _surfaceCount;
            if (IOSurfaceGetUseCount(_surfaces[candidate]) == 0)
                break;
        }
        if (i == _surfaceCount) { _pendingDrops++; return NO; }
        *slot = (_nextSurface + i) % _surfaceCount;
        _nextSurface = (*slot + 1) % _surfaceCount;
        /* Reserve the surface for this delivery. Clients that keep working
         * with it increment the count themselves, so a nonzero count tells
         * the pool not to overwrite it yet. */
        IOSurfaceIncrementUseCount(_surfaces[*slot]);
        _inFlight++;
        *drops = _pendingDrops;
        _pendingDrops = 0;
    }
    return YES;
}
- (void) deliverSurface: (IOSurfaceRef) surface rect: (CGRect) rect time: (uint64_t) time drops: (size_t) drops {
    CGDisplayStreamUpdate *update = [[CGDisplayStreamUpdate alloc] initWithRect: rect dropCount: drops];
    if (_queue != NULL) {
        CGDisplayStreamFrameAvailableHandler handler = [_handler retain];
        CFRetain(surface); [update retain];
        dispatch_async(_queue, ^{
            @synchronized (self) { if (_inFlight > 0) _inFlight--; }
            handler(kCGDisplayStreamFrameStatusFrameComplete, time, surface, (CGDisplayStreamUpdateRef) update);
            IOSurfaceDecrementUseCount(surface);
            CFRelease(surface); [update release]; [handler release];
        });
        [update release];
    } else {
        CFRunLoopSourceRef sourceRef = [self runLoopSource];
        DarlingDisplayFrame *item = [[DarlingDisplayFrame alloc] init];
        item->surface = (IOSurfaceRef) CFRetain(surface);
        item->update = update;
        item->displayTime = time;
        @synchronized (_pending) { [_pending addObject: item]; }
        [item release];
        if (sourceRef != NULL) { CFRunLoopSourceSignal(sourceRef); CFRunLoopWakeUp(CFRunLoopGetMain()); CFRunLoopWakeUp(CFRunLoopGetCurrent()); }
    }
}
// One reading of the window system, on the poll queue: a frame when the screen changed, else the idle status.
- (void) pollScreen: (CGRect) source {
    @autoreleasepool {
        CGImageRef image = CGSCopyFilteredScreenImage(source, _showCursor, _filter, true);
        if (image == NULL) {
            // A single window can be hidden, or not have drawn itself yet: its frames go on when it can be read.
            if (_filter == NULL || !CFDictionaryContainsKey(_filter, _kCGSDisplayStreamWindow))
                [self stopFromBackend];
            return;
        }
        CGRect destination = [self outputRectForSource: CGRectIsNull(source)
            ? CGRectMake(0, 0, CGImageGetWidth(image), CGImageGetHeight(image)) : source];
        if (CGRectIsNull(destination) || CGRectIsEmpty(destination)) {
            CGImageRelease(image);
            return;
        }
        CFDataRef pixels = CGDataProviderCopyData(CGImageGetDataProvider(image));
        if (_previousPixels != NULL && pixels != NULL && CFEqual(pixels, _previousPixels)) {
            CFRelease(pixels);
            CGImageRelease(image);
            if (_queue == NULL) {
                // A frame without a surface is the idle status; one that is waiting is enough.
                DarlingDisplayFrame *item = [[DarlingDisplayFrame alloc] init];
                item->displayTime = mach_absolute_time();
                @synchronized (_pending) { if ([_pending count] == 0) [_pending addObject: item]; }
                [item release];
                CFRunLoopSourceRef sourceRef = [self runLoopSource];
                if (sourceRef != NULL) { CFRunLoopSourceSignal(sourceRef); CFRunLoopWakeUp(CFRunLoopGetMain()); }
            } else {
                CGDisplayStreamFrameAvailableHandler handler = [_handler retain];
                CFRetain(self);
                dispatch_async(_queue, ^{
                    BOOL running;
                    @synchronized (self) { running = _running; }
                    if (running)
                        handler(kCGDisplayStreamFrameStatusFrameIdle, mach_absolute_time(), NULL, NULL);
                    [handler release];
                    CFRelease(self);
                });
            }
            return;
        }
        size_t slot = 0, drops = 0;
        uint64_t time = mach_absolute_time();
        if (![self reserveSurface: &slot time: &time drops: &drops]) {
            // The changed picture is still to be delivered.
            if (pixels != NULL) CFRelease(pixels);
            CGImageRelease(image);
            return;
        }
        if (_previousPixels != NULL) CFRelease(_previousPixels);
        _previousPixels = pixels;

        IOSurfaceRef surface = _surfaces[slot];
        IOSurfaceLock(surface, 0, NULL);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        uint32_t stride;
        uint8_t *base = [self pixelsForSurface: slot stride: &stride];
        CGContextRef context = CGBitmapContextCreate(base, _outputWidth, _outputHeight, 8, stride, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGColorSpaceRelease(space);
        if (context != NULL) {
            // A window's picture can be transparent, and cover less than the one that was in the surface before.
            if (_filter != NULL) CGContextClearRect(context, CGRectMake(0, 0, _outputWidth, _outputHeight));
            // The destination counts rows from the top, a context from the bottom.
            CGContextDrawImage(context, CGRectMake(destination.origin.x,
                _outputHeight - CGRectGetMaxY(destination), destination.size.width, destination.size.height), image);
            CGContextRelease(context);
            [self finishSurface: slot rect: destination];
        }
        IOSurfaceUnlock(surface, 0, NULL);
        CGImageRelease(image);
        [self deliverSurface: surface rect: destination time: time drops: drops];
    }
}
// Ends whichever capture is running and waits for its thread.
- (void) stopCapture {
    if (_pollTimer != NULL) {
        dispatch_source_cancel(_pollTimer);
        dispatch_sync(_pollQueue, ^{});
        dispatch_release(_pollTimer);
        dispatch_release(_pollQueue);
        _pollTimer = NULL;
        _pollQueue = NULL;
    }
    if (_previousPixels != NULL) {
        CFRelease(_previousPixels);
        _previousPixels = NULL;
    }
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
    if (_capture != NULL) { darling_screen_capture_start(_capture, 0); darling_screen_capture_close(_capture); _capture = NULL; }
#endif
}
- (CGError) start {
    if (_running) return kCGErrorSuccess;
    if (_surfaceCount == 0) return kCGErrorFailure;
    CGRect source = [self capturedRect];
    if (CGRectIsEmpty(CGDisplayBounds(_display)) || (CGRectIsEmpty(source) && (_filter == NULL || _hasSourceRect)))
        return kCGErrorIllegalArgument;
    CGImageRef probe = CGSCopyFilteredScreenImage(source, false, _filter, false);
    if (probe != NULL) {
        CGImageRelease(probe);
        [self markRunning];
        CFRetain(self);
        uint64_t interval = _minimumFrameIntervalNs > 0 ? _minimumFrameIntervalNs : NSEC_PER_SEC / 60;
        _pollQueue = dispatch_queue_create("org.darlinghq.CGDisplayStream", NULL);
        _pollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _pollQueue);
        dispatch_source_set_timer(_pollTimer, DISPATCH_TIME_NOW, interval, interval / 10);
        __block CGDisplayStream *stream = self; // not retained: stopCapture waits for the timer
        dispatch_source_set_event_handler(_pollTimer, ^{ [stream pollScreen: source]; });
        dispatch_resume(_pollTimer);
        return kCGErrorSuccess;
    }
    // A ScreenCast portal gives the whole screen.
    if (_filter != NULL) return kCGErrorFailure;
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
    {
        CGRect bounds = CGDisplayBounds(_display);
        struct darling_screen_capture_callbacks callbacks;
        int result;
        if (CGRectIsEmpty(bounds)) return kCGErrorIllegalArgument;
        bounds = CGSDesktopRect(bounds);
        uint32_t displays = 0;
        CGGetOnlineDisplayList(0, NULL, &displays);
        memset(&callbacks, 0, sizeof(callbacks));
        callbacks.frame = receivePipeWireFrame;
        callbacks.error = receivePipeWireError;
        result = darling_screen_capture_open_display((int32_t) bounds.origin.x, (int32_t) bounds.origin.y, (uint32_t) bounds.size.width, (uint32_t) bounds.size.height, displays <= 1, _showCursor, darling_screen_capture_supports_hdr() ? 1 : 0, &callbacks, self, &_capture);
        // The user refused: told apart from a backend that failed.
        if (result != 0) return result == -EACCES ? kCGErrorCannotComplete : kCGErrorFailure;
        if (!CGSCaptureShownRect(_capture, CGDisplayBounds(_display), &_shown)) { darling_screen_capture_close(_capture); _capture = NULL; return kCGErrorFailure; }
        result = darling_screen_capture_start(_capture, 1);
        if (result != 0) { darling_screen_capture_close(_capture); _capture = NULL; return kCGErrorFailure; }
        result = darling_screen_capture_wait(_capture, 5000);
        if (result != 0) { darling_screen_capture_close(_capture); _capture = NULL; return kCGErrorFailure; }
    }
#else
    /* Without a capture backend no frame can ever be delivered. */
    return kCGErrorCannotComplete;
#endif
    [self markRunning];
    CFRetain(self);
    return kCGErrorSuccess;
}
- (CGError) stop {
    BOOL deliver = NO;
    @synchronized (self) {
        if (!_running) return kCGErrorSuccess;
        _running = NO;
        if (!_stopDelivered) {
            _stopDelivered = YES;
            _stopPending = YES;
            deliver = YES;
        }
    }
    [self stopCapture];
    @synchronized (_pending) { [_pending removeAllObjects]; }
    if (!deliver) return kCGErrorSuccess;
    if (_queue != NULL) {
        CGDisplayStreamFrameAvailableHandler handler = [_handler retain];
        dispatch_async(_queue, ^{
            handler(kCGDisplayStreamFrameStatusStopped, 0, NULL, NULL);
            [handler release];
            CFRelease(self);
        });
    } else if (_runLoopSource != NULL) {
        CFRunLoopSourceSignal(_runLoopSource);
        CFRunLoopWakeUp(CFRunLoopGetMain());
        CFRunLoopWakeUp(CFRunLoopGetCurrent());
    } else {
        _handler(kCGDisplayStreamFrameStatusStopped, 0, NULL, NULL);
        CFRelease(self);
    }
    return kCGErrorSuccess;
}
- (void) stopFromBackend {
    /* Called on the capture thread, which stop() would have to join. */
    [self retain];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self stop];
        [self release];
    });
}
- (void) deliverStop {
    BOOL deliver = NO;
    @synchronized (self) {
        if (_stopPending) { _stopPending = NO; deliver = YES; }
    }
    if (!deliver) return;
    _handler(kCGDisplayStreamFrameStatusStopped, 0, NULL, NULL);
    CFRelease(self);
}
- (void) deliverPendingFrame {
    DarlingDisplayFrame *frame = nil;
    @synchronized (_pending) {
        if (!_stopPending && [_pending count] > 0) {
            frame = [[_pending objectAtIndex: 0] retain];
            [_pending removeObjectAtIndex: 0];
        }
    }
    if (frame == nil) return;
    if (frame->surface == NULL) {
        _handler(kCGDisplayStreamFrameStatusFrameIdle, frame->displayTime, NULL, NULL);
        [frame release];
        return;
    }
    @synchronized (self) { if (_inFlight > 0) _inFlight--; }
    _handler(kCGDisplayStreamFrameStatusFrameComplete, frame->displayTime, frame->surface, (CGDisplayStreamUpdateRef) frame->update);
    [frame release];
}
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
- (void) receiveFrame: (const struct darling_screen_capture_frame *) frame {
    CGRect bounds = CGRectIsNull(_shown) ? CGDisplayBounds(_display) : _shown;
    CGRect source = [self capturedRect];
    CGRect destination;
    uint64_t pts, nowNs;
    size_t slot = 0, drops = 0;
    if (CGRectIsNull(source) || CGRectIsEmpty(source)) return;
    if (!CGRectIsNull(_shown) && !CGSCaptureFrameFits(frame, _shown)) { [self stopFromBackend]; return; }
    destination = [self outputRectForSource: source];
    if (CGRectIsNull(destination) || CGRectIsEmpty(destination)) return;
    source = CGSCaptureFrameRect(frame, source, bounds);
    // The guest's CLOCK_MONOTONIC is another clock. The host's one, of which the buffer's time is, counts the mach time.
    nowNs = nanosecondsFromMachTime(mach_absolute_time());
    /* The compositor's buffer timestamp (a stream may repeat one timestamp for every buffer). */
    pts = machTimeFromNanoseconds(frame->pts_ns > 0 ? (uint64_t) frame->pts_ns : nowNs);
    uint64_t due = 0;
    @synchronized (self) {
        /* The minimum frame time is wall-clock time between deliveries. */
        if (_minimumFrameIntervalNs > 0 && _lastFrameTimeNs != 0)
            due = _lastFrameTimeNs + _minimumFrameIntervalNs;
    }
    if (due > nowNs) {
        // A frame that is early waits, on this thread, which is the capture's own: no other frame need come after it,
        // and a source as fast as the stream asks for is often early by a little. A newer frame takes its place.
        struct darling_pw_stream *pipe = darling_screen_capture_pipe(_capture);
        darling_pw_stream_wait_event(pipe, 0); // the event of this frame, or of a stop
        @synchronized (self) { if (!_running) return; }
        if (darling_pw_stream_wait_event(pipe, (int) ((due - nowNs) / 1000000)) != 0)
            return;
        nowNs = nanosecondsFromMachTime(mach_absolute_time());
        if (due > nowNs)
            usleep((useconds_t) ((due - nowNs) / 1000 + 1));
    }
    if (![self reserveSurface: &slot time: &pts drops: &drops]) return;
    IOSurfaceRef surface = _surfaces[slot];
    uint32_t stride;
    uint8_t *base = [self pixelsForSurface: slot stride: &stride];
    uint32_t dx = (uint32_t) destination.origin.x, dy = (uint32_t) destination.origin.y;
    uint32_t dw = (uint32_t) destination.size.width, dh = (uint32_t) destination.size.height;
    IOSurfaceLock(surface, 0, NULL);
    if (darling_screen_capture_convert_bgra_rect(frame, base, stride, (uint32_t) _outputWidth, (uint32_t) _outputHeight,
            (int32_t) source.origin.x, (int32_t) source.origin.y,
            (uint32_t) source.size.width, (uint32_t) source.size.height, dx, dy, dw, dh) == 0)
        [self finishSurface: slot rect: destination];
    IOSurfaceUnlock(surface, 0, NULL);
    [self deliverSurface: surface rect: destination time: pts drops: drops];
}
#endif
@end

CFTypeID CGDisplayStreamGetTypeID(void) { return (CFTypeID) [CGDisplayStream self]; }
CFTypeID CGDisplayStreamUpdateGetTypeID(void) { return (CFTypeID) [CGDisplayStreamUpdate self]; }

static CGDisplayStreamRef createStream(CGDirectDisplayID display, size_t outputWidth, size_t outputHeight, int32_t pixelFormat, CFDictionaryRef properties, CGDisplayStreamFrameAvailableHandler handler, dispatch_queue_t queue) {
    if (handler == NULL || outputWidth == 0 || outputHeight == 0) return NULL;
    if (isYCbCr(pixelFormat) && properties != NULL) {
        CFTypeRef matrix = CFDictionaryGetValue(properties, kCGDisplayStreamYCbCrMatrix);
        if (matrix != NULL && !CFEqual(matrix, kCGDisplayStreamYCbCrMatrix_ITU_R_601_4) &&
            !CFEqual(matrix, kCGDisplayStreamYCbCrMatrix_ITU_R_709_2) &&
            !CFEqual(matrix, kCGDisplayStreamYCbCrMatrix_SMPTE_240M_1995))
            return NULL;
    }
    if (ioSurfacePixelFormat(pixelFormat) == 0) return NULL;
    return (CGDisplayStreamRef) [[CGDisplayStream alloc] initWithDisplay: display width: outputWidth height: outputHeight pixelFormat: pixelFormat properties: properties handler: handler queue: queue];
}
CGDisplayStreamRef CGDisplayStreamCreate(CGDirectDisplayID display, size_t outputWidth, size_t outputHeight, int32_t pixelFormat, CFDictionaryRef properties, CGDisplayStreamFrameAvailableHandler handler) {
    return createStream(display, outputWidth, outputHeight, pixelFormat, properties, handler, NULL);
}
CGDisplayStreamRef CGDisplayStreamCreateWithDispatchQueue(CGDirectDisplayID display, size_t outputWidth, size_t outputHeight, int32_t pixelFormat, CFDictionaryRef properties, dispatch_queue_t queue, CGDisplayStreamFrameAvailableHandler handler) {
    if (queue == NULL) return NULL;
    return createStream(display, outputWidth, outputHeight, pixelFormat, properties, handler, queue);
}
CFRunLoopSourceRef CGDisplayStreamGetRunLoopSource(CGDisplayStreamRef displayStream) { return [(CGDisplayStream *) displayStream runLoopSource]; }
CGError CGDisplayStreamStart(CGDisplayStreamRef displayStream) { if (displayStream == NULL) return kCGErrorIllegalArgument; return [(CGDisplayStream *) displayStream start]; }
CGError CGDisplayStreamStop(CGDisplayStreamRef displayStream) { if (displayStream == NULL) return kCGErrorIllegalArgument; return [(CGDisplayStream *) displayStream stop]; }
const CGRect *CGDisplayStreamUpdateGetRects(CGDisplayStreamUpdateRef updateRef, CGDisplayStreamUpdateRectType rectType, size_t *rectCount) {
    CGDisplayStreamUpdate *update = (CGDisplayStreamUpdate *) updateRef;
    if (rectType < kCGDisplayStreamUpdateRefreshedRects ||
        rectType > kCGDisplayStreamUpdateReducedDirtyRects) {
        if (rectCount != NULL) *rectCount = 0; return NULL;
    }
    if (rectCount != NULL) *rectCount = update != nil ? update->_count : 0;
    return update != nil ? &update->_rect : NULL;
}
CGDisplayStreamUpdateRef CGDisplayStreamUpdateCreateMergedUpdate(CGDisplayStreamUpdateRef firstUpdate, CGDisplayStreamUpdateRef secondUpdate) {
    CGDisplayStreamUpdate *first = (CGDisplayStreamUpdate *) firstUpdate;
    CGDisplayStreamUpdate *second = (CGDisplayStreamUpdate *) secondUpdate;
    CGRect rect; size_t drops;
    if (first == nil && second == nil) return NULL;
    if (first == nil) return (CGDisplayStreamUpdateRef) [[CGDisplayStreamUpdate alloc] initWithRect: second->_rect dropCount: second->_dropCount];
    if (second == nil) return (CGDisplayStreamUpdateRef) [[CGDisplayStreamUpdate alloc] initWithRect: first->_rect dropCount: first->_dropCount];
    rect = CGRectUnion(first->_rect, second->_rect); drops = first->_dropCount + second->_dropCount;
    return (CGDisplayStreamUpdateRef) [[CGDisplayStreamUpdate alloc] initWithRect: rect dropCount: drops];
}
void CGDisplayStreamUpdateGetMovedRectsDelta(CGDisplayStreamUpdateRef updateRef, CGFloat *dx, CGFloat *dy) { (void) updateRef; if (dx) *dx = 0; if (dy) *dy = 0; }
size_t CGDisplayStreamUpdateGetDropCount(CGDisplayStreamUpdateRef updateRef) { CGDisplayStreamUpdate *update = (CGDisplayStreamUpdate *) updateRef; return update != nil ? update->_dropCount : 0; }
