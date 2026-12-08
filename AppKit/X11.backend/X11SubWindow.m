#import "X11SubWindow.h"
#import "X11Display.h"
#import "X11Window.h"
#import <AppKit/NSWindow.h>
#import <X11/extensions/shape.h>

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
    frame.origin.y = [_parent frame].size.height - CGRectGetMaxY(frame);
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

    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(parentBackingDidFlush:)
                                                 name: X11WindowBackingDidFlushNotification
                                               object: parent];
    [self show];
    return self;
}

- (void) parentBackingDidFlush: (NSNotification *) note {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: CGSubWindowBackdropDidChangeNotification
                          object: self];
}

// The parent's drawn pixels beneath the subwindow; a child window is a plain
// opaque X window, so the layer tree blends against these itself.
- (CGImageRef) createBackdropImage {
    return (CGImageRef) [_parent createBackingImageInDeviceRect: [_parent deviceRect: _drawableFrame]];
}

- (void) dealloc {
    // the child windows go with this one
    [_ownedMetalWindows release];
    [_metalWindows release];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    if (_usingParentDrawable)
        [_parent releaseLayerDrawable: self];
    // Invalidating the parent already destroyed its X window with all its children.
    // Destroying this one again is a BadWindow error, and the id may be reused.
    if ([_parent windowHandle] != None)
        XDestroyWindow(_display, _window);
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

// The subwindow is shown while it is visible and draws into its own drawable.
- (void) updateMapping {
    BOOL mapped = _visible && !_usingParentDrawable;
    if (mapped == _mapped)
        return;
    _mapped = mapped;
    if (mapped)
        XMapWindow(_display, _window);
    else
        XUnmapWindow(_display, _window);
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
    [self updateClipShape];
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
}

- (void) updateClipShape {
    int eventBase, errorBase;

    if (!XShapeQueryExtension(_display, &eventBase, &errorBase))
        return;
    if (CGRectIsInfinite(_clipRect)) {
        XShapeCombineMask(_display, _window, ShapeBounding, 0, 0, None, ShapeSet);
        return;
    }

    // The part of the frame that shows, in the child window's own coordinates (points, origin at the top left),
    // then in its pixels like the window itself.
    CGRect shown = CGRectIntersection(_frame, _clipRect);
    if (CGRectIsNull(shown) || CGRectIsEmpty(shown)) {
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
    XShapeCombineRectangles(_display, _window, ShapeBounding, 0, 0, &rect, 1, ShapeSet, Unsorted);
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
    // the layer's frames cover every pixel
    XSetWindowBackgroundPixmap(_display, window, None);
    XMapWindow(_display, window);
    // the Vulkan surface is made for a window the server knows
    XSync(_display, False);

    NSNumber *handle = [NSNumber numberWithUnsignedLong: window];
    @synchronized(self) {
        [_metalWindows setObject: handle forKey: layer];
        [_ownedMetalWindows addObject: handle];
    }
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

- (void) destroyMetalSurfaceForLayer: (CAMetalLayer *) layer {
    CANativeSurface surface = {};
    @synchronized(self) {
        NSNumber *handle = [_metalWindows objectForKey: layer];
        if (handle == nil)
            return;
        surface.kind = CANativeSurfaceKindXlib;
        surface.display = _display;
        surface.window = [handle unsignedLongValue];
    }
    [self releaseMetalWindow: surface destroyWindow: YES];
}

@end
