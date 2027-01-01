#import <Onyx2D/O2Encoder_JPG.h>
#import <Onyx2D/O2ImageDestination.h>
#import <Onyx2D/O2ImageMetadata.h>

#ifdef LIBJPEG_PRESENT
#import <jpeglib.h>

O2JPGEncoderRef O2JPGEncoderCreate(O2DataConsumerRef consumer) {
    O2JPGEncoderRef self = NSZoneCalloc(NULL, 1, sizeof(struct O2JPGEncoder));
    self->_consumer = (id) CFRetain(consumer);
    return self;
}

void O2JPGEncoderDealloc(O2JPGEncoderRef self) {
    if (self->_consumer != NULL)
        CFRelease(self->_consumer);
    NSZoneFree(NULL, self);
}

void O2JPGEncoderWriteImage(O2JPGEncoderRef self, O2ImageRef image,
                            CFDictionaryRef props)
{
    NSDictionary *properties = (NSDictionary *) props;

    unsigned long length = 0;
    size_t width = O2ImageGetWidth(image);
    size_t height = O2ImageGetHeight(image);

    if (width == 0 || height == 0 || width > JPEG_MAX_DIMENSION || height > JPEG_MAX_DIMENSION)
        return;

    O2ColorSpaceRef space = O2ImageGetColorSpace(image);
    int channels = space != NULL && O2ColorSpaceGetModel(space) == kO2ColorSpaceModelMonochrome ? 1 : 3;
    O2argb8u *span = calloc(width, sizeof(*span));
    uint8_t *rowBuffer = malloc(width * channels);
    if (span == NULL || rowBuffer == NULL) {
        free(span);
        free(rowBuffer);
        return;
    }
    uint8_t *outbuffer = NULL;

    struct jpeg_compress_struct cinfo = {0};
    struct jpeg_error_mgr jerr;

    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    jpeg_mem_dest(&cinfo, &outbuffer, &length);

    cinfo.image_width = width;
    cinfo.image_height = height;
    cinfo.input_components = channels;
    cinfo.in_color_space = channels == 1 ? JCS_GRAYSCALE : JCS_RGB;

    jpeg_set_defaults(&cinfo);

    NSNumber *dpi =
            [properties objectForKey: (NSString *) kO2ImageDestinationDPI];
    if (dpi) {
        int dpiValue = [dpi intValue];
        // Density units 0 (aspect ratio only), as macOS writes them next to
        // the dots per inch values.
        cinfo.density_unit = 0;
        cinfo.X_density = dpiValue; /* Horizontal pixel density */
        cinfo.Y_density = dpiValue; /* Vertical pixel density */
    }

    double xResolution, yResolution;
    uint16_t unit;
    if (O2ImageMetadataResolution(properties, YES, &xResolution, &yResolution, &unit) &&
        xResolution < 65535 && yResolution < 65535) {
        cinfo.density_unit = 0;
        cinfo.X_density = xResolution + 0.5;
        cinfo.Y_density = yResolution + 0.5;
    }

    NSNumber *compression = [properties
            objectForKey: (NSString *)
                                  kO2ImageDestinationLossyCompressionQuality];
    BOOL maximumQuality = NO;
    if (compression) {
        float factor = [compression floatValue];
        jpeg_set_quality(&cinfo, 100 * factor, TRUE);
        maximumQuality = factor >= 1.0f;
    }
    if (maximumQuality) {
        // Quality 1.0 keeps full-resolution chroma (4:4:4) and uses the
        // accurate DCT, so that the result stays close to the source.
        cinfo.comp_info[0].h_samp_factor = 1;
        cinfo.comp_info[0].v_samp_factor = 1;
        cinfo.dct_method = JDCT_ISLOW;
    } else {
        cinfo.dct_method = JDCT_FASTEST;
    }

    jpeg_start_compress(&cinfo, TRUE);

    // Exif goes in an APP1 segment (Exif 2.3, section 4.7.2), which holds 65533 bytes
    NSData *exif = O2ImageMetadataExifData(properties, width, height);
    if (exif != nil && [exif length] <= 65533 - 6) {
        NSMutableData *segment = [NSMutableData dataWithBytes: "Exif\0\0" length: 6];
        [segment appendData: exif];
        jpeg_write_marker(&cinfo, JPEG_APP0 + 1, [segment bytes], [segment length]);
    }

    while (cinfo.next_scanline < cinfo.image_height) {
        O2argb8u *pixels = O2Image_read_argb8u(image, 0, cinfo.next_scanline, span, width);
        if (pixels == NULL)
            pixels = span;
        if (channels == 1) {
            for (size_t x = 0; x < width; x++)
                rowBuffer[x] = pixels[x].r;
        } else {
            for (size_t x = 0; x < width; x++) {
                rowBuffer[x * 3] = pixels[x].r;
                rowBuffer[x * 3 + 1] = pixels[x].g;
                rowBuffer[x * 3 + 2] = pixels[x].b;
            }
        }
        JSAMPROW row = rowBuffer;
        jpeg_write_scanlines(&cinfo, &row, 1);
    }
    free(rowBuffer);
    free(span);

    jpeg_finish_compress(&cinfo);

    O2DataConsumerPutBytes(self->_consumer, outbuffer, length);

    jpeg_destroy_compress(&cinfo);

    // A libjpeg built as Mach-O (DARLING_NATIVE_MACHO) uses our own malloc; the host's ELF one needs the host's free.
#if !defined(DARLING) || defined(DARLING_NATIVE_MACHO)
    free(outbuffer);
#else
#include <elfcalls.h>
    extern const struct elf_calls *_elfcalls;
    void (*elf_free)(void *);
    *((void **) (&elf_free)) = ELFCALLS_SIGN(ELFCALL(_elfcalls, dlsym_fatal)(NULL, "free"));

    elf_free(outbuffer);
#endif
}

#endif
