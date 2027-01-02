/* Copyright (c) 2009 Christopher J. W. Lloyd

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

#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2ImageSource_GIF.h>
#include <elfcalls.h>
#include <string.h>

static int readCallback(GifFileType *ft, GifByteType *buf, int count) {
    NSInputStream *stream = (NSInputStream *) ft->UserData;
    return [stream read: buf maxLength: count];
}

static BOOL gifLoopCountInBlocks(const ExtensionBlock *blocks, int count, int *loopCountOut) {
    if (blocks == NULL || count < 2)
        return NO;

    for (int i = 0; i + 1 < count; i++) {
        const ExtensionBlock *app = blocks + i;
        const ExtensionBlock *sub = blocks + i + 1;
        if (app->Function != APPLICATION_EXT_FUNC_CODE || app->ByteCount != 11 || app->Bytes == NULL)
            continue;
        if (memcmp(app->Bytes, "NETSCAPE2.0", 11) != 0 && memcmp(app->Bytes, "ANIMEXTS1.0", 11) != 0)
            continue;
        if (sub->Function != CONTINUE_EXT_FUNC_CODE || sub->ByteCount < 3 || sub->Bytes == NULL)
            continue;
        if (sub->Bytes[0] != 1)
            continue;
        *loopCountOut = (int) sub->Bytes[1] | ((int) sub->Bytes[2] << 8);
        return YES;
    }
    return NO;
}

static BOOL gifLoopCount(const GifFileType *gif, int *loopCountOut) {
    if (gif == NULL)
        return NO;

    for (int i = 0; i < gif->ImageCount; i++) {
        if (gifLoopCountInBlocks(gif->SavedImages[i].ExtensionBlocks,
                                 gif->SavedImages[i].ExtensionBlockCount, loopCountOut))
            return YES;
    }
    return gifLoopCountInBlocks(gif->ExtensionBlocks, gif->ExtensionBlockCount, loopCountOut);
}

@implementation O2ImageSource_GIF

+ (BOOL) isPresentInDataProvider: (O2DataProvider *) provider {
    enum { signatureLength = 4 };
    unsigned char signature[signatureLength] = {'G', 'I', 'F', '8'};
    unsigned char check[signatureLength];
    NSInteger i, size = [provider getBytes: check
                                     range: NSMakeRange(0, signatureLength)];

    if (size != signatureLength)
        return NO;

    for (i = 0; i < signatureLength; i++)
        if (signature[i] != check[i])
            return NO;

    return YES;
}

- initWithDataProvider: (O2DataProvider *) provider
               options: (NSDictionary *) options
{
    [super initWithDataProvider: provider options: options];

    NSInputStream *stream = [_provider inputStream];
    if ((_gif = DGifOpen(stream, ELFCALLS_STRIP(readCallback), NULL)) == NULL) {
        [self dealloc];
        return nil;
    }

    DGifSlurp(_gif);
    // Like macOS, a picture has alpha from the first frame with a transparent
    // color on.
    for (; _firstAlpha < _gif->ImageCount; _firstAlpha++) {
        GraphicsControlBlock gcb = {.TransparentColor = NO_TRANSPARENT_COLOR};
        DGifSavedExtensionToGCB(_gif, _firstAlpha, &gcb);
        if (gcb.TransparentColor != NO_TRANSPARENT_COLOR)
            break;
    }
    // An empty screen takes the size of the only picture, as on macOS.
    if (_gif->SWidth == 0 && _gif->SHeight == 0 && _gif->ImageCount == 1) {
        GifImageDesc *desc = &_gif->SavedImages[0].ImageDesc;
        if (desc->Left == 0 && desc->Top == 0) {
            _gif->SWidth = desc->Width;
            _gif->SHeight = desc->Height;
        }
    }
    return self;
}

- (void) dealloc {
    if (_gif != NULL)
        DGifCloseFile(_gif, NULL);
    if (_canvas != NULL)
        NSZoneFree(NULL, _canvas);

    [super dealloc];
}

- (CFStringRef) type {
    return (CFStringRef) @"com.compuserve.gif";
}

- (NSUInteger) count {
    return _gif->ImageCount;
}

- (CFDictionaryRef) copyProperties: (CFDictionaryRef) options {
    NSMutableDictionary *properties = [[NSMutableDictionary alloc] init];
    int loopCount = 0;

    if (gifLoopCount(_gif, &loopCount)) {
        [properties setObject: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: loopCount]
                                                           forKey: @"LoopCount"]
                       forKey: @"{GIF}"];
    }
    return (CFDictionaryRef) properties;
}

- (CFDictionaryRef) copyPropertiesAtIndex: (NSUInteger) index
                                  options: (CFDictionaryRef) options
{
    if (index >= _gif->ImageCount)
        return NULL;

    // The pixel size is that of the image createImageAtIndex: makes: every frame
    // is shown on the whole screen of the file. GIF files have no resolution.
    NSMutableDictionary *properties = [[NSMutableDictionary alloc] initWithObjectsAndKeys:
        [NSNumber numberWithInt: _gif->SWidth], kO2ImagePropertyPixelWidth,
        [NSNumber numberWithInt: _gif->SHeight], kO2ImagePropertyPixelHeight,
        @"RGB", @"ColorModel",
        [NSNumber numberWithInt: 8], @"Depth",
        nil];

    // The delay is in hundredths of a second. DelayTime is what a player waits: a tenth of a second for the delays
    // below 0.02 s (observed on macOS 26.7.3 for 0 and 0.01 s; 0.02 s and longer are kept). A frame without a graphics
    // control extension says nothing about its delay.
    GraphicsControlBlock gcb;
    if (DGifSavedExtensionToGCB(_gif, index, &gcb) == GIF_OK) {
        double unclamped = gcb.DelayTime / 100.0;
        [properties setObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                       [NSNumber numberWithDouble: gcb.DelayTime < 2 ? 0.1 : unclamped], @"DelayTime",
                                       [NSNumber numberWithDouble: unclamped], @"UnclampedDelayTime",
                                       nil]
                       forKey: @"{GIF}"];
    }
    if (index >= _firstAlpha)
        [properties setObject: [NSNumber numberWithBool: YES] forKey: @"HasAlpha"];
    return (CFDictionaryRef) properties;
}

// Draws a frame on a canvas of the size of the screen. What lies outside is cut.
static void drawFrame(GifFileType *gif, NSUInteger index, O2rgba8u_BE *canvas) {
    SavedImage *frame = gif->SavedImages + index;
    GifImageDesc *desc = &frame->ImageDesc;
    // The frame's own table comes before the one of the file.
    ColorMapObject *colorMap = desc->ColorMap != NULL ? desc->ColorMap : gif->SColorMap;
    if (colorMap == NULL || frame->RasterBits == NULL)
        return;

    GraphicsControlBlock gcb = {.TransparentColor = NO_TRANSPARENT_COLOR};
    DGifSavedExtensionToGCB(gif, index, &gcb);

    // DGifSlurp() has already put the rows of an interlaced frame in order.
    for (int r = 0; r < desc->Height && desc->Top + r < gif->SHeight; r++) {
        unsigned char *source = frame->RasterBits + (size_t) r * desc->Width;
        O2rgba8u_BE *row = canvas + (size_t) (desc->Top + r) * gif->SWidth + desc->Left;

        for (int c = 0; c < desc->Width && desc->Left + c < gif->SWidth; c++) {
            // The logical screen's background color index is only a hint for
            // compositing; pixels of that index keep their color and are
            // transparent only through the transparency index.
            if (source[c] >= colorMap->ColorCount || source[c] == gcb.TransparentColor)
                continue;
            GifColorType *color = colorMap->Colors + source[c];
            row[c].r = color->Red;
            row[c].g = color->Green;
            row[c].b = color->Blue;
            row[c].a = 255;
        }
    }
}

// Goes on from the canvas before this frame to the one before the next frame.
static void finishFrame(GifFileType *gif, NSUInteger index, O2rgba8u_BE *canvas) {
    GifImageDesc *desc = &gif->SavedImages[index].ImageDesc;
    GraphicsControlBlock gcb = {.DisposalMode = DISPOSAL_UNSPECIFIED};
    DGifSavedExtensionToGCB(gif, index, &gcb);

    if (gcb.DisposalMode == DISPOSAL_UNSPECIFIED || gcb.DisposalMode == DISPOSE_DO_NOT) {
        drawFrame(gif, index, canvas);
    } else if (gcb.DisposalMode == DISPOSE_BACKGROUND && desc->Left < gif->SWidth) {
        size_t width = MIN(desc->Width, gif->SWidth - desc->Left);
        for (int r = 0; r < desc->Height && desc->Top + r < gif->SHeight; r++)
            memset(canvas + (size_t) (desc->Top + r) * gif->SWidth + desc->Left, 0, width * sizeof(*canvas));
    }
    // DISPOSE_PREVIOUS, and the values without a meaning as on macOS: the
    // canvas stays as it was before the frame.
}

- (O2Image *) createImageAtIndex: (NSUInteger) index
                         options: (NSDictionary *) options
{
    if (index >= _gif->ImageCount)
        return nil;

    SavedImage *frame = _gif->SavedImages + index;
    if ((frame->ImageDesc.ColorMap == NULL && _gif->SColorMap == NULL) || frame->RasterBits == NULL)
        return nil;

    // A file of a few bytes can ask for a screen of 65535 x 65535.
    size_t width = _gif->SWidth;
    size_t height = _gif->SHeight;
    if (width == 0 || height == 0 || width * height > 100000000)
        return nil;

    size_t bytesPerRow = width * sizeof(O2rgba8u_BE);
    size_t bitsPerComponent = 8;
    size_t bitsPerPixel = 32;
    O2rgba8u_BE *pixels = NSZoneMalloc(NULL, bytesPerRow * height);
    if (pixels == NULL)
        return nil;

    // The canvas before this frame is kept, as the next call mostly asks for the
    // next frame. The first frame needs none: a file with one picture keeps
    // nothing.
    if (index == 0) {
        memset(pixels, 0, bytesPerRow * height);
    } else {
        @synchronized(self) {
            if (_canvas == NULL || _canvasIndex > index) {
                if (_canvas == NULL)
                    _canvas = NSZoneMalloc(NULL, bytesPerRow * height);
                if (_canvas != NULL)
                    memset(_canvas, 0, bytesPerRow * height);
                _canvasIndex = 0;
            }
            if (_canvas != NULL) {
                for (; _canvasIndex < index; _canvasIndex++)
                    finishFrame(_gif, _canvasIndex, _canvas);
                memcpy(pixels, _canvas, bytesPerRow * height);
            }
        }
        if (_canvas == NULL) {
            NSZoneFree(NULL, pixels);
            return nil;
        }
    }
    drawFrame(_gif, index, pixels);

    NSData *bitmap = [[NSData alloc] initWithBytesNoCopy: pixels
                                                  length: bytesPerRow * height];
    O2ColorSpaceRef colorSpace = O2ColorSpaceCreateDeviceRGB();

    O2DataProvider *provider =
            O2DataProviderCreateWithCFData((CFDataRef) bitmap);
    O2BitmapInfo info =
            kO2BitmapByteOrder32Big | (index >= _firstAlpha ? kO2ImageAlphaPremultipliedLast
                                                          : kO2ImageAlphaNoneSkipLast);

    O2Image *result =
            [[O2Image alloc] initWithWidth: width
                                    height: height
                          bitsPerComponent: bitsPerComponent
                              bitsPerPixel: bitsPerPixel
                               bytesPerRow: bytesPerRow
                                colorSpace: colorSpace
                                bitmapInfo: info
                                   decoder: NULL
                                  provider: provider
                                    decode: NULL
                               interpolate: NO
                           renderingIntent: kO2RenderingIntentDefault];

    [colorSpace release];
    [provider release];
    [bitmap release];

    return result;
}

@end
