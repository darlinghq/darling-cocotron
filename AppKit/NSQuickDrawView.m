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

#import <AppKit/NSQuickDrawView.h>

#ifndef __LP64__

#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSScreen.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>

// QuickDraw announces the flushed part of a port (QDFlushPortBuffer) to the
// local notification center under this name, with the port as the object and
// the flushed rectangle, when there is one, as CFNumber values in the user info.
static NSString *const QDPortFlushedNotificationName = @"com.darlinghq.QD.PortFlushed";

static void portFlushed(CFNotificationCenterRef center, void *observer,
                        CFNotificationName name, const void *object,
                        CFDictionaryRef userInfo);

@interface NSQuickDrawView ()
- (void) _portFlushed: (NSValue *) dirtyRect;
@end

// What was last applied to the port: the view's rectangle in the window, top down, the size of the window,
// and the port's own pixel map; and the size its pixels were allocated with. An association, as the instance
// size is fixed.
typedef struct {
    Rect view;
    short width, height;
    short columns, rows;
    PixMapHandle pixMap;
} QDLayout;
static char layoutKey;

@implementation NSQuickDrawView

// QuickDraw coordinates have their origin at the top left.
- (BOOL) isFlipped {
    return YES;
}

// QUIRK: the pixel map of the port is the window's, not the view's. Its base address is the top left pixel of
// the window frame (title bar included) and its bounds are the frame in the view's local coordinates, so a
// pixel at local (h,v) is (v - bounds.top) rows and (h - bounds.left) pixels from the base address; portRect
// is the view's size with local (0,0) at its top left. Programs add the view's offset in the window to the
// base address themselves. Not documented. Evidence: black-box observation on Mac OS X 10.14.4, i386 (tier 2);
// SDL 1.2's Quartz video driver relies on it. Test: tests/appkit-quickdraw-view.m, checkSDL.
// Each view has pixels of its own here (on macOS all views share the window's). The base address and the row
// size never change, although macOS changes both when the window is resized.
- (void *) qdPort {
    NSSize size = [self bounds].size;
    CGFloat left = 0, top = 0, columns = size.width, rows = size.height;
    NSSize frame = size;
    if ([self window] != nil) {
        NSRect inWindow = [self convertRect: [self bounds] toView: nil];
        NSSize window = [[self window] frame].size;
        frame = window;
        left = floor(MAX(NSMinX(inWindow), 0));
        top = floor(MAX(window.height - NSMaxY(inWindow), 0));
        columns = MAX(window.width, MAX(left, NSMinX([self frame])) + size.width);
        rows = MAX(window.height - MIN(NSMinY([self frame]), 0), top + size.height);
    }
    // One more row: drawRect reads whole rows starting from the view's first column.
    rows = ceil(rows) + 1;
    columns = ceil(columns);
    if (size.width < 1 || size.height < 1 || columns > 32767 || rows > 32767)
        return _qdPort;
    Rect view;
    SetRect(&view, (short) left, (short) top,
            (short) (left + (short) size.width), (short) (top + (short) size.height));

    if (_qdPort == NULL) {
        NSRect screens = NSZeroRect;
        for (NSScreen *screen in [NSScreen screens])
            screens = NSUnionRect(screens, [screen frame]);
        // Room for a window as large as the screens. Rows of more than 4091 pixels
        // do not fit the 14 bits of a PixMap's rowBytes.
        Rect all;
        SetRect(&all, 0, 0, (short) MAX(columns, MIN(NSWidth(screens), 4091)),
                (short) MAX(rows, MIN(NSHeight(screens) + 1, 32767)));
        GWorldPtr port = NULL;
        if (NewGWorld(&port, 32, &all, NULL, NULL, 0) != noErr)
            return NULL;
        NSMutableData *data = [NSMutableData dataWithLength: sizeof(QDLayout)];
        QDLayout *created = [data mutableBytes];
        created->pixMap = GetPortPixMap(port);
        created->columns = all.right;
        created->rows = all.bottom;
        objc_setAssociatedObject(self, &layoutKey, data, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        _qdPort = port;
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), self,
                                        portFlushed, (CFStringRef) QDPortFlushedNotificationName,
                                        port,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }

    // With the same geometry the port is left as the program set it, and so is a pixel map of its
    // own (SetPortPix). A window that outgrows the pixels keeps the last layout that fitted.
    CGrafPtr port = (CGrafPtr) _qdPort;
    QDLayout *layout = [objc_getAssociatedObject(self, &layoutKey) mutableBytes];
    PixMapHandle pixMap = GetPortPixMap(port);
    Rect pixels;
    GetPixBounds(pixMap, &pixels);
    BOOL fits = columns <= layout->columns && rows <= layout->rows;
    short width = (short) ceil(frame.width), height = (short) ceil(frame.height);
    static BOOL logged;
    if (!fits && pixMap == layout->pixMap && !logged) {
        logged = YES;
        NSLog(@"NSQuickDrawView: the window has outgrown the pixels of its QuickDraw port");
    }
    BOOL moved = !EqualRect(&view, &layout->view);
    if ((moved || width != layout->width || height != layout->height) && pixMap == layout->pixMap && fits) {
        Rect have, bounds;
        GetPortBounds(port, &have);
        pixels.left = have.left - view.left;
        pixels.top = have.top - view.top;
        pixels.right = pixels.left + width;
        pixels.bottom = pixels.top + height;
        (**pixMap).bounds = pixels;
        // A change of the window's size alone keeps the port rectangle the program set (PortSize).
        if (moved) {
            // The origin the program set (SetOrigin) stays.
            SetRect(&bounds, have.left, have.top,
                    have.left + view.right - view.left, have.top + view.bottom - view.top);
            SetPortBounds(port, &bounds);
            RgnHandle visible = NewRgn();
            RectRgn(visible, &bounds);
            SetPortVisibleRegion(port, visible);
            DisposeRgn(visible);
        }
        layout->view = view;
        layout->width = width;
        layout->height = height;
    }
    return _qdPort;
}

- (void) dealloc {
    if (_qdPort != NULL) {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetLocalCenter(), self);
        DisposeGWorld((GWorldPtr) _qdPort);
        _qdPort = NULL;
    }
    [super dealloc];
}

// The pixels of the port are drawn at the top left of the view, as 32-bit
// ARGB with the alpha byte ignored.
- (void) drawRect: (NSRect) dirtyRect {
    if (_qdPort == NULL)
        return;

    PixMapHandle pixMap = GetPortPixMap((CGrafPtr) _qdPort);
    Rect bounds, pixels, shown;
    GetPortBounds((CGrafPtr) _qdPort, &bounds);
    if (pixMap == NULL)
        return;
    GetPixBounds(pixMap, &pixels);
    // The program can move the port rectangle (PortSize, MovePortTo): only what has pixels is drawn.
    if (!SectRect(&bounds, &pixels, &shown))
        return;
    size_t width = shown.right - shown.left, height = shown.bottom - shown.top;
    size_t rowBytes = (size_t) GetPixRowBytes(pixMap);
    size_t skipped = (shown.left - pixels.left) * 4;

    LockPixels(pixMap);
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    const char *first = (const char *) GetPixBaseAddr(pixMap)
            + (shown.top - pixels.top) * rowBytes + skipped;
    CGDataProviderRef provider = CGDataProviderCreateWithData(
            NULL, first, MIN(rowBytes * height, rowBytes * (pixels.bottom - shown.top) - skipped), NULL);
    CGImageRef image = CGImageCreate(width, height, 8, 32, rowBytes,
                                     colorSpace,
                                     kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Big,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    if (image != NULL && context != NULL) {
        NSPoint origin = [self bounds].origin;
        CGContextSaveGState(context);
        CGContextClipToRect(context, NSRectToCGRect(dirtyRect));
        // The view is flipped, the image is not.
        CGContextTranslateCTM(context, origin.x + shown.left - bounds.left,
                              origin.y + shown.top - bounds.top + height);
        CGContextScaleCTM(context, 1, -1);
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
        CGContextRestoreGState(context);
    }
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(colorSpace);
    UnlockPixels(pixMap);
}

// Redraws the flushed part on the main thread, at once: QuickDraw callers
// expect the flush to put the pixels on screen.
- (void) _portFlushed: (NSValue *) dirtyRect {
    NSRect rect = [self bounds];
    if (dirtyRect != nil) {
        NSRect flushed = [dirtyRect rectValue];
        flushed.origin.x += rect.origin.x;
        flushed.origin.y += rect.origin.y;
        rect = NSIntersectionRect(rect, flushed);
    }
    if (NSIsEmptyRect(rect))
        return;
    [self setNeedsDisplayInRect: rect];
    [self displayRect: rect];
}

static void portFlushed(CFNotificationCenterRef center, void *observer,
                        CFNotificationName name, const void *object,
                        CFDictionaryRef userInfo)
{
    NSQuickDrawView *view = (NSQuickDrawView *) observer;
    NSValue *dirty = nil;
    if (userInfo != NULL) {
        short values[4] = {0, 0, 0, 0};
        CFStringRef keys[4] = {CFSTR("top"), CFSTR("left"), CFSTR("bottom"), CFSTR("right")};
        for (int i = 0; i < 4; i++) {
            CFNumberRef number = CFDictionaryGetValue(userInfo, keys[i]);
            if (number != NULL)
                CFNumberGetValue(number, kCFNumberShortType, &values[i]);
        }
        dirty = [NSValue valueWithRect: NSMakeRect(values[1], values[0], values[3] - values[1], values[2] - values[0])];
    }
    if ([NSThread isMainThread]) {
        [view _portFlushed: dirty];
    } else {
        [view performSelectorOnMainThread: @selector(_portFlushed:) withObject: dirty waitUntilDone: NO];
    }
}

@end

#endif
