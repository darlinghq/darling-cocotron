/* Copyright (C) 2026 Lubos Dolezel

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

// NSCGImageRep: an image representation that wraps a CGImage. It is not in the public AppKit headers, but it exists as a subclass of
// NSImageRep on macOS 26.7.3 and Mac OS X 10.14.4 (observed through the Objective-C runtime) and applications look it up by name to
// find out what kind of representation they were handed. Observed there for a rep made from a 4 x 3 image: the size and the pixel size
// are the size of the image, -initWithCGImage:size: sets only the point size, the rep answers the image it was made with, a copy shares
// the image, and -draw paints the image into the current context. Darling's NSImage and NSBitmapImageRep do not create these reps.

#import <AppKit/NSImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <CoreGraphics/CoreGraphics.h>

@interface NSCGImageRep : NSImageRep {
    CGImageRef _cgImage;
}
- (id) initWithCGImage: (CGImageRef) image;
- (id) initWithCGImage: (CGImageRef) image size: (NSSize) size;
- (CGImageRef) CGImage;
- (BOOL) _isValid;
@end

@implementation NSCGImageRep

- (id) initWithCGImage: (CGImageRef) image {
    NSSize size = image != NULL ? NSMakeSize(CGImageGetWidth(image), CGImageGetHeight(image)) : NSZeroSize;
    return [self initWithCGImage: image size: size];
}

- (id) initWithCGImage: (CGImageRef) image size: (NSSize) size {
    if ((self = [super init]) == nil)
        return nil;
    _cgImage = CGImageRetain(image);
    [self setSize: size];
    if (image != NULL) {
        [self setPixelsWide: (int) CGImageGetWidth(image)];
        [self setPixelsHigh: (int) CGImageGetHeight(image)];
    }
    return self;
}

- (void) dealloc {
    CGImageRelease(_cgImage);
    [super dealloc];
}

- (id) copyWithZone: (NSZone *) zone {
    NSCGImageRep *copy = [super copyWithZone: zone];
    copy->_cgImage = CGImageRetain(_cgImage);
    return copy;
}

- (CGImageRef) CGImage {
    return _cgImage;
}

- (BOOL) _isValid {
    return _cgImage != NULL;
}

- (CGImageRef) CGImageForProposedRect: (NSRect *) proposedDestRect
                              context: (NSGraphicsContext *) context
                                hints: (NSDictionary *) hints {
    return _cgImage;
}

- (BOOL) draw {
    CGContextRef context = NSCurrentGraphicsPort();
    if (context == NULL || _cgImage == NULL)
        return NO;
    NSSize size = [self size];
    CGContextDrawImage(context, CGRectMake(0, 0, size.width, size.height), _cgImage);
    return YES;
}

@end
