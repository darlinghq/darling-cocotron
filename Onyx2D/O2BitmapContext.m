/* Copyright (c) 2007 Christopher J. W. Lloyd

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

#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2GraphicsState.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2Surface.h>

@implementation O2BitmapContext

- initWithSurface: (O2Surface *) surface flipped: (BOOL) flipped {
    O2AffineTransform flip =
            flipped ? O2AffineTransformIdentity
                    : O2AffineTransformMake(1, 0, 0, -1, 0,
                                            O2ImageGetHeight(surface));
    // Released, not autoreleased: a program that makes bitmap contexts without an autorelease pool would never free it.
    O2GState *initialState = [[O2GState alloc] initWithDeviceTransform: flip];

    [super initWithGraphicsState: initialState];
    [initialState release];
    _surface = [surface retain];
    return self;
}

- (Class) surfaceClass {
    return [O2Surface class];
}

- initWithBytes: (void *) bytes
                   width: (size_t) width
                  height: (size_t) height
        bitsPerComponent: (size_t) bitsPerComponent
             bytesPerRow: (size_t) bytesPerRow
              colorSpace: (O2ColorSpaceRef) colorSpace
              bitmapInfo: (O2BitmapInfo) bitmapInfo
         releaseCallback: (O2BitmapContextReleaseDataCallback) releaseCallback
             releaseInfo: (void *) releaseInfo
{
    O2Surface *surface =
            [[[self surfaceClass] alloc] initWithBytes: bytes
                                                 width: width
                                                height: height
                                      bitsPerComponent: bitsPerComponent
                                           bytesPerRow: bytesPerRow
                                            colorSpace: colorSpace
                                            bitmapInfo: bitmapInfo];

    // QUIRK: there is no bitmap without pixels, nor one with rows of 2 GB or more. Not documented. Evidence: black-box
    // calls on macOS 26.7.3 (tier 2): 0x0, 0x4 and 4x0 return NULL, also with the caller's data, and so do 2^29 x 1 pixels
    // of 4 bytes and a bytesPerRow of 2^31, while rows of 2^31 - 32 bytes work.
    // Test: tests/coregraphics-bitmap-context-null.c
    if (surface != nil && (width == 0 || height == 0 || O2ImageGetBytesPerRow(surface) > INT32_MAX)) {
        [surface release];
        surface = nil;
    }

    // The surface rejects sizes whose backing store cannot be represented
    // or a caller buffer whose rows are too short; creating the context
    // fails in that case.
    if (surface == nil) {
        // QUIRK: the release callback is also called when the context cannot
        // be created, with the caller's data, so the caller's cleanup of the
        // data runs on every path. Not documented. Evidence: black-box
        // observation on macOS 26.7.3 (tier 2): a too short bytesPerRow returns
        // NULL and calls the callback once (unsupported pixel formats behave
        // the same there). Test: bitmap-context-release-callback.c, "quirk"
        // cases.
        if (releaseCallback != NULL && bytes != NULL)
            releaseCallback(releaseInfo, bytes);
        [self release];
        return nil;
    }

    [self initWithSurface: surface flipped: NO];
    [surface release];
    _releaseCallback = releaseCallback;
    _releaseInfo = releaseInfo;
    return self;
}

- (void) dealloc {
    // The callback gets the pixel buffer, whether it is the caller's or the
    // context's own (data was NULL at creation), while that buffer is still
    // valid; the surface is released afterwards.
    if (_releaseCallback != NULL)
        _releaseCallback(_releaseInfo, [_surface pixelBytes]);
    [_surface release];
    [super dealloc];
}

- (O2Surface *) surface {
    return _surface;
}

O2ContextRef O2BitmapContextCreateWithData(
        void *data, size_t width, size_t height, size_t bitsPerComponent,
        size_t bytesPerRow, O2ColorSpaceRef colorSpace, O2BitmapInfo bitmapInfo,
        O2BitmapContextReleaseDataCallback releaseCallback, void *releaseInfo)
{
    return [O2Context createWithBytes: data
                                width: width
                               height: height
                     bitsPerComponent: bitsPerComponent
                          bytesPerRow: bytesPerRow
                           colorSpace: colorSpace
                           bitmapInfo: bitmapInfo
                      releaseCallback: releaseCallback
                          releaseInfo: releaseInfo];
}

O2ContextRef O2BitmapContextCreate(void *data, size_t width, size_t height,
                                   size_t bitsPerComponent, size_t bytesPerRow,
                                   O2ColorSpaceRef colorSpace,
                                   O2BitmapInfo bitmapInfo)
{
    return O2BitmapContextCreateWithData(data, width, height, bitsPerComponent,
                                         bytesPerRow, colorSpace, bitmapInfo,
                                         NULL, NULL);
}

// Without a context there is nothing to tell: 0 or NULL, as on macOS 26.7.3.
// Test: tests/coregraphics-bitmap-context-null.c
void *O2BitmapContextGetData(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return NULL;

    return [self->_surface pixelBytes];
}

size_t O2BitmapContextGetWidth(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return 0;

    return O2ImageGetWidth(self->_surface);
}

size_t O2BitmapContextGetHeight(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return 0;

    return O2ImageGetHeight(self->_surface);
}

size_t O2BitmapContextGetBitsPerComponent(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return 0;

    return O2ImageGetBitsPerComponent(self->_surface);
}

size_t O2BitmapContextGetBitsPerPixel(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return 0;

    // what the pixels of the surface take, a skipped component included
    return O2ImageGetBitsPerPixel(self->_surface);
}

size_t O2BitmapContextGetBytesPerRow(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return 0;

    return O2ImageGetBytesPerRow(self->_surface);
}

O2ColorSpaceRef O2BitmapContextGetColorSpace(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return NULL;

    return O2ImageGetColorSpace(self->_surface);
}

O2ImageAlphaInfo O2BitmapContextGetAlphaInfo(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return kO2ImageAlphaNone;

    return O2ImageGetAlphaInfo(self->_surface);
}

O2BitmapInfo O2BitmapContextGetBitmapInfo(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return 0;

    return O2ImageGetBitmapInfo(self->_surface);
}

O2ImageRef O2BitmapContextCreateImage(O2ContextRef selfX) {
    O2BitmapContextRef self = (O2BitmapContextRef) selfX;

    if (self == nil)
        return NULL;

    return O2SurfaceCreateImage(self->_surface);
}

@end
