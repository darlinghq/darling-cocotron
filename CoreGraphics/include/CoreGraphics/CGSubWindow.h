#ifdef __OBJC__

#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CGImage.h>
#import <Foundation/Foundation.h>

// Posted, with the subwindow as the object, when the parent window's pixels under it
// have been redrawn.
extern NSString *const CGSubWindowBackdropDidChangeNotification;

// Posted, with the subwindow as the object, when the window system lost pixels that had been presented in it (it was
// uncovered or shown again): the owner presents the whole frame again. Window systems that keep them do not post it.
extern NSString *const CGSubWindowContentsWereLostNotification;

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
// It is the same object as the last time while the pixels are the same.
- (CGImageRef) createBackdropImage;
// Where the last image differs from the one returned before it: pixels, origin at the top left; CGRectInfinite when
// that is not known.
- (CGRect) backdropImageDamage;

// Nor can it blend with the child windows of the same parent beneath it, so a subwindow's backdrop also holds what
// the subwindows below it show there. The owner reads back what it drew in this rectangle of its drawable (pixels,
// origin at the top left) after each frame and passes it to -setBackdropPixels:bytesPerRow:inRect:, for the
// subwindows above that cover it. CGRectNull, the default, when there are none (or the backend blends on its own).
- (CGRect) backdropCaptureRect;
// The pixels the owner drew in the -backdropCaptureRect it was given: RGBA, 8 bits each, the top row first.
- (void) setBackdropPixels: (const void *) pixels bytesPerRow: (size_t) bytesPerRow inRect: (CGRect) rect;

// Whether the backend wants to know where the owner draws something, because the window takes the mouse only there (see
// CGSDrawnMask.h). An owner that does not tell it covers the whole subwindow. The default is NO.
- (BOOL) wantsDrawnMask;
// The mask of a frame that was drawn, with a byte for a square of `cell` pixels of a drawable of this size; NULL when the
// owner cannot tell. On the main thread. swapFollows: the owner swaps the drawable right after this.
- (void) setDrawnMask: (const uint8_t *) mask cell: (size_t) cell drawableSize: (CGSize) size swapFollows: (BOOL) swapFollows;
// The owner passes masks when they are wanted.
- (void) ownerTellsDrawnMask;
// Whether the backend cuts the subwindow to the mask, which then has to have a byte for each pixel. The default is NO.
- (BOOL) isCutToDrawnMask;
// Whether it shows nothing until it has a mask, so that the one of a frame has to be there before the swap.
- (BOOL) waitsForDrawnMask;

// For the surface of an application's OpenGL context, which shows nothing until a frame was swapped to it:
// -showAtFirstPresent keeps the subwindow out of sight, and -willPresent, called on the swapping thread before its
// first swap, shows it. Backends whose subwindows are invisible without a frame need neither.
- (void) showAtFirstPresent;
- (void) willPresent;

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
