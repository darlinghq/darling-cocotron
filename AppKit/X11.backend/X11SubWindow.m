#import "X11SubWindow.h"
#import "X11Display.h"
#import "X11Window.h"
#import "../../CoreGraphics/X11.backend/X11AlphaShape.h"
#import <AppKit/NSWindow.h>
#import <X11/extensions/shape.h>
#import <CoreGraphics/CoreGraphics.h>

// The window system limit of a window's size and position is 16 bits; this is well inside it
// for any realistic scale. A frame outside it, or not a number, is not a frame.
#define X11SubWindowMaxDimension 16384.0

static BOOL validSubWindowFrame(CGRect frame) {
    return isfinite(frame.origin.x) && isfinite(frame.origin.y) &&
           isfinite(frame.size.width) && isfinite(frame.size.height) &&
           fabs(frame.origin.x) <= X11SubWindowMaxDimension &&
           fabs(frame.origin.y) <= X11SubWindowMaxDimension &&
           frame.size.width >= 0 && frame.size.height >= 0 &&
           frame.size.width <= X11SubWindowMaxDimension &&
           frame.size.height <= X11SubWindowMaxDimension;
}

@implementation X11SubWindow

- (CGRect) convertFrame: (CGRect) frame {
    CGFloat top, left, bottom, right;
    CGNativeBorderFrameWidthsForStyle([_parent styleMask], &top, &left, &bottom,
                                      &right);
    // Not -frame, which is the frame the window system has confirmed: while a resize is under way that is still the
    // old one, and the child window would be placed from the wrong top.
    frame.origin.y = [_parent frameHeight] - CGRectGetMaxY(frame);
    frame.origin.y -= top;
    frame.origin.x -= left;
    return frame;
}

- (id) initWithParentWindow: (X11Window *) parent frame: (CGRect) frame {
    // Owners such as NSOpenGLContext can keep a subwindow after its NSWindow
    // has gone, and the subwindow still asks its parent for its geometry.
    _parent = [parent retain];
    _frame = frame;
    _clipRect = CGRectInfinite;
    frame = [self convertFrame: frame];
    _drawableFrame = frame;
    _syncsToDisplay = YES;

    _display = [(X11Display *) [NSDisplay currentDisplay] display];

    // _drawableFrame is in points; a child window is positioned in the parent's
    // device pixels. X rejects a zero-sized window.
    O2Rect device = [parent deviceRect: frame];
    device.size.width = fmax(device.size.width, 1.0);
    device.size.height = fmax(device.size.height, 1.0);
    _window = XCreateSimpleWindow(_display, [parent windowHandle],
                                  device.origin.x, device.origin.y,
                                  device.size.width, device.size.height, 0, 0,
                                  0 /* border_width, border, background */
    );
    // The application paints every pixel of a subwindow, so the server must not
    // clear it to a background first.
    XSetWindowBackgroundPixmap(_display, _window, None);
    // Nor does it keep what was presented where another window covers this one (see -[X11Display postXEvent:]).
    XSelectInput(_display, _window, ExposureMask);

    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(parentBackingDidFlush:)
                                                 name: X11WindowBackingDidFlushNotification
                                               object: parent];
    [self show];
    return self;
}

- (void) windowSystemDidExpose {
    [[NSNotificationCenter defaultCenter] postNotificationName: CGSubWindowContentsWereLostNotification object: self];
}

- (void) parentBackingDidFlush: (NSNotification *) note {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: CGSubWindowBackdropDidChangeNotification
                          object: self];
}

// The subwindow's frame in its parent's device pixels, from the top-left corner.
- (CGRect) deviceFrame {
    return NSRectToCGRect([_parent deviceRect: _drawableFrame]);
}

// The part of the frame that shows (see -setClipRect:), in the same pixels; CGRectNull when none does.
- (CGRect) shownDeviceFrame {
    if (!_mapped)
        return CGRectNull;
    CGRect shown = CGRectIsInfinite(_clipRect) ? _frame : CGRectIntersection(_frame, _clipRect);
    if (CGRectIsNull(shown) || CGRectIsEmpty(shown))
        return CGRectNull;
    return NSRectToCGRect([_parent deviceRect: [self convertFrame: shown]]);
}

// The other subwindows of the parent that are drawn below this one (above when above is set), lowest first.
- (NSArray *) siblingsAbove: (BOOL) above {
    NSMutableArray *result = [NSMutableArray array];
    BOOL passed = NO;
    for (id other in [_parent orderedSubWindows]) {
        if (other == self)
            passed = YES;
        else if (passed == above && [other isKindOfClass: [X11SubWindow class]])
            [result addObject: other];
    }
    return result;
}

static BOOL rectsOverlap(CGRect a, CGRect b) {
    CGRect overlap = CGRectIntersection(a, b);
    return !CGRectIsNull(overlap) && !CGRectIsEmpty(overlap);
}

// Where two pictures of the same size with 32 bits per pixel differ: from the top left, CGRectNull if nowhere.
static CGRect changedPixels(const uint8_t *a, size_t aBytesPerRow, const uint8_t *b, size_t bBytesPerRow,
                            size_t width, size_t height)
{
    size_t left = width, right = 0, top = height, bottom = 0;
    for (size_t y = 0; y < height; y++, a += aBytesPerRow, b += bBytesPerRow) {
        if (memcmp(a, b, width * 4) == 0)
            continue;
        if (top == height)
            top = y;
        bottom = y + 1;
        size_t x = 0;
        while (x < left && memcmp(a + x * 4, b + x * 4, 4) == 0)
            x++;
        left = x;
        x = width;
        while (x > right && memcmp(a + x * 4 - 4, b + x * 4 - 4, 4) == 0)
            x--;
        right = x;
    }
    return top == height ? CGRectNull : CGRectMake(left, top, right - left, bottom - top);
}

- (CGRect) backdropImageDamage {
    return _backdropImageDamage;
}

// Compares pixels with those of the last image. Makes that the image to use again when they are the same.
- (BOOL) backdropImageHasPixels: (const uint8_t *) pixels bytesPerRow: (size_t) bytesPerRow
                          width: (size_t) width height: (size_t) height {
    _backdropImageDamage = CGRectInfinite;
    if (_backdropImage == NULL || _backdropImagePixels == NULL || width != CGImageGetWidth(_backdropImage) ||
        height != CGImageGetHeight(_backdropImage) || CGImageGetBitsPerPixel(_backdropImage) != 32 ||
        (size_t) CFDataGetLength(_backdropImagePixels) < CGImageGetBytesPerRow(_backdropImage) * height)
        return NO;
    _backdropImageDamage = changedPixels(pixels, bytesPerRow, CFDataGetBytePtr(_backdropImagePixels),
                                         CGImageGetBytesPerRow(_backdropImage), width, height);
    return CGRectIsNull(_backdropImageDamage);
}

// The image is the last one now.
- (CGImageRef) keepBackdropImage: (CGImageRef) image {
    CGImageRelease(_backdropImage);
    if (_backdropImagePixels != NULL)
        CFRelease(_backdropImagePixels);
    _backdropImage = CGImageRetain(image);
    _backdropImagePixels = image != NULL ? CGDataProviderCopyData(CGImageGetDataProvider(image)) : NULL;
    return image;
}

// The pixels beneath the subwindow. A child window is a plain opaque X window, which the server neither blends with
// its parent nor with the other child windows beneath it, so the layer tree blends against these itself: the parent's
// drawn pixels, with what the subwindows below this one show over them (an application's controls in front of a
// layer-backed view, for one). A subwindow below that has not drawn the part it is asked for yet is asked to draw.
- (CGImageRef) createBackdropImage {
    CGRect mine = [self deviceFrame];
    NSMutableArray *below = [NSMutableArray array];
    for (X11SubWindow *other in [self siblingsAbove: NO])
        if (rectsOverlap(mine, [other shownDeviceFrame]))
            [below addObject: other];
    // Not composed of the pixels of subwindows below, and compared without a copy
    BOOL plain = [below count] == 0;
    if (plain) {
        size_t bytesPerRow, columns, rows;
        const uint8_t *pixels = [_parent backingPixelsInDeviceRect: NSRectFromCGRect(mine) bytesPerRow: &bytesPerRow
                                                             width: &columns height: &rows];
        if (pixels != NULL && _backdropImageIsPlain &&
            [self backdropImageHasPixels: pixels bytesPerRow: bytesPerRow width: columns height: rows])
            return CGImageRetain(_backdropImage);
        if (pixels == NULL || !_backdropImageIsPlain)
            _backdropImageDamage = CGRectInfinite;
    }
    CGImageRef backing = (CGImageRef) [_parent createBackingImageInDeviceRect: NSRectFromCGRect(mine)];
    if (plain) {
        _backdropImageIsPlain = YES;
        return [self keepBackdropImage: backing];
    }

    size_t width = (size_t) mine.size.width, height = (size_t) mine.size.height;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = width && height ? CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                                   (CGBitmapInfo) kCGImageAlphaPremultipliedLast)
                                           : NULL;
    if (context == NULL) {
        CGColorSpaceRelease(space);
        _backdropImageDamage = CGRectInfinite;
        _backdropImageIsPlain = NO;
        return [self keepBackdropImage: backing];
    }
    // Rectangles below are in device pixels from the parent's top-left corner; the context's origin is at the bottom
    // left of the subwindow.
#define CONTEXT_RECT(r) CGRectMake(CGRectGetMinX(r) - CGRectGetMinX(mine), \
                                   CGRectGetMaxY(mine) - CGRectGetMaxY(r), (r).size.width, (r).size.height)
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    if (backing != NULL) {
        // The backing image is cut to the parent's bounds, which start at the top-left corner.
        CGRect placed = CGRectMake(fmax(CGRectGetMinX(mine), 0), fmax(CGRectGetMinY(mine), 0),
                                   CGImageGetWidth(backing), CGImageGetHeight(backing));
        CGContextDrawImage(context, CONTEXT_RECT(placed), backing);
        CGImageRelease(backing);
    }
    for (X11SubWindow *other in below) {
        CGRect overlap = CGRectIntersection(mine, [other shownDeviceFrame]);
        CGRect otherFrame = [other deviceFrame];
        NSData *pixels = other->_backdropPixels;
        CGRect drawn = CGRectOffset(other->_backdropPixelsRect, CGRectGetMinX(otherFrame), CGRectGetMinY(otherFrame));
        if (pixels == nil || !CGRectContainsRect(drawn, overlap))
            [[NSNotificationCenter defaultCenter] postNotificationName: CGSubWindowBackdropDidChangeNotification
                                                                object: other];
        if (pixels == nil)
            continue;
        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) pixels);
        CGImageRef image = CGImageCreate((size_t) drawn.size.width, (size_t) drawn.size.height, 8, 32,
                                         other->_backdropBytesPerRow, space, (CGBitmapInfo) kCGImageAlphaNoneSkipLast, provider,
                                         NULL, false, kCGRenderingIntentDefault);
        CGDataProviderRelease(provider);
        if (image == NULL)
            continue;
        CGContextSaveGState(context);
        CGContextClipToRect(context, CONTEXT_RECT(overlap));
        CGContextDrawImage(context, CONTEXT_RECT(drawn), image);
        CGContextRestoreGState(context);
        CGImageRelease(image);
    }
#undef CONTEXT_RECT
    CGColorSpaceRelease(space);
    BOOL composed = !_backdropImageIsPlain;
    _backdropImageIsPlain = NO;
    if ([self backdropImageHasPixels: CGBitmapContextGetData(context) bytesPerRow: CGBitmapContextGetBytesPerRow(context)
                               width: width height: height] && composed) {
        CGContextRelease(context);
        return CGImageRetain(_backdropImage);
    }
    // The pixels of the two kinds have different layouts
    if (!composed)
        _backdropImageDamage = CGRectInfinite;
    CGImageRef result = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return [self keepBackdropImage: result];
}

// The part of the drawable that the subwindows above this one cover.
- (CGRect) backdropCaptureRect {
    CGRect mine = [self deviceFrame];
    CGRect wanted = CGRectNull;
    if (!_mapped)
        return CGRectNull;
    for (X11SubWindow *other in [self siblingsAbove: YES]) {
        CGRect overlap = CGRectIntersection(mine, [other shownDeviceFrame]);
        if (!CGRectIsNull(overlap) && !CGRectIsEmpty(overlap))
            wanted = CGRectUnion(wanted, overlap);
    }
    if (CGRectIsNull(wanted))
        return CGRectNull;
    CGSize size = [self drawablePixelSize];
    wanted = CGRectIntegral(CGRectOffset(wanted, -CGRectGetMinX(mine), -CGRectGetMinY(mine)));
    return CGRectIntersection(wanted, CGRectMake(0, 0, size.width, size.height));
}

// The subwindows above that cover what changed draw again over the new pixels.
- (void) setBackdropPixels: (const void *) pixels bytesPerRow: (size_t) bytesPerRow inRect: (CGRect) rect {
    NSData *data = [NSData dataWithBytes: pixels length: bytesPerRow * (size_t) rect.size.height];
    if (CGRectEqualToRect(rect, _backdropPixelsRect) && [data isEqualToData: _backdropPixels])
        return;
    [_backdropPixels release];
    _backdropPixels = [data retain];
    _backdropBytesPerRow = bytesPerRow;
    _backdropPixelsRect = rect;

    CGRect mine = [self deviceFrame];
    CGRect changed = CGRectOffset(rect, CGRectGetMinX(mine), CGRectGetMinY(mine));
    for (X11SubWindow *other in [self siblingsAbove: YES])
        if (rectsOverlap(changed, [other shownDeviceFrame]))
            [[NSNotificationCenter defaultCenter] postNotificationName: CGSubWindowBackdropDidChangeNotification
                                                                object: other];
}

- (void) dealloc {
    // the child windows go with this one
    [_ownedMetalWindows release];
    [_metalWindows release];
    [_metalFrames release];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    if (_usingParentDrawable)
        [_parent releaseLayerDrawable: self];
    // Before the parent is told of the change: it goes through its subwindows then, and an array with this one in it
    // would release it once more when it is gone.
    // Test: tests/appkit-transparent-window-layer-view-removed.m
    [_parent forgetSubWindow: self];
    // Invalidating the parent already destroyed its X window with all its children.
    // Destroying this one again is a BadWindow error, and the id may be reused.
    if ([_parent windowHandle] != None) {
        XDestroyWindow(_display, _window);
        [self tellParentOfChange];
    }
    [_backdropPixels release];
    [self keepBackdropImage: NULL];
    free(_drawnRects);
    [_outline release];
    [_parent release];
    [super dealloc];
}

- (void *) nativeWindow {
    return (void *) _window;
}

- (void) setAllowsParentDrawable: (BOOL) allowed {
    _allowsParentDrawable = allowed;
}

- (void) setSyncsToDisplay: (BOOL) syncs {
    if (syncs == _syncsToDisplay)
        return;
    _syncsToDisplay = syncs;
    if (_usingParentDrawable)
        [_parent setLayerDrawable: self syncsToDisplay: syncs];
}

// A borderless window whose content is a single full-size layer tree, such as
// a game's Metal view, presents that tree in the window itself rather than in
// a child window stacked on top. A compositor can then show the application's
// frames without compositing them (and drive variable refresh by them), which
// it cannot do for a child window. Any other subwindow keeps its own drawable.
- (void *) sharedCGLWindow {
    CGSize parentSize = [_parent frame].size;
    BOOL hasMetalWindows = NO;
    @synchronized(self) {
        hasMetalWindows = [_metalWindows count] > 0;
    }
    // A Metal layer's window is a child of this one, which has to stay mapped for it to show.
    BOOL coversParent =
            _allowsParentDrawable && _visible && !hasMetalWindows &&
            !([_parent styleMask] & NSWindowStyleMaskTitled) &&
            CGRectEqualToRect(_drawableFrame,
                              CGRectMake(0, 0, parentSize.width, parentSize.height));
    void *surface = coversParent ? [_parent layerDrawableFor: self] : NULL;
    BOOL usingParent = surface != NULL;

    if (usingParent != _usingParentDrawable) {
        _usingParentDrawable = usingParent;
        if (usingParent)
            [_parent acquireLayerDrawable: self syncsToDisplay: _syncsToDisplay];
        else
            [_parent releaseLayerDrawable: self];
    }
    [self updateMapping];
    return surface;
}

// A native Metal child needs this ancestor mapped even while the layer
// context is still drawing into the parent's GL drawable.
- (void) updateMapping {
    BOOL mapped = _visible && !_awaitsFirstPresent && (!_usingParentDrawable || [_metalWindows count] != 0);
    if (mapped == _mapped)
        return;
    _mapped = mapped;
    if (mapped)
        XMapWindow(_display, _window);
    else
        XUnmapWindow(_display, _window);
    [self tellParentOfChange];
}

// The parent asks the server about its children on its own connection, which has to have this change by then.
- (void) tellParentOfChange {
    XSync(_display, False);
    [_parent subWindowsDidChange];
}

// A child window that nothing was drawn into still covers what is below it (with whatever the server has there),
// unlike a Wayland subsurface without a buffer.
// Test: tests/appkit-opengl-unpresented-surface.m
- (void) showAtFirstPresent {
    _awaitsFirstPresent = YES;
    [self updateMapping];
}

// Mapped here, on the swapping thread, as a frame swapped to an unmapped window is lost. The connection is
// shared between threads (XInitThreads()).
- (void) willPresent {
    if (!_awaitsFirstPresent || [_parent windowHandle] == None)
        return;
    _awaitsFirstPresent = NO;
    if (_visible && !_usingParentDrawable) {
        _mapped = YES;
        XMapWindow(_display, _window);
        XSync(_display, False);
        [self performSelectorOnMainThread: @selector(tellParentOfChange) withObject: nil waitUntilDone: NO];
    }
}

- (void) show {
    _visible = YES;
    [self updateMapping];
}

- (void) hide {
    _visible = NO;
    [self updateMapping];
}

- (void) setFrame: (CGRect) frame {
    // The previous frame stays when the new one cannot be a window geometry, as
    // on the Wayland backend; handing it to the window system would resize the
    // window to nothing or wrap its 16-bit coordinates.
    if (!validSubWindowFrame(frame))
        return;
    _frame = frame;
    frame = [self convertFrame: frame];
    _drawableFrame = frame;

    O2Rect device = [_parent deviceRect: frame];
    device.size.width = fmax(device.size.width, 1.0);
    device.size.height = fmax(device.size.height, 1.0);

    XMoveResizeWindow(_display, _window, device.origin.x, device.origin.y,
                      device.size.width, device.size.height);
    [self placeMetalWindows];
    [self updateClipShape];
    [self tellParentOfChange];
}

- (void) parentHeightDidChange {
    [self setFrame: _frame];
}

// What the owner clips the frame to (a clip view above the view) is cut out of the child window with the shape
// extension, which the window system applies to what the window draws and to input alike; a child window is
// otherwise cropped only by its parent. The rect is in the coordinates of the frame, origin at the bottom left.
// Test: tests/appkit-layer-window-clipped-to-clip-view.m
- (void) setClipRect: (CGRect) clip {
    if (CGRectEqualToRect(clip, _clipRect))
        return;
    _clipRect = clip;
    [self updateClipShape];
    [self tellParentOfChange];
}

- (void) updateClipShape {
    int eventBase, errorBase;

    if (!XShapeQueryExtension(_display, &eventBase, &errorBase))
        return;
    const BOOL cut = [self isCutToDrawnMask];
    if (CGRectIsInfinite(_clipRect) && !(cut && (_outline != nil || !_maskKnown))) {
        XShapeCombineMask(_display, _window, ShapeBounding, 0, 0, None, ShapeSet);
        return;
    }

    // The part of the frame that shows, in the child window's own coordinates (points, origin at the top left),
    // then in its pixels like the window itself.
    CGRect shown = CGRectIsInfinite(_clipRect) ? _frame : CGRectIntersection(_frame, _clipRect);
    if (CGRectIsNull(shown) || CGRectIsEmpty(shown) || (cut && !_maskKnown)) {
        XShapeCombineRectangles(_display, _window, ShapeBounding, 0, 0, NULL, 0, ShapeSet, Unsorted);
        return;
    }
    CGFloat scale = [_parent backingScaleFactor];
    CGFloat left = (shown.origin.x - _frame.origin.x) * scale;
    CGFloat top = (CGRectGetMaxY(_frame) - CGRectGetMaxY(shown)) * scale;
    XRectangle rect;
    rect.x = (short) floor(left);
    rect.y = (short) floor(top);
    rect.width = (unsigned short) fmax(ceil(left + shown.size.width * scale) - rect.x, 1);
    rect.height = (unsigned short) fmax(ceil(top + shown.size.height * scale) - rect.y, 1);
    if (!cut || _outline == nil) {
        XShapeCombineRectangles(_display, _window, ShapeBounding, 0, 0, &rect, 1, ShapeSet, Unsorted);
        return;
    }

    XShapeCombineRectangles(_display, _window, ShapeBounding, 0, 0, (XRectangle *) [_outline bytes],
                            (int) ([_outline length] / sizeof(XRectangle)), ShapeSet, YXBanded);
    // The child windows of Metal layers are not in the mask: all of them shows.
    @synchronized(self) {
        for (NSValue *value in [_metalFrames objectEnumerator]) {
            CGRect frame = NSRectToCGRect([value rectValue]);
            O2Rect device = [self metalDeviceRectForFrame: frame];
            XRectangle metal = {(short) device.origin.x, (short) device.origin.y, (unsigned short) device.size.width,
                                (unsigned short) device.size.height};
            XShapeCombineRectangles(_display, _window, ShapeBounding, 0, 0, &metal, 1, ShapeUnion, Unsorted);
        }
    }
    XShapeCombineRectangles(_display, _window, ShapeBounding, 0, 0, &rect, 1, ShapeIntersect, Unsorted);
}

// Without a compositing manager the transparent pixels of a child window would be black. In a window that is not opaque it
// has the outline of what its owner draws instead, and the parent adds that to its own (see -[CGSWindowX11
// _applyContentsShape]). Until the owner has told it there is nothing of it on the screen.
// Test: tests/appkit-layer-backed-translucent-window-x11.sh
- (BOOL) isCutToDrawnMask {
    return _ownerTellsMask && [_parent isCutToContents];
}

- (void) ownerTellsDrawnMask {
    _ownerTellsMask = YES;
    [self updateClipShape];
}

// A Metal layer can be placed on any thread.
- (void) metalFramesDidChange {
    if (![self isCutToDrawnMask])
        return;
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread: _cmd withObject: nil waitUntilDone: NO];
        return;
    }
    [self updateClipShape];
    [self tellParentOfChange];
}

- (BOOL) waitsForDrawnMask {
    return [self isCutToDrawnMask] && (!_maskKnown || !CGSizeEqualToSize(_drawnRectsSize, [self drawablePixelSize]));
}

- (void) parentOpacityDidChange {
    if (!_ownerTellsMask)
        return;
    [self updateClipShape];
    [self tellParentOfChange];
    // for a new mask
    [[NSNotificationCenter defaultCenter] postNotificationName: CGSubWindowBackdropDidChangeNotification object: self];
}

// A subwindow draws at the display's scale, like the window that holds it.
- (CGFloat) backingScaleFactor {
    return [_parent backingScaleFactor];
}

// The pixel size of this window's own drawable (not its parent's), whole pixels
// as the OpenGL view requires.
- (CGSize) drawablePixelSize {
    NSSize device = [_parent deviceSize: _drawableFrame.size];
    return CGSizeMake(device.width, device.height);
}

- (BOOL) wantsDrawnMask {
    return [_parent takesMouseWhereDrawn] || [self isCutToDrawnMask];
}

- (void) setDrawnMask: (const uint8_t *) mask cell: (size_t) cell drawableSize: (CGSize) size swapFollows: (BOOL) swapFollows {
    // One of a drawable that has another size by now says nothing.
    if (mask != NULL && !CGSizeEqualToSize(size, [self drawablePixelSize]))
        return;
    free(_drawnRects);
    _drawnRects = NULL;
    _drawnRectsSize = size;
    if (mask != NULL)
        _drawnRects = CGSDrawnMaskCopyRects(mask, ((size_t) size.width + cell - 1) / cell, ((size_t) size.height + cell - 1) / cell,
                                            (double) cell * _drawableFrame.size.width / size.width, &_drawnRectCount);
    [_parent updateDrawnRects];

    NSData *outline = nil;
    size_t count = 0;
    const BOOL cut = [self isCutToDrawnMask];
    if (mask != NULL && cell == 1 && cut) {
        XRectangle *rects = X11MaskOutlineCreate(mask, 1, (size_t) size.width, (int) size.width, (int) size.height, &count);
        if (rects != NULL)
            outline = [[NSData alloc] initWithBytesNoCopy: rects length: count * sizeof(XRectangle) freeWhenDone: YES];
    }
    const BOOL same = _maskKnown && (outline == _outline || [outline isEqualToData: _outline]);
    // One with larger squares was asked for before the subwindow was cut to it.
    _maskKnown = mask == NULL || cell == 1;
    [_outline release];
    _outline = outline;
    if (cut && !same) {
        [self updateClipShape];
        [self tellParentOfChange];
    }
}

static void appendDrawnRect(NSMutableData *rects, CGRect rect) {
    if (CGRectIsNull(rect) || CGRectIsEmpty(rect))
        return;
    CGSDrawnRect drawn = {(int32_t) floor(rect.origin.x), (int32_t) floor(rect.origin.y), 0, 0};
    drawn.width = (int32_t) ceil(CGRectGetMaxX(rect)) - drawn.x;
    drawn.height = (int32_t) ceil(CGRectGetMaxY(rect)) - drawn.y;
    [rects appendBytes: &drawn length: sizeof(drawn)];
}

// The child windows of Metal layers lie inside this one. What they show is not in the mask: all of them counts.
- (void) appendDrawnRectsTo: (NSMutableData *) rects {
    if (!_visible || _awaitsFirstPresent)
        return;
    CGRect shown = CGRectIsInfinite(_clipRect) ? _frame : CGRectIntersection(_frame, _clipRect);
    if (CGRectIsNull(shown) || CGRectIsEmpty(shown))
        return;
    shown = [self convertFrame: shown];
    if (_drawnRects == NULL || !CGSizeEqualToSize(_drawnRectsSize, [self drawablePixelSize])) {
        appendDrawnRect(rects, shown);
        return;
    }
    for (size_t i = 0; i < _drawnRectCount; i++)
        appendDrawnRect(rects, CGRectIntersection(shown, CGRectMake(_drawableFrame.origin.x + _drawnRects[i].x,
                                                                    _drawableFrame.origin.y + _drawnRects[i].y,
                                                                    _drawnRects[i].width, _drawnRects[i].height)));
    @synchronized(self) {
        for (NSValue *value in [_metalFrames objectEnumerator]) {
            CGRect frame = NSRectToCGRect([value rectValue]);
            frame.origin.x += _drawableFrame.origin.x;
            frame.origin.y = CGRectGetMaxY(_drawableFrame) - CGRectGetMaxY(frame);
            appendDrawnRect(rects, CGRectIntersection(shown, frame));
        }
    }
}

// A Metal layer's surface is a child window of this one, where the layer is in the tree.

// The layer's frame (points, lower left origin, relative to this window's content) in the
// pixels of the child window, whose origin is at the upper left.
- (O2Rect) metalDeviceRectForFrame: (CGRect) frame {
    CGFloat scale = [_parent backingScaleFactor];
    CGFloat top = _drawableFrame.size.height - CGRectGetMaxY(frame);
    O2Rect device;
    device.origin.x = floor(frame.origin.x * scale + 0.5);
    device.origin.y = floor(top * scale + 0.5);
    device.size = [_parent deviceSize: frame.size];
    device.size.width = fmax(device.size.width, 1.0);
    device.size.height = fmax(device.size.height, 1.0);
    return device;
}

// A Metal window is placed from this window's height, but a layer only asks for a move when its own frame changes.
// It may have got its new frame before this window did: a view that sets the drawable size while it is resized.
// Test: tests/appkit-x11-metal-window-follows-resize.m
- (void) placeMetalWindows {
    NSMutableArray *placements = [NSMutableArray array];
    @synchronized(self) {
        for (CAMetalLayer *layer in [[_metalWindows keyEnumerator] allObjects]) {
            NSNumber *handle = [_metalWindows objectForKey: layer];
            NSValue *frame = [_metalFrames objectForKey: layer];
            if (handle != nil && frame != nil)
                [placements addObject: [NSArray arrayWithObjects: handle, frame, nil]];
        }
    }
    for (NSArray *placement in placements) {
        O2Rect device = [self metalDeviceRectForFrame: NSRectToCGRect([[placement objectAtIndex: 1] rectValue])];
        XMoveWindow(_display, [[placement objectAtIndex: 0] unsignedLongValue], device.origin.x, device.origin.y);
    }
}

- (CGSize) pixelSizeForMetalSurfaceFrame: (CGRect) frame {
    O2Rect device = [self metalDeviceRectForFrame: frame];
    return CGSizeMake(device.size.width, device.size.height);
}

- (void) describeMetalWindow: (Window) window
                      device: (O2Rect) device
                     surface: (CANativeSurface *) surface {
    surface->kind = CANativeSurfaceKindXlib;
    surface->display = _display;
    surface->window = window;
    surface->surface = NULL;
    surface->pixelSize = CGSizeMake(device.size.width, device.size.height);
}

- (BOOL) createMetalSurface: (CANativeSurface *) surface
                   forLayer: (CAMetalLayer *) layer
                      frame: (CGRect) frame {
    NSNumber *existing = nil;
    @synchronized(self) {
        if (_metalWindows == nil)
            _metalWindows = [[NSMapTable mapTableWithWeakToStrongObjects] retain];
        if (_metalFrames == nil)
            _metalFrames = [[NSMapTable mapTableWithWeakToStrongObjects] retain];
        if (_ownedMetalWindows == nil)
            _ownedMetalWindows = [[NSMutableSet alloc] init];
        existing = [_metalWindows objectForKey: layer];
    }
    if (existing != nil)
        return [self updateMetalSurface: surface forLayer: layer frame: frame];
    if ([_parent windowHandle] == None || !validSubWindowFrame(frame))
        return NO;

    O2Rect device = [self metalDeviceRectForFrame: frame];
    Window window = XCreateSimpleWindow(_display, _window, device.origin.x, device.origin.y,
                                        device.size.width, device.size.height, 0, 0, 0);
    if (window == None)
        return NO;
    NSNumber *handle = [NSNumber numberWithUnsignedLong: window];
    @synchronized(self) {
        [_metalWindows setObject: handle forKey: layer];
        [_metalFrames setObject: [NSValue valueWithRect: NSRectFromCGRect(frame)] forKey: layer];
        [_ownedMetalWindows addObject: handle];
    }
    [self metalFramesDidChange];
    [self updateMapping];

    // the layer's frames cover every pixel
    XSetWindowBackgroundPixmap(_display, window, None);
    XMapWindow(_display, window);
    // the Vulkan surface is made only after the server knows the window
    // and its ancestor's updated mapping.
    XSync(_display, False);

    [self describeMetalWindow: window device: device surface: surface];
    return YES;
}

- (BOOL) updateMetalSurface: (CANativeSurface *) surface
                   forLayer: (CAMetalLayer *) layer
                      frame: (CGRect) frame {
    NSNumber *handle = nil;
    @synchronized(self) {
        handle = [[_metalWindows objectForKey: layer] retain];
    }
    if (handle == nil || [_parent windowHandle] == None || !validSubWindowFrame(frame)) {
        [handle release];
        return NO;
    }
    @synchronized(self) {
        [_metalFrames setObject: [NSValue valueWithRect: NSRectFromCGRect(frame)] forKey: layer];
    }
    [self metalFramesDidChange];

    Window window = [handle unsignedLongValue];
    [handle release];
    O2Rect device = [self metalDeviceRectForFrame: frame];
    XMoveResizeWindow(_display, window, device.origin.x, device.origin.y,
                      device.size.width, device.size.height);
    [self describeMetalWindow: window device: device surface: surface];
    return YES;
}

- (void) clearMetalSurfaceLayer: (CAMetalLayer *) layer {
    @synchronized(self) {
        [_metalWindows removeObjectForKey: layer];
    }
}

- (void) releaseMetalWindow: (CANativeSurface) surface destroyWindow: (BOOL) destroyWindow {
    if (surface.kind != CANativeSurfaceKindXlib || surface.window == None)
        return;
    NSNumber *handle = [NSNumber numberWithUnsignedLong: surface.window];
    @synchronized(self) {
        if (![_ownedMetalWindows containsObject: handle])
            return;
        if (destroyWindow)
            [_ownedMetalWindows removeObject: handle];
        if ([_metalWindows count] > 0) {
            for (CAMetalLayer *layer in [[_metalWindows keyEnumerator] allObjects]) {
                if ([[_metalWindows objectForKey: layer] unsignedLongValue] == surface.window)
                    [_metalWindows removeObjectForKey: layer];
            }
        }
    }
    if ([_parent windowHandle] != None) {
        if (destroyWindow)
            XDestroyWindow(_display, surface.window);
        else
            XUnmapWindow(_display, surface.window);
        [self updateMapping];
        XFlush(_display);
    }
}

- (void) detachMetalSurface: (CANativeSurface) surface {
    [self releaseMetalWindow: surface destroyWindow: NO];
}

- (void) detachMetalSurfaceForLayer: (CAMetalLayer *) layer {
    CANativeSurface surface = {};
    @synchronized(self) {
        NSNumber *handle = [_metalWindows objectForKey: layer];
        if (handle == nil)
            return;
        surface.kind = CANativeSurfaceKindXlib;
        surface.display = _display;
        surface.window = [handle unsignedLongValue];
    }
    [self releaseMetalWindow: surface destroyWindow: NO];
}

- (void) destroyMetalSurface: (CANativeSurface) surface {
    [self releaseMetalWindow: surface destroyWindow: YES];
}

@end
