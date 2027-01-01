#import <Onyx2D/O2ImageDecoder.h>

BOOL O2JPEGGetHeader(CFDataRef data, size_t *width, size_t *height, BOOL *gray);
BOOL O2JPEGGetDimensions(CFDataRef data, size_t *width, size_t *height);

@interface O2ImageDecoder_JPEG_libjpeg : O2ImageDecoder {
    CFDataRef _pixelData;
}

- initWithDataProvider: (O2DataProviderRef) dataProvider;

@end
