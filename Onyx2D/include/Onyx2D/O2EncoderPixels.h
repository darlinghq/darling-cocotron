// Copyright (C) 2026 Lubos Dolezel
#import <Onyx2D/O2Image.h>
#import <stdbool.h>
#import <stdint.h>

// Returns a newly allocated width*height*4 buffer (free with NSZoneFree(NULL, p)) holding the
// image as 8-bit R, G, B, A bytes with straight (not premultiplied) alpha, whatever the
// image's byte order, alpha position and premultiplication. *hasAlpha tells whether the image
// has an alpha channel at all; without one every alpha byte is 255. Returns NULL when the
// image cannot be read or the buffer cannot be allocated.
uint8_t *O2ImageCreateStraightRGBA8(O2ImageRef image, bool *hasAlpha);

typedef struct {
    uint8_t *bytes;
    size_t rowBytes;
    unsigned depth, colors;
    bool hasAlpha, premultiplied;
} O2EncoderSamples;

// Tightly packed gray or RGB with alpha last and big-endian words. The alpha is straight, or with keepPremultiplied as
// in the image. The returned bytes are freed with NSZoneFree(NULL, samples.bytes).
bool O2ImageCopyEncoderSamples(O2ImageRef image, unsigned maxDepth, bool keepPremultiplied, O2EncoderSamples *samples);

// As above, with missing rows filled with zeros for PDF streams.
bool O2ImageCopyPDFSamples(O2ImageRef image, O2EncoderSamples *samples);
