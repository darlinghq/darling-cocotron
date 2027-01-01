#import <ApplicationServices/ApplicationServices.h>
#import <QuartzCore/LegacyIvarLayout.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/CABase.h>

CA_EXPORT NSString *const kCARendererColorSpace;
CA_EXPORT NSString *const kCARendererMetalCommandQueue;
// Exported by QuartzCore (listed in the macOS SDK QuartzCore.tbd) but not declared in the public SDK headers.
CA_EXPORT NSString *const kCARendererClearsDestination;

@class CALayer, O2Surface;

@interface CARenderer : NSObject {
    NS_EXTRA_IVARS_BEGIN(CARenderer)
        void *_cglContext;
        CGRect _bounds;
        CALayer *_rootLayer;
        BOOL _clearsToTransparent;
        CGImageRef _backdropImage;
        unsigned int _backdropTexture;
        unsigned int _roundedClipProgram;
        BOOL _roundedClipUnavailable;
        unsigned int _backdropBlurProgram;
        BOOL _backdropBlurUnavailable;
        struct CARendererBackdropCache *_backdropCache;
        unsigned int _maskProgram;
        BOOL _maskUnavailable;
        unsigned int _filterProgram;
        BOOL _filterUnavailable;
        BOOL _compositesOnly;
        BOOL _backdropUploaded;
        // The layers were laid out, displayed and compared for the next -render, see -_prepareFrameInRect:...
        BOOL _prepared;
        BOOL _comparedBackdrop; // the tree had a backdrop then
        NSData *_backdropCaptures;
        CGRect _partialRect;
        NSMutableArray *_shadowCache;
        NSUInteger _shadowCacheBytes;
        uint64_t _shadowCacheUse;
        uint64_t _shadowCacheFrame;
        void *_shadowCacheContext;
        BOOL _inFrame;
        CFTimeInterval _frameTime;
        BOOL _tracksUpdates;
        BOOL _updateComputed;
        BOOL _externalDamage;
        CGRect _updateBounds;
        CGRect _changedSinceCompared;
        CFTimeInterval _comparedTime;
        CFDictionaryRef _layerStates;
        unsigned int _shadowFramebuffer;
        unsigned int _shadowScratch[2];
        int _shadowScratchSize[2][2];
        unsigned int _shadowSpare;
        int _shadowSpareSize[2];
        BOOL _makingShadow;
        uint64_t _shadowScratchFrame;
        // Textures that rounded and masked layers are drawn through, newest first
        struct { unsigned int texture, framebuffer; int width, height; } _offscreens[8];
        uint64_t _offscreenFrame;
    NS_EXTRA_IVARS_END(CARenderer)
}

@property(assign) CGRect bounds;
@property(retain) CALayer *layer;

+ (CARenderer *) rendererWithCGLContext: (void *) cglContext
                                options: (NSDictionary *) options;

- (void) beginFrameAtTime: (CFTimeInterval) currentTime
                timeStamp: (CVTimeStamp *) timeStamp;

// The part of bounds that differs from the previous frame, and what -addUpdateRect: added.
// CGRectNull when nothing does, and outside a frame.
- (CGRect) updateBounds;
// Adds to the update region of the current frame; ignored outside a frame.
- (void) addUpdateRect: (CGRect) rect;

- (void) render;

// When the layers change next: the time of this frame while an animation runs, the time the
// next one begins, or infinity. Infinity outside a frame too.
- (CFTimeInterval) nextFrameTime;

- (void) endFrame;

@end
