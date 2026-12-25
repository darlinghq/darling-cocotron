/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSCachedImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSWindow.h>
#import <CoreGraphics/CGWindowPrivate.h>

@implementation NSCachedImageRep

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (instancetype) initWithWindow: (NSWindow *) window rect: (NSRect) rect {
    _size = rect.size;
    _window = [window retain];
    _origin = rect.origin;

    // This is a little broken, the windows get resized to larger size when
    // on-screen.
    if ([[NSUserDefaults standardUserDefaults] boolForKey: @"NSShowAllWindows"])
        [_window orderFront: nil];
    return self;
}

- (instancetype) initWithSize: (NSSize) size
                        depth: (NSWindowDepth) windowDepth
                     separate: (BOOL) separateWindow
                        alpha: (BOOL) hasAlpha
{
    // FIXME: Implement shared caches, but also update NSImage to handle caching
    // in them.
    NSWindowStyleMask styleMask = NSBorderlessWindowMask;
    if ([[NSUserDefaults standardUserDefaults]
                boolForKey: @"NSShowAllWindows"] == NO) {
        styleMask |= NSAppKitPrivateWindow;
    }
    NSRect rect = {NSZeroPoint, size};
    NSWindow *window =
            [[NSWindow alloc] initWithContentRect: rect
                                        styleMask: styleMask
                                          backing: NSBackingStoreBuffered
                                            defer: NO];

    NSDictionary *entries = [NSDictionary dictionaryWithObject: @"Onyx" forKey: @"CGContext"];
    [[window _platformWindow] addEntriesToDeviceDictionary: entries];
    [self initWithWindow: window rect: rect];
    [window release];
    return self;
}

// A cached image rep in an NSArchiver (typedstream) archive is TIFF data followed by a char
// and three ints (of unknown meaning). The window it was cached in does not exist when
// unarchiving, so the rep comes back as the NSBitmapImageRep of the TIFF data; without data
// no rep comes back, as on macOS. Versions up to 16 are refused.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding])
        return [super initWithCoder: coder];

    // A class the archive does not record gives NSNotFound, which passes the gate.
    NSInteger version = [coder versionForClassName: @"NSCachedImageRep"];
    if (version < 17)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Cannot decode very old archived cached image reps.  Cached image rep is version %ld.",
                            (long) version];

    NSData *tiff = [coder decodeDataObject];
    char unknownChar;
    int unknownInts[3];
    [coder decodeValuesOfObjCTypes: "c", &unknownChar];
    [coder decodeValuesOfObjCTypes: "iii", &unknownInts[0], &unknownInts[1], &unknownInts[2]];

    if (tiff == nil) {
        [self release];
        return nil;
    }

    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithData: tiff];
    if (bitmap == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s]: unreadable TIFF data (%lu bytes)", [self class], sel_getName(_cmd),
                            (unsigned long) [tiff length]];
    [self release];
    return (id) bitmap;
}

- copyWithZone: (NSZone *) zone {
    NSCachedImageRep *result = [super copyWithZone: zone];

    // -dealloc releases the window; NSCopyObject did not retain it for the copy.
    [result->_window retain];
    return result;
}

- (void) dealloc {
    [_window release];
    [super dealloc];
}

- (NSWindow *) window {
    return _window;
}

- (NSRect) rect {
    return NSMakeRect(_origin.x, _origin.y, _size.width, _size.height);
}

- (BOOL) drawAtPoint: (NSPoint) point {
    NSRect rect = {point, _size};
    CGImageRef imageRef = CGBitmapContextCreateImage(
            [[_window graphicsContext] graphicsPort]);
    CGContextDrawImage(NSCurrentGraphicsPort(), rect, imageRef);
    CGImageRelease(imageRef);
    return YES;
}

- (BOOL) drawInRect: (NSRect) rect {
    CGImageRef imageRef = CGBitmapContextCreateImage(
            [[_window graphicsContext] graphicsPort]);
    CGContextDrawImage(NSCurrentGraphicsPort(), rect, imageRef);
    CGImageRelease(imageRef);
    return YES;
}

- (BOOL) draw {
    return [self drawInRect: [self rect]];
}
@end
