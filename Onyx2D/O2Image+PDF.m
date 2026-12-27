#import <Onyx2D/O2ColorSpace+PDF.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Image+PDF.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFStream.h>

#if defined(__APPLE__) && !defined(DARLING)
#else
#import <Onyx2D/O2Defines_zlib.h>
#endif

#if ZLIB_PRESENT
#import <zlib.h>
#endif

@implementation O2Image (PDF)

O2ColorRenderingIntent O2ImageRenderingIntentWithName(const char *name) {
    if (name == NULL)
        return kO2RenderingIntentDefault;

    if (strcmp(name, "AbsoluteColorimetric") == 0)
        return kO2RenderingIntentAbsoluteColorimetric;
    else if (strcmp(name, "RelativeColorimetric") == 0)
        return kO2RenderingIntentRelativeColorimetric;
    else if (strcmp(name, "Saturation") == 0)
        return kO2RenderingIntentSaturation;
    else if (strcmp(name, "Perceptual") == 0)
        return kO2RenderingIntentPerceptual;
    else
        return kO2RenderingIntentDefault; // unknown
}

const char *O2ImageNameWithIntent(O2ColorRenderingIntent intent) {
    switch (intent) {

    case kO2RenderingIntentAbsoluteColorimetric:
        return "AbsoluteColorimetric";

    case kO2RenderingIntentRelativeColorimetric:
        return "RelativeColorimetric";

    case kO2RenderingIntentSaturation:
        return "Saturation";

    default:
    case kO2RenderingIntentDefault:
    case kO2RenderingIntentPerceptual:
        return "Perceptual";
    }
}

- (O2PDFObject *) encodeReferenceWithContext: (O2PDFContext *) context {
    O2PDFStream *result = [O2PDFStream pdfStream];
    O2PDFDictionary *dictionary = [result dictionary];

    [dictionary setNameForKey: "Type" value: "XObject"];
    [dictionary setNameForKey: "Subtype" value: "Image"];
    [dictionary setIntegerForKey: "Width" value: _width];
    [dictionary setIntegerForKey: "Height" value: _height];
    if (_colorSpace != nil)
        [dictionary
                setObjectForKey: "ColorSpace"
                          value: [_colorSpace
                                         encodeReferenceWithContext: context]];
    [dictionary setIntegerForKey: "BitsPerComponent" value: _bitsPerComponent];
    [dictionary setNameForKey: "Intent"
                        value: O2ImageNameWithIntent(_renderingIntent)];
    [dictionary setBooleanForKey: "ImageMask" value: _isMask];
    if (_mask != nil) {
        O2PDFObject *mask = [_mask encodeReferenceWithContext: context];
        if (mask == nil)
            return nil;
        [dictionary setObjectForKey: "Mask" value: mask];
    }
    if (_decode != NULL)
        [dictionary
                setObjectForKey: "Decode"
                          value: [O2PDFArray
                                         pdfArrayWithNumbers: _decode
                                                       count: O2ColorSpaceGetNumberOfComponents(
                                                                      _colorSpace) *
                                                              2]];
    [dictionary setBooleanForKey: "Interpolate" value: _interpolate];

    if (O2ImageDecoderGetCompressionType(_decoder) == O2ImageCompressionJPEG) {
        // If the image is JPEG compressed, we can put the JPEG data in the PDF,
        // using a DCTDecode filter
        O2DataProviderRef dataProvider =
                O2ImageDecoderGetDataProvider(_decoder);
        CFDataRef dctData = O2DataProviderCopyData(dataProvider);

        [dictionary setNameForKey: "Filter" value: "DCTDecode"];

        [[result mutableData] appendData: (NSData *) dctData];
        CFRelease(dctData);
    } else {
        // A row too wide to count its bits, or to allocate, is refused.
        if (_bitsPerPixel != 0 && _width > (SIZE_MAX - 7) / _bitsPerPixel)
            return nil;
        size_t rowBytes = (_width * _bitsPerPixel + 7) / 8;
        // Each row is read from a copy: one the data does not hold stays zero, and the zeros after it take the reads
        // of three bytes from pixels that are narrower. calloc: NSMutableData raises for a row of 2 GiB or more.
        uint8_t *row = calloc(1, rowBytes + 4);
        if (row == NULL)
            return nil;
#define CHUNK 65536

        // Input buffer for image data
        uint8_t in[CHUNK + 3]; // CHUNK size + some additional room for rgb
        int idx = 0;

#if ZLIB_PRESENT
        // Put ZLIB compressed data in the PDF, using a DCTDecode filter
        [dictionary setNameForKey: "Filter" value: "FlateDecode"];

        // allocate deflate state
        NSUInteger have;
        z_stream strm;
        strm.zalloc = Z_NULL;
        strm.zfree = Z_NULL;
        strm.opaque = Z_NULL;

        deflateInit(&strm, 9);

        // Compressed output buffer
        uint8_t out[CHUNK + 3];
#else
        // No compression : out buffer = in buffer
        uint8_t *out = in;
#endif

        const uint8_t *bytes = [self directBytes];

        /* FIX, generate soft mask for alpha data
         [dictionary setObjectForKey:"SMask" value:[softMask
         encodeReferenceWithContext:context]];
         */

        // It would be nice if jpg data would stay jpg data (instead of an
        // uncompress stream), as it does with Quartz and CGImage

        // Export RGB bytes, without the alpha data, in the expected order
        // TODO : support non 32 bits pixels, respect the premultiplied state,
        // non-RGB pixels...
        int alphaInfo = _bitmapInfo & kO2BitmapAlphaInfoMask;
        BOOL hasAlpha = alphaInfo != kO2ImageAlphaNone;
        BOOL alphaFirst = alphaInfo == kO2ImageAlphaPremultipliedFirst ||
                          alphaInfo == kO2ImageAlphaFirst ||
                          alphaInfo == kO2ImageAlphaNoneSkipFirst;
        BOOL alphaLast = hasAlpha && (alphaFirst == NO);
        // The default byte order is component order (R before B), like the
        // 32-bit big-endian one.
        O2BitmapInfo byteOrder = _bitmapInfo & kO2BitmapByteOrderMask;
        BOOL littleEndian = byteOrder == kO2BitmapByteOrder16Little ||
                            byteOrder == kO2BitmapByteOrder32Little;
        BOOL bigEndian = littleEndian == NO;
        int bytesPerPixel = _bitsPerPixel / 8;
        // Pixels of one component alone are written as they are packed in the data, which is what the color space
        // and bits per component of the image dictionary say; gray with alpha loses the alpha. Others become RGB.
        BOOL oneComponent = _colorSpace != nil && O2ColorSpaceGetNumberOfComponents(_colorSpace) == 1;
        BOOL packed = oneComponent && _bitsPerPixel == _bitsPerComponent && _bitsPerComponent <= 16;
        BOOL grayPixels = oneComponent && _bitsPerComponent == 8 && bytesPerPixel >= 1;
        // PDF samples are big-endian
        int swap = packed && _bitsPerComponent == 16 && littleEndian;
        size_t count = packed ? rowBytes : _width;
        for (size_t i = 0; i < _height; i++) {
            // The last row need not be padded to bytesPerRow. Divided, so that the product below cannot wrap.
            if (rowBytes <= _directLength && (i == 0 || _bytesPerRow <= (_directLength - rowBytes) / i))
                memcpy(row, bytes + i * _bytesPerRow, rowBytes);
            else
                memset(row, 0, rowBytes);
            const uint8_t *linePtr = row;
            for (size_t j = 0; j < count; j++, linePtr += bytesPerPixel) {
                const uint8_t *pixelPtr = linePtr;
                /*
                 AlphaFirst => The Alpha channel is next to the Red channel
                 (ARGB and BGRA are both Alpha First formats)
                 AlphaLast => The Alpha channel is next to the Blue channel
                 (RGBA and ABGR are both Alpha Last formats)

                 LittleEndian => Blue comes before Red
                 (BGRA and ABGR are Little endian formats)
                 BigEndian => Red comes before Blue
                 (ARGB and RGBA are Big endian formats).
                 */
                uint8_t r = 0, g = 0, b = 0;
                if ((alphaFirst && bigEndian) || (alphaLast && littleEndian)) {
                    // Skip the alpha
                    ++pixelPtr;
                }
                if (packed) {
                    in[idx++] = row[j ^ swap];
                } else if (grayPixels) {
                    in[idx++] = *pixelPtr;
                } else if (bigEndian) {
                    r = *pixelPtr++;
                    g = *pixelPtr++;
                    b = *pixelPtr++;
                } else {
                    b = *pixelPtr++;
                    g = *pixelPtr++;
                    r = *pixelPtr++;
                }
                if (!packed && !grayPixels) {
                    in[idx++] = r;
                    in[idx++] = g;
                    in[idx++] = b;
                }
                BOOL flush =
                        (i == _height - 1 && j == count - 1) || (idx > CHUNK);
                if (flush) {
#if ZLIB_PRESENT
                    strm.avail_in = idx;
                    // not in flush: Z_FINISH does not fit in a BOOL that is a bool
                    int mode = (i == _height - 1 && j == count - 1) ? Z_FINISH : Z_NO_FLUSH;
                    strm.next_in = in;

                    // run deflate() on input until the output buffer is not
                    // full
                    do {
                        strm.avail_out = idx;
                        strm.next_out = out;
                        deflate(&strm, mode);
                        have = idx - strm.avail_out;
                        [[result mutableData] appendBytes: out length: have];
                    } while (strm.avail_out == 0);
#else
                    [[result mutableData] appendBytes: out length: idx];
#endif
                    idx = 0;
                }
            }
        }
#if ZLIB_PRESENT
        deflateEnd(&strm);
#endif
        free(row);
    }
    return [context encodeIndirectPDFObject: result];
}

// Rewrites samples as 8-bit ones with the Decode array applied (PDF 32000-1 8.9.5.2): a component
// becomes 0...255 of its range, an index of an indexed space an entry of its table.
static NSData *unpackSamples(NSData *data, size_t width, size_t height, size_t components,
                             size_t bits, size_t bytesPerRow, const O2Float *decode,
                             BOOL indexed)
{
    NSMutableData *result = [NSMutableData dataWithLength: width * height * components];
    uint8_t *out = [result mutableBytes];
    double max = (1u << bits) - 1;

    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = (const uint8_t *) [data bytes] + y * bytesPerRow;

        for (size_t i = 0; i < width * components; i++) {
            unsigned sample;

            if (bits == 16)
                sample = row[2 * i] << 8 | row[2 * i + 1];
            else
                sample = (row[i * bits / 8] >> (8 - bits - i * bits % 8)) & (unsigned) max;

            double low = decode != NULL ? decode[2 * (i % components)] : 0;
            double high = decode != NULL ? decode[2 * (i % components) + 1] : (indexed ? max : 1);
            double value = (low + sample * (high - low) / max) * (indexed ? 1 : 255) + 0.5;

            *out++ = value > 0 ? (value < 255 ? (uint8_t) value : 255) : 0;
        }
    }
    return result;
}

static BOOL hasDCTFilter(O2PDFDictionary *dictionary) {
    O2PDFArray *filters;
    const char *name;

    if ([dictionary getNameForKey: "Filter" value: &name])
        return strcmp(name, "DCTDecode") == 0;
    if ([dictionary getArrayForKey: "Filter" value: &filters])
        return [filters getNameAtIndex: [filters count] - 1 value: &name] &&
               strcmp(name, "DCTDecode") == 0;
    return NO;
}

+ (O2Image *) imageWithPDFObject: (O2PDFObject *) object {
    O2PDFStream *stream = (O2PDFStream *) object;
    O2PDFDictionary *dictionary = [stream dictionary];
    O2PDFInteger width;
    O2PDFInteger height;
    O2PDFObject *colorSpaceObject = NULL;
    O2PDFInteger bitsPerComponent;
    const char *intent;
    O2PDFBoolean isImageMask = NO;
    O2PDFObject *imageMaskObject = NULL;
    O2ColorSpaceRef colorSpace = NULL;
    int componentsPerPixel;
    O2PDFArray *decodeArray;
    O2Float *decode = NULL;
    BOOL interpolate;
    O2PDFStream *softMaskStream = nil;
    O2Image *softMask = NULL;

    if (![dictionary getIntegerForKey: "Width" value: &width]) {
        O2PDFError(__FILE__, __LINE__, @"Image has no Width");
        return NULL;
    }
    if (![dictionary getIntegerForKey: "Height" value: &height]) {
        O2PDFError(__FILE__, __LINE__, @"Image has no Height");
        return NULL;
    }

    if (![dictionary getIntegerForKey: "BitsPerComponent"
                                value: &bitsPerComponent]) {
        O2PDFError(__FILE__, __LINE__, @"Image has no BitsPerComponent");
        return NULL;
    }

    if (![dictionary getNameForKey: "Intent" value: &intent])
        intent = NULL;

    [dictionary getBooleanForKey: "ImageMask" value: &isImageMask];

    if (isImageMask)
        O2PDFFix(__FILE__, __LINE__, @"ImageMask present");

    if ([dictionary getObjectForKey: "Mask" value: &imageMaskObject]) {
        O2PDFFix(__FILE__, __LINE__, @"Mask present");
    }

    if ([dictionary getObjectForKey: "ColorSpace" value: &colorSpaceObject]) {
        if ((colorSpace = [O2ColorSpace
                     createColorSpaceFromPDFObject: colorSpaceObject]) ==
            NULL) {
            O2PDFError(__FILE__, __LINE__, @"Unable to create ColorSpace %@",
                       colorSpaceObject);
            return NULL;
        }
    }

    if (!isImageMask && colorSpace == NULL) {
        O2PDFError(__FILE__, __LINE__, @"Image has no ColorSpace %@",
                   dictionary);
        return NULL;
    }

    if (colorSpace == NULL)
        componentsPerPixel = 1;
    else
        componentsPerPixel = O2ColorSpaceGetNumberOfComponents(colorSpace);

    if (![dictionary getArrayForKey: "Decode" value: &decodeArray])
        decode = NULL;
    else {
        NSUInteger count;

        if (![decodeArray getNumbers: &decode count: &count]) {
            O2PDFError(__FILE__, __LINE__, @"Unable to read decode array %@",
                       decodeArray);
            return NULL;
        }

        if (count != componentsPerPixel * 2) {
            O2PDFError(__FILE__, __LINE__,
                       @"Invalid decode array, count=%d, should be %d", count,
                       componentsPerPixel * 2);
            return NULL;
        }
    }

    if (![dictionary getBooleanForKey: "Interpolate" value: &interpolate])
        interpolate = NO;

    if ([dictionary getStreamForKey: "SMask" value: &softMaskStream]) {
        softMask = [self imageWithPDFObject: softMaskStream];
    }

    NSData *data = [stream data];
    NSUInteger length = [data length];
    // The sizes are the file's: nothing is computed from them before they are bounded, and rows
    // are counted by division, so that nothing wraps.
    BOOL valid = width > 0 && height > 0 && (uint64_t) width <= (uint64_t) length * 8 &&
                 componentsPerPixel > 0 && componentsPerPixel <= 32 &&
                 (bitsPerComponent == 1 || bitsPerComponent == 2 || bitsPerComponent == 4 ||
                  bitsPerComponent == 8 || bitsPerComponent == 16);
    uint64_t rowBytes = valid ? ((uint64_t) width * componentsPerPixel * bitsPerComponent + 7) / 8 : 0;
    size_t bytesPerRow = [stream bytesPerRow] != 0 ? [stream bytesPerRow] : (size_t) rowBytes;

    valid = valid && rowBytes <= length && bytesPerRow >= rowBytes &&
            (uint64_t) height <= 2 * (uint64_t) length / bytesPerRow &&
            (uint64_t) width * componentsPerPixel * height <= NSIntegerMax;
    if (valid && (uint64_t) height > length / bytesPerRow) {
        // At least half of the samples are there: the rest are zeros.
        NSMutableData *filled = [[data mutableCopy] autorelease];
        [filled setLength: (NSUInteger) height * bytesPerRow];
        data = filled;
        length = [filled length];
    }
    if (!valid) {
        O2PDFError(__FILE__, __LINE__, @"Image data does not hold half of its %ld x %ld samples", (long) width, (long) height);
        if (decode != NULL)
            NSZoneFree(NULL, decode);
        O2ColorSpaceRelease(colorSpace);
        [softMask release];
        return NULL;
    }
    int bitsPerPixel = componentsPerPixel * bitsPerComponent;
    O2BitmapInfo bitmapInfo = 0;
    BOOL dct = hasDCTFilter(dictionary);

    // The DCT (JPEG) decoder always returns 8-bit RGBA (4 bytes per pixel), while the
    // image samples are what /ColorSpace says: 3 bytes for DeviceRGB, 1 for DeviceGray.
    // Repack them, otherwise every row is read with the wrong pixel stride.
    if (bitsPerComponent == 8 && (componentsPerPixel == 1 || componentsPerPixel == 3) &&
        bytesPerRow == (uint64_t) width * 4 && (uint64_t) height <= length / bytesPerRow) {
        size_t packedRow = width * componentsPerPixel;
        NSMutableData *packed = [NSMutableData dataWithLength: height * packedRow];
        const unsigned char *src = [data bytes];
        unsigned char *dst = [packed mutableBytes];

        for (O2PDFInteger y = 0; y < height; y++)
            for (O2PDFInteger x = 0; x < width; x++)
                for (int c = 0; c < componentsPerPixel; c++)
                    dst[y * packedRow + x * componentsPerPixel + c] =
                            src[y * bytesPerRow + x * 4 + c];
        data = packed;
        bytesPerRow = packedRow;
    }
    // Four components are different: the decoder has already converted them to RGB, taking the
    // samples for inverted ones (Adobe's, which an image says with Decode [1 0 1 0 1 0 1 0]).
    if (dct && componentsPerPixel == 4 && bitsPerComponent == 8 && bytesPerRow == (uint64_t) width * 4) {
        O2ColorSpaceRelease(colorSpace);
        colorSpace = O2ColorSpaceCreateDeviceRGB();
        componentsPerPixel = 3;
        bitmapInfo = kO2ImageAlphaNoneSkipLast | kO2BitmapByteOrder32Big;
        if (decode != NULL)
            NSZoneFree(NULL, decode);
        decode = NULL;
    }
    O2DataProvider *provider;
    O2Image *image = NULL;

    //     NSLog(@"width=%d,height=%d,bpc=%d,bpp=%d,bpr=%d,cpp=%d",width,height,bitsPerComponent,bitsPerPixel,bytesPerRow,componentsPerPixel);

    // The renderer reads samples as they are stored, so a Decode array that changes them is
    // applied here, and so are the packed samples it cannot read.
    BOOL indexed = colorSpace != NULL && O2ColorSpaceGetModel(colorSpace) == kO2ColorSpaceModelIndexed;
    BOOL remap = bitsPerComponent < 8 && (indexed || componentsPerPixel > 1);

    if (decode != NULL) {
        O2Float high = indexed ? (1 << bitsPerComponent) - 1 : 1;

        for (int i = 0; i < componentsPerPixel; i++)
            if (decode[2 * i] != 0 || decode[2 * i + 1] != high)
                remap = YES;
    }
    if (remap) {
        data = unpackSamples(data, width, height, componentsPerPixel, bitsPerComponent,
                             bytesPerRow, decode, indexed);
        bitsPerComponent = 8;
        bitsPerPixel = componentsPerPixel * 8;
        bytesPerRow = width * componentsPerPixel;
        if (decode != NULL)
            NSZoneFree(NULL, decode);
        decode = NULL;
    }

    provider = O2DataProviderCreateWithCFData((CFDataRef) data);
    if (isImageMask) {
        image = [[O2Image alloc] initMaskWithWidth: width
                                            height: height
                                  bitsPerComponent: bitsPerComponent
                                      bitsPerPixel: bitsPerPixel
                                       bytesPerRow: bytesPerRow
                                          provider: provider
                                            decode: decode
                                       interpolate: interpolate];
    } else {
        image = [[O2Image alloc]
                   initWithWidth: width
                          height: height
                bitsPerComponent: bitsPerComponent
                    bitsPerPixel: bitsPerPixel
                     bytesPerRow: bytesPerRow
                      colorSpace: colorSpace
                      bitmapInfo: bitmapInfo
                         decoder: NULL
                        provider: provider
                          decode: decode
                     interpolate: interpolate
                 renderingIntent: O2ImageRenderingIntentWithName(intent)];

        if (softMask != NULL)
            [image setMask: softMask];
    }

    if (decode != NULL)
        NSZoneFree(NULL, decode);

    O2DataProviderRelease(provider);
    O2ColorSpaceRelease(colorSpace);

    return image;
}

@end
