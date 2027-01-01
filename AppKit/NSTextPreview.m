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

#import <AppKit/NSTextPreview.h>

@implementation NSTextPreview

- (instancetype) initWithSnapshotImage: (CGImageRef) snapshotImage
                     presentationFrame: (NSRect) presentationFrame {
    return [self initWithSnapshotImage: snapshotImage
                     presentationFrame: presentationFrame
                        candidateRects: [NSArray array]];
}

- (instancetype) initWithSnapshotImage: (CGImageRef) snapshotImage
                     presentationFrame: (NSRect) presentationFrame
                        candidateRects: (NSArray<NSValue *> *) candidateRects {
    if ((self = [super init])) {
        _previewImage = CGImageRetain(snapshotImage);
        _presentationFrame = presentationFrame;
        // QUIRK: no array or an empty one gives nil, and another array is kept, not copied, so later changes to
        // it show. Not documented. A public-API program on macOS 26.7.3 saw all of this.
        // Test: tests/appkit-text-preview.m.
        if ([candidateRects count] > 0)
            _candidateRects = [candidateRects retain];
    }
    return self;
}

- (void) dealloc {
    CGImageRelease(_previewImage);
    [_candidateRects release];
    [super dealloc];
}

- (CGImageRef) previewImage {
    return _previewImage;
}

- (NSRect) presentationFrame {
    return _presentationFrame;
}

// The getter can return nil although it is declared nonnull, as on macOS.
- (NSArray<NSValue *> *) candidateRects {
    return _candidateRects;
}

@end
