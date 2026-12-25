/* Copyright (c) 2026 Darling developers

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

#import <CoreGraphics/CGImage.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// An image of a view's text for the system's text effects. It only holds its values: no effect here uses it.
@interface NSTextPreview : NSObject {
    CGImageRef _previewImage;
    NSRect _presentationFrame;
    NSArray<NSValue *> *_candidateRects;
}

- (instancetype) initWithSnapshotImage: (CGImageRef) snapshotImage
                     presentationFrame: (NSRect) presentationFrame;
- (instancetype) initWithSnapshotImage: (CGImageRef) snapshotImage
                     presentationFrame: (NSRect) presentationFrame
                        candidateRects: (NSArray<NSValue *> *) candidateRects;

@property(readonly) CGImageRef previewImage;
@property(readonly) NSRect presentationFrame;
@property(readonly) NSArray<NSValue *> *candidateRects;

@end

NS_ASSUME_NONNULL_END
