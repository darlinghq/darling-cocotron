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
        int _backdropDestination;
        unsigned int _maskProgram;
        BOOL _maskUnavailable;
        BOOL _compositesOnly;
        NSMutableArray *_shadowCache;
        NSUInteger _shadowCacheBytes;
        uint64_t _shadowCacheUse;
        uint64_t _shadowCacheFrame;
        void *_shadowCacheContext;
        BOOL _inFrame;
        BOOL _rendered;
        BOOL _tracksUpdates;
        CFTimeInterval _frameTime;
        CGRect _addedRect;
        CGRect _changedRect;
        NSMutableDictionary *_drawnLayers;
        NSMutableDictionary *_frameLayers;
        CGRect _drawnBounds;
    NS_EXTRA_IVARS_END(CARenderer)
}

@property(assign) CGRect bounds;
@property(retain) CALayer *layer;

+ (CARenderer *) rendererWithCGLContext: (void *) cglContext
                                options: (NSDictionary *) options;

- (void) beginFrameAtTime: (CFTimeInterval) currentTime
                timeStamp: (CVTimeStamp *) timeStamp;

- (void) addUpdateRect: (CGRect) rect;

- (CGRect) updateBounds;

- (CFTimeInterval) nextFrameTime;

- (void) render;

- (void) endFrame;

@end
