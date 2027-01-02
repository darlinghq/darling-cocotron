#import <CoreGraphics/CGSDrawnMask.h>
#import <CoreGraphics/CGSubWindow.h>
#import <QuartzCore/CAMetalLayerSurface.h>
#import <X11/Xlib.h>

@class X11Window;

@interface X11SubWindow : CGSubWindow <CAMetalLayerSurfaceProvider> {
    X11Window *_parent;
    Display *_display;
    Window _window;
    CGRect _drawableFrame; // in the parent's coordinate space, points
    CGRect _frame;         // as given by the owner: window coordinates, origin at the bottom left
    CGRect _clipRect;      // what shows of _frame, in the same coordinates; CGRectInfinite shows all of it
    BOOL _visible;
    BOOL _mapped;
    BOOL _awaitsFirstPresent;
    BOOL _allowsParentDrawable;
    BOOL _usingParentDrawable;
    BOOL _syncsToDisplay;
    // The child windows Metal layers present to, by layer (not retained): Window values.
    NSMapTable *_metalWindows;
    // The frames those layers gave them (NSValues), by layer.
    NSMapTable *_metalFrames;
    // All live X11 child Windows created for Metal layers, including detached ones
    // awaiting deferred destruction after swapchain/VkSurfaceKHR teardown.
    NSMutableSet *_ownedMetalWindows;
    // What the owner last drew in its -backdropCaptureRect, and where (pixels of the drawable, origin at the top left).
    NSData *_backdropPixels;
    size_t _backdropBytesPerRow;
    CGRect _backdropPixelsRect;
    // The last -createBackdropImage, its pixels, and where they differ from those before.
    CGImageRef _backdropImage;
    CFDataRef _backdropImagePixels;
    CGRect _backdropImageDamage;
    BOOL _backdropImageIsPlain; // the parent's pixels alone
    // What the owner draws, in points of the whole frame, for a drawable of this size; NULL: not known, all of it. On the
    // main thread.
    CGSDrawnRect *_drawnRects;
    size_t _drawnRectCount;
    CGSize _drawnRectsSize;
    // The same as XRectangles in pixels, for a subwindow that is cut to it; nil: not known, or all of it (_maskKnown).
    NSData *_outline;
    BOOL _ownerTellsMask;
    BOOL _maskKnown;
}

- initWithParentWindow: (X11Window *) parent frame: (CGRect) frame;

// What the layer context sizes its GL viewport from: without these, the
// CGSubWindow defaults (1.0 and CGSizeZero) would give a scaled subwindow a
// viewport that shows a fraction of it.
- (CGFloat) backingScaleFactor;
- (CGSize) drawablePixelSize;

// The server lost what was presented in the window.
- (void) windowSystemDidExpose;

// The window that holds this one has a new height (see -[X11Window placeSubWindows]).
- (void) parentHeightDidChange;
- (void) parentOpacityDidChange;
// Appends where this subwindow draws something, in points from the upper left corner of the parent (CGSDrawnRect).
- (void) appendDrawnRectsTo: (NSMutableData *) rects;
@end
