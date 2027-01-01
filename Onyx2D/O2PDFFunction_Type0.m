/* Copyright (c) 2010 Christopher J. W. Lloyd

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

#import <Foundation/NSArray.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFFunction_Type0.h>
#import <stddef.h>

@implementation O2PDFFunction_Type0

static void zeroOutputs(O2PDFFunction_Type0 *self, O2Float *output) {
    NSUInteger i, numberOfOutputs = self->_rangeCount / 2;
    for (i = 0; i < numberOfOutputs; i++)
        output[i] = 0;
}

static void evaluate(void *info, const O2Float *input, O2Float *output) {
    O2PDFFunction_Type0 *self = info;

    if (self->_sizeCount != 1) {
        zeroOutputs(self, output);
        O2PDFError(__FILE__, __LINE__, @"Type0 can not handle size count!=1");
        return;
    }

    if (self->_domainCount / 2 != 1) {
        zeroOutputs(self, output);
        O2PDFError(__FILE__, __LINE__,
                   @"Type0 can not handle size more than one input");
        return;
    }

    if (self->_bitsPerSample != 8) {
        zeroOutputs(self, output);
        O2PDFError(__FILE__, __LINE__, @"Type0 can not handle bps!=8");
        return;
    }
    if (self->_order != 1) {
        zeroOutputs(self, output);
        O2PDFError(__FILE__, __LINE__, @"Type0 can not handle order!=1");
        return;
    }
    // FIXME, scale input to domain, more bounds checking
    NSUInteger i, numberOfOutputs = self->_rangeCount / 2;

    if (self->_sizeCount < 1 || self->_size[0] <= 0 || numberOfOutputs == 0) {
        zeroOutputs(self, output);
        return;
    }

    size_t maxIdx = (size_t) (self->_size[0] - 1);
    O2Float scaled = input[0] * (O2Float) maxIdx;
    size_t inputIndex;
    if (!(scaled >= 0))
        inputIndex = 0;
    else if (scaled >= (O2Float) maxIdx)
        inputIndex = maxIdx;
    else {
        inputIndex = (size_t) scaled;
        if (inputIndex > maxIdx)
            inputIndex = maxIdx;
    }

    size_t bytesPerSample = (size_t) (self->_bitsPerSample / 8);
    size_t sampleSize = bytesPerSample * numberOfOutputs;
    if (sampleSize > self->_dataLength ||
        inputIndex > (self->_dataLength - sampleSize) / sampleSize) {
        zeroOutputs(self, output);
        return;
    }
    size_t sampleOffset = inputIndex * sampleSize;

    const uint8_t *samples = self->_bytes + sampleOffset;

    for (i = 0; i < numberOfOutputs; i++) {
        output[i] = samples[i];
        output[i] = output[i] / 255.0;
    }
}

- initWithDomain: (O2PDFArray *) domain
                range: (O2PDFArray *) range
                 size: (O2PDFArray *) size
        bitsPerSample: (O2PDFInteger) bps
                order: (O2PDFInteger) order
               encode: (O2PDFArray *) encode
               decode: (O2PDFArray *) decode
                 data: (NSData *) data
{
    if ([super initWithDomain: domain range: range] == nil)
        return nil;

    if (_domainCount != 2) {
        [self dealloc];
        return nil;
    }

    _info = self;
    _callbacks.evaluate = evaluate;

    _sizeCount = 0;
    [size getIntegers: &_size count: &_sizeCount];
    _bitsPerSample = bps;
    _order = order;
    [encode getNumbers: &_encode count: &_encodeCount];
    [decode getNumbers: &_decode count: &_decodeCount];
    _data = [data retain];
    _dataLength = [data length];
    _bytes = [data bytes];

    return self;
}

- (void) dealloc {
    if (_size != NULL)
        NSZoneFree(NULL, _size);
    if (_encode != NULL)
        NSZoneFree(NULL, _encode);
    if (_decode != NULL)
        NSZoneFree(NULL, _decode);
    [_data release];
    [super dealloc];
}

- (BOOL) isLinear {
    return NO;
}

- (O2PDFObject *) encodeReferenceWithContext: (O2PDFContext *) context {
    O2PDFDictionary *result = [O2PDFDictionary pdfDictionary];
    int i;

    [result setIntegerForKey: "FunctionType" value: 4];
    [result setObjectForKey: "Domain"
                      value: [O2PDFArray pdfArrayWithNumbers: _domain
                                                       count: _domainCount]];
    [result setObjectForKey: "Range"
                      value: [O2PDFArray pdfArrayWithNumbers: _range
                                                       count: _rangeCount]];
    // FIXME  stream

    return [context encodeIndirectPDFObject: result];
}

- (NSString *) description {
    NSMutableString *result = [NSMutableString string];
    [result appendFormat: @"<%@ %p:", [self class], self];
    [result appendFormat: @">"];

    return result;
}

@end
