#import <Onyx2D/O2Decoder_TIFF.h>
#import <Onyx2D/O2Encoder_TIFF.h>
#import <Onyx2D/O2EncoderPixels.h>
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
    if (!self->_failed && O2DataConsumerPutBytes(self->_consumer, self->_mutableBytes,
                                                 self->_bufferCount) != self->_bufferCount)
        self->_failed = true;

    NSZoneFree(NULL, self->_mutableBytes);
    self->_mutableBytes = NULL;
    self->_consumerOffset += self->_bufferCount;
}

static uint32_t currentPosition(O2TIFFEncoderRef self) {
    return self->_consumerPosition;
}

static void putBytes(O2TIFFEncoderRef self, const uint8_t *values, uint32_t count) {
    if (self->_failed || count > UINT32_MAX - self->_consumerPosition) {
        self->_failed = true;
        return;
    }
    size_t needed = self->_bufferCount + count;
    if (self->_mutableBytes == NULL || needed > self->_bufferCapacity) {
        uint8_t *bytes = NSZoneRealloc(NULL, self->_mutableBytes, needed);
        if (bytes == NULL) {
            self->_failed = true;
            return;
        }
        self->_mutableBytes = bytes;
        self->_bufferCapacity = needed;
    }
    memcpy(self->_mutableBytes + self->_bufferCount, values, count);
    self->_bufferCount = needed;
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
    O2EncoderSamples samples;
    if (self->_failed)
        return;
    if (imageWidth > UINT32_MAX || imageHeight > UINT32_MAX ||
        !O2ImageCopyEncoderSamples(image, 16, true, &samples)) {
        self->_failed = true;
        return;
    }

    size_t tiffBytesPerRow = samples.rowBytes;
    size_t tiffPixelByteCount = imageHeight * tiffBytesPerRow;
    if (tiffPixelByteCount > UINT32_MAX - self->_consumerPosition) {
        NSZoneFree(NULL, samples.bytes);
        self->_failed = true;
        return;
    }
    uint32_t rowsPerStrip = MAX(8192, tiffBytesPerRow) / tiffBytesPerRow;
    uint32_t stripSize = rowsPerStrip * tiffBytesPerRow;
    uint32_t stripCount = (imageHeight - 1) / rowsPerStrip + 1;
    uint32_t *stripOffsets = NSZoneCalloc(NULL, stripCount, sizeof(uint32_t));
    uint32_t *stripByteCounts = NSZoneCalloc(NULL, stripCount, sizeof(uint32_t));
    if (stripOffsets == NULL || stripByteCounts == NULL) {
        NSZoneFree(NULL, stripOffsets);
        NSZoneFree(NULL, stripByteCounts);
        NSZoneFree(NULL, samples.bytes);
        self->_failed = true;
        return;
    }
    for (uint32_t strip = 0; strip < stripCount; strip++)
        stripByteCounts[strip] = MIN(rowsPerStrip, imageHeight - (strip * rowsPerStrip)) * tiffBytesPerRow;
    unsigned tiffSamplesPerPixel = samples.colors + samples.hasAlpha;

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
    for (NSUInteger i = 0; i < [entries count]; i++) {
        O2TIFFEntry *entry = [entries objectAtIndex: i];
        oriented = oriented || entry->_tag == NSTIFFTagOrientation;
    }
    if (!oriented)
        [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagOrientation value: 1]];
    [entries addObject: dimensionEntry(NSTIFFTagImageWidth, imageWidth)];
    [entries addObject: dimensionEntry(NSTIFFTagImageLength, imageHeight)];

    NSMutableData *bps = [NSMutableData data];
    uint8_t sampleDepth[] = {0, samples.depth};
    for (unsigned sample = 0; sample < tiffSamplesPerPixel; sample++)
        [bps appendBytes: sampleDepth length: 2];
    [entries addObject: [O2TIFFEntry entryWithTag: NSTIFFTagBitsPerSample
                                             type: NSTIFFTypeSHORT
                                            count: tiffSamplesPerPixel
                                            value: bps]];
    [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagCompression value: NSTIFFCompression_none]];
    if (samples.hasAlpha)
        [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagExtraSamples
                                                     value: samples.premultiplied ? NSTIFFExtraSamples_associatedAlpha
                                                                               : NSTIFFExtraSamples_unassociatedAlpha]];
    [entries addObject: [O2TIFFEntry shortEntryWithTag: NSTIFFTagPhotometricInterpretation
                                                 value: samples.colors == 1 ? NSTIFFPhotometricInterpretationBlackIsZero
                                                                           : NSTIFFPhotometricInterpretationRGB]];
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
    size_t directoryLength = [O2TIFFDirectoryData(entries, directoryOffset, 0) length];
    size_t pad = tiffPixelByteCount & 1;
    if (directoryLength > UINT32_MAX - directoryOffset ||
        tiffPixelByteCount > UINT32_MAX - directoryOffset - directoryLength ||
        pad > UINT32_MAX - directoryOffset - directoryLength - tiffPixelByteCount) {
        self->_failed = true;
        endBuffering(self);
        goto done;
    }
    uint32_t pixelsOffset = directoryOffset + directoryLength;

    for (uint32_t strip = 0; strip < stripCount; strip++)
        stripOffsets[strip] = pixelsOffset + strip * stripSize;
    [entries removeObject: offsetsEntry];
    [entries addObject: [O2TIFFEntry longsEntryWithTag: NSTIFFTagStripOffsets
                                                values: stripOffsets
                                                 count: stripCount]];

    // A following directory begins on a word boundary.
    NSData *directory = O2TIFFDirectoryData(entries, directoryOffset,
                                            lastImage ? 0 : pixelsOffset + tiffPixelByteCount + pad);
    putBytes(self, [directory bytes], [directory length]);
    endBuffering(self);
    if (!self->_failed && O2DataConsumerPutBytes(self->_consumer, samples.bytes, tiffPixelByteCount) != tiffPixelByteCount)
        self->_failed = true;
    if (!self->_failed && pad && O2DataConsumerPutBytes(self->_consumer, "\0", 1) != 1)
        self->_failed = true;
    self->_consumerPosition += tiffPixelByteCount + pad;
    self->_consumerOffset += tiffPixelByteCount + pad;

done:
    NSZoneFree(NULL, stripOffsets);
    NSZoneFree(NULL, stripByteCounts);
    NSZoneFree(NULL, samples.bytes);
}

void O2TIFFEncoderEnd(O2TIFFEncoderRef self) {
}
