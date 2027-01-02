#import <CoreGraphics/CGSubWindow.h>
#import <Onyx2D/O2Exceptions.h>

NSString *const CGSubWindowBackdropDidChangeNotification = @"CGSubWindowBackdropDidChange";
NSString *const CGSubWindowContentsWereLostNotification = @"CGSubWindowContentsWereLost";

@implementation CGSubWindow

- (void *) nativeWindow {
    O2InvalidAbstractInvocation();
    return NULL;
}

// Backends without a parent drawable to lend never lend one.
- (void) setAllowsParentDrawable: (BOOL) allowed {
}

- (void) setSyncsToDisplay: (BOOL) syncs {
}

- (void *) sharedCGLWindow {
    return NULL;
}

- (CGImageRef) createBackdropImage { return NULL; }
- (CGRect) backdropImageDamage { return CGRectInfinite; }
- (CGRect) backdropCaptureRect { return CGRectNull; }
- (void) setBackdropPixels: (const void *) pixels bytesPerRow: (size_t) bytesPerRow inRect: (CGRect) rect {
    (void) pixels;
    (void) bytesPerRow;
    (void) rect;
}
- (BOOL) wantsDrawnMask { return NO; }
- (void) setDrawnMask: (const uint8_t *) mask cell: (size_t) cell drawableSize: (CGSize) size swapFollows: (BOOL) swapFollows {
    (void) mask;
    (void) cell;
    (void) size;
    (void) swapFollows;
}
- (void) ownerTellsDrawnMask {
}
- (BOOL) isCutToDrawnMask { return NO; }
- (BOOL) waitsForDrawnMask { return NO; }
- (CGFloat) backingScaleFactor { return 1.0; }
- (CGSize) drawablePixelSize { return CGSizeZero; }
- (void) flush {}
- (BOOL) requiresMainThreadPresentation { return NO; }
- (uint32_t) refreshMillihertz { return 0; }
- (void) setWantsExtendedDynamicRangeContent: (BOOL) wants forLayer: (id) layer {
    (void) wants;
    (void) layer;
}

- (void) show {
    O2InvalidAbstractInvocation();
}

- (void) hide {
    O2InvalidAbstractInvocation();
}

- (void) setFrame: (CGRect) frame {
    O2InvalidAbstractInvocation();
}

- (void) setClipRect: (CGRect) clip {
}

- (void) setOpaque: (BOOL) opaque {
}

- (void) showAtFirstPresent {
}

- (void) willPresent {
}

@end
