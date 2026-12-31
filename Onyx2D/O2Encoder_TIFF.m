#import <Onyx2D/O2Decoder_TIFF.h>
#import <Onyx2D/O2Encoder_TIFF.h>
#import <Onyx2D/O2ImageMetadata.h>

O2TIFFEncoderRef O2TIFFEncoderCreate(O2DataConsumerRef consumer) {
    O2TIFFEncoderRef self = NSZoneCalloc(NULL, 1, sizeof(struct O2TIFFEncoder));
    self->_bigEndian = YES;
    self->_consumerOffset = 0;
    self->_consumerPosition = 0;
    self->_bufferCapacity = 0;
    self->_bufferCount = 0;
    self->_mutableBytes = NULL;
    self->_consumer = (id) CFRetain(consumer);
    return self;
}

void O2TIFFEncoderDealloc(O2TIFFEncoderRef self) {
    if (self->_mutableBytes != NULL)
        NSZoneFree(NULL, self->_mutableBytes);
    if (self->_consumer != NULL)
        CFRelease(self->_consumer);
    NSZoneFree(NULL, self);
}

static void beginBuffering(O2TIFFEncoderRef self) {
    self->_bufferCapacity = 256;
    self->_bufferCount = 0;
    self->_mutableBytes = NSZoneMalloc(NULL, self->_bufferCapacity);
}

static void endBuffering(O2TIFFEncoderRef self) {
    O2DataConsumerPutBytes(self->_consumer, self->_mutableBytes,
                           self->_bufferCount);

    NSZoneFree(NULL, self->_mutableBytes);
    self->_mutableBytes = NULL;
    self->_consumerOffset += self->_bufferCount;
}

static uint32_t currentPosition(O2TIFFEncoderRef self) {
    return self->_consumerPosition;
}

static void ensureByteCount(O2TIFFEncoderRef self, size_t count) {
    if (self->_bufferCount + count > self->_bufferCapacity) {
        while (self->_bufferCount + count > self->_bufferCapacity)
            self->_bufferCapacity *= 2;

        self->_mutableBytes =
                NSZoneRealloc(NULL, self->_mutableBytes, self->_bufferCapacity);
    }
}

static void putBytes(O2TIFFEncoderRef self, const uint8_t *values, uint32_t count) {
    ensureByteCount(self, count);
    memcpy(self->_mutableBytes + self->_bufferCount, values, count);
    self->_bufferCount += count;
    self->_consumerPosition += count;
}

static void putUnsigned8(O2TIFFEncoderRef self, uint8_t value) {
    putBytes(self, &value, 1);
}

static void putUnsigned16(O2TIFFEncoderRef self, uint16_t value) {
    uint8_t bytes[2] = { value >> 8, value };
    putBytes(self, bytes, 2);
}

static void putUnsigned32(O2TIFFEncoderRef self, uint32_t value) {
    uint8_t bytes[4] = { value >> 24, value >> 16, value >> 8, value };
    putBytes(self, bytes, 4);
}

void O2TIFFEncoderBegin(O2TIFFEncoderRef self) {
    beginBuffering(self);
    if (self->_bigEndian) {
        putUnsigned8(self, 'M');
        putUnsigned8(self, 'M');
    } else {
        putUnsigned8(self, 'I');
        putUnsigned8(self, 'I');
    }
    putUnsigned16(self, 42);
    endBuffering(self);
}

void pack_argb8u_as_rgb8u(O2argb8u *imageRow, size_t width, uint8_t *tiffRow) {
    int i, byteIndex = 0;

    for (i = 0; i < width; i++) {
        O2argb8u pixel = imageRow[i];
        tiffRow[byteIndex++] = pixel.r;
        tiffRow[byteIndex++] = pixel.g;
        tiffRow[byteIndex++] = pixel.b;
    }
}

void pack_argb8u_as_rgba8u(O2argb8u *imageRow, size_t width, uint8_t *tiffRow) {
    int i, byteIndex = 0;

    for (i = 0; i < width; i++) {
        O2argb8u pixel = imageRow[i];
        tiffRow[byteIndex++] = pixel.r;
        tiffRow[byteIndex++] = pixel.g;
        tiffRow[byteIndex++] = pixel.b;
        tiffRow[byteIndex++] = pixel.a;
    }
}

static O2TIFFEntry *dimensionEntry(uint16_t tag, uint32_t value) {
    if (value <= 0xFFFF)
        return [O2TIFFEntry shortEntryWithTag: tag value: value];
    return [O2TIFFEntry longsEntryWithTag: tag values: &value count: 1];
}

void O2TIFFEncoderWriteImage(O2TIFFEncoderRef self, O2ImageRef image,
                             CFDictionaryRef properties, bool lastImage)
{
    size_t imageWidth = O2ImageGetWidth(image);
    size_t imageHeight = O2ImageGetHeight(image);
    O2ImageAlphaInfo imageAlphaInfo = O2ImageGetAlphaInfo(image);
    // FIX, needs to premultiply
    bool imageHasAlpha = (imageAlphaInfo == kO2ImageAlphaPremultipliedLast ||
                          imageAlphaInfo == kO2ImageAlphaPremultipliedFirst ||
                          imageAlphaInfo == kO2ImageAlphaLast ||
                          imageAlphaInfo == kO2ImageAlphaFirst);

    int tiffBitsPerComponent = 8;
    int tiffSamplesPerPixel = imageHasAlpha ? 4 : 3;
    int tiffBitsPerPixel = tiffBitsPerComponent * tiffSamplesPerPixel;
    int tiffBytesPerRow = (tiffBitsPerPixel * imageWidth) / 8;

    size_t tiffPixelByteCount = imageHeight * tiffBytesPerRow;

    uint32_t idealStripSize =
            MAX(8192, tiffBytesPerRow); // 8k recommended by spec.
    uint32_t rowsPerStrip = (idealStripSize / tiffBytesPerRow);
    uint32_t stripSize = rowsPerStrip * tiffBytesPerRow;
    uint32_t stripCount = (tiffPixelByteCount + (stripSize - 1)) / stripSize;
    uint32_t stripOffsets[stripCount];
    uint32_t stripByteCounts[stripCount];
    O2argb8u imageRowBuffer[imageWidth];
    O2argb8u *imageRow;
    uint8_t tiffRowBuffer[tiffBytesPerRow];

    int strip, y = 0;

    for (strip = 0; strip < stripCount; strip++) {
        stripOffsets[strip] = 0;
        stripByteCounts[strip] =
                MIN(rowsPerStrip, imageHeight - (strip * rowsPerStrip)) * tiffBytesPerRow;
    }

    beginBuffering(self);

    // The first image's IFD is reached from the offset word of the file header; the IFD of a later
    // image is reached from the previous IFD's next-IFD offset, which points right here.
    if (!self->_wroteFirstImage)
        putUnsigned32(self, currentPosition(self) + 4);
    self->_wroteFirstImage = true;

    NSDictionary *dictionary = (NSDictionary *) properties;
    NSMutableArray *entries = O2ImageMetadataEntries(dictionary, imageWidth, imageHeight, NO);
    // Without an orientation of its own the image is upright, and the file says so
    BOOL oriented = NO;
    for (O2TIFFEntry *entry in entries)
        oriented = oriented || entry->_tag == NSTIFFTagOrientation;
    if (!oriented)
        [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagOrientation value: 1]];
    [entries addObject: dimensionEntry(NSTIFFTagImageWidth, imageWidth)];
    [entries addObject: dimensionEntry(NSTIFFTagImageLength, imageHeight)];

    NSMutableData *bps = [NSMutableData data];
    for (int sample = 0; sample < tiffSamplesPerPixel; sample++)
        [bps appendBytes: "\0\10" length: 2];
    [entries addObject: [O2TIFFEntry entryWithTag: NSTIFFTagBitsPerSample
                                             type: NSTIFFTypeSHORT
                                            count: tiffSamplesPerPixel
                                            value: bps]];
    [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagCompression value: NSTIFFCompression_none]];
    if (imageHasAlpha)
        [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagExtraSamples
                                                     value: NSTIFFExtraSamples_associatedAlpha]];
    [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagPhotometricInterpretation
                                                 value: NSTIFFPhotometricInterpretationRGB]];
    [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagSamplesPerPixel value: tiffSamplesPerPixel]];
    [entries addObject: [O2TIFFEntry longsEntryWithTag: NSTIFFTagRowsPerStrip values: &rowsPerStrip count: 1]];
    [entries addObject: [O2TIFFEntry longsEntryWithTag: NSTIFFTagStripByteCounts
                                                values: stripByteCounts
                                                 count: stripCount]];

    // The resolution says how many pixels make a point: 72 for an image of one pixel per point
    double xResolution = 72.0, yResolution = 72.0;
    uint16_t resolutionUnit = NSTIFFResolutionUnit_inch;
    O2ImageMetadataResolution(dictionary, NO, &xResolution, &yResolution, &resolutionUnit);
    [entries addObject: [O2TIFFEntry rationalEntryWithTag: NSTIFFTagXResolution value: xResolution]];
    [entries addObject: [O2TIFFEntry rationalEntryWithTag: NSTIFFTagYResolution value: yResolution]];
    [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagResolutionUnit value: resolutionUnit]];

    // The directory's length does not depend on the offsets in it, so it is
    // made once to learn where the strips begin.
    O2TIFFEntry *offsetsEntry = [O2TIFFEntry longsEntryWithTag: NSTIFFTagStripOffsets
                                                        values: stripOffsets
                                                         count: stripCount];
    [entries addObject: offsetsEntry];
    uint32_t directoryOffset = currentPosition(self);
    uint32_t pixelsOffset = directoryOffset + [O2TIFFDirectoryData(entries, directoryOffset, 0) length];

    for (strip = 0; strip < stripCount; strip++)
        stripOffsets[strip] = pixelsOffset + strip * stripSize;
    [entries removeObject: offsetsEntry];
    [entries addObject: [O2TIFFEntry longsEntryWithTag: NSTIFFTagStripOffsets
                                                values: stripOffsets
                                                 count: stripCount]];

    // A following directory begins on a word boundary
    size_t pad = tiffPixelByteCount & 1;
    NSData *directory = O2TIFFDirectoryData(entries, directoryOffset,
                                            lastImage ? 0 : pixelsOffset + tiffPixelByteCount + pad);
    putBytes(self, [directory bytes], [directory length]);

    for (strip = 0; strip < stripCount; strip++) {
        int row, rowCount = stripByteCounts[strip] / tiffBytesPerRow;

        for (row = 0; row < rowCount; row++, y++) {

            imageRow = image->_read_argb8u(image, 0, y, imageRowBuffer,
                                           imageWidth);
            if (imageRow == NULL)
                imageRow = imageRowBuffer;

            if (imageHasAlpha)
                pack_argb8u_as_rgba8u(imageRow, imageWidth, tiffRowBuffer);
            else
                pack_argb8u_as_rgb8u(imageRow, imageWidth, tiffRowBuffer);

            putBytes(self, tiffRowBuffer, tiffBytesPerRow);
        };
    }
    if (pad)
        putUnsigned8(self, 0);

    endBuffering(self);
}

void O2TIFFEncoderEnd(O2TIFFEncoderRef self) {
}
