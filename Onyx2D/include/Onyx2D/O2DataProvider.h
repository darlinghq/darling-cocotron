/* Copyright (c) 2007 Christopher J. W. Lloyd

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

#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>
#import <Onyx2D/O2Geometry.h>

@class NSData, NSInputStream, NSURL;

@class O2DataProvider;

typedef O2DataProvider *O2DataProviderRef;

typedef void (*O2DataProviderReleaseDataCallback)(void *info, const void *data,
                                                  size_t size);

// The callbacks of a provider that is read front to back (the layout of CGDataProviderSequentialCallbacks).
typedef struct O2DataProviderSequentialCallbacks {
    unsigned int version;
    size_t (*getBytes)(void *info, void *buffer, size_t count);
    off_t (*skipForward)(void *info, off_t count);
    void (*rewind)(void *info);
    void (*releaseInfo)(void *info);
} O2DataProviderSequentialCallbacks;

@interface O2DataProvider : NSObject {
    NSInputStream *_inputStream;
    NSData *_data;
    NSString *_path;
    BOOL _isDirectAccess;
    const void *_bytes;
    size_t _length;
    void *_releaseInfo;
    const void *_releaseData;
    size_t _releaseSize;
    O2DataProviderReleaseDataCallback _releaseCallback;
    // A sequential provider: the callbacks are copied, the content is read when something needs it.
    BOOL _sequential;
    void *_sequentialInfo;
    O2DataProviderSequentialCallbacks _sequentialCallbacks;
    BOOL _wrapsExternalBytes;
}

- initWithURL: (NSURL *) url;
- initWithBytes: (const void *) bytes length: (size_t) length;

O2DataProviderRef
O2DataProviderCreateWithData(void *info, const void *data, size_t size,
                             O2DataProviderReleaseDataCallback releaseCallback);
O2DataProviderRef O2DataProviderCreateWithCFData(CFDataRef data);
// NULL for NULL callbacks, a version other than 0 or no getBytes callback.
O2DataProviderRef O2DataProviderCreateSequential(void *info, const O2DataProviderSequentialCallbacks *callbacks);
O2DataProviderRef O2DataProviderCreateWithURL(NSURL *url);
O2DataProviderRef O2DataProviderCreateWithFilename(const char *pathCString);
O2DataProviderRef O2DataProviderRetain(O2DataProviderRef self);
void O2DataProviderRelease(O2DataProviderRef self);
CFDataRef O2DataProviderCopyData(O2DataProviderRef self);
// Whether the length is known without reading the content from a file or through callbacks
BOOL O2DataProviderKnowsLength(O2DataProviderRef self);

size_t O2DataProviderRewind(O2DataProviderRef self);
size_t O2DataProviderGetBytesAtPosition(O2DataProviderRef self, void *buffer,
                                        size_t length, size_t position);
size_t O2DataProviderGetBytes(O2DataProviderRef self, void *buffer,
                              size_t length);

- (NSInputStream *) inputStream;

- (BOOL) isDirectAccess;

- (NSString *) path;

- (NSData *) data;
- (const void *) bytes;
- (size_t) length;

- (void) rewind;
- (NSInteger) getBytes: (void *) bytes range: (NSRange) range;

@end
