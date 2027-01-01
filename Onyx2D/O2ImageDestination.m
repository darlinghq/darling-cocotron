#import <Onyx2D/O2Encoder_BMP.h>
#import <Onyx2D/O2Encoder_GIF.h>
#import <Onyx2D/O2Encoder_JPG.h>
#import <Onyx2D/O2Encoder_PNG.h>
#import <Onyx2D/O2Encoder_TIFF.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2ImageDestination.h>

// Using the same value as CoreGraphics - that's removing the needs for
// conversion
const CFStringRef kO2ImageDestinationLossyCompressionQuality =
        (const CFStringRef) @"kCGImageDestinationLossyCompressionQuality";
const CFStringRef kO2ImageDestinationBackgroundColor =
        (const CFStringRef) @"kCGImageDestinationBackgroundColor";
const CFStringRef kO2ImageDestinationDPI =
        (const CFStringRef) @"kCGImageDestinationDPI";

@interface _O2ImageDestination : O2ImageDestination
@end

@implementation O2ImageDestination

typedef enum {
    O2ImageFileUnknown,
    O2ImageFileTIFF,
    O2ImageFileBMP,
    O2ImageFileGIF,
    O2ImageFileJPEG,
    O2ImageFilePNG,
    O2ImageFileJPEG2000,
} O2ImageFileType;

static O2ImageFileType fileTypeForUTI(CFStringRef uti) {

    if ([(NSString *) uti isEqualToString: @"public.tiff"])
        return O2ImageFileTIFF;

    if ([(NSString *) uti isEqualToString: @"com.microsoft.bmp"])
        return O2ImageFileBMP;

    if ([(NSString *) uti isEqualToString: @"com.compuserve.gif"])
        return O2ImageFileGIF;

    if ([(NSString *) uti isEqualToString: @"public.jpeg"])
        return O2ImageFileJPEG;

    if ([(NSString *) uti isEqualToString: @"public.png"])
        return O2ImageFilePNG;

    if ([(NSString *) uti isEqualToString: @"public.jpeg-2000"])
        return O2ImageFileJPEG2000;

    return O2ImageFileUnknown;
}

CFTypeID O2ImageDestinationGetTypeID(void) {
    return 0;
}

// The types that have an encoder here (fileTypeForUTI also knows JPEG 2000, which
// has none). macOS lists more; the documented answer is never NULL.
// Test: tests/src/imageio_destination_types.c
CFArrayRef O2ImageDestinationCopyTypeIdentifiers(void) {
    const void *types[] = {
        CFSTR("public.png"), CFSTR("public.tiff"), CFSTR("com.microsoft.bmp"),
        CFSTR("com.compuserve.gif"),
#ifdef LIBJPEG_PRESENT
        CFSTR("public.jpeg"),
#endif
    };
    return CFArrayCreate(NULL, types, sizeof(types) / sizeof(types[0]),
                         &kCFTypeArrayCallBacks);
}

O2ImageDestinationRef O2ImageDestinationCreateWithData(CFMutableDataRef data,
                                                       CFStringRef type,
                                                       size_t imageCount,
                                                       CFDictionaryRef options)
{
    O2DataConsumerRef consumer = O2DataConsumerCreateWithCFData(data);
    O2ImageDestinationRef self = O2ImageDestinationCreateWithDataConsumer(
            consumer, type, imageCount, options);
    O2DataConsumerRelease(consumer);
    return self;
}

O2ImageDestinationRef
O2ImageDestinationCreateWithDataConsumer(O2DataConsumerRef dataConsumer,
                                         CFStringRef type, size_t imageCount,
                                         CFDictionaryRef options)
{
    // No destination for an unknown type, as on macOS 26.7.3
    if (fileTypeForUTI(type) == O2ImageFileUnknown)
        return NULL;

    O2ImageDestinationRef self =
            NSAllocateObject([O2ImageDestination class], 0, NULL);

    if (self) {

        self->_consumer = O2DataConsumerRetain(dataConsumer);
        self->_type = fileTypeForUTI(type);
        self->_imageCount = imageCount;
        self->_options = (options == NULL) ? NULL : CFRetain(options);

        switch (self->_type) {

        case O2ImageFileUnknown:
            break;

        case O2ImageFileTIFF:
            self->_encoder = O2TIFFEncoderCreate(self->_consumer);
            break;

        case O2ImageFileBMP:
            self->_encoder = O2BMPEncoderCreate(self->_consumer);
            break;

        case O2ImageFileGIF:
            self->_encoder = O2GIFEncoderCreate(self->_consumer);
            break;

        case O2ImageFileJPEG:
#ifdef LIBJPEG_PRESENT
            self->_encoder = O2JPGEncoderCreate(self->_consumer);
#endif
            break;

        case O2ImageFilePNG:
            self->_encoder = O2PNGEncoderCreate(self->_consumer);
            break;

        case O2ImageFileJPEG2000:
            break;
        }
    }

    return self;
}

O2ImageDestinationRef O2ImageDestinationCreateWithURL(CFURLRef url,
                                                      CFStringRef type,
                                                      size_t imageCount,
                                                      CFDictionaryRef options)
{
    O2DataConsumerRef consumer = O2DataConsumerCreateWithURL(url);
    O2ImageDestinationRef self = O2ImageDestinationCreateWithDataConsumer(
            consumer, type, imageCount, options);
    O2DataConsumerRelease(consumer);
    return self;
}

void O2ImageDestinationSetProperties(O2ImageDestinationRef self,
                                     CFDictionaryRef properties)
{
}

void O2ImageDestinationAddImage(O2ImageDestinationRef self, O2ImageRef image,
                                CFDictionaryRef properties)
{
    // A NULL image counts as none, as on macOS: the BMP and GIF encoders would write nothing for it
    // Nor can one be added to a finished destination, which has no encoder any more.
    if (self == NULL || image == NULL || self->_encoder == NULL)
        return;

    // Not when the destination is made: O2ImageDestinationCopyImageSource needs one nothing was written to.
    if (self->_type == O2ImageFileTIFF && !self->_hasImage)
        O2TIFFEncoderBegin(self->_encoder);

    self->_imageCount--;
    self->_hasImage = YES;

    switch (self->_type) {

    case O2ImageFileUnknown:
        break;

    case O2ImageFileTIFF:
        O2TIFFEncoderWriteImage(self->_encoder, image, properties,
                                (self->_imageCount == 0) ? YES : NO);
        break;

    case O2ImageFileBMP:
        O2BMPEncoderWriteImage(self->_encoder, image, properties);
        break;

    case O2ImageFileGIF:
        O2GIFEncoderWriteImage(self->_encoder, image, properties);
        break;

    case O2ImageFileJPEG:
#ifdef LIBJPEG_PRESENT
        O2JPGEncoderWriteImage(self->_encoder, image, properties);
#endif
        break;

    case O2ImageFilePNG:
        O2PNGEncoderWriteImage(self->_encoder, image, properties);
        break;

    case O2ImageFileJPEG2000:
        break;
    }
}

void O2ImageDestinationAddImageFromSource(O2ImageDestinationRef self,
                                          O2ImageSourceRef imageSource,
                                          size_t index,
                                          CFDictionaryRef properties)
{
    O2ImageRef image =
            O2ImageSourceCreateImageAtIndex(imageSource, index, NULL);
    O2ImageDestinationAddImage(self, image, properties);
    O2ImageRelease(image);
}

bool O2ImageDestinationFinalize(O2ImageDestinationRef self) {
    if (self == NULL)
        return false;

    // A type without an encoder, such as JPEG 2000, was never written, and a file needs an image.
    bool written = self->_encoder != NULL && self->_hasImage;

    // Without an encoder, as on a second call, there is none to end or free.
    switch (self->_encoder != NULL ? self->_type : O2ImageFileUnknown) {

    case O2ImageFileUnknown:
        break;

    case O2ImageFileTIFF:
        written = written && !((O2TIFFEncoderRef) self->_encoder)->_failed;
        O2TIFFEncoderEnd(self->_encoder);
        O2TIFFEncoderDealloc(self->_encoder);
        self->_encoder = NULL;
        break;

    case O2ImageFileBMP:
        O2BMPEncoderDealloc(self->_encoder);
        self->_encoder = NULL;
        break;

    case O2ImageFileGIF:
        O2GIFEncoderDealloc(self->_encoder);
        self->_encoder = NULL;
        break;

    case O2ImageFileJPEG:
#ifdef LIBJPEG_PRESENT
        O2JPGEncoderDealloc(self->_encoder);
        self->_encoder = NULL;
#endif
        break;

    case O2ImageFilePNG:
        written = written && !((O2PNGEncoderRef) self->_encoder)->_failed;
        O2PNGEncoderDealloc(self->_encoder);
        self->_encoder = NULL;
        break;

    case O2ImageFileJPEG2000:
        break;
    }
    [self->_consumer release]; // This is needed so the consumer can finalize
                               // its work before we exit this function
    self->_consumer = nil;
    if (self->_options)
        CFRelease(self->_options);
    self->_options = NULL;

    return written;
}

bool O2ImageDestinationCopyImageSource(O2ImageDestinationRef self,
                                       O2ImageSourceRef imageSource)
{
    // macOS replaces an image added before; here it is in the file already.
    if (self == NULL || self->_encoder == NULL || self->_hasImage ||
        fileTypeForUTI([imageSource type]) != self->_type)
        return false;

    NSData *data = (NSData *) [imageSource copyEncodedData];
    size_t length = [data length];
    bool copied = length != 0 && O2DataConsumerPutBytes(self->_consumer, [data bytes],
                                                        length) == length;
    [data release];

    // The file is complete: this closes it, and a later Finalize returns false, as on macOS.
    if (copied)
        O2ImageDestinationFinalize(self);
    return copied;
}

// Finalize frees the encoder and the consumer, and does nothing the second time.
- (void) dealloc {
    O2ImageDestinationFinalize(self);
    [super dealloc];
}

@end
