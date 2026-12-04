#ifdef __OBJC__

#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CGImage.h>
#import <Foundation/Foundation.h>

// Posted, with the subwindow as the object, when the parent window's pixels under it
// have been redrawn.
extern NSString *const CGSubWindowBackdropDidChangeNotification;

@interface CGSubWindow : NSObject

- (void *) nativeWindow;

// Whether the owner may draw into the parent window's own drawable instead of
// this subwindow's while the subwindow covers the whole parent (NO by default).
- (void) setAllowsParentDrawable: (BOOL) allowed;
// Whether what the owner draws waits for the display refresh.
- (void) setSyncsToDisplay: (BOOL) syncs;
// The parent window's drawable (a CGL window) when the owner may and can draw
// into it, NULL to draw into -nativeWindow. The parent keeps it. Called again,
// it re-evaluates, as the subwindow's or its parent's geometry may have changed.
- (void *) sharedCGLWindow;

// Physical drawable pixels per logical point (1 for unscaled backends).
- (CGFloat) backingScaleFactor;

// Exact allocated drawable size, or CGSizeZero when this backend does not
// expose it. Nonzero dimensions must be positive integral physical pixels.
- (CGSize) drawablePixelSize;

// A native child window cannot blend with its parent, so a layer tree drawn into it
// shows its transparent areas through to what the parent window has drawn beneath
// the subwindow, which the owner draws first. Returns a copy of those pixels as a
// new image to release, or NULL when the backend blends on its own (or has none).
- (CGImageRef) createBackdropImage;

// Present after a successful drawable swap, on the window/UI thread.
- (void) flush;
- (BOOL) requiresMainThreadPresentation;

// Refresh rate in millihertz of the output the window is shown on, or 0 when
// the backend does not know. The OpenGL layer paces swaps to it.
- (uint32_t) refreshMillihertz;

// An OpenGL layer in this subwindow wants its content to use extended dynamic
// range. Layers are tracked separately so one layer turning the property off
// does not turn it off for another; backends without EDR presentation ignore it.
- (void) setWantsExtendedDynamicRangeContent: (BOOL) wants forLayer: (id) layer;

- (void) show;
- (void) hide;

- (void) setFrame: (CGRect) frame;

// The part of the frame that shows, in the coordinates of the frame (those of the parent window, origin at
// its bottom left). CGRectInfinite, the default, shows all of it; a rect that does not meet the frame hides
// the subwindow. Backends that cannot crop a child window show all of it.
- (void) setClipRect: (CGRect) clip;

// Whether the subwindow is shown without blending it with what lies beneath it, whatever alpha the owner
// draws into it (the default is NO: the alpha is blended where the backend can). An OpenGL context with a
// destination alpha shows its surface like this by default (NSOpenGLCPSurfaceOpacity). Backends whose child
// windows never blend ignore it.
- (void) setOpaque: (BOOL) opaque;

@end

#endif
