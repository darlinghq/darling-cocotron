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

static void pack_argb8u_as_rgb8u(O2argb8u *imageRow, size_t width,
                                 uint8_t *rowbuffer)
{
    while (width--) {
        O2argb8u pixel = *imageRow++;
        *rowbuffer++ = pixel.r;
        *rowbuffer++ = pixel.g;
        *rowbuffer++ = pixel.b;
    }
}
void O2JPGEncoderWriteImage(O2JPGEncoderRef self, O2ImageRef image,
                            CFDictionaryRef props)
{
    NSDictionary *properties = (NSDictionary *) props;

    unsigned long length = 0;
    size_t width = O2ImageGetWidth(image);
    size_t height = O2ImageGetHeight(image);

    uint8_t *outbuffer = NULL;

    struct jpeg_compress_struct cinfo = {0};
    struct jpeg_error_mgr jerr;

    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    jpeg_mem_dest(&cinfo, &outbuffer, &length);

    cinfo.image_width = width;
    cinfo.image_height = height;
    cinfo.input_components = 3;
    cinfo.in_color_space = JCS_RGB;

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

    O2argb8u imageRowBuffer[width];                  // a ARGB pixel row
    uint8_t rgbdata[width * cinfo.input_components]; // a RGB pixel row
    JSAMPROW row_pointer[1];                         // Array of a single row
    row_pointer[0] = rgbdata;
    while (cinfo.next_scanline < cinfo.image_height) {
        // Read a single row in argb u8 format
        O2argb8u *imageRow = image->_read_argb8u(image, 0, cinfo.next_scanline,
                                                 imageRowBuffer, width);
        if (imageRow == NULL) {
            imageRow = imageRowBuffer;
        }
        pack_argb8u_as_rgb8u(imageRow, width, rgbdata);

        jpeg_write_scanlines(&cinfo, row_pointer, 1);
    }

    jpeg_finish_compress(&cinfo);

    O2DataConsumerPutBytes(self->_consumer, outbuffer, length);

    jpeg_destroy_compress(&cinfo);

#ifndef DARLING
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
