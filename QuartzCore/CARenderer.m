#define GL_GLEXT_PROTOTYPES 1
#import "CARetire.h"
#import <Foundation/NSAutoreleasePool.h>
#import <CoreVideo/CoreVideo.h>
#import <IOSurface/IOSurface.h>
#import <Onyx2D/O2Color.h>
#import <Onyx2D/O2Surface.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/CAAnimation.h>
#import <QuartzCore/CAGradientLayer.h>
#import <QuartzCore/CAScrollLayer.h>
#import <QuartzCore/CAShapeLayer.h>
#import <QuartzCore/CATextLayer.h>
#import <QuartzCore/CATiledLayer.h>
#import "CADynamicProperties.h"
#import "CAPathSegments.h"
#import "CABackdropLayer.h"
#import <QuartzCore/CAMediaTimingFunction.h>
#import <QuartzCore/CARenderer.h>
#import <QuartzCore/CATransformLayer.h>
#import <QuartzCore/CAAnimationGroup.h>
#import <QuartzCore/CASpringAnimation.h>
#import <QuartzCore/CATransition.h>
#import <QuartzCore/CAValueFunction.h>
#import "CALayerInternal.h"
#import "CAAnimationInternal.h"
#import <QuartzCore/CALayerHost.h>

#import <objc/runtime.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

@interface CALayer (PrivateMultiplyColor)
- (CGColorRef) contentsMultiplyColor;
- (NSString *) contentsSwizzle;
@end

@interface CASpringAnimation (Private)
- (CGFloat) _springProgressAtTime: (CFTimeInterval) t;
@end

@interface CAMediaTimingFunction (Private)
- (float) _solveForInput: (float) input;
@end

NSString *const kCARendererColorSpace = @"kCARendererColorSpace";
NSString *const kCARendererMetalCommandQueue = @"kCARendererMetalCommandQueue";
NSString *const kCARendererClearsDestination = @"kCARendererClearsDestination";

// The order of the positions of sublayers (NSNumbers) by depth; the context is the depths. The array position is the
// tie-break.
static NSInteger compareDepths(id a, id b, void *context) {
    const CGFloat *depths = context;
    NSUInteger ia = [a unsignedIntegerValue], ib = [b unsignedIntegerValue];

    if (depths[ia] != depths[ib])
        return depths[ia] < depths[ib] ? NSOrderedAscending : NSOrderedDescending;
    return ia < ib ? NSOrderedAscending : NSOrderedDescending;
}

void CATexImage2DCGImage(CGImageRef image);

// What NSImage contents answer. -layerContentsForContentsScale: gives the image for a layer's
// scale; -CGImageForProposedRect:context:hints: is NSImage's public way to produce a CGImage.
// Whether SwiftUI's private proxy image object answers either is unverified.
@protocol CARendererImageSource
- (id) layerContentsForContentsScale: (CGFloat) scale;
- (CGImageRef) CGImageForProposedRect: (NSRect *) proposedDestRect
                              context: (id) referenceContext
                                hints: (NSDictionary *) hints;
@end

static IMP defaultDrawLayerContentsIMP = NULL;
static IMP defaultDrawLayerContentsFlippedIMP = NULL;

typedef struct {
    GLuint texture;
    GLint width, height;
} CARendererBackdropTexture;

@interface CARendererBackdropEntry : NSObject {
@public
    CARendererBackdropTexture image;
    CGRect capture, filterRect, bounds;
    GLdouble matrix[16];
    CGFloat sigma;
    uint64_t frame;
    NSUInteger prefixCount;
    BOOL valid;
}
@end

@implementation CARendererBackdropEntry
@end

typedef struct {
    uint32_t identity;
    unsigned long stamp;
    CGFloat radius;
    CGRect extent;
} CARendererBackdropInput;

typedef struct CARendererBackdropCache {
    CGLContextObj context;
    NSMutableDictionary *entries;
    NSMutableData *inputs;
    CARendererBackdropTexture scratch[3];
    CARendererBackdropTexture filter[3];
    GLuint framebuffer, blurProgram, reduceProgram, paintProgram, mergeProgram;
    GLint viewport[4], destination;
    GLdouble projection[16];
    NSUInteger inputCount;
    CGRect damage;
    BOOL changed, uncacheable, attempted, paintAttempted, clearsToTransparent;
} CARendererBackdropCache;

@interface CARendererShadowCacheEntry : NSObject {
@public
    uint32_t _identity;
    GLuint _texture;
    NSUInteger _bytes;
    uint64_t _lastUse;
    uint64_t _lastFrame;
    NSData *_state;
    CGPathRef _path;
    CGFloat _radius;
    BOOL _parentFlipped;
    CGPoint _boundsOrigin;
    CGFloat _scale[2];
    CGFloat _sigma[2];
    GLint _origin[2];
    GLint _size[2];
    GLint _level;
    NSData *_shape;     // set for a texture shared by every layer of one shape
}
@end

@implementation CARendererShadowCacheEntry

- (void) dealloc {
    [_state release];
    [_shape release];
    if (_path != NULL)
        CGPathRelease(_path);
    [super dealloc];
}

@end

// What the picture of a shadow that layers share is drawn from: the values their shapes were compared by, and nothing
// else. Another thread may change the layers themselves in the meantime.
@interface CARendererShapeLayer : CALayer
@end

@implementation CARendererShapeLayer

// The setters are not used because they would begin a transaction on this thread.
- initWithSize: (CGSize) size
       cornerRadius: (CGFloat) cornerRadius
            corners: (CACornerMask) corners
         continuous: (BOOL) continuous
    backgroundAlpha: (CGFloat) backgroundAlpha
        borderWidth: (CGFloat) borderWidth
        borderAlpha: (CGFloat) borderAlpha
{
    self = [super init];
    if (self != nil) {
        NS_EXTRA(CALayer, self)->_bounds.size = size;
        NS_EXTRA(CALayer, self)->_cornerRadius = cornerRadius;
        NS_EXTRA(CALayer, self)->_maskedCorners = corners;
        if (continuous) {
            [NS_EXTRA(CALayer, self)->_cornerCurve release];
            NS_EXTRA(CALayer, self)->_cornerCurve = [kCACornerCurveContinuous copy];
        }
        NS_EXTRA(CALayer, self)->_backgroundColor = CGColorCreateGenericRGB(0, 0, 0, backgroundAlpha);
        NS_EXTRA(CALayer, self)->_borderWidth = borderWidth;
        NS_EXTRA(CALayer, self)->_borderColor = CGColorCreateGenericRGB(0, 0, 0, borderAlpha);
    }
    return self;
}

@end

typedef struct {
    uint32_t identity;
    uint32_t generation;
} CARendererShadowLayerState;

static BOOL shadowCacheSupportsLayerClass(Class cls) {
    return cls == [CALayer class] || cls == [CAGradientLayer class] ||
           cls == [CAScrollLayer class] || cls == [CAShapeLayer class] ||
           cls == [CATextLayer class] || cls == [CATiledLayer class] ||
           cls == [CATransformLayer class];
}

static BOOL shadowCacheSupportsLayer(CALayer *layer) {
    return shadowCacheSupportsLayerClass([layer class]) || [layer _canCacheRendererShadow];
}

// Whether an animation can only move, fade or recolour a shadow, not change what casts it: the
// silhouette of a layer is drawn in its own coordinates at full opacity.
static BOOL animationKeepsSilhouette(CAAnimation *animation) {
    if ([animation isKindOfClass: [CAAnimationGroup class]]) {
        for (CAAnimation *member in [(CAAnimationGroup *) animation animations]) {
            if (!animationKeepsSilhouette(member))
                return NO;
        }
        return YES;
    }
    if (![animation isKindOfClass: [CAPropertyAnimation class]])
        return NO;
    NSString *keyPath = [(CAPropertyAnimation *) animation keyPath];
    NSRange dot = [keyPath rangeOfString: @"."];
    NSString *property = dot.location == NSNotFound ? keyPath : [keyPath substringToIndex: dot.location];
    // A transform, shadow radius or shadow path changes what the texture is made from, which
    // is compared with it.
    static NSString *const kept[] = {@"position", @"opacity", @"zPosition", @"transform", @"shadowOpacity",
                                     @"shadowOffset", @"shadowColor", @"shadowRadius", @"shadowPath"};
    for (size_t i = 0; i < sizeof(kept) / sizeof(kept[0]); i++) {
        if ([property isEqualToString: kept[i]])
            return YES;
    }
    return NO;
}

static BOOL animationsKeepSilhouette(CALayer *layer) {
    for (NSString *key in [layer animationKeys]) {
        if (!animationKeepsSilhouette([layer animationForKey: key]))
            return NO;
    }
    return YES;
}

// root is the layer that casts the shadow; its sublayers must not animate at all.
static BOOL shadowLayerCanBeCached(CALayer *layer, BOOL root) {
    if (!shadowCacheSupportsLayer(layer) || [layer _shadowIdentity] == 0 ||
        ([layer _hasAnyAnimations] && !(root && animationsKeepSilhouette(layer))))
        return NO;
    if ([[layer filters] count] != 0 || [[layer backgroundFilters] count] != 0 ||
        [layer compositingFilter] != nil)
        return NO;

    id contents = [layer contents];
    return contents == nil || CFGetTypeID((CFTypeRef) contents) == CGImageGetTypeID();
}

// Appends an exact, ordered description of every layer that the silhouette pass can draw.
// Classes with live or externally mutable contents are regenerated conservatively.
static BOOL appendShadowLayerState(CALayer *layer, BOOL root, NSMutableData *state) {
    if (layer == nil)
        return YES;
    if (!shadowLayerCanBeCached(layer, root))
        return NO;

    CARendererShadowLayerState item;
    item.identity = [layer _shadowIdentity];
    item.generation = root ? [layer _shadowRootGeneration] : [layer _shadowGeneration];
    if (item.generation == 0)
        return NO;
    [state appendBytes: &item length: sizeof(item)];

    if (!appendShadowLayerState([layer mask], NO, state))
        return NO;
    for (CALayer *child in [layer sublayers]) {
        if (!appendShadowLayerState(child, NO, state))
            return NO;
    }
    return YES;
}

static BOOL compareShadowLayerState(CALayer *layer, BOOL root,
                                    const CARendererShadowLayerState *items,
                                    NSUInteger count, NSUInteger *index) {
    if (layer == nil)
        return YES;
    if (!shadowLayerCanBeCached(layer, root))
        return NO;

    uint32_t generation = root ? [layer _shadowRootGeneration] : [layer _shadowGeneration];
    if (*index >= count || generation == 0 || items[*index].identity != [layer _shadowIdentity] ||
        items[*index].generation != generation)
        return NO;
    (*index)++;

    if (!compareShadowLayerState([layer mask], NO, items, count, index))
        return NO;
    for (CALayer *child in [layer sublayers]) {
        if (!compareShadowLayerState(child, NO, items, count, index))
            return NO;
    }
    return YES;
}

static BOOL shadowLayerStateMatches(CALayer *layer, NSData *state) {
    NSUInteger count = [state length] / sizeof(CARendererShadowLayerState);
    NSUInteger index = 0;

    return compareShadowLayerState(layer, YES, [state bytes], count, &index) && index == count;
}

// Nested passes need one each.
enum { kOffscreenPoolSize = 8 };

@interface CARenderer (Changes)
- (CGRect) _compareLayersInBounds: (CGRect) bounds
                   pixelsPerPoint: (CGFloat) pixelsPerPoint
                         captures: (NSMutableData *) captures
                       everything: (BOOL *) everything;
- (BOOL) _layer: (CALayer *) layer isOutside: (CGRect) rect;
@end

@implementation CARenderer

+ (void) initialize {
    if (self == [CARenderer class])
        defaultDrawLayerContentsIMP = [CALayer instanceMethodForSelector: @selector(_drawLayerContents:opacity:)];
        defaultDrawLayerContentsFlippedIMP = [CALayer instanceMethodForSelector: @selector(_drawLayerContents:opacity:flipped:)];
}

- (void) _deleteShadowTexture: (GLuint) texture {
    if (texture == 0)
        return;
    CGLContextObj previous = CGLGetCurrentContext();
    CGLContextObj context = (CGLContextObj) NS_EXTRA(CARenderer, self)->_shadowCacheContext;

    if (context == NULL)
        return;
    if (previous != context)
        CGLSetCurrentContext(context);
    glDeleteTextures(1, &texture);
    if (previous != context)
        CGLSetCurrentContext(previous);
}

- (BOOL) _retainShadowCacheContext {
    if (NS_EXTRA(CARenderer, self)->_shadowCacheContext != NULL)
        return YES;
    CGLContextObj context = (CGLContextObj) NS_EXTRA(CARenderer, self)->_cglContext;
    if (context == NULL)
        return NO;
    NS_EXTRA(CARenderer, self)->_shadowCacheContext = CGLRetainContext(context);
    return NS_EXTRA(CARenderer, self)->_shadowCacheContext != NULL;
}

// The framebuffer and the textures that making a shadow reuses.
- (void) _deleteShadowScratch {
    CGLContextObj context = (CGLContextObj) NS_EXTRA(CARenderer, self)->_shadowCacheContext;
    if (context == NULL)
        return;
    CGLContextObj previous = CGLGetCurrentContext();
    if (previous != context)
        CGLSetCurrentContext(context);
    glDeleteFramebuffers(1, &NS_EXTRA(CARenderer, self)->_shadowFramebuffer);
    glDeleteTextures(2, NS_EXTRA(CARenderer, self)->_shadowScratch);
    glDeleteTextures(1, &NS_EXTRA(CARenderer, self)->_shadowSpare);
    if (previous != context)
        CGLSetCurrentContext(previous);
    NS_EXTRA(CARenderer, self)->_shadowFramebuffer = 0;
    NS_EXTRA(CARenderer, self)->_shadowSpare = 0;
    memset(NS_EXTRA(CARenderer, self)->_shadowScratch, 0, sizeof(NS_EXTRA(CARenderer, self)->_shadowScratch));
    memset(NS_EXTRA(CARenderer, self)->_shadowScratchSize, 0, sizeof(NS_EXTRA(CARenderer, self)->_shadowScratchSize));
}

// Takes over a texture no entry has any more, for the next shadow of its size.
- (void) _setSpareShadowTexture: (GLuint) texture width: (GLint) width height: (GLint) height {
    [self _deleteShadowTexture: NS_EXTRA(CARenderer, self)->_shadowSpare];
    NS_EXTRA(CARenderer, self)->_shadowSpare = texture;
    NS_EXTRA(CARenderer, self)->_shadowScratchFrame = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
    NS_EXTRA(CARenderer, self)->_shadowSpareSize[0] = width;
    NS_EXTRA(CARenderer, self)->_shadowSpareSize[1] = height;
}

- (BOOL) _keepsOffscreens {
    for (int i = 0; i < kOffscreenPoolSize; i++)
        if (NS_EXTRA(CARenderer, self)->_offscreens[i].texture != 0)
            return YES;
    return NO;
}

- (void) _deleteOffscreens {
    CGLContextObj context = (CGLContextObj) NS_EXTRA(CARenderer, self)->_shadowCacheContext;
    if (context == NULL || ![self _keepsOffscreens])
        return;
    CGLContextObj previous = CGLGetCurrentContext();
    if (previous != context)
        CGLSetCurrentContext(context);
    for (int i = 0; i < kOffscreenPoolSize; i++) {
        glDeleteFramebuffers(1, &NS_EXTRA(CARenderer, self)->_offscreens[i].framebuffer);
        glDeleteTextures(1, &NS_EXTRA(CARenderer, self)->_offscreens[i].texture);
    }
    if (previous != context)
        CGLSetCurrentContext(previous);
    memset(NS_EXTRA(CARenderer, self)->_offscreens, 0, sizeof(NS_EXTRA(CARenderer, self)->_offscreens));
}

- (void) _releaseShadowCacheContextIfUnused {
    if ([NS_EXTRA(CARenderer, self)->_shadowCache count] != 0 || [self _keepsOffscreens] ||
        NS_EXTRA(CARenderer, self)->_shadowFramebuffer != 0 || NS_EXTRA(CARenderer, self)->_shadowSpare != 0)
        return;
    CGLContextObj context = (CGLContextObj) NS_EXTRA(CARenderer, self)->_shadowCacheContext;
    NS_EXTRA(CARenderer, self)->_shadowCacheContext = NULL;
    if (context != NULL)
        CGLReleaseContext(context);
}

- (void) _removeShadowCacheEntryAtIndex: (NSUInteger) index {
    CARendererShadowCacheEntry *entry =
            [NS_EXTRA(CARenderer, self)->_shadowCache objectAtIndex: index];

    [self _deleteShadowTexture: entry->_texture];
    NS_EXTRA(CARenderer, self)->_shadowCacheBytes -= entry->_bytes;
    [NS_EXTRA(CARenderer, self)->_shadowCache removeObjectAtIndex: index];
    [self _releaseShadowCacheContextIfUnused];
}

- (void) _clearShadowCache {
    NSMutableArray *cache = NS_EXTRA(CARenderer, self)->_shadowCache;

    while ([cache count] != 0)
        [self _removeShadowCacheEntryAtIndex: [cache count] - 1];
    [self _deleteShadowScratch];
    [self _deleteOffscreens];
    [self _releaseShadowCacheContextIfUnused];
}

- (void) _clearBackdropCache {
    CARendererBackdropCache *cache = NS_EXTRA(CARenderer, self)->_backdropCache;
    if (cache == NULL)
        return;

    [self _deleteOffscreens];
    [self _releaseShadowCacheContextIfUnused];
    CGLContextObj previous = CGLGetCurrentContext();
    if (previous == cache->context || CGLSetCurrentContext(cache->context) == kCGLNoError) {
        for (CARendererBackdropEntry *entry in [cache->entries objectEnumerator])
            glDeleteTextures(1, &entry->image.texture);
        for (int i = 0; i < 3; i++) {
            glDeleteTextures(1, &cache->scratch[i].texture);
            glDeleteTextures(1, &cache->filter[i].texture);
        }
        glDeleteFramebuffers(1, &cache->framebuffer);
        glDeleteProgram(cache->blurProgram);
        glDeleteProgram(cache->reduceProgram);
        glDeleteProgram(cache->paintProgram);
        glDeleteProgram(cache->mergeProgram);
        if (previous != cache->context)
            CGLSetCurrentContext(previous);
    }
    CGLReleaseContext(cache->context);
    [cache->entries release];
    [cache->inputs release];
    free(cache);
    NS_EXTRA(CARenderer, self)->_backdropCache = NULL;
}

- (CGRect) bounds {
    return NS_EXTRA(CARenderer, self)->_bounds;
}

- (void) setBounds: (CGRect) value {
    if (!CGSizeEqualToSize(value.size, NS_EXTRA(CARenderer, self)->_bounds.size))
        [self _clearBackdropCache];
    NS_EXTRA(CARenderer, self)->_bounds = value;
}

- (CALayer *) layer {
    return NS_EXTRA(CARenderer, self)->_rootLayer;
}

- (void) setLayer: (CALayer *) layer {
    if (layer == NS_EXTRA(CARenderer, self)->_rootLayer)
        return;
    [self _clearShadowCache];
    [self _clearBackdropCache];
    [layer retain];
    CAReplaceObject((id *) &NS_EXTRA(CARenderer, self)->_rootLayer, layer);
}

// Takes over the reference.
- (void) _setLayerStates: (CFDictionaryRef) states {
    if (NS_EXTRA(CARenderer, self)->_layerStates != NULL)
        CFRelease(NS_EXTRA(CARenderer, self)->_layerStates);
    NS_EXTRA(CARenderer, self)->_layerStates = states;
}

- (void) _setClearsToTransparent: (BOOL) value {
    NS_EXTRA(CARenderer, self)->_clearsToTransparent = value;
}

- (void) _setCompositesOnly: (BOOL) value {
    NS_EXTRA(CARenderer, self)->_compositesOnly = value;
}

// Returns NO when the image is the one it has.
- (BOOL) _setBackdropImage: (CGImageRef) image {
    if (image == NS_EXTRA(CARenderer, self)->_backdropImage)
        return NO;
    if (image != NULL)
        CGImageRetain(image);
    CGImageRelease(NS_EXTRA(CARenderer, self)->_backdropImage);
    NS_EXTRA(CARenderer, self)->_backdropImage = image;
    NS_EXTRA(CARenderer, self)->_backdropUploaded = NO;
    return YES;
}

- (void) dealloc {
    [self _clearBackdropCache];
    [self _clearShadowCache];
    [NS_EXTRA(CARenderer, self)->_shadowCache release];
    // The backdrop texture goes with the GL context, which may not be current here.
    CGImageRelease(NS_EXTRA(CARenderer, self)->_backdropImage);
    [self _setLayerStates: NULL];
    [NS_EXTRA(CARenderer, self)->_backdropCaptures release];
    // The layer property is retain, so the renderer owns one reference.
    [NS_EXTRA(CARenderer, self)->_rootLayer release];
    NS_EXTRA_FREE(CARenderer, self);
    [super dealloc];
}

// Draws the backdrop over the whole drawable, in clip coordinates.
- (void) _drawBackdrop {
    if (NS_EXTRA(CARenderer, self)->_backdropImage == NULL)
        return;
    if (NS_EXTRA(CARenderer, self)->_backdropTexture == 0) {
        glGenTextures(1, &NS_EXTRA(CARenderer, self)->_backdropTexture);
        NS_EXTRA(CARenderer, self)->_backdropUploaded = NO;
    }

    glEnable(GL_TEXTURE_2D);
    glBindTexture(GL_TEXTURE_2D, NS_EXTRA(CARenderer, self)->_backdropTexture);
    if (!NS_EXTRA(CARenderer, self)->_backdropUploaded)
        CATexImage2DCGImage(NS_EXTRA(CARenderer, self)->_backdropImage);
    NS_EXTRA(CARenderer, self)->_backdropUploaded = YES;
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP);

    // Texture row 0 is the top of the image, which is the top of the drawable.
    static const GLfloat texture[4 * 2] = {0, 1, 1, 1, 0, 0, 1, 0};
    static const GLfloat vertices[4 * 2] = {-1, -1, 1, -1, -1, 1, 1, 1};

    glMatrixMode(GL_PROJECTION);
    glPushMatrix();
    glLoadIdentity();
    glEnableClientState(GL_VERTEX_ARRAY);
    glEnableClientState(GL_TEXTURE_COORD_ARRAY);
    glTexCoordPointer(2, GL_FLOAT, 0, texture);
    glVertexPointer(2, GL_FLOAT, 0, vertices);
    glColor4f(1, 1, 1, 1);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    glDisableClientState(GL_TEXTURE_COORD_ARRAY);
    glDisable(GL_TEXTURE_2D);
    glPopMatrix();
    // The layers are drawn through the modelview matrix, which -_renderLayer: saves and restores by value.
    glMatrixMode(GL_MODELVIEW);
}

- initWithCGLContext: (void *) cglContext options: (NSDictionary *) options {
    if (NS_EXTRA(CARenderer, self)->_shadowCache != nil) {
        [self _clearBackdropCache];
        [self _clearShadowCache];
        [NS_EXTRA(CARenderer, self)->_shadowCache release];
        [NS_EXTRA(CARenderer, self)->_rootLayer release];
    }
    NS_EXTRA(CARenderer, self)->_cglContext = cglContext;
    NS_EXTRA(CARenderer, self)->_backdropBlurProgram = 0;
    NS_EXTRA(CARenderer, self)->_backdropBlurUnavailable = NO;
    NS_EXTRA(CARenderer, self)->_bounds = CGRectZero;
    NS_EXTRA(CARenderer, self)->_rootLayer = nil;
    NS_EXTRA(CARenderer, self)->_shadowCache = [[NSMutableArray alloc] init];
    NS_EXTRA(CARenderer, self)->_shadowCacheBytes = 0;
    NS_EXTRA(CARenderer, self)->_shadowCacheUse = 0;
    NS_EXTRA(CARenderer, self)->_shadowCacheFrame = 0;
    NS_EXTRA(CARenderer, self)->_shadowCacheContext = NULL;
    [self _setLayerStates: NULL];
    NS_EXTRA(CARenderer, self)->_inFrame = NO;
    NS_EXTRA(CARenderer, self)->_tracksUpdates = NO;
    NS_EXTRA(CARenderer, self)->_updateComputed = NO;
    NS_EXTRA(CARenderer, self)->_backdropUploaded = NO;
    NS_EXTRA(CARenderer, self)->_prepared = NO;
    NS_EXTRA(CARenderer, self)->_comparedBackdrop = NO;
    NS_EXTRA(CARenderer, self)->_partialRect = CGRectNull;
    return self;
}

+ (CARenderer *) rendererWithCGLContext: (void *) cglContext
                                options: (NSDictionary *) options
{
    return [[[self alloc] initWithCGLContext: cglContext
                                     options: options] autorelease];
}

// A layer's animations run on the layer's own time, which its speed, beginTime
// and timeOffset derive from its superlayer's (CAMediaTiming).
// The time the superlayer of a layer is at, the absolute time when there is none.
static CFTimeInterval timeOfSuperlayer(CALayer *layer, CFTimeInterval time) {
    CALayer *superlayer = layer.superlayer;

    return superlayer != nil ? [superlayer convertTime: time fromLayer: nil] : time;
}

static void startAnimationsInLayer(CALayer *layer, CFTimeInterval parentTime) {
    if (layer == nil)
        return;

    CFTimeInterval currentTime = [layer _localTimeForParentTime: parentTime];

    if ([layer _hasAnyAnimations]) {
        NSArray *keys = [layer animationKeys];

        for (NSString *key in keys) {
            CAAnimation *check = [[[layer animationForKey: key] retain] autorelease];
            if (check == nil)
                continue;

            // beginTime 0 stands for "not started"; a paused layer can be at
            // local time 0, so the start is nudged off it.
            if ([check beginTime] == 0.0)
                [check setBeginTime: currentTime != 0 ? currentTime : DBL_MIN];

            if (currentTime < [check beginTime])
                continue;

            float speed = [check speed];
            CFTimeInterval effectiveDuration = INFINITY;
            if (speed > 0.0f) {
                CFTimeInterval repeatDuration = [check repeatDuration];
                if (repeatDuration > 0.0) {
                    if (isfinite(repeatDuration))
                        effectiveDuration = repeatDuration / (CFTimeInterval) speed;
                } else {
                    CFTimeInterval duration = [check duration];
                    if (isfinite(duration) && duration >= 0.0) {
                        CFTimeInterval cycle = [check autoreverses] ? (duration * 2.0) : duration;
                        float repeatCount = [check repeatCount];
                        CFTimeInterval total = (repeatCount > 0.0f) ? (cycle * (CFTimeInterval) repeatCount) : cycle;
                        if (isfinite(total))
                            effectiveDuration = MAX(total - [check timeOffset], 0) / (CFTimeInterval) speed;
                    }
                }
            }

            [layer _stepAnimationForKey: key
                            currentTime: currentTime
                      effectiveDuration: effectiveDuration];
        }
    }

    CALayer *mask = [layer mask];
    if (mask != nil && mask != layer)
        startAnimationsInLayer(mask, currentTime);

    NSArray *layerSublayers = layer.sublayers;
    if ([layerSublayers count] > 0) {
        for (CALayer *child in layerSublayers)
            startAnimationsInLayer(child, currentTime);
    }
}

- (void) beginFrameAtTime: (CFTimeInterval) currentTime
                timeStamp: (CVTimeStamp *) timeStamp
{
    CALayer *root = NS_EXTRA(CARenderer, self)->_rootLayer;
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        startAnimationsInLayer(root, timeOfSuperlayer(root, currentTime));
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }
    NS_EXTRA(CARenderer, self)->_frameTime = currentTime;
    NS_EXTRA(CARenderer, self)->_inFrame = YES;

    NS_EXTRA(CARenderer, self)->_updateBounds = CGRectNull;
    NS_EXTRA(CARenderer, self)->_externalDamage = NO;
    NS_EXTRA(CARenderer, self)->_updateComputed = NO;
    // Only a program that asks for the update region pays for comparing the frames
    if (NS_EXTRA(CARenderer, self)->_tracksUpdates)
        [self _computeUpdateBounds];
}

- (CFTimeInterval) _renderTime {
    return NS_EXTRA(CARenderer, self)->_inFrame || NS_EXTRA(CARenderer, self)->_prepared ? NS_EXTRA(CARenderer, self)->_frameTime : CACurrentMediaTime();
}

static CGFloat applyMediaTimingFunction(CAMediaTimingFunction *function,
                                        CGFloat t)
{
    return [function _solveForInput: t];
}

// An animation as the renderer applies it: with the time it is asked about, the
// time it began and how long a cycle of it lasts. These are the animation's own,
// except for the members of a group, whose clock is the group's.
typedef struct {
    CAAnimation *animation;
    NSString *key;
    CFTimeInterval begin;
    CFTimeInterval time;
    CFTimeInterval duration;
    BOOL groupIsOver;
} CARendererAnimation;

// How long an animation is active, in its own time, given how long a cycle of it takes
static CFTimeInterval activeDuration(CAAnimation *animation, CFTimeInterval cycle)
{
    CFTimeInterval total = [animation repeatDuration];

    return total > 0 ? total : cycle * ([animation repeatCount] > 0 ? [animation repeatCount] : 1);
}

// The position of the animation within its duration at the given time, in seconds,
// by the CAMediaTiming rules: the local time is (time - beginTime) * speed +
// timeOffset, a cycle is the duration (twice it with autoreverses) and the
// animation holds its end state after the active duration. beginTime is set by
// the first animation frame; a render before that (e.g. from a view display)
// shows the start value, unless the animation is paused at a time offset.
static CFTimeInterval animationElapsed(const CARendererAnimation *entry, double *cycles)
{
    CAAnimation *animation = entry->animation;
    CFTimeInterval duration = entry->duration;
    float speed = [animation speed];

    if (cycles != NULL)
        *cycles = 0;
    if (speed != 0 && entry->begin == 0)
        return 0;
    if (duration <= 0)
        return 0;

    CFTimeInterval local = [animation timeOffset];
    if (speed != 0)
        local += (entry->time - entry->begin) * speed;
    if (local < 0)
        local = 0;

    BOOL reverses = [animation autoreverses];
    CFTimeInterval cycle = reverses ? duration * 2 : duration;
    CFTimeInterval total = activeDuration(animation, cycle);

    // The end of the last cycle is not the start of another one. The tolerance is for
    // durations like 0.1, of which a multiple is not quite the total.
    double passed = MIN(local, total) / cycle, nearest = round(passed);
    if (fabs(passed - nearest) < 1e-9)
        passed = nearest;

    double whole = floor(passed);
    if (whole > 0 && passed == whole && passed >= total / cycle - 1e-9)
        whole -= 1;
    local = isfinite(cycle) ? MIN((passed - whole) * cycle, cycle) : MIN(local, total);
    if (cycles != NULL)
        *cycles = whole;
    return local > duration ? cycle - local : local;
}

static CGFloat mediaTimingScale(const CARendererAnimation *entry)
{
    CAAnimation *animation = entry->animation;
    CFTimeInterval duration = entry->duration;

    if (duration <= 0)
        return entry->begin == 0 && [animation speed] != 0 ? 0 : 1;

    CFTimeInterval elapsed = animationElapsed(entry, NULL);
    if ([animation isKindOfClass: [CASpringAnimation class]])
        return [(CASpringAnimation *) animation _springProgressAtTime: elapsed];

    double zeroToOne = MIN(MAX(elapsed / duration, 0.0), 1.0);
    CAMediaTimingFunction *function = [animation timingFunction];

    // No timing function means linear pacing.
    return function != nil ? applyMediaTimingFunction(function, zeroToOne)
                           : zeroToOne;
}

static BOOL animationEnded(const CARendererAnimation *entry)
{
    CAAnimation *animation = entry->animation;
    float speed = [animation speed];
    CFTimeInterval cycle = [animation autoreverses] ? entry->duration * 2 : entry->duration;
    CFTimeInterval total = activeDuration(animation, cycle);

    // The tolerance is for the members of a group, whose times are sums
    return entry->begin != 0 && speed > 0 && total > 0 &&
           (entry->time - entry->begin) * speed + [animation timeOffset] > total + 1e-6;
}

// Whether an animation shows at its time: before it begins and after it has ended only if its fillMode says so.
static BOOL animationShows(const CARendererAnimation *entry)
{
    CAAnimation *animation = entry->animation;
    NSString *fill = [animation fillMode];

    if (entry->begin == 0 || [animation speed] == 0)
        return YES;
    if (entry->time < entry->begin)
        return [fill isEqualToString: kCAFillModeBackwards] || [fill isEqualToString: kCAFillModeBoth];
    return !animationEnded(entry) || [fill isEqualToString: kCAFillModeForwards] || [fill isEqualToString: kCAFillModeBoth];
}

// Whether the value of an animation that shows does not change any more. The clock of a group stops at
// the group's end, so a member may never get past its own.
static BOOL animationIsOver(const CARendererAnimation *entry)
{
    return entry->groupIsOver || animationEnded(entry) ||
           (entry->duration <= 0 && entry->begin != 0 && entry->time >= entry->begin && [entry->animation speed] > 0);
}

enum { kMaxRendererAnimations = 64, kMaxGroupDepth = 4 };

// Adds the members of a group to the list. A member runs on the group's local
// time: its beginTime is measured from the group's start, and it shows nothing
// outside its own active time unless its fillMode says so.
// GUESS: a member without a duration lasts as long as the group, and the group's
// timing function (linear when it has none) warps the time the members see.
static NSUInteger addGroupMembers(CAAnimationGroup *group,
                                  const CARendererAnimation *parent,
                                  CARendererAnimation *list, NSUInteger count,
                                  int depth)
{
    CFTimeInterval elapsed = animationElapsed(parent, NULL);

    if (parent->duration > 0 && [group timingFunction] != nil)
        elapsed = parent->duration * applyMediaTimingFunction(
                [group timingFunction],
                MIN(MAX(elapsed / parent->duration, 0.0), 1.0));

    for (CAAnimation *member in [group animations]) {
        CFTimeInterval begin = [member beginTime];
        CFTimeInterval duration = [member duration];

        if (!(duration > 0))
            duration = parent->duration;

        // Shifted by one so that a member starting with the group is not
        // taken for one that has not begun.
        CARendererAnimation entry = {member, nil, begin + 1, elapsed + 1, duration, animationIsOver(parent)};

        if (!animationShows(&entry))
            continue;
        if ([member isKindOfClass: [CAAnimationGroup class]]) {
            if (depth < kMaxGroupDepth)
                count = addGroupMembers((CAAnimationGroup *) member, &entry,
                                        list, count, depth + 1);
        } else if (count < kMaxRendererAnimations) {
            list[count++] = entry;
        }
    }
    return count;
}

// The layer's animations at its local time, groups replaced by their members.
static NSUInteger rendererAnimations(CALayer *layer, CFTimeInterval time,
                                     CARendererAnimation *list)
{
    NSUInteger count = 0;

    for (NSString *key in [layer animationKeys]) {
        CAAnimation *animation = [layer animationForKey: key];

        if (animation == nil)
            continue;

        CARendererAnimation entry = {animation, key, [animation beginTime], time,
                                     [animation duration]};

        if (!animationShows(&entry))
            continue;
        if ([animation isKindOfClass: [CAAnimationGroup class]])
            count = addGroupMembers((CAAnimationGroup *) animation, &entry,
                                    list, count, 0);
        else if (count < kMaxRendererAnimations)
            list[count++] = entry;
    }
    return count;
}

// Copies the first `knots` key times into times when they are usable: every one a
// number in [0,1] and none smaller than the one before (a NaN is not a number in
// range). Anything else is ignored, as documented for CAKeyframeAnimation.keyTimes.
static BOOL copyUsableKeyTimes(NSArray *keyTimes, NSUInteger knots,
                               double *times)
{
    if ([keyTimes count] < knots || knots < 2)
        return NO;

    double previous = 0;
    for (NSUInteger i = 0; i < knots; i++) {
        double time = [[keyTimes objectAtIndex: i] doubleValue];
        if (!(time >= previous && time <= 1))
            return NO;
        times[i] = previous = time;
    }
    return YES;
}

// The index of the span of knot times that progress falls in: the last knot at or
// before progress starts the span, the first span when there is none, and there
// are `spans` spans.
static NSUInteger spanAtProgress(const double *times, NSUInteger spans,
                                 double progress)
{
    NSUInteger index = 0;

    while (index + 1 < spans && times[index + 1] <= progress)
        index++;
    return index;
}

typedef struct {
    id before, from, to, after;
    double fraction;
    BOOL cubic;
    double shape[2][3]; // tension, continuity and bias at from and to
} CARendererSpan;

enum { StackKnots = 32 };

// Where a keyframe animation is: between the values `from` and `from + 1`, or, when it holds a
// value, at `from`. Only the first `knots` values take part.
typedef struct {
    NSUInteger from, knots;
    double fraction;
    BOOL holds;
} CARendererKeyframe;

static BOOL isPaced(CAKeyframeAnimation *animation)
{
    NSString *mode = [animation calculationMode];

    return [mode isEqualToString: kCAAnimationPaced] || [mode isEqualToString: kCAAnimationCubicPaced];
}

// The place of an animation of `count` values; `distances` are those between the values if it is
// paced. For a discrete animation count is the number of values it holds.
//
// QUIRK: the documentation says little about key times that do not fit the values.
// Black-box observation of macOS 26.7.3 (tier 2): the key times are used as long as
// there are at least two numbers in [0,1] that never decrease, whatever the first and
// last are: before the first key time the first value is shown and after the last
// one the last value; with more key times than values, or fewer, only as many of the
// leading ones as there are knots are used (fewer than values: only the leading values
// take part); with no usable key times the knots are evenly spaced. A discrete
// animation takes one more key time than values, or just as many, in which case the
// last value is not reached before the end of the animation: the value of a span holds
// from its key time until the next.
// Test: the key time checks of tests/quartzcore-keyframe-animation-render.m
//
// GUESS: a paced animation ignores timingFunctions (the header says it ignores
// keyTimes and timingFunctions) but still gets the animation's own timingFunction.
static BOOL keyframePlace(const CARendererAnimation *entry, NSUInteger count,
                          const double *distances, CARendererKeyframe *place)
{
    CAKeyframeAnimation *animation = (CAKeyframeAnimation *) entry->animation;
    BOOL discrete = [[animation calculationMode] isEqualToString: kCAAnimationDiscrete];

    CFTimeInterval duration = entry->duration;
    double progress = 0;
    // As for the basic animations, nothing has started before beginTime is set.
    if (entry->begin != 0 || [animation speed] == 0)
        progress = duration > 0
                ? MIN(MAX(animationElapsed(entry, NULL) / duration, 0.0), 1.0)
                : 1;
    // The animation's own timing function comes first, then the one of the span.
    if ([animation timingFunction] != nil)
        progress = applyMediaTimingFunction([animation timingFunction],
                                            progress);

    // Linear and paced animations have a knot per value, a discrete one a knot at the
    // start of every value and one at the end of the last.
    NSUInteger knots = discrete ? count + 1 : count;
    double stackTimes[StackKnots];
    double *times = knots <= StackKnots ? stackTimes
                                        : malloc(knots * sizeof(double));

    if (times == NULL)
        return NO;

    if (distances != NULL) {
        double total = 0;
        times[0] = 0;
        for (NSUInteger i = 1; i < count; i++) {
            total += distances[i - 1];
            times[i] = total;
        }
        for (NSUInteger i = 1; i < count; i++)
            times[i] = total > 0 ? times[i] / total : (double) i / (count - 1);
    } else {
        NSArray *keyTimes = [animation keyTimes];
        NSUInteger given = [keyTimes count];
        NSUInteger used = MIN(given, knots);

        if (copyUsableKeyTimes(keyTimes, used, times)) {
            knots = used;
        } else {
            for (NSUInteger i = 0; i < knots; i++)
                times[i] = (double) i / (knots - 1);
        }
    }

    place->knots = knots;
    place->fraction = 0;
    place->holds = YES;
    if (discrete) {
        // the value of a span holds from its key time until the next
        place->from = spanAtProgress(times, knots - 1, progress);
    } else if (progress <= times[0]) {
        place->from = 0;
    } else if (progress >= times[knots - 1]) {
        place->from = knots - 1;
    } else {
        NSUInteger from = spanAtProgress(times, knots - 1, progress);
        double start = times[from], end = times[from + 1];
        double local = end > start ? (progress - start) / (end - start) : 1;
        NSArray *functions = distances != NULL ? nil : [animation timingFunctions];

        if (from < [functions count])
            local = applyMediaTimingFunction([functions objectAtIndex: from], local);
        place->from = from;
        place->fraction = local;
        place->holds = NO;
    }
    if (times != stackTimes)
        free(times);
    return YES;
}

// The two values a keyframe animation is between at the given time and how far
// through that span it is; for the cubic modes also their neighbours and the
// shape parameters of the spline. NO, so that the caller leaves the layer at its
// model value, for what is not covered: a path (the docs say values are then
// ignored), fewer than two values (an animation of one value shows nothing), and
// a paced animation of values without a distance.
static BOOL keyframeSpan(const CARendererAnimation *entry,
                         double (*distance)(id, id), CARendererSpan *span)
{
    CAKeyframeAnimation *animation = (CAKeyframeAnimation *) entry->animation;
    NSArray *values = [animation values];
    NSUInteger count = [values count];
    NSString *mode = [animation calculationMode];
    BOOL paced = isPaced(animation);
    BOOL cubic = [mode isEqualToString: kCAAnimationCubic] ||
                 [mode isEqualToString: kCAAnimationCubicPaced];
    double *distances = NULL;
    CARendererKeyframe place;

    if ([animation path] != NULL || count < 2 || (paced && distance == NULL))
        return NO;
    if (!paced && !cubic && ![mode isEqualToString: kCAAnimationLinear] &&
        ![mode isEqualToString: kCAAnimationDiscrete])
        return NO;
    if (paced) {
        distances = malloc((count - 1) * sizeof(double));
        if (distances == NULL)
            return NO;
        for (NSUInteger i = 0; i + 1 < count; i++)
            distances[i] = distance([values objectAtIndex: i], [values objectAtIndex: i + 1]);
    }

    BOOL found = keyframePlace(entry, count, distances, &place);
    free(distances);
    if (!found)
        return NO;

    NSUInteger from = place.from, to = place.holds ? from : from + 1;
    NSUInteger before = place.holds || from == 0 ? from : from - 1;
    NSUInteger after = place.holds || to + 1 >= place.knots ? to : to + 1;

    memset(span, 0, sizeof(*span));
    span->fraction = place.fraction;
    span->cubic = cubic && !place.holds;
    span->before = [values objectAtIndex: before];
    span->from = [values objectAtIndex: from];
    span->to = [values objectAtIndex: to];
    span->after = [values objectAtIndex: after];

    if (cubic) {
        // tensionValues, continuityValues and biasValues hold a value per
        // keyframe; what is missing is 0.
        NSArray *shape[3] = {[animation tensionValues],
                             [animation continuityValues],
                             [animation biasValues]};

        for (int i = 0; i < 3; i++) {
            if (from < [shape[i] count])
                span->shape[0][i] = [[shape[i] objectAtIndex: from] doubleValue];
            if (to < [shape[i] count])
                span->shape[1][i] = [[shape[i] objectAtIndex: to] doubleValue];
        }
    }
    return YES;
}

// A component of the value of a span, given that component of the four values:
// linear, or for the cubic modes a Kochanek-Bartels spline (which with all
// parameters 0 is a Catmull-Rom spline).
// GUESS: the tangents take no account of uneven key times, and an end keyframe
// stands in for its missing neighbour.
static double spanValue(const CARendererSpan *span, double p0, double p1,
                        double p2, double p3)
{
    double f = span->fraction;

    if (!span->cubic)
        return p1 + (p2 - p1) * f;

    const double *a = span->shape[0], *b = span->shape[1];
    double m1 = (1 - a[0]) * ((1 + a[2]) * (1 + a[1]) * (p1 - p0) +
                              (1 - a[2]) * (1 - a[1]) * (p2 - p1)) / 2;
    double m2 = (1 - b[0]) * ((1 + b[2]) * (1 - b[1]) * (p2 - p1) +
                              (1 - b[2]) * (1 + b[1]) * (p3 - p2)) / 2;
    double f2 = f * f, f3 = f2 * f;

    return (2 * f3 - 3 * f2 + 1) * p1 + (f3 - 2 * f2 + f) * m1 +
           (-2 * f3 + 3 * f2) * p2 + (f3 - f2) * m2;
}

// The RGBA components of a grey or RGB colour.
static BOOL rgbaComponents(CGColorRef color, CGFloat *rgba)
{
    if (color == NULL)
        return NO;

    size_t count = CGColorGetNumberOfComponents(color);
    const CGFloat *c = CGColorGetComponents(color);
    CGColorSpaceModel model = CGColorSpaceGetModel(CGColorGetColorSpace(color));

    if (model == kCGColorSpaceModelRGB && count >= 3) {
        rgba[0] = c[0]; rgba[1] = c[1]; rgba[2] = c[2];
        rgba[3] = count > 3 ? c[3] : 1;
    } else if (model == kCGColorSpaceModelMonochrome && count >= 2) {
        rgba[0] = rgba[1] = rgba[2] = c[0];
        rgba[3] = c[1];
    } else {
        return NO;
    }
    return YES;
}

// Animated values as numbers: a number has one component, a point or size two, a
// rectangle four (x, y, width, height) and a colour four (red, green, blue, alpha).
enum { kMaxComponents = 4 };

typedef BOOL (*ComponentReader)(id value, double *components, NSUInteger count);

static BOOL readColor(id value, double *components, NSUInteger count)
{
    CGFloat rgba[4];

    if (!rgbaComponents((CGColorRef) value, rgba))
        return NO;
    for (NSUInteger i = 0; i < count; i++)
        components[i] = rgba[i];
    return YES;
}

static BOOL readNumbers(id value, double *components, NSUInteger count)
{
    if (count == 1) {
        if (![value respondsToSelector: @selector(doubleValue)])
            return NO;
        components[0] = [value doubleValue];
        return YES;
    }

    CGFloat numbers[kMaxComponents];
    NSUInteger size = 0;

    if (![value isKindOfClass: [NSValue class]] || [value isKindOfClass: [NSNumber class]])
        return NO;
    NSGetSizeAndAlignment([value objCType], &size, NULL);
    if (size != count * sizeof(CGFloat))
        return NO;
    [value getValue: numbers];
    for (NSUInteger i = 0; i < count; i++)
        components[i] = numbers[i];
    return YES;
}

static double numberDistance(id a, id b)
{
    double p, q;

    if (!readNumbers(a, &p, 1) || !readNumbers(b, &q, 1))
        return 0;
    return fabs(q - p);
}

static double pointDistance(id a, id b)
{
    double p[2], q[2];

    if (!readNumbers(a, p, 2) || !readNumbers(b, q, 2))
        return 0;
    return hypot(q[0] - p[0], q[1] - p[1]);
}

// Where an animation along a path is and which way it goes there, and the ends of the path.
// Every segment takes as long as the others, or as long as its length if the animation is paced.
static BOOL pathPlace(const CARendererAnimation *entry, CGPoint *point, double *angle,
                      CGPoint *first, CGPoint *last)
{
    CAKeyframeAnimation *animation = (CAKeyframeAnimation *) entry->animation;
    CARendererKeyframe place;
    NSUInteger count;
    CAPathSegment *segments = CAPathCopySegments([animation path], &count);
    double *lengths = NULL;

    if (segments == NULL)
        return NO;
    if (isPaced(animation) && (lengths = malloc(count * sizeof(double))) != NULL) {
        for (NSUInteger i = 0; i < count; i++)
            lengths[i] = CAPathSegmentLength(&segments[i], 0, NULL);
    }

    // A discrete animation stays at the start of every segment
    BOOL discrete = [[animation calculationMode] isEqualToString: kCAAnimationDiscrete];
    BOOL found = keyframePlace(entry, discrete ? count : count + 1, lengths, &place);
    if (found) {
        BOOL atEnd = place.from >= count;
        const CAPathSegment *segment = &segments[atEnd ? count - 1 : place.from];
        double t = atEnd ? 1 : place.fraction;

        if (lengths != NULL && !place.holds)
            CAPathSegmentLength(segment, lengths[place.from] * place.fraction, &t);
        *point = CAPathSegmentPoint(segment, t);
        *angle = CAPathSegmentAngle(segment, t);
        *first = segments[0].points[0];
        *last = segments[count - 1].points[3];
    }
    free(lengths);
    free(segments);
    return found;
}

// What follows the property and a dot in a key path below the property, else nil
static NSString *tailOfKeyPath(NSString *keyPath, NSString *property)
{
    NSUInteger length = [property length];

    if ([keyPath length] <= length + 1 || ![keyPath hasPrefix: property] ||
        [keyPath characterAtIndex: length] != '.')
        return nil;
    return [keyPath substringFromIndex: length + 1];
}

// The components a key path below a property stands for, as the "x" of position.x
static BOOL componentsOfKeyPath(NSString *tail, NSUInteger count,
                                NSUInteger *first, NSUInteger *width)
{
    static const struct {
        NSString *tail;
        NSUInteger count, first, width;
    } parts[] = {
        {@"x", 2, 0, 1}, {@"y", 2, 1, 1},
        {@"origin", 4, 0, 2}, {@"origin.x", 4, 0, 1}, {@"origin.y", 4, 1, 1},
        {@"size", 4, 2, 2}, {@"size.width", 4, 2, 1}, {@"size.height", 4, 3, 1},
    };

    for (size_t i = 0; i < sizeof(parts) / sizeof(parts[0]); i++) {
        if (parts[i].count == count && [parts[i].tail isEqualToString: tail]) {
            *first = parts[i].first;
            *width = parts[i].width;
            return YES;
        }
    }
    return NO;
}

// The value an animation gives, `current` being the value without it. NO if it gives none.
// QUIRK (observed on macOS 26.7.3): a cumulative animation adds, for every cycle it has
// completed, the value a cycle ends with, not the difference between its two ends.
static BOOL animatedComponents(const CARendererAnimation *entry, const double *current,
                               double *result, NSUInteger count, ComponentReader read)
{
    CAPropertyAnimation *animation = (CAPropertyAnimation *) entry->animation;
    double first[kMaxComponents], last[kMaxComponents];

    if ([animation isKindOfClass: [CABasicAnimation class]]) {
        CABasicAnimation *basic = (CABasicAnimation *) animation;
        id from = [basic fromValue], to = [basic toValue], by = [basic byValue];
        double change[kMaxComponents];

        if ((from != nil && !read(from, first, count)) ||
            (to != nil && !read(to, last, count)) ||
            (by != nil && !read(by, change, count)))
            return NO;

        double fraction = mediaTimingScale(entry);

        for (NSUInteger i = 0; i < count; i++) {
            if (from == nil)
                first[i] = to != nil && by != nil ? last[i] - change[i] : current[i];
            if (to == nil)
                last[i] = by != nil ? first[i] + change[i] : current[i];
            result[i] = first[i] + (last[i] - first[i]) * fraction;
        }
        if (from == nil && to == nil && by == nil && [animation isAdditive])
            return NO;
    } else if ([animation isKindOfClass: [CAKeyframeAnimation class]] && count == 2 &&
               [(CAKeyframeAnimation *) animation path] != NULL) {
        CGPoint point, start, end;
        double angle;

        if (!pathPlace(entry, &point, &angle, &start, &end))
            return NO;
        result[0] = point.x; result[1] = point.y;
        first[0] = start.x; first[1] = start.y;
        last[0] = end.x; last[1] = end.y;
    } else if ([animation isKindOfClass: [CAKeyframeAnimation class]]) {
        CARendererSpan span;
        double p[4][kMaxComponents];
        NSArray *values = [(CAKeyframeAnimation *) animation values];
        // GUESS: a paced animation of rectangles or colours, for which no distance is documented, shows nothing
        double (*distance)(id, id) = count == 1 ? numberDistance : count == 2 ? pointDistance : NULL;

        if (!keyframeSpan(entry, distance, &span) ||
            !read(span.before, p[0], count) || !read(span.from, p[1], count) ||
            !read(span.to, p[2], count) || !read(span.after, p[3], count) ||
            !read([values objectAtIndex: 0], first, count) ||
            !read([values lastObject], last, count))
            return NO;
        for (NSUInteger i = 0; i < count; i++)
            result[i] = spanValue(&span, p[0][i], p[1][i], p[2][i], p[3][i]);
    } else {
        return NO;
    }

    if ([animation isCumulative]) {
        double cycles;

        animationElapsed(entry, &cycles);
        for (NSUInteger i = 0; i < count; i++)
            result[i] += cycles * ([animation autoreverses] ? first[i] : last[i]);
    }
    return YES;
}

// Applies the animations of a property and of its components to its value, in the order
// they were added: each one works on what those before it gave.
static void animateComponents(CALayer *layer, NSString *property, CFTimeInterval time,
                              double *value, NSUInteger count, ComponentReader read)
{
    CARendererAnimation list[kMaxRendererAnimations];
    NSUInteger animations = rendererAnimations(layer, time, list);

    for (NSUInteger i = 0; i < animations; i++) {
        CAPropertyAnimation *animation = (CAPropertyAnimation *) list[i].animation;
        NSUInteger first = 0, width = count;
        double result[kMaxComponents];

        if (![animation isKindOfClass: [CAPropertyAnimation class]])
            continue;

        // One without a key path animates the property it was added for
        NSString *keyPath = [animation keyPath] ?: list[i].key;

        if (![keyPath isEqualToString: property] &&
            !(read == readNumbers &&
              componentsOfKeyPath(tailOfKeyPath(keyPath, property), count, &first, &width)))
            continue;
        if (!animatedComponents(&list[i], value + first, result, width, read))
            continue;
        for (NSUInteger c = 0; c < width; c++)
            value[first + c] = result[c] + ([animation isAdditive] ? value[first + c] : 0);
    }
}

static CGFloat interpolateFloatInLayerKey(CALayer *layer, NSString *key, BOOL hasAnimations,
                                          CGFloat defaultValue, CFTimeInterval currentTime)
{
    double value = defaultValue;

    if (hasAnimations)
        animateComponents(layer, key, currentTime, &value, 1, readNumbers);
    return value;
}

static CGPoint interpolatePointInLayerKey(CALayer *layer, NSString *key, BOOL hasAnimations,
                                          CGPoint defaultValue, CFTimeInterval currentTime)
{
    double value[2] = {defaultValue.x, defaultValue.y};

    if (hasAnimations)
        animateComponents(layer, key, currentTime, value, 2, readNumbers);
    return CGPointMake(value[0], value[1]);
}

static CGSize interpolateSizeInLayerKey(CALayer *layer, NSString *key, BOOL hasAnimations,
                                        CGSize defaultValue, CFTimeInterval currentTime)
{
    CGPoint size = interpolatePointInLayerKey(layer, key, hasAnimations,
            CGPointMake(defaultValue.width, defaultValue.height), currentTime);

    return CGSizeMake(size.x, size.y);
}

static CGRect interpolateRectInLayerKey(CALayer *layer, NSString *key, BOOL hasAnimations,
                                        CGRect defaultValue, CFTimeInterval currentTime)
{
    double value[4] = {defaultValue.origin.x, defaultValue.origin.y,
                       defaultValue.size.width, defaultValue.size.height};

    if (hasAnimations)
        animateComponents(layer, key, currentTime, value, 4, readNumbers);
    return CGRectMake(value[0], value[1], value[2], value[3]);
}

// The colour is interpolated in the device RGB space and autoreleased.
static CGColorRef interpolateColorInLayerKey(CALayer *layer, NSString *key, BOOL hasAnimations,
                                             CGColorRef defaultValue, CFTimeInterval currentTime)
{
    if (!hasAnimations)
        return defaultValue;

    // No colour is NAN, and so is all that an animation makes of it
    double value[4] = {NAN, NAN, NAN, NAN}, before[4];

    readColor((id) defaultValue, value, 4);
    memcpy(before, value, sizeof(value));
    animateComponents(layer, key, currentTime, value, 4, readColor);
    if (memcmp(before, value, sizeof(value)) == 0 || isnan(value[0]))
        return defaultValue;
    for (int i = 0; i < 4; i++)
        value[i] = MIN(MAX(value[i], 0.0), 1.0);

    CGColorRef color = CGColorCreateGenericRGB(value[0], value[1], value[2], value[3]);
    return (CGColorRef) [(id) color autorelease];
}

typedef struct {
    CGPathElementType type;
    CGPoint points[3];
} CARendererPathElement;

static void appendPathElement(void *elements, const CGPathElement *element) {
    static const size_t counts[] = {1, 1, 2, 3, 0}; // by CGPathElementType
    CARendererPathElement copy = {element->type};
    memcpy(copy.points, element->points, counts[element->type] * sizeof(CGPoint));
    [(NSMutableData *) elements appendBytes: &copy length: sizeof(copy)];
}

// The path between from and to, whose points move in straight lines, for paths of the same elements.
// CoreAnimation leaves the others undefined: they are not blended. The result is autoreleased or to.
static CGPathRef blendPaths(CGPathRef from, CGPathRef to, CGFloat fraction) {
    if (from == NULL || to == NULL)
        return to;

    NSMutableData *a = [NSMutableData data], *b = [NSMutableData data];
    CGPathApply(from, a, appendPathElement);
    CGPathApply(to, b, appendPathElement);
    if ([a length] != [b length])
        return to;

    const CARendererPathElement *ends[2] = {[a bytes], [b bytes]};
    CGMutablePathRef path = CGPathCreateMutable();
    [(id) path autorelease];
    for (NSUInteger i = 0; i < [a length] / sizeof(CARendererPathElement); i++) {
        CGPoint p[3];
        if (ends[0][i].type != ends[1][i].type)
            return to;
        for (int j = 0; j < 3; j++) {
            CGPoint start = ends[0][i].points[j], end = ends[1][i].points[j];
            p[j] = CGPointMake(start.x + (end.x - start.x) * fraction, start.y + (end.y - start.y) * fraction);
        }
        switch (ends[0][i].type) {
        case kCGPathElementMoveToPoint:
            CGPathMoveToPoint(path, NULL, p[0].x, p[0].y);
            break;
        case kCGPathElementAddLineToPoint:
            CGPathAddLineToPoint(path, NULL, p[0].x, p[0].y);
            break;
        case kCGPathElementAddQuadCurveToPoint:
            CGPathAddQuadCurveToPoint(path, NULL, p[0].x, p[0].y, p[1].x, p[1].y);
            break;
        case kCGPathElementAddCurveToPoint:
            CGPathAddCurveToPoint(path, NULL, p[0].x, p[0].y, p[1].x, p[1].y, p[2].x, p[2].y);
            break;
        case kCGPathElementCloseSubpath:
            CGPathCloseSubpath(path);
            break;
        }
    }
    return path;
}

// The two values that the last animation of the property is between, which is the one that shows.
// NO if there is none; an animation without a value starts from or ends at the property's own.
static BOOL lastAnimationSpan(CALayer *layer, NSString *key, id value, CFTimeInterval currentTime,
                              id *from, id *to, CGFloat *fraction)
{
    CARendererAnimation list[kMaxRendererAnimations], entry = {0};
    CARendererSpan span;

    NSUInteger animations = rendererAnimations(layer, currentTime, list);
    for (NSUInteger i = 0; i < animations; i++) {
        CAAnimation *animation = list[i].animation;
        if ([animation isKindOfClass: [CAPropertyAnimation class]] &&
            [([(CAPropertyAnimation *) animation keyPath] ?: list[i].key) isEqualToString: key])
            entry = list[i];
    }
    if ([entry.animation isKindOfClass: [CABasicAnimation class]]) {
        CABasicAnimation *basic = (CABasicAnimation *) entry.animation;
        *from = [basic fromValue] ?: value;
        *to = [basic toValue] ?: value;
        *fraction = mediaTimingScale(&entry);
        return YES;
    }
    if ([entry.animation isKindOfClass: [CAKeyframeAnimation class]] && keyframeSpan(&entry, NULL, &span)) {
        *from = span.from;
        *to = span.to;
        *fraction = span.fraction;
        return YES;
    }
    return NO;
}

static CGPathRef interpolatePathInLayerKey(CALayer *layer, NSString *key, BOOL hasAnimations,
                                           CGPathRef defaultValue, CFTimeInterval currentTime)
{
    id from, to;
    CGFloat fraction;

    if (!hasAnimations || !lastAnimationSpan(layer, key, (id) defaultValue, currentTime, &from, &to, &fraction))
        return defaultValue;
    return blendPaths((CGPathRef) from, (CGPathRef) to, fraction);
}

CGFloat _CALayerAnimatedNumber(CALayer *layer, NSString *key, CGFloat value, CFTimeInterval time)
{
    return interpolateFloatInLayerKey(layer, key, YES, value, time);
}

CGPoint _CALayerAnimatedPoint(CALayer *layer, NSString *key, CGPoint value, CFTimeInterval time)
{
    return interpolatePointInLayerKey(layer, key, YES, value, time);
}

CGColorRef _CALayerAnimatedColor(CALayer *layer, NSString *key, CGColorRef value, CFTimeInterval time)
{
    return interpolateColorInLayerKey(layer, key, YES, value, time);
}

// GUESS: arrays of different lengths, and elements of other kinds, are not blended: the second one shows.
// byValue, additive and cumulative animations of arrays are not covered.
NSArray *_CALayerAnimatedArray(CALayer *layer, NSString *key, NSArray *value, CFTimeInterval time)
{
    id from, to;
    CGFloat fraction;

    if (!lastAnimationSpan(layer, key, value, time, &from, &to, &fraction))
        return value;
    if (to != nil && ![to isKindOfClass: [NSArray class]])
        return value;
    if (![from isKindOfClass: [NSArray class]] || [from count] != [to count])
        return to;

    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [to count]];
    for (NSUInteger i = 0; i < [to count]; i++) {
        id first = [from objectAtIndex: i], last = [to objectAtIndex: i];
        double a[4], b[4];

        if (readNumbers(first, a, 1) && readNumbers(last, b, 1)) {
            [result addObject: [NSNumber numberWithDouble: a[0] + (b[0] - a[0]) * fraction]];
        } else if (readColor(first, a, 4) && readColor(last, b, 4)) {
            for (int c = 0; c < 4; c++)
                a[c] = MIN(MAX(a[c] + (b[c] - a[c]) * fraction, 0.0), 1.0);
            CGColorRef color = CGColorCreateGenericRGB(a[0], a[1], a[2], a[3]);
            [result addObject: (id) color];
            CGColorRelease(color);
        } else {
            return to;
        }
    }
    return result;
}

// Transforms between from and to. Affine transforms of the plane are taken apart
// into translation, rotation, scale and shear, so that a rotation turns instead
// of collapsing the layer half way; others are blended element by element.
static CATransform3D blendTransforms(CATransform3D from, CATransform3D to,
                                     CGFloat fraction)
{
    if (CATransform3DIsAffine(from) && CATransform3DIsAffine(to)) {
        CGAffineTransform ends[2] = {CATransform3DGetAffineTransform(from),
                                     CATransform3DGetAffineTransform(to)};
        CGFloat sx[2], sy[2], angle[2], shear[2];
        BOOL regular = YES;

        for (int i = 0; i < 2; i++) {
            CGAffineTransform t = ends[i];
            CGFloat determinant = t.a * t.d - t.b * t.c;

            sx[i] = hypot(t.a, t.b);
            if (sx[i] < 1e-9 || fabs(determinant) < 1e-9) {
                regular = NO;
                break;
            }
            angle[i] = atan2(t.b, t.a);
            sy[i] = determinant / sx[i];
            shear[i] = (t.a * t.c + t.b * t.d) / determinant;
        }
        if (regular) {
            CGFloat turn = remainder(angle[1] - angle[0], 2 * M_PI);
            CGFloat x = sx[0] + (sx[1] - sx[0]) * fraction;
            CGFloat y = sy[0] + (sy[1] - sy[0]) * fraction;
            CGFloat r = angle[0] + turn * fraction;
            CGFloat m = shear[0] + (shear[1] - shear[0]) * fraction;
            CGAffineTransform t;

            t.a = x * cos(r);
            t.b = x * sin(r);
            t.c = y * (m * cos(r) - sin(r));
            t.d = y * (m * sin(r) + cos(r));
            t.tx = ends[0].tx + (ends[1].tx - ends[0].tx) * fraction;
            t.ty = ends[0].ty + (ends[1].ty - ends[0].ty) * fraction;
            return CATransform3DMakeAffineTransform(t);
        }
    }

    CATransform3D result;
    const CGFloat *a = &from.m11, *b = &to.m11;
    CGFloat *r = &result.m11;

    for (int i = 0; i < 16; i++)
        r[i] = a[i] + (b[i] - a[i]) * fraction;
    return result;
}

static BOOL readTransform(id value, CATransform3D *transform)
{
    NSUInteger size = 0;

    if (![value isKindOfClass: [NSValue class]])
        return NO;
    NSGetSizeAndAlignment([value objCType], &size, NULL);
    if (size != sizeof(*transform))
        return NO;
    *transform = [value CATransform3DValue];
    return YES;
}

// What an animation of whole transforms gives. byValue and what a cumulative animation adds
// are applied before the value they change.
static BOOL animatedTransform(const CARendererAnimation *entry, CATransform3D current,
                              CATransform3D *result)
{
    CAPropertyAnimation *animation = (CAPropertyAnimation *) entry->animation;
    CATransform3D first = current, last = current;

    if ([animation isKindOfClass: [CABasicAnimation class]]) {
        CABasicAnimation *basic = (CABasicAnimation *) animation;
        id from = [basic fromValue], to = [basic toValue], by = [basic byValue];
        CATransform3D change;

        if ((from == nil && to == nil && by == nil) || (from != nil && !readTransform(from, &first)) ||
            (to != nil && !readTransform(to, &last)) || (by != nil && !readTransform(by, &change)))
            return NO;
        if (by != nil && to == nil)
            last = CATransform3DConcat(change, first);
        else if (by != nil && from == nil)
            first = CATransform3DConcat(CATransform3DInvert(change), last);
        *result = blendTransforms(first, last, mediaTimingScale(entry));
    } else if ([animation isKindOfClass: [CAKeyframeAnimation class]]) {
        NSArray *values = [(CAKeyframeAnimation *) animation values];
        CARendererSpan span;
        CATransform3D a, b;

        // GUESS: the cubic modes go straight from one transform to the next.
        if (!keyframeSpan(entry, NULL, &span) || !readTransform(span.from, &a) || !readTransform(span.to, &b) ||
            !readTransform([values objectAtIndex: 0], &first) || !readTransform([values lastObject], &last))
            return NO;
        *result = blendTransforms(a, b, span.fraction);
    } else {
        return NO;
    }

    if ([animation isCumulative]) {
        double cycles;
        CATransform3D power = [animation autoreverses] ? first : last;

        animationElapsed(entry, &cycles);
        for (uint64_t n = MIN(cycles, 1e15); n > 0; n >>= 1) {
            if (n & 1)
                *result = CATransform3DConcat(power, *result);
            power = CATransform3DConcat(power, power);
        }
    }
    return YES;
}

static BOOL readVector(id value, double *components, NSUInteger count)
{
    if (count == 1)
        return readNumbers(value, components, 1);
    if (![value isKindOfClass: [NSArray class]] || [value count] != count)
        return NO;
    for (NSUInteger i = 0; i < count; i++) {
        if (!readNumbers([value objectAtIndex: i], &components[i], 1))
            return NO;
    }
    return YES;
}

// The transform that a value function makes of the numbers of an animation.
// QUIRK: macOS raises an exception when a value is missing; here the animation shows nothing.
static BOOL functionTransform(const CARendererAnimation *entry, CATransform3D *result)
{
    enum { Translate, Scale, Rotate };
    static const struct {
        NSString *const *name;
        int kind, axis; // axis 3: a number for each
    } functions[] = {
        {&kCAValueFunctionTranslateX, Translate, 0}, {&kCAValueFunctionTranslateY, Translate, 1},
        {&kCAValueFunctionTranslateZ, Translate, 2}, {&kCAValueFunctionTranslate, Translate, 3},
        {&kCAValueFunctionScaleX, Scale, 0}, {&kCAValueFunctionScaleY, Scale, 1},
        {&kCAValueFunctionScaleZ, Scale, 2}, {&kCAValueFunctionScale, Scale, 3},
        {&kCAValueFunctionRotateX, Rotate, 0}, {&kCAValueFunctionRotateY, Rotate, 1},
        {&kCAValueFunctionRotateZ, Rotate, 2},
    };
    NSString *name = [[(CAPropertyAnimation *) entry->animation valueFunction] name];
    const double missing[3] = {NAN, NAN, NAN};

    for (size_t i = 0; i < sizeof(functions) / sizeof(functions[0]); i++) {
        if (![name isEqualToString: *functions[i].name])
            continue;

        int kind = functions[i].kind, axis = functions[i].axis;
        double rest = kind == Scale ? 1 : 0, given[3], v[3] = {rest, rest, rest};

        if (!animatedComponents(entry, missing, given, axis == 3 ? 3 : 1, readVector) || isnan(given[0]))
            return NO;
        if (axis == 3)
            memcpy(v, given, sizeof(v));
        else
            v[axis] = given[0];
        *result = kind == Translate ? CATransform3DMakeTranslation(v[0], v[1], v[2])
                : kind == Scale ? CATransform3DMakeScale(v[0], v[1], v[2])
                                : CATransform3DMakeRotation(given[0], axis == 0, axis == 1, axis == 2);
        return YES;
    }
    return NO;
}

// The transform with the animations of "transform", of its parts (transform.rotation.z,
// transform.scale.x and so on) and of a rotationMode applied, in the order they were added.
static CATransform3D interpolateTransformInLayerKey(CALayer *layer, NSString *key,
                                                    BOOL hasAnimations,
                                                    CATransform3D defaultValue,
                                                    CFTimeInterval currentTime)
{
    if (!hasAnimations)
        return defaultValue;

    CATransform3D result = defaultValue;
    CARendererAnimation list[kMaxRendererAnimations];
    NSUInteger count = rendererAnimations(layer, currentTime, list);

    for (NSUInteger i = 0; i < count; i++) {
        CAPropertyAnimation *animation = (CAPropertyAnimation *) list[i].animation;

        if (![animation isKindOfClass: [CAPropertyAnimation class]])
            continue;

        NSString *keyPath = [animation keyPath] ?: list[i].key, *tail;
        BOOL additive = [animation isAdditive];

        if ([keyPath isEqualToString: key]) {
            CATransform3D value;

            if ([animation valueFunction] != nil ? functionTransform(&list[i], &value)
                                                 : animatedTransform(&list[i], result, &value))
                result = additive ? CATransform3DConcat(value, result) : value;
        } else if ((tail = tailOfKeyPath(keyPath, key)) != nil) {
            double now[2] = {result.m41, result.m42}, value[2];
            CGFloat part;

            if ([tail isEqualToString: @"translation"]) {
                if (animatedComponents(&list[i], now, value, 2, readNumbers)) {
                    result.m41 = value[0] + (additive ? now[0] : 0);
                    result.m42 = value[1] + (additive ? now[1] : 0);
                }
            } else if (CALayerTransformComponent(tail, &result, &part, NO)) {
                now[0] = part;
                if (animatedComponents(&list[i], now, value, 1, readNumbers)) {
                    part = value[0] + (additive ? now[0] : 0);
                    CALayerTransformComponent(tail, &result, &part, YES);
                }
            }
        } else if ([keyPath isEqualToString: @"position"] &&
                   [animation isKindOfClass: [CAKeyframeAnimation class]] &&
                   [(CAKeyframeAnimation *) animation path] != NULL) {
            NSString *mode = [(CAKeyframeAnimation *) animation rotationMode];
            BOOL reverse = [mode isEqualToString: kCAAnimationRotateAutoReverse];
            CGPoint point, first, last;
            double angle;

            if ((reverse || [mode isEqualToString: kCAAnimationRotateAuto]) &&
                pathPlace(&list[i], &point, &angle, &first, &last))
                result = CATransform3DConcat(CATransform3DMakeRotation(angle + (reverse ? M_PI : 0), 0, 0, 1), result);
        }
    }
    return result;
}

// The key an animation changes: the first part of its key path. One without a key path
// animates the property it was added for.
static NSString *animatedKey(CAAnimation *animation, NSString *key)
{
    if (![animation isKindOfClass: [CAPropertyAnimation class]])
        return nil;
    NSString *path = [(CAPropertyAnimation *) animation keyPath] ?: key;
    NSRange dot = [path rangeOfString: @"."];
    return dot.location != NSNotFound ? [path substringToIndex: dot.location] : path;
}

// The properties of a shape layer that its content is drawn from. The documentation lists them as
// animatable; +needsDisplayForKey: is left alone.
static BOOL isShapeContentKey(NSString *key)
{
    static NSString *const keys[] = {@"path", @"fillColor", @"strokeColor", @"strokeStart", @"strokeEnd",
                                     @"lineWidth", @"miterLimit", @"lineDashPhase"};

    for (NSUInteger i = 0; i < sizeof(keys) / sizeof(*keys); i++)
        if ([key isEqualToString: keys[i]])
            return YES;
    return NO;
}

BOOL _CALayerRedrawsForAnimations(CALayer *layer, CFTimeInterval time, BOOL *ended)
{
    if (![layer _hasAnyAnimations])
        return NO;

    CARendererAnimation list[kMaxRendererAnimations];
    NSUInteger count = rendererAnimations(layer, time, list);
    BOOL redraws = NO, running = NO;

    for (NSUInteger i = 0; i < count; i++) {
        NSString *key = animatedKey(list[i].animation, list[i].key);

        if (key != nil && ([[layer class] _redrawsForAnimationOfKey: key] ||
                           ([layer isKindOfClass: [CAShapeLayer class]] && isShapeContentKey(key)))) {
            redraws = YES;
            running = running || !animationIsOver(&list[i]);
        }
    }
    if (ended != NULL)
        *ended = redraws && !running;
    return redraws;
}

// The animated values of the @dynamic properties of a subclass: numbers, points, sizes,
// rectangles, 3D transforms and colours.
static void applyDynamicAnimations(CALayer *model, CALayer *presentation, CFTimeInterval time)
{
    CARendererAnimation list[kMaxRendererAnimations];
    NSUInteger count = rendererAnimations(model, time, list);
    NSMutableSet *done = [NSMutableSet set];

    for (NSUInteger i = 0; i < count; i++) {
        NSString *key = animatedKey(list[i].animation, list[i].key);
        const char *type = key != nil ? [model _typeOfDynamicPropertyForKey: key] : NULL;

        if (type == NULL || [done containsObject: key])
            continue;
        [done addObject: key];

        id value = [model valueForKey: key], animated = nil;
        if (strncmp(type, "^{CGColor=", 10) == 0) {
            animated = (id) interpolateColorInLayerKey(model, key, YES, (CGColorRef) value, time);
        } else if (type[0] == '{') {
            NSUInteger size = 0;
            NSGetSizeAndAlignment(type, &size, NULL);
            if (size == sizeof(CATransform3D)) {
                animated = [NSValue valueWithCATransform3D: interpolateTransformInLayerKey(
                        model, key, YES, [value CATransform3DValue], time)];
            } else if (size == 2 * sizeof(CGFloat) || size == 4 * sizeof(CGFloat)) {
                NSUInteger components = size / sizeof(CGFloat);
                double numbers[kMaxComponents];
                CGFloat members[kMaxComponents];

                if (!readNumbers(value, numbers, components))
                    continue;
                animateComponents(model, key, time, numbers, components, readNumbers);
                for (NSUInteger c = 0; c < components; c++)
                    members[c] = numbers[c];
                animated = [NSValue valueWithBytes: members objCType: type];
            }
        } else if (type[0] != '@' && type[0] != '^') {
            animated = [NSNumber numberWithDouble: interpolateFloatInLayerKey(
                    model, key, YES, [value doubleValue], time)];
        }
        // Past the setter, which would ask the copy for an action
        if (animated != nil)
            _CALayerSetValue(presentation, key, animated);
    }
}

static void applyShapeAnimations(CAShapeLayer *model, CAShapeLayer *presentation, CFTimeInterval time)
{
    [presentation setPath: interpolatePathInLayerKey(model, @"path", YES, model.path, time)];
    [presentation setFillColor: interpolateColorInLayerKey(model, @"fillColor", YES, model.fillColor, time)];
    [presentation setStrokeColor: interpolateColorInLayerKey(model, @"strokeColor", YES, model.strokeColor, time)];
    [presentation setStrokeStart: interpolateFloatInLayerKey(model, @"strokeStart", YES, model.strokeStart, time)];
    [presentation setStrokeEnd: interpolateFloatInLayerKey(model, @"strokeEnd", YES, model.strokeEnd, time)];
    [presentation setLineWidth: interpolateFloatInLayerKey(model, @"lineWidth", YES, model.lineWidth, time)];
    [presentation setMiterLimit: interpolateFloatInLayerKey(model, @"miterLimit", YES, model.miterLimit, time)];
    [presentation setLineDashPhase: interpolateFloatInLayerKey(
            model, @"lineDashPhase", YES, model.lineDashPhase, time)];
}

void _CALayerApplyAnimations(CALayer *model, CALayer *presentation,
                             CFTimeInterval time)
{
    if (![model _hasAnyAnimations])
        return;

    [presentation setAnchorPoint: interpolatePointInLayerKey(
            model, @"anchorPoint", YES, model.anchorPoint, time)];
    [presentation setPosition: interpolatePointInLayerKey(
            model, @"position", YES, model.position, time)];
    [presentation setBounds: interpolateRectInLayerKey(
            model, @"bounds", YES, model.bounds, time)];
    [presentation setContentsRect: interpolateRectInLayerKey(
            model, @"contentsRect", YES, model.contentsRect, time)];
    [presentation setContentsCenter: interpolateRectInLayerKey(
            model, @"contentsCenter", YES, model.contentsCenter, time)];
    [presentation setTransform: interpolateTransformInLayerKey(
            model, @"transform", YES, model.transform, time)];
    [presentation setOpacity: interpolateFloatInLayerKey(
            model, @"opacity", YES, model.opacity, time)];
    [presentation setZPosition: interpolateFloatInLayerKey(
            model, @"zPosition", YES, model.zPosition, time)];
    [presentation setCornerRadius: interpolateFloatInLayerKey(
            model, @"cornerRadius", YES, model.cornerRadius, time)];
    [presentation setBorderWidth: interpolateFloatInLayerKey(
            model, @"borderWidth", YES, model.borderWidth, time)];
    [presentation setBackgroundColor: interpolateColorInLayerKey(
            model, @"backgroundColor", YES, model.backgroundColor, time)];
    [presentation setBorderColor: interpolateColorInLayerKey(
            model, @"borderColor", YES, model.borderColor, time)];
    [presentation setShadowColor: interpolateColorInLayerKey(
            model, @"shadowColor", YES, model.shadowColor, time)];
    [presentation setShadowOpacity: interpolateFloatInLayerKey(
            model, @"shadowOpacity", YES, model.shadowOpacity, time)];
    [presentation setShadowRadius: interpolateFloatInLayerKey(
            model, @"shadowRadius", YES, model.shadowRadius, time)];
    [presentation setShadowOffset: interpolateSizeInLayerKey(
            model, @"shadowOffset", YES, model.shadowOffset, time)];
    [presentation setShadowPath: interpolatePathInLayerKey(
            model, @"shadowPath", YES, model.shadowPath, time)];
    [presentation _takeAnimatedValuesOf: model atTime: time];
    if ([model isKindOfClass: [CAShapeLayer class]])
        applyShapeAnimations((CAShapeLayer *) model, (CAShapeLayer *) presentation, time);
    applyDynamicAnimations(model, presentation, time);
}

typedef struct {
    CALayer *snapshot;
    NSString *type;
    NSString *subtype;
    CGFloat progress;
} CARendererTransition;

// The transition running on a layer at its local time, if it has a snapshot of
// the state it started from.
static BOOL currentTransition(CALayer *layer, CFTimeInterval time,
                              CARendererTransition *result)
{
    if (![layer _hasAnyAnimations])
        return NO;

    CATransition *animation = nil;
    CALayer *snapshot = [layer _transitionSnapshot: &animation];

    if (snapshot == nil)
        return NO;

    CARendererAnimation entry = {animation, nil, [animation beginTime], time,
                                 [animation duration]};
    CGFloat start = [animation startProgress], end = [animation endProgress];

    result->snapshot = snapshot;
    result->type = [animation type];
    result->subtype = [animation subtype];
    result->progress = start + (end - start) * mediaTimingScale(&entry);
    return YES;
}

static GLint interpolationFromName(NSString *name) {
    if (name == kCAFilterLinear)
        return GL_LINEAR;
    else if (name == kCAFilterNearest)
        return GL_NEAREST;
    else if ([name isEqualToString: kCAFilterLinear])
        return GL_LINEAR;
    else if ([name isEqualToString: kCAFilterNearest])
        return GL_NEAREST;
    else
        return GL_LINEAR;
}

typedef struct {
    CALayer *layer;
    CGRect bounds;
    CGFloat radius;
    BOOL rounded;
} CARendererBackdropGeometry;

static BOOL backdropFillsSuperlayer(CALayer *layer) {
    return [layer isKindOfClass: [CABackdropLayer class]] &&
           [(CABackdropLayer *) layer darlingFillsSuperlayerBounds];
}

static BOOL backdropReplacesBackground(CALayer *layer) {
    for (CALayer *child in layer.sublayers) {
        if (!child.hidden && [child isKindOfClass: [CABackdropLayer class]] &&
            [(CABackdropLayer *) child _darlingReplacesSuperlayerBackground])
            return YES;
    }
    return NO;
}

static void fitBackdrop(CGRect parentBounds, CGPoint anchor, CGRect *bounds, CGPoint *position) {
    bounds->size = parentBounds.size;
    position->x = parentBounds.origin.x + anchor.x * bounds->size.width;
    position->y = parentBounds.origin.y + anchor.y * bounds->size.height;
}

// Column-major 4x4 matrix helpers mirroring OpenGL modelview state on the CPU
// so clean/empty layers issue zero glGetDoublev or redundant glLoadMatrixd calls.
typedef struct {
    GLdouble projection[16];
    GLint viewport[4];
    GLdouble loadedModelview[16];
    BOOL modelviewValid;
    // While the silhouette of a layer is drawn for its shadow, that layer.
    CALayer *silhouette;
    // Whether it is drawn as the input of its filters instead: without them, its clip and its mask.
    BOOL isFilterInput;
    CARendererBackdropCache *backdrop;
    struct CARendererOffscreen *group;
    GLint backdropDestination;
    BOOL backdropReadable;
    CALayer *windowFilterInput;
    const GLdouble *windowFilterMatrix;
    const CARendererBackdropGeometry *parentGeometry;
    // Only the layers that show in cullRect (the coordinates of the root's superlayer) are drawn; NULL draws all.
    const CGRect *cullRect;
    // No blur can show in the frame: what the blurs were made from stays as it was recorded.
    BOOL backdropsRest;
} CARendererFrameState;

static void mat4Identity(GLdouble *m) {
    memset(m, 0, 16 * sizeof(GLdouble));
    m[0] = m[5] = m[10] = m[15] = 1.0;
}

static void mat4Translate(GLdouble *m, GLdouble tx, GLdouble ty, GLdouble tz) {
    if (tx == 0.0 && ty == 0.0 && tz == 0.0)
        return;
    for (int r = 0; r < 4; r++)
        m[12 + r] += m[r] * tx + m[4 + r] * ty + m[8 + r] * tz;
}

static void mat4ScaleYFlip(GLdouble *m) {
    for (int r = 0; r < 4; r++)
        m[4 + r] = -m[4 + r];
}

static void mat4Multiply(GLdouble *out, const GLdouble *a, const GLdouble *b) {
    GLdouble tmp[16];
    for (int c = 0; c < 4; c++) {
        for (int r = 0; r < 4; r++) {
            tmp[c * 4 + r] =
                    a[r] * b[c * 4] +
                    a[4 + r] * b[c * 4 + 1] +
                    a[8 + r] * b[c * 4 + 2] +
                    a[12 + r] * b[c * 4 + 3];
        }
    }
    memcpy(out, tmp, sizeof(tmp));
}

static void mat4MultiplyCATransform3D(GLdouble *m, CATransform3D t) {
    if (CATransform3DIsIdentity(t))
        return;
    const GLdouble b[16] = {
        t.m11, t.m12, t.m13, t.m14,
        t.m21, t.m22, t.m23, t.m24,
        t.m31, t.m32, t.m33, t.m34,
        t.m41, t.m42, t.m43, t.m44,
    };
    mat4Multiply(m, m, b);
}

// Applies a layer's sublayer transform about its anchor point. The matrix has
// the layer's bounds corner at the origin, so the anchor point is at
// anchorPoint * size.
static void mat4ApplySublayerTransform(GLdouble *m, CATransform3D t,
                                      CGPoint anchorPoint, CGRect bounds)
{
    if (CATransform3DIsIdentity(t))
        return;
    GLdouble ax = bounds.size.width * anchorPoint.x;
    GLdouble ay = bounds.size.height * anchorPoint.y;
    mat4Translate(m, ax, ay, 0.0);
    mat4MultiplyCATransform3D(m, t);
    mat4Translate(m, -ax, -ay, 0.0);
}

static inline void ensureModelviewLoaded(CARendererFrameState *frame,
                                         const GLdouble *m)
{
    if (!frame->modelviewValid ||
        memcmp(frame->loadedModelview, m, 16 * sizeof(GLdouble)) != 0) {
        glLoadMatrixd(m);
        memcpy(frame->loadedModelview, m, 16 * sizeof(GLdouble));
        frame->modelviewValid = YES;
    }
}

// Uploads client pixels into the bound GL_TEXTURE_2D object while isolating
// caller unpack/PBO state and restoring it afterwards.
static void texImage2DClient(GLenum internalFormat, GLsizei width, GLsizei height,
                             GLenum format, GLenum type, GLint rowLength,
                             const void *pixels)
{
    static const GLenum unpackState[] = {
        GL_UNPACK_ROW_LENGTH,
        GL_UNPACK_ALIGNMENT,
        GL_UNPACK_SKIP_PIXELS,
        GL_UNPACK_SKIP_ROWS,
        GL_UNPACK_SWAP_BYTES,
    };
    const GLint unpackValues[] = {rowLength, 1, 0, 0, GL_FALSE};
    GLint previousState[sizeof(unpackState) / sizeof(*unpackState)] = {
        0, 4, 0, 0, GL_FALSE,
    };
    GLint previousBuffer = 0;

    glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &previousBuffer);
    if (previousBuffer != 0)
        glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
    for (size_t i = 0; i < sizeof(unpackState) / sizeof(*unpackState); i++) {
        glGetIntegerv(unpackState[i], &previousState[i]);
        if (previousState[i] != unpackValues[i])
            glPixelStorei(unpackState[i], unpackValues[i]);
    }

    glTexImage2D(GL_TEXTURE_2D, 0, internalFormat, width, height, 0, format,
                 type, pixels);

    for (size_t i = 0; i < sizeof(unpackState) / sizeof(*unpackState); i++) {
        if (previousState[i] != unpackValues[i])
            glPixelStorei(unpackState[i], previousState[i]);
    }
    if (previousBuffer != 0)
        glBindBuffer(GL_PIXEL_UNPACK_BUFFER, (GLuint) previousBuffer);
}

// Specifies the bound texture as a single transparent pixel, for contents
// that have no pixels to upload, so that nothing stale is drawn.
static void texImage2DTransparent(void) {
    static const uint8_t transparent[4] = {0, 0, 0, 0};

    texImage2DClient(GL_RGBA8, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, 0, transparent);
}

// A layer's contents can be any object (-[CALayer setContents:] keeps what it is given), and what is
// not a CGImage has no image or data provider to read. Says so once for each class, so the reason
// a layer stays empty is in the log.
static BOOL isCGImage(id object) {
    return object != nil && CFGetTypeID((CFTypeRef) object) == CGImageGetTypeID();
}

// The CGImage that contents stand for at the layer's scale, or NULL. Not retained: the contents
// object owns it (or it is autoreleased).
static CGImageRef imageForContents(id contents, CGFloat scale, CGSize pointSize) {
    if (contents == nil)
        return NULL;
    if (CFGetTypeID((CFTypeRef) contents) == CGImageGetTypeID())
        return (CGImageRef) contents;

    id image = nil;
    if ([contents respondsToSelector: @selector(layerContentsForContentsScale:)])
        image = [(id<CARendererImageSource>) contents layerContentsForContentsScale: scale];
    if ((image == nil || CFGetTypeID((CFTypeRef) image) != CGImageGetTypeID()) &&
        [contents respondsToSelector: @selector(CGImageForProposedRect:context:hints:)]) {
        NSRect rect = NSMakeRect(0, 0, ceil(pointSize.width * scale), ceil(pointSize.height * scale));
        image = (id) [(id<CARendererImageSource>) contents CGImageForProposedRect: &rect
                                                                          context: nil
                                                                            hints: nil];
    }
    return image != nil && CFGetTypeID((CFTypeRef) image) == CGImageGetTypeID() ? (CGImageRef) image : NULL;
}

static void logSkippedContents(id object, const char *site) {
    static NSMutableSet *logged;
    NSString *name = NSStringFromClass([object class]);
    @synchronized([CARenderer class]) {
        if (logged == nil)
            logged = [[NSMutableSet alloc] init];
        if ([logged containsObject: name])
            return;
        [logged addObject: name];
    }
    NSLog(@"CARenderer: %s draws nothing for an object of class %@, which is not a CGImage or an IOSurface and gives no CGImage", site, name);
}

// Draws an image into a new bitmap of premultiplied RGBA8 pixels in the space of the screen, which any image can be
// uploaded from. NULL when there is no memory for it.
static CGImageRef createRGBAImage(CGImageRef image) {
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);

    if (width == 0 || height == 0 || width > INT_MAX / 4 || height > INT_MAX || height > SIZE_MAX / (width * 4))
        return NULL;

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, width * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGImageRef result = NULL;

    CGColorSpaceRelease(space);
    if (context != NULL) {
        CGContextSetInterpolationQuality(context, kCGInterpolationNone);
        CGContextSetBlendMode(context, kCGBlendModeCopy);
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
        result = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
    }
    return result;
}

// Whether an image has to be drawn into such a bitmap before CATexImage2DCGImage can upload it: gray, CMYK and
// indexed images, and samples of other than 8 bits. RGB with 8 bits a sample and masks are uploaded as they are.
static BOOL needsRGBAImage(CGImageRef image) {
    CGBitmapInfo info = CGImageGetBitmapInfo(image);
    CGColorSpaceRef space = CGImageGetColorSpace(image);

    if ((info & kCGBitmapAlphaInfoMask) == kCGImageAlphaOnly || space == NULL ||
        (info & kCGImagePixelFormatMask) != kCGImagePixelFormatPacked)
        return NO;
    return CGColorSpaceGetModel(space) != kCGColorSpaceModelRGB || CGImageGetBitsPerComponent(image) != 8;
}

static void uploadPixels(CGImageRef image);

void CATexImage2DCGImage(CGImageRef image) {
    if (image != NULL && !isCGImage((id) image)) {
        logSkippedContents((id) image, "CATexImage2DCGImage");
        image = NULL;
    }
    if (image != NULL && needsRGBAImage(image)) {
        CGImageRef converted = createRGBAImage(image);

        uploadPixels(converted);
        CGImageRelease(converted);
        return;
    }
    uploadPixels(image);
}

static void uploadPixels(CGImageRef image) {
    CGDataProviderRef provider = image ? CGImageGetDataProvider(image) : NULL;
    CFDataRef data = provider ? CGDataProviderCopyData(provider) : NULL;
    const uint8_t *pixelBytes = data ? CFDataGetBytePtr(data) : NULL;
    CFIndex rawLen = data ? CFDataGetLength(data) : 0;
    size_t imageWidth = image ? CGImageGetWidth(image) : 0;
    size_t imageHeight = image ? CGImageGetHeight(image) : 0;
    CGColorSpaceRef colorSpace = image ? CGImageGetColorSpace(image) : NULL;
    BOOL isAlphaOnly = image != NULL &&
            (CGImageGetBitmapInfo(image) & kCGBitmapAlphaInfoMask) == kCGImageAlphaOnly;

    if (pixelBytes == NULL || rawLen <= 0 || imageWidth == 0 ||
        imageHeight == 0 || imageWidth > INT_MAX || imageHeight > INT_MAX ||
        (!isAlphaOnly &&
         (colorSpace == NULL ||
          CGColorSpaceGetModel(colorSpace) != kCGColorSpaceModelRGB))) {
        if (data != NULL)
            CFRelease(data);
        texImage2DTransparent();
        return;
    }

    CGBitmapInfo bitmapInfo = CGImageGetBitmapInfo(image);
    size_t bpc = CGImageGetBitsPerComponent(image);
    size_t bpp = CGImageGetBitsPerPixel(image);
    size_t bpr = CGImageGetBytesPerRow(image);
    CGImageAlphaInfo alphaInfo = bitmapInfo & kCGBitmapAlphaInfoMask;
    CGBitmapInfo byteOrder = bitmapInfo & kCGBitmapByteOrderMask;
    BOOL validByteOrder = (byteOrder == kCGBitmapByteOrderDefault ||
                           byteOrder == kCGBitmapByteOrder32Big ||
                           byteOrder == kCGBitmapByteOrder32Little);
    BOOL isPackedFormat =
            (bitmapInfo & kCGImagePixelFormatMask) == kCGImagePixelFormatPacked;

#ifdef __BIG_ENDIAN__
    const GLenum glOrderPacked = GL_UNSIGNED_INT_8_8_8_8_REV;
    const GLenum glOrderBytes = GL_UNSIGNED_INT_8_8_8_8;
#else
    const GLenum glOrderPacked = GL_UNSIGNED_INT_8_8_8_8;
    const GLenum glOrderBytes = GL_UNSIGNED_INT_8_8_8_8_REV;
#endif

    GLenum glInternalFormat = GL_RGBA8;
    GLenum glFormat = GL_BGRA;
    GLenum glType = glOrderBytes;
    size_t pixelSize = 0;
    BOOL needsPremultiply = NO;
    BOOL alphaAtByte0 = NO;
    BOOL expandAlphaOnly = NO;

    if ((bitmapInfo & kCGBitmapFloatComponents) == 0 && isPackedFormat &&
        validByteOrder && bpc == 8 && bpp == 32) {
        BOOL isLittle = (byteOrder == kCGBitmapByteOrder32Little);
        switch (alphaInfo) {
        case kCGImageAlphaNoneSkipLast:
            // Unused alpha byte may be 0 or garbage; drop it so GL samples alpha = 1.0.
            glInternalFormat = GL_RGB8;
            /* fall through */
        case kCGImageAlphaLast:
            needsPremultiply = (alphaInfo == kCGImageAlphaLast);
            /* fall through */
        case kCGImageAlphaPremultipliedLast:
            // Default and 32Big are R, G, B, A in memory; 32Little is 0xRRGGBBAA (A, B, G, R).
            pixelSize = 4;
            glFormat = GL_RGBA;
            glType = isLittle ? glOrderPacked : glOrderBytes;
            alphaAtByte0 = isLittle;
            break;

        case kCGImageAlphaNoneSkipFirst:
            glInternalFormat = GL_RGB8;
            /* fall through */
        case kCGImageAlphaFirst:
            needsPremultiply = (alphaInfo == kCGImageAlphaFirst);
            /* fall through */
        case kCGImageAlphaPremultipliedFirst:
            // Default and 32Big are A, R, G, B in memory; 32Little is 0xAARRGGBB (B, G, R, A).
            pixelSize = 4;
            glFormat = GL_BGRA;
            glType = isLittle ? glOrderBytes : glOrderPacked;
            alphaAtByte0 = !isLittle;
            break;

        default:
            break;
        }
    } else if ((bitmapInfo & kCGBitmapFloatComponents) == 0 && isPackedFormat &&
               bpc == 8 && bpp == 8 && alphaInfo == kCGImageAlphaOnly) {
        // One coverage byte per pixel. GL has no premultiplied alpha-only
        // format that the blend function (GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
        // could use, so it is uploaded as premultiplied RGBA (a, a, a, a).
        pixelSize = 1;
        expandAlphaOnly = YES;
        glFormat = GL_RGBA;
        glType = GL_UNSIGNED_BYTE;
    } else if ((bitmapInfo & kCGBitmapFloatComponents) == 0 && isPackedFormat &&
               validByteOrder && bpc == 8 && bpp == 24 &&
               alphaInfo == kCGImageAlphaNone) {
        pixelSize = 3;
        glInternalFormat = GL_RGB8;
        glFormat = GL_RGB;
        glType = GL_UNSIGNED_BYTE;
    }

    size_t dataLen = (size_t) rawLen;
    if (pixelSize == 0 || imageWidth > SIZE_MAX / pixelSize) {
        CFRelease(data);
        texImage2DTransparent();
        return;
    }

    size_t rowBytes = imageWidth * pixelSize;
    if (bpr < rowBytes || imageHeight - 1 > (SIZE_MAX - rowBytes) / bpr ||
        dataLen < (imageHeight - 1) * bpr + rowBytes) {
        CFRelease(data);
        texImage2DTransparent();
        return;
    }

    BOOL canUseRowLength = !expandAlphaOnly && (bpr > rowBytes) &&
                           (bpr % pixelSize) == 0 &&
                           (bpr / pixelSize) <= INT_MAX &&
                           imageHeight <= SIZE_MAX / bpr &&
                           bpr * imageHeight <= dataLen;
    BOOL needsPack = expandAlphaOnly || needsPremultiply ||
                     (bpr > rowBytes && !canUseRowLength);

    uint8_t *packed = NULL;
    const uint8_t *uploadPtr = pixelBytes;
    GLint rowLength = 0;

    if (expandAlphaOnly) {
        if (imageWidth > SIZE_MAX / 4 / imageHeight) {
            CFRelease(data);
            texImage2DTransparent();
            return;
        }
        packed = malloc(imageWidth * 4 * imageHeight);
        if (packed == NULL) {
            CFRelease(data);
            texImage2DTransparent();
            return;
        }
        for (size_t row = 0; row < imageHeight; row++) {
            const uint8_t *src = pixelBytes + row * bpr;
            uint8_t *dst = packed + row * imageWidth * 4;
            for (size_t col = 0; col < imageWidth; col++) {
                dst[col * 4 + 0] = dst[col * 4 + 1] = dst[col * 4 + 2] =
                        dst[col * 4 + 3] = src[col];
            }
        }
        uploadPtr = packed;
    } else if (needsPack) {
        if (imageHeight > SIZE_MAX / rowBytes) {
            CFRelease(data);
            texImage2DTransparent();
            return;
        }
        packed = malloc(rowBytes * imageHeight);
        if (packed == NULL) {
            CFRelease(data);
            texImage2DTransparent();
            return;
        }
        for (size_t row = 0; row < imageHeight; row++) {
            uint8_t *dst = packed + row * rowBytes;
            memcpy(dst, pixelBytes + row * bpr, rowBytes);
            if (needsPremultiply) {
                for (size_t col = 0; col < imageWidth; col++) {
                    uint8_t *p = dst + col * 4;
                    uint8_t a = p[alphaAtByte0 ? 0 : 3];
                    if (a == 0) {
                        p[0] = p[1] = p[2] = p[3] = 0;
                    } else if (a < 255) {
                        if (alphaAtByte0) {
                            p[1] = (uint8_t) ((p[1] * a + 127) / 255);
                            p[2] = (uint8_t) ((p[2] * a + 127) / 255);
                            p[3] = (uint8_t) ((p[3] * a + 127) / 255);
                        } else {
                            p[0] = (uint8_t) ((p[0] * a + 127) / 255);
                            p[1] = (uint8_t) ((p[1] * a + 127) / 255);
                            p[2] = (uint8_t) ((p[2] * a + 127) / 255);
                        }
                    }
                }
            }
        }
        uploadPtr = packed;
    } else if (canUseRowLength) {
        rowLength = (GLint) (bpr / pixelSize);
    }

    texImage2DClient(glInternalFormat, (GLsizei) imageWidth,
                     (GLsizei) imageHeight, glFormat, glType, rowLength,
                     uploadPtr);

    free(packed);
    CFRelease(data);
}

// Premultiplied colour (the blend function is GL_ONE, GL_ONE_MINUS_SRC_ALPHA).
static BOOL setPremultipliedColor(CGColorRef color, CGFloat opacity) {
    if (color == NULL)
        return NO;

    size_t count = CGColorGetNumberOfComponents(color);
    const CGFloat *c = CGColorGetComponents(color);
    CGColorSpaceModel model =
            CGColorSpaceGetModel(CGColorGetColorSpace(color));
    CGFloat r, g, b, a;

    if (c == NULL)
        return NO;
    // Only RGB and grey components can be used as they are; a CMYK colour also
    // has 4+ components, which must not be read as RGBA.
    if (model == kCGColorSpaceModelRGB && count >= 4) {
        r = c[0]; g = c[1]; b = c[2]; a = c[3];
    } else if (model == kCGColorSpaceModelRGB && count == 3) {
        r = c[0]; g = c[1]; b = c[2]; a = 1;
    } else if (model == kCGColorSpaceModelMonochrome && count >= 2) {
        r = g = b = c[0]; a = c[1];
    } else if (model == kCGColorSpaceModelCMYK && count >= 5) {
        // Match Onyx2D's device-CMYK approximation; this is not ICC matching.
        O2Float rgb[4];
        if (!O2ColorConvertComponentsToDeviceRGB(
                (O2ColorSpaceRef)CGColorGetColorSpace(color), c, rgb))
            return NO;
        r = rgb[0]; g = rgb[1]; b = rgb[2]; a = rgb[3];
    } else {
        return NO;
    }

    a *= opacity;
    if (a <= 0)
        return NO;
    glColor4f(r * a, g * a, b * a, a);
    return YES;
}

enum { kCornerSegments = 8, kRoundedRectPoints = 4 * (kCornerSegments + 1) };

// A circular corner is a quarter circle of the corner radius. A continuous
// corner is a smoother curve that departs from the straight edges further away
// (about 1.53 times the radius) and cuts a little more off the corner. It is
// drawn as the superellipse |x|^n + |y|^n = 1 over that extent.
static const CGFloat kContinuousCornerExponent = 3.5;

static BOOL hasContinuousCorners(CALayer *layer) {
    return [layer.cornerCurve isEqualToString: kCACornerCurveContinuous];
}

// The distance from a corner at which its curve meets the straight edges. The
// radius is limited so that the corners fit in the smaller side. The curves of
// continuous corners may overlap along a short side.
static CGFloat cornerExtent(CGFloat radius, CGSize size, BOOL continuous) {
    CGFloat half = MIN(size.width, size.height) / 2;
    radius = MAX(0, MIN(radius, half));
    return continuous ? radius * CAContinuousCornerExtent : radius;
}

// Outline of a rounded rect, counter-clockwise from the bottom-right corner.
// Always kRoundedRectPoints points (a zero radius repeats the corner), so an
// outer and an inner outline can be zipped into a border triangle strip.
// Only the corners in `corners` are rounded.
static void roundedRectOutline(CGRect r, CGFloat radius, BOOL continuous,
                               CACornerMask corners, GLfloat *xy)
{
    // The outline cannot overlap itself, so its corners stop at the middle of the sides.
    const CGFloat extent = MIN(cornerExtent(radius, r.size, continuous),
                               MIN(r.size.width, r.size.height) / 2);
    const CGFloat power = continuous ? 2 / kContinuousCornerExponent : 1;
    const CACornerMask cornerBits[4] = {kCALayerMaxXMinYCorner, kCALayerMaxXMaxYCorner,
                                        kCALayerMinXMaxYCorner, kCALayerMinXMinYCorner};
    int n = 0;

    for (int corner = 0; corner < 4; corner++) {
        CGFloat e = (corners & cornerBits[corner]) ? extent : 0;
        CGFloat cx = (corner < 2 ? CGRectGetMaxX(r) : CGRectGetMinX(r)) + (corner < 2 ? -e : e);
        CGFloat cy = (corner == 0 || corner == 3 ? CGRectGetMinY(r) : CGRectGetMaxY(r)) +
                     (corner == 0 || corner == 3 ? e : -e);
        CGFloat start = (corner - 1) * M_PI_2;
        for (int i = 0; i <= kCornerSegments; i++) {
            CGFloat angle = start + M_PI_2 * i / kCornerSegments;
            CGFloat c = cos(angle), s = sin(angle);
            xy[n++] = cx + e * copysign(pow(fabs(c), power), c);
            xy[n++] = cy + e * copysign(pow(fabs(s), power), s);
        }
    }
}

// A triangle fan that fills the rounded rect. Out of line: inlined, it slows down the drawing of all layers.
__attribute__((noinline)) static void roundedRectFan(CGRect r, CGFloat radius, BOOL continuous,
                           CACornerMask corners, GLfloat fan[2 * (kRoundedRectPoints + 2)])
{
    fan[0] = CGRectGetMidX(r);
    fan[1] = CGRectGetMidY(r);
    roundedRectOutline(r, radius, continuous, corners, fan + 2);
    fan[2 * (kRoundedRectPoints + 1)] = fan[2];
    fan[2 * (kRoundedRectPoints + 1) + 1] = fan[3];
}

- (void) _drawBackgroundOfLayer: (CALayer *) layer
                          color: (CGColorRef) color
                   cornerRadius: (CGFloat) radius
                         bounds: (CGRect) bounds
                        opacity: (CGFloat) opacity
                         matrix: (const GLdouble *) matrix
                          frame: (CARendererFrameState *) frame
{
    if (!setPremultipliedColor(color, opacity))
        return;

    ensureModelviewLoaded(frame, matrix);

    CACornerMask corners = layer.maskedCorners;
    if (radius <= 0 || corners == 0) {
        const GLfloat quad[4 * 2] = {
            0, 0,
            bounds.size.width, 0,
            0, bounds.size.height,
            bounds.size.width, bounds.size.height,
        };
        glVertexPointer(2, GL_FLOAT, 0, quad);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        return;
    }

    GLfloat fan[2 * (kRoundedRectPoints + 2)];
    CGRect rect = CGRectMake(0, 0, bounds.size.width, bounds.size.height);

    roundedRectFan(rect, radius, hasContinuousCorners(layer), corners, fan);
    glVertexPointer(2, GL_FLOAT, 0, fan);
    glDrawArrays(GL_TRIANGLE_FAN, 0, kRoundedRectPoints + 2);
}

- (void) _drawBorderOfLayer: (CALayer *) layer
                      width: (CGFloat) width
                      color: (CGColorRef) color
               cornerRadius: (CGFloat) radius
                     bounds: (CGRect) bounds
                    opacity: (CGFloat) opacity
                     matrix: (const GLdouble *) matrix
                      frame: (CARendererFrameState *) frame
{
    if (width <= 0)
        return;
    /* A border narrower than a pixel would miss the pixel centres along some
     * of the edges: draw it a pixel wide and as faint as it covers. */
    CGFloat scale = hypot(matrix[0], matrix[1]);
    if (scale > 0 && width * scale < 1) {
        opacity *= width * scale;
        width = 1 / scale;
    }
    if (!setPremultipliedColor(color, opacity))
        return;

    ensureModelviewLoaded(frame, matrix);

    CGRect outerRect = CGRectMake(0, 0, bounds.size.width, bounds.size.height);
    CGRect innerRect = CGRectInset(outerRect, width, width);
    if (innerRect.size.width < 0 || innerRect.size.height < 0)
        innerRect = CGRectMake(CGRectGetMidX(outerRect), CGRectGetMidY(outerRect), 0, 0);

    CACornerMask corners = layer.maskedCorners;
    if (radius <= 0 || corners == 0) {
        GLfloat ox0 = CGRectGetMinX(outerRect), ox1 = CGRectGetMaxX(outerRect);
        GLfloat oy0 = CGRectGetMinY(outerRect), oy1 = CGRectGetMaxY(outerRect);
        GLfloat ix0 = CGRectGetMinX(innerRect), ix1 = CGRectGetMaxX(innerRect);
        GLfloat iy0 = CGRectGetMinY(innerRect), iy1 = CGRectGetMaxY(innerRect);
        const GLfloat strip[10 * 2] = {
            ox0, oy0, ix0, iy0,
            ox1, oy0, ix1, iy0,
            ox1, oy1, ix1, iy1,
            ox0, oy1, ix0, iy1,
            ox0, oy0, ix0, iy0,
        };
        glVertexPointer(2, GL_FLOAT, 0, strip);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 10);
        return;
    }

    GLfloat outer[2 * kRoundedRectPoints], inner[2 * kRoundedRectPoints];
    GLfloat strip[2 * 2 * (kRoundedRectPoints + 1)];

    roundedRectOutline(outerRect, radius, hasContinuousCorners(layer), corners, outer);
    roundedRectOutline(innerRect, MAX(0, radius - width),
                       hasContinuousCorners(layer), corners, inner);

    for (int i = 0; i <= kRoundedRectPoints; i++) {
        int j = i % kRoundedRectPoints;
        strip[4 * i] = outer[2 * j];
        strip[4 * i + 1] = outer[2 * j + 1];
        strip[4 * i + 2] = inner[2 * j];
        strip[4 * i + 3] = inner[2 * j + 1];
    }

    glVertexPointer(2, GL_FLOAT, 0, strip);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 2 * (kRoundedRectPoints + 1));
}

#ifndef __ppc__ // no IOSurface on ppc (Mac OS X 10.6 API)
// Specifies the bound texture from the surface's pixels. Only the 32-bit
// formats that map directly onto a GL format are drawn; other surfaces are
// drawn transparent. Returns the seed the uploaded pixels have.
static uint32_t texImage2DIOSurface(CGLContextObj context,
                                    IOSurfaceRef surface)
{
    GLenum format, type;

    switch (IOSurfaceGetPixelFormat(surface)) {
    case 'BGRA':
        format = GL_BGRA;
        type = GL_UNSIGNED_INT_8_8_8_8_REV;
        break;
    case 'RGBA':
        format = GL_RGBA;
        type = GL_UNSIGNED_BYTE;
        break;
    default:
        texImage2DTransparent();
        return IOSurfaceGetSeed(surface);
    }

    // Keep writers out while the pixels are copied into the texture.
    uint32_t seed = 0;
    IOSurfaceLock(surface, kIOSurfaceLockReadOnly, &seed);
    CGLError error = CGLTexImageIOSurface2D(
            context, GL_TEXTURE_2D, GL_RGBA8,
            (GLsizei) IOSurfaceGetWidth(surface),
            (GLsizei) IOSurfaceGetHeight(surface), format, type, surface, 0);
    IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);

    if (error != kCGLNoError)
        texImage2DTransparent();
    return seed;
}
#endif /* __ppc__ */

CGRect CALayerContentsRectForGravity(NSString *gravity, CGRect rect, CGSize size) {
    if (gravity == nil || [gravity isEqualToString: kCAGravityResize] ||
        size.width <= 0 || size.height <= 0)
        return rect;

    if ([gravity isEqualToString: kCAGravityResizeAspect] ||
        [gravity isEqualToString: kCAGravityResizeAspectFill]) {
        CGFloat sx = rect.size.width / size.width;
        CGFloat sy = rect.size.height / size.height;
        CGFloat scale = [gravity isEqualToString: kCAGravityResizeAspect] ? MIN(sx, sy) : MAX(sx, sy);
        size = CGSizeMake(size.width * scale, size.height * scale);
        return CGRectMake(CGRectGetMidX(rect) - size.width / 2,
                          CGRectGetMidY(rect) - size.height / 2, size.width,
                          size.height);
    }

    BOOL left = [gravity isEqualToString: kCAGravityLeft] ||
                [gravity isEqualToString: kCAGravityTopLeft] ||
                [gravity isEqualToString: kCAGravityBottomLeft];
    BOOL right = [gravity isEqualToString: kCAGravityRight] ||
                 [gravity isEqualToString: kCAGravityTopRight] ||
                 [gravity isEqualToString: kCAGravityBottomRight];
    BOOL top = [gravity isEqualToString: kCAGravityTop] ||
               [gravity isEqualToString: kCAGravityTopLeft] ||
               [gravity isEqualToString: kCAGravityTopRight];
    BOOL bottom = [gravity isEqualToString: kCAGravityBottom] ||
                  [gravity isEqualToString: kCAGravityBottomLeft] ||
                  [gravity isEqualToString: kCAGravityBottomRight];

    // An unknown name is treated as the default, resize.
    if (!left && !right && !top && !bottom &&
        ![gravity isEqualToString: kCAGravityCenter])
        return rect;

    CGFloat x = left ? CGRectGetMinX(rect)
                     : right ? CGRectGetMaxX(rect) - size.width
                             : CGRectGetMidX(rect) - size.width / 2;
    CGFloat y = bottom ? CGRectGetMinY(rect)
                       : top ? CGRectGetMaxY(rect) - size.height
                             : CGRectGetMidY(rect) - size.height / 2;
    return CGRectMake(x, y, size.width, size.height);
}

// Draws in the current colour scaled by the texture's alpha, until the environment mode is set again.
static void scaleColorByTextureAlpha(void) {
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
    glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_MODULATE);
    glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_RGB, GL_PRIMARY_COLOR);
    glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND0_RGB, GL_SRC_COLOR);
    glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE1_RGB, GL_TEXTURE);
    glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND1_RGB, GL_SRC_ALPHA);
    glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_ALPHA, GL_MODULATE);
    glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_ALPHA, GL_PRIMARY_COLOR);
    glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND0_ALPHA, GL_SRC_ALPHA);
    glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE1_ALPHA, GL_TEXTURE);
    glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND1_ALPHA, GL_SRC_ALPHA);
}

- (void) _drawContentsOfLayer: (CALayer *) layer
                       bounds: (CGRect) bounds
                 cornerRadius: (CGFloat) cornerRadius
                      opacity: (CGFloat) opacity
                      flipped: (BOOL) flipped
                hasAnimations: (BOOL) hasAnimations
                       matrix: (const GLdouble *) matrix
                        frame: (CARendererFrameState *) frame
                       atTime: (CFTimeInterval) currentTime
{
    CGRect rect = CGRectMake(0, 0, bounds.size.width, bounds.size.height);
    id contents = [layer _contentsForRendering: &rect];

    if (contents == nil)
        return;

    // Contents can be a CGImage, an IOSurface, or an object that gives a CGImage (NSImage).
    CGImageRef image = NULL;
    IOSurfaceRef surface = NULL;
#ifndef __ppc__ // no IOSurface on ppc (Mac OS X 10.6 API)
    if (CFGetTypeID((CFTypeRef) contents) == IOSurfaceGetTypeID())
        surface = (IOSurfaceRef) contents;
#endif /* __ppc__ */
    // Layout and display code runs inside -render, after the layer's context named the tree, so a
    // sublayer it added has no texture yet. Drawing it without one would upload into whatever texture
    // is bound and replace that picture. A layer with no context is left as it was: its context is
    // what deletes the name when the layer goes.
    NSNumber *textureId = [layer _textureId];
    if (textureId == nil && [layer _context] != nil) {
        GLuint name = 0;
        glGenTextures(1, &name);
        if (name != 0) {
            textureId = [NSNumber numberWithUnsignedInt: name];
            [layer _setTextureId: textureId];
        }
    }
    GLuint texture = [textureId unsignedIntValue];

    // Upload when the texture object doesn't exist yet (check before binding:
    // glBindTexture creates it) or when the layer got new contents since the
    // last upload (a layer-backed NSView sets a new image on every display).
    // A surface is drawn by CPU or GPU code that keeps the same object, so
    // its pixels are uploaded again once its seed has moved on.
    BOOL upload = texture == 0 || glIsTexture(texture) == GL_FALSE ||
                  [layer _textureContents] != contents;
#ifndef __ppc__
    if (surface != NULL && !upload && CASurfaceChangedSince(surface, [layer _textureSeed]))
        upload = YES;
#endif /* __ppc__ */

    // The cache keys on the contents object: an NSImage changed in place keeps its old texture
    // until the contents are set again. The image is resolved (NSImage may rasterize one) only
    // for an upload.
    if (surface == NULL && upload) {
        CGFloat contentsScale = layer.contentsScale > 0 ? layer.contentsScale : 1;
        image = imageForContents(contents, contentsScale, rect.size);
        if (image == NULL) {
            logSkippedContents(contents, "-[CARenderer _drawContentsOfLayer:]");
            return;
        }
    }

    glEnable(GL_TEXTURE_2D);
    glEnableClientState(GL_TEXTURE_COORD_ARRAY);

    if (texture != 0)
        glBindTexture(GL_TEXTURE_2D, texture);

    if (upload) {
#ifndef __ppc__
        if (surface != NULL) {
            [layer _setTextureSeed: texImage2DIOSurface(NS_EXTRA(CARenderer, self)->_cglContext, surface)];
        } else
#endif /* __ppc__ */
        {
            CATexImage2DCGImage(image);
            [layer _setTexturePixelSize: CGSizeMake(CGImageGetWidth(image), CGImageGetHeight(image))];
        }
        [layer _setTextureContents: contents];

        GLint minFilter = interpolationFromName(layer.minificationFilter);
        GLint magFilter = interpolationFromName(layer.magnificationFilter);

        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, minFilter);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, magFilter);

        // Parts of contentsRect outside the unit square show the edge
        // pixels, extended outwards (as the contentsRect documentation says).
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    }

    // The part of the contents to show, in the unit coordinates of the
    // contents. Its y = 0 is the image edge at the layer's bounds origin:
    // the bottom of the image, or its top when the layer's coordinate space
    // is flipped on screen. The image itself stays upright.
    CGRect part = interpolateRectInLayerKey(layer, @"contentsRect", hasAnimations,
                                            layer.contentsRect, currentTime);

#ifndef __ppc__
    size_t pixelsWide = surface != NULL ? IOSurfaceGetWidth(surface)
                                        : [layer _texturePixelSize].width;
    size_t pixelsHigh = surface != NULL ? IOSurfaceGetHeight(surface)
                                        : [layer _texturePixelSize].height;
#else
    size_t pixelsWide = [layer _texturePixelSize].width;
    size_t pixelsHigh = [layer _texturePixelSize].height;
#endif /* __ppc__ */
    CGFloat scale = [layer _pixelsPerPoint];
    CGSize partSize = CGSizeMake(fabs(part.size.width) * pixelsWide / scale,
                                 fabs(part.size.height) * pixelsHigh / scale);
    rect = CALayerContentsRectForGravity(layer.contentsGravity, rect, partSize);

    // contentsCenter, in the unit coordinates of the part, splits the contents
    // into nine parts. The corners keep their size (in points, so pixels divided
    // by contentsScale), the edges stretch along their length and the centre in
    // both directions to fill what is left of rect. Corners that don't fit shrink
    // in proportion. The default, the unit rectangle, stretches everything.
    CGRect center = interpolateRectInLayerKey(layer, @"contentsCenter", hasAnimations,
                                              layer.contentsCenter, currentTime);
    center = CGRectIntersection(CGRectStandardize(center), CGRectMake(0, 0, 1, 1));
    if (CGRectIsNull(center))
        center = CGRectMake(0, 0, 1, 1);

    // Where the nine parts begin and end across (x) and up (y) the rectangle,
    // and the contents coordinates (s, v) that go with them.
    part = CGRectStandardize(part);
    CGFloat x[4], y[4], s[4], v[4];
    CGFloat leftFixed = center.origin.x * partSize.width;
    CGFloat rightFixed = (1 - CGRectGetMaxX(center)) * partSize.width;
    CGFloat bottomFixed = center.origin.y * partSize.height;
    CGFloat topFixed = (1 - CGRectGetMaxY(center)) * partSize.height;
    if (leftFixed + rightFixed > rect.size.width) {
        CGFloat shrink = rect.size.width / (leftFixed + rightFixed);
        leftFixed *= shrink;
        rightFixed *= shrink;
    }
    if (bottomFixed + topFixed > rect.size.height) {
        CGFloat shrink = rect.size.height / (bottomFixed + topFixed);
        bottomFixed *= shrink;
        topFixed *= shrink;
    }
    x[0] = CGRectGetMinX(rect);
    x[1] = x[0] + leftFixed;
    x[3] = CGRectGetMaxX(rect);
    x[2] = x[3] - rightFixed;
    y[0] = CGRectGetMinY(rect);
    y[1] = y[0] + bottomFixed;
    y[3] = CGRectGetMaxY(rect);
    y[2] = y[3] - topFixed;
    s[0] = CGRectGetMinX(part);
    s[1] = s[0] + center.origin.x * part.size.width;
    s[2] = s[0] + CGRectGetMaxX(center) * part.size.width;
    s[3] = CGRectGetMaxX(part);
    v[0] = CGRectGetMinY(part);
    v[1] = v[0] + center.origin.y * part.size.height;
    v[2] = v[0] + CGRectGetMaxY(center) * part.size.height;
    v[3] = CGRectGetMaxY(part);

    // Texture row 0 (t = 0) is the top of the image.
    GLfloat vertices[9 * 6 * 2], textureVertices[9 * 6 * 2];
    int count = 0;
    for (int row = 0; row < 3; row++) {
        for (int column = 0; column < 3; column++) {
            if (!(x[column + 1] > x[column] && y[row + 1] > y[row]))
                continue;
            const CGFloat xs[6] = {x[column], x[column + 1], x[column], x[column + 1], x[column], x[column + 1]};
            const CGFloat ys[6] = {y[row], y[row], y[row + 1], y[row], y[row + 1], y[row + 1]};
            const CGFloat ss[6] = {s[column], s[column + 1], s[column], s[column + 1], s[column], s[column + 1]};
            const CGFloat vs[6] = {v[row], v[row], v[row + 1], v[row], v[row + 1], v[row + 1]};
            for (int i = 0; i < 6; i++) {
                vertices[2 * count] = xs[i];
                vertices[2 * count + 1] = ys[i];
                textureVertices[2 * count] = ss[i];
                textureVertices[2 * count + 1] = flipped ? vs[i] : 1 - vs[i];
                count++;
            }
        }
    }

    GLenum mode = GL_TRIANGLES;
    if (cornerRadius > 0 && layer.maskedCorners != 0 && [layer _roundsOwnContent] && count > 0) {
        mode = GL_TRIANGLE_FAN;
        count = kRoundedRectPoints + 2;
        roundedRectFan(CGRectMake(0, 0, bounds.size.width, bounds.size.height), cornerRadius,
                       hasContinuousCorners(layer), layer.maskedCorners, vertices);
        for (int i = 0; i < count; i++) {
            CGFloat up = v[0] + (vertices[2 * i + 1] - y[0]) / (y[3] - y[0]) * (v[3] - v[0]);
            textureVertices[2 * i] = s[0] + (vertices[2 * i] - x[0]) / (x[3] - x[0]) * (s[3] - s[0]);
            textureVertices[2 * i + 1] = flipped ? up : 1 - up;
        }
    }

    glTexCoordPointer(2, GL_FLOAT, 0, textureVertices);
    glVertexPointer(2, GL_FLOAT, 0, vertices);
    // contentsMultiplyColor tints the contents (GL_MODULATE with the
    // premultiplied multiply colour); without one only the opacity applies.
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
    CGColorRef multiplyColor = [layer contentsMultiplyColor];
    BOOL drawContents = YES;
    if (multiplyColor != NULL)
        drawContents = setPremultipliedColor(multiplyColor, opacity);
    else
        glColor4f(opacity, opacity, opacity, opacity);
    // A contentsSwizzle of "AAAA" reads every channel from the contents'
    // alpha, so the premultiplied colour above is scaled by coverage alone:
    // the contents are a mask filled with contentsMultiplyColor.
    if ([@"AAAA" isEqualToString: [layer contentsSwizzle]])
        scaleColorByTextureAlpha();
    if (drawContents) {
        ensureModelviewLoaded(frame, matrix);
        glDrawArrays(mode, 0, count);
    }
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);

    glDisableClientState(GL_TEXTURE_COORD_ARRAY);
    glDisable(GL_TEXTURE_2D);
}

// The clip that masking layers (masksToBounds) set up for their contents and
// sublayers. A layer whose bounds are an axis-aligned rectangle on the
// drawable narrows the scissor box. Otherwise its bounds are clipped with
// four user clip planes, which work whatever buffers the drawable has; when
// the planes run out, the scissor box around its bounds is used instead.
// Nested clips intersect.
typedef struct {
    BOOL scissor;
    GLint box[4];
    GLint planes;
    GLint maxPlanes;
} CARendererClip;

static BOOL windowPoint(const GLdouble *m, const GLdouble *p, const GLint *viewport,
                        GLdouble x, GLdouble y, GLdouble out[2])
{
    GLdouble eye[4], clip[4];
    for (int i = 0; i < 4; i++)
        eye[i] = m[i] * x + m[4 + i] * y + m[12 + i];
    for (int i = 0; i < 4; i++)
        clip[i] = p[i] * eye[0] + p[4 + i] * eye[1] + p[8 + i] * eye[2] + p[12 + i] * eye[3];
    if (!(clip[3] > 0))
        return NO;
    out[0] = viewport[0] + (clip[0] / clip[3] + 1) * viewport[2] / 2;
    out[1] = viewport[1] + (clip[1] / clip[3] + 1) * viewport[3] / 2;
    return YES;
}

static inline GLint clampToGLint(GLdouble v) {
    GLdouble rounded = floor(v + 0.5);
    if (!(rounded > (GLdouble) INT_MIN))
        return INT_MIN;
    if (!(rounded < (GLdouble) INT_MAX))
        return INT_MAX;
    return (GLint) rounded;
}

static void intersectScissor(CARendererClip *clip, GLdouble minX, GLdouble minY,
                             GLdouble maxX, GLdouble maxY)
{
    // An edge through the centres of pixels keeps them on both sides: whether
    // they belong to the layer is up to GL's fill rule, which decides for the
    // contents. Dropping them here would leave a gap between layers that touch.
    const GLdouble tie = 1.0 / 256;
    GLint x0 = clampToGLint(minX - tie), y0 = clampToGLint(minY - tie);
    GLint x1 = clampToGLint(maxX + tie), y1 = clampToGLint(maxY + tie);
    if (clip->scissor) {
        int64_t bx1 = (int64_t) clip->box[0] + clip->box[2];
        int64_t by1 = (int64_t) clip->box[1] + clip->box[3];
        if (clip->box[0] > x0)
            x0 = clip->box[0];
        if (clip->box[1] > y0)
            y0 = clip->box[1];
        if (bx1 < x1)
            x1 = bx1 < INT_MIN ? INT_MIN : (GLint) bx1;
        if (by1 < y1)
            y1 = by1 < INT_MIN ? INT_MIN : (GLint) by1;
    }
    int64_t w = (int64_t) x1 - x0;
    int64_t h = (int64_t) y1 - y0;
    clip->scissor = YES;
    clip->box[0] = x0;
    clip->box[1] = y0;
    clip->box[2] = w <= 0 ? 0 : (w > INT_MAX ? INT_MAX : (GLint) w);
    clip->box[3] = h <= 0 ? 0 : (h > INT_MAX ? INT_MAX : (GLint) h);
    glEnable(GL_SCISSOR_TEST);
    glScissor(clip->box[0], clip->box[1], clip->box[2], clip->box[3]);
}

// Computes the screen-space bounds and axis alignment of (0, 0, width, height)
// under `m`, and returns whether all four corners lie in front of the viewer.
static BOOL computeBoundsWindowBox(const GLdouble *m, const CARendererFrameState *frame,
                                   CGFloat width, CGFloat height,
                                   GLdouble outMinMax[4], BOOL *outAligned)
{
    GLdouble corners[4][2];
    BOOL inFront = windowPoint(m, frame->projection, frame->viewport, 0, 0, corners[0]) &&
                   windowPoint(m, frame->projection, frame->viewport, width, 0, corners[1]) &&
                   windowPoint(m, frame->projection, frame->viewport, 0, height, corners[2]) &&
                   windowPoint(m, frame->projection, frame->viewport, width, height, corners[3]);
    if (!inFront)
        return NO;

    GLdouble minX = INFINITY, minY = INFINITY, maxX = -INFINITY, maxY = -INFINITY;
    for (int i = 0; i < 4; i++) {
        minX = MIN(minX, corners[i][0]);
        maxX = MAX(maxX, corners[i][0]);
        minY = MIN(minY, corners[i][1]);
        maxY = MAX(maxY, corners[i][1]);
    }
    outMinMax[0] = minX;
    outMinMax[1] = minY;
    outMinMax[2] = maxX;
    outMinMax[3] = maxY;
    if (outAligned != NULL) {
        // The edges from corner 0 run along the window's axes (in either
        // order) and the far corner closes the rectangle.
        const GLdouble e = 1.0 / 64;
        GLdouble ux = corners[1][0] - corners[0][0], uy = corners[1][1] - corners[0][1];
        GLdouble vx = corners[2][0] - corners[0][0], vy = corners[2][1] - corners[0][1];
        *outAligned = ((fabs(uy) < e && fabs(vx) < e) || (fabs(ux) < e && fabs(vy) < e)) &&
                      fabs(corners[3][0] - (corners[0][0] + ux + vx)) < e &&
                      fabs(corners[3][1] - (corners[0][1] + uy + vy)) < e;
    }
    return YES;
}

static BOOL windowBoxIntersectsClip(const GLdouble minMax[4],
                                    const CARendererClip *clip,
                                    const GLint viewport[4])
{
    GLint x0 = clampToGLint(minMax[0]), y0 = clampToGLint(minMax[1]);
    GLint x1 = clampToGLint(minMax[2]), y1 = clampToGLint(minMax[3]);
    GLint cx0 = viewport[0], cy0 = viewport[1];
    GLint cx1 = viewport[0] + viewport[2], cy1 = viewport[1] + viewport[3];
    if (clip->scissor) {
        cx0 = MAX(cx0, clip->box[0]);
        cy0 = MAX(cy0, clip->box[1]);
        cx1 = MIN(cx1, clip->box[0] + clip->box[2]);
        cy1 = MIN(cy1, clip->box[1] + clip->box[3]);
    }
    return MIN(x1, cx1) > MAX(x0, cx0) && MIN(y1, cy1) > MAX(y0, cy0);
}

// Clips to (0, 0, width, height) of `m`.
static void pushBoundsClip(CARendererClip *clip, CARendererFrameState *frame,
                           const GLdouble *m, CGFloat width, CGFloat height,
                           BOOL precomputedInFront, const GLdouble *precomputedMinMax,
                           BOOL precomputedAligned)
{
    if (precomputedInFront) {
        intersectScissor(clip, precomputedMinMax[0], precomputedMinMax[1],
                         precomputedMinMax[2], precomputedMinMax[3]);
        if (precomputedAligned)
            return;
    }

    if (clip->planes + 4 > clip->maxPlanes)
        return;
    ensureModelviewLoaded(frame, m);
    // ax + by + d >= 0 is kept; the planes are given in the current
    // modelview coordinates.
    const GLdouble equations[4][4] = {
        {1, 0, 0, 0},
        {-1, 0, 0, width},
        {0, 1, 0, 0},
        {0, -1, 0, height},
    };
    for (int i = 0; i < 4; i++) {
        glClipPlane(GL_CLIP_PLANE0 + clip->planes + i, equations[i]);
        glEnable(GL_CLIP_PLANE0 + clip->planes + i);
    }
    clip->planes += 4;
}

static void popClip(CARendererClip *clip, const CARendererClip *saved)
{
    for (GLint i = saved->planes; i < clip->planes; i++)
        glDisable(GL_CLIP_PLANE0 + i);
    if (saved->scissor) {
        glEnable(GL_SCISSOR_TEST);
        glScissor(saved->box[0], saved->box[1], saved->box[2], saved->box[3]);
    } else {
        glDisable(GL_SCISSOR_TEST);
    }
    *clip = *saved;
}

// Rounded clips. The drawables have no stencil buffer, so a masking layer
// with rounded corners draws its contents and sublayers into a temporary
// texture first. The texture is then drawn over the bounds of the layer with
// the coverage of the rounded rectangle applied by a fragment shader, which
// also anti-aliases the curve. Nested rounded clips intersect because the
// inner layer is composited into the outer layer's texture.
static const char kRoundedClipVertexShader[] =
        "#version 120\n"
        "varying vec2 layerPosition;\n"
        "void main() {\n"
        "    layerPosition = gl_Vertex.xy;\n"
        "    gl_ClipVertex = gl_ModelViewMatrix * gl_Vertex;\n"
        "    gl_Position = ftransform();\n"
        "}\n";

#define CA_ROUNDED_COVERAGE \
        "uniform vec2 layerSize;\n" \
        "uniform float extent;\n" \
        "uniform float exponent;\n" \
        "uniform float pixelsPerUnit;\n" \
        "uniform vec4 rounded;\n" \
        "varying vec2 layerPosition;\n" \
        "float cornerCoverage() {\n" \
        "    vec2 edge = min(layerPosition, layerSize - layerPosition);\n" \
        "    bool right = layerPosition.x > layerSize.x * 0.5;\n" \
        "    bool top = layerPosition.y > layerSize.y * 0.5;\n" \
        "    float corner = top ? (right ? rounded.w : rounded.z)\n" \
        "                       : (right ? rounded.y : rounded.x);\n" \
        "    float coverage = 1.0;\n" \
        "    if (corner > 0.5 && edge.x < extent && edge.y < extent) {\n" \
        "        vec2 u = max((vec2(extent) - edge) / extent, vec2(0.0));\n" \
        "        float f = pow(pow(u.x, exponent) + pow(u.y, exponent), 1.0 / exponent);\n" \
        "        coverage = clamp(0.5 - (f - 1.0) * extent * pixelsPerUnit, 0.0, 1.0);\n" \
        "    }\n" \
        "    return coverage;\n" \
        "}\n"

static const char kRoundedClipFragmentShader[] =
        "#version 120\n"
        "uniform sampler2D content;\n"
        "uniform vec2 inverseTextureSize;\n"
        CA_ROUNDED_COVERAGE
        "void main() {\n"
        "    gl_FragColor = texture2D(content, gl_FragCoord.xy * inverseTextureSize) * cornerCoverage();\n"
        "}\n";

static GLuint compileShader(GLenum type, const char *source) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &source, NULL);
    glCompileShader(shader);
    GLint ok = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

static GLuint linkShaders(const char *vertexSource, const char *fragmentSource) {
    GLuint vertex = compileShader(GL_VERTEX_SHADER, vertexSource);
    GLuint fragment = compileShader(GL_FRAGMENT_SHADER, fragmentSource);
    GLuint program = 0;
    if (vertex != 0 && fragment != 0) {
        program = glCreateProgram();
        glAttachShader(program, vertex);
        glAttachShader(program, fragment);
        glLinkProgram(program);
        GLint linked = 0;
        glGetProgramiv(program, GL_LINK_STATUS, &linked);
        if (!linked) {
            glDeleteProgram(program);
            program = 0;
        }
    }
    if (vertex != 0)
        glDeleteShader(vertex);
    if (fragment != 0)
        glDeleteShader(fragment);
    return program;
}

typedef struct CARendererOffscreen {
    GLuint texture, framebuffer;
    GLint drawFramebuffer, readFramebuffer;
    GLint width, height;
    struct CARendererOffscreen *parent;
    BOOL backdropPass;
} CARendererOffscreen;

// Window pixels per unit of the given modelview coordinates.
static CGFloat pixelsPerUnit(const GLdouble *m, const CARendererFrameState *frame) {
    GLdouble a[2], b[2], c[2];
    if (!windowPoint(m, frame->projection, frame->viewport, 0, 0, a) ||
        !windowPoint(m, frame->projection, frame->viewport, 1, 0, b) ||
        !windowPoint(m, frame->projection, frame->viewport, 0, 1, c))
        return 1;
    return (hypot(b[0] - a[0], b[1] - a[1]) + hypot(c[0] - a[0], c[1] - a[1])) / 2;
}

- (GLuint) _roundedClipProgram {
    if (NS_EXTRA(CARenderer, self)->_roundedClipProgram != 0 ||
        NS_EXTRA(CARenderer, self)->_roundedClipUnavailable)
        return NS_EXTRA(CARenderer, self)->_roundedClipProgram;

    GLuint program = linkShaders(kRoundedClipVertexShader, kRoundedClipFragmentShader);
    // The program goes with the GL context, which may not be current when the
    // renderer is released.
    NS_EXTRA(CARenderer, self)->_roundedClipProgram = program;
    NS_EXTRA(CARenderer, self)->_roundedClipUnavailable = program == 0;
    return program;
}

// Takes a texture of at least the size of the pass, and its framebuffer, from the ones earlier passes
// left, or makes them. The pass has the size of the texture then.
- (BOOL) _takeOffscreen: (CARendererOffscreen *) pass {
    for (int i = 0; i < kOffscreenPoolSize; i++) {
        if (NS_EXTRA(CARenderer, self)->_offscreens[i].texture == 0 ||
            NS_EXTRA(CARenderer, self)->_offscreens[i].width < pass->width ||
            NS_EXTRA(CARenderer, self)->_offscreens[i].height < pass->height)
            continue;
        pass->width = NS_EXTRA(CARenderer, self)->_offscreens[i].width;
        pass->height = NS_EXTRA(CARenderer, self)->_offscreens[i].height;
        pass->texture = NS_EXTRA(CARenderer, self)->_offscreens[i].texture;
        pass->framebuffer = NS_EXTRA(CARenderer, self)->_offscreens[i].framebuffer;
        memset(&NS_EXTRA(CARenderer, self)->_offscreens[i], 0, sizeof(NS_EXTRA(CARenderer, self)->_offscreens[i]));
        return YES;
    }

    GLint previousTexture;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previousTexture);
    glGenTextures(1, &pass->texture);
    glBindTexture(GL_TEXTURE_2D, pass->texture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, pass->width, pass->height, 0, GL_RGBA,
                 GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, previousTexture);

    glGenFramebuffers(1, &pass->framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, pass->framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                           pass->texture, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE)
        return YES;
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, pass->drawFramebuffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, pass->readFramebuffer);
    glDeleteFramebuffers(1, &pass->framebuffer);
    glDeleteTextures(1, &pass->texture);
    return NO;
}

// Keeps the texture for later passes. The oldest one gives way.
- (void) _keepOffscreen: (CARendererOffscreen *) pass {
    if (![self _retainShadowCacheContext]) {
        glDeleteFramebuffers(1, &pass->framebuffer);
        glDeleteTextures(1, &pass->texture);
        return;
    }
    int last = kOffscreenPoolSize - 1;
    if (NS_EXTRA(CARenderer, self)->_offscreens[last].texture != 0) {
        glDeleteFramebuffers(1, &NS_EXTRA(CARenderer, self)->_offscreens[last].framebuffer);
        glDeleteTextures(1, &NS_EXTRA(CARenderer, self)->_offscreens[last].texture);
    }
    memmove(&NS_EXTRA(CARenderer, self)->_offscreens[1], &NS_EXTRA(CARenderer, self)->_offscreens[0],
            last * sizeof(NS_EXTRA(CARenderer, self)->_offscreens[0]));
    NS_EXTRA(CARenderer, self)->_offscreens[0].texture = pass->texture;
    NS_EXTRA(CARenderer, self)->_offscreens[0].framebuffer = pass->framebuffer;
    NS_EXTRA(CARenderer, self)->_offscreens[0].width = pass->width;
    NS_EXTRA(CARenderer, self)->_offscreens[0].height = pass->height;
    NS_EXTRA(CARenderer, self)->_offscreenFrame = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
}

// Redirects drawing to a texture that covers the drawable's window coordinates.
// It is transparent inside the clip and, when that is given, the window box
// {min x, min y, max x, max y}; the rest has old pixels and must not be used.
// Returns NO, drawing unchanged, when that isn't possible.
- (BOOL) _beginOffscreen: (CARendererOffscreen *) pass clip: (const CARendererClip *) clip
                     box: (const GLdouble *) minMax {
    GLint viewport[4];
    pass->backdropPass = NO;
    glGetIntegerv(GL_VIEWPORT, viewport);
    pass->width = viewport[0] + viewport[2];
    pass->height = viewport[1] + viewport[3];
    if (pass->width <= 0 || pass->height <= 0)
        return NO;

    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &pass->drawFramebuffer);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &pass->readFramebuffer);
    if (![self _takeOffscreen: pass])
        return NO;
    glBindFramebuffer(GL_FRAMEBUFFER, pass->framebuffer);

    GLint left = 0, bottom = 0, right = pass->width, top = pass->height;
    if (clip->scissor) {
        left = MAX(left, clip->box[0]);
        bottom = MAX(bottom, clip->box[1]);
        right = MIN(right, clip->box[0] + clip->box[2]);
        top = MIN(top, clip->box[1] + clip->box[3]);
    }
    if (minMax != NULL) {
        // One pixel more on each side: a pixel on the edge may be drawn.
        left = MAX((GLdouble) left, floor(MIN(minMax[0], right)) - 1);
        bottom = MAX((GLdouble) bottom, floor(MIN(minMax[1], top)) - 1);
        right = MIN((GLdouble) right, ceil(MAX(minMax[2], left)) + 1);
        top = MIN((GLdouble) top, ceil(MAX(minMax[3], bottom)) + 1);
    }
    if (right > left && top > bottom) {
        GLfloat clearColor[4];
        glGetFloatv(GL_COLOR_CLEAR_VALUE, clearColor);
        glEnable(GL_SCISSOR_TEST);
        glScissor(left, bottom, right - left, top - bottom);
        glClearColor(0, 0, 0, 0);
        glClear(GL_COLOR_BUFFER_BIT);
        glClearColor(clearColor[0], clearColor[1], clearColor[2], clearColor[3]);
        if (clip->scissor)
            glScissor(clip->box[0], clip->box[1], clip->box[2], clip->box[3]);
        else
            glDisable(GL_SCISSOR_TEST);
    }
    return YES;
}

// A sampled group must be clear outside the clip too: its texture may have
// been used before, and the next blur can reach beyond the current clip.
- (BOOL) _beginBackdropGroup: (CARendererOffscreen *) pass frame: (CARendererFrameState *) frame
                         clip: (const CARendererClip *) clip box: (const GLdouble *) box {
    if (frame->backdrop == NULL)
        return [self _beginOffscreen: pass clip: clip box: box];
    CARendererClip whole = *clip;
    whole.scissor = NO;
    glPushAttrib(GL_COLOR_BUFFER_BIT);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    BOOL made = [self _beginOffscreen: pass clip: &whole box: NULL];
    glPopAttrib();
    if (!made)
        return NO;
    if (clip->scissor) {
        glEnable(GL_SCISSOR_TEST);
        glScissor(clip->box[0], clip->box[1], clip->box[2], clip->box[3]);
    }
    pass->backdropPass = YES;
    pass->parent = frame->group;
    frame->group = pass;
    return YES;
}

static void endBackdropGroup(const CARendererOffscreen *pass, CARendererFrameState *frame) {
    if (frame->group == pass)
        frame->group = pass->parent;
}

// Returns to the previous drawing destination and draws the texture over
// (0, 0, width, height) of the current modelview coordinates, keeping the
// part inside the rounded rectangle.
- (void) _endOffscreen: (CARendererOffscreen *) pass
                 layer: (CALayer *) layer
          cornerRadius: (CGFloat) cornerRadius
                  size: (CGSize) size
                matrix: (const GLdouble *) matrix
                 frame: (CARendererFrameState *) frame
{
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, pass->drawFramebuffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, pass->readFramebuffer);

    ensureModelviewLoaded(frame, matrix);

    BOOL continuous = hasContinuousCorners(layer);
    CACornerMask corners = layer.maskedCorners;
    GLuint program = [self _roundedClipProgram];
    GLint previousProgram, previousTexture, previousUnit;
    glGetIntegerv(GL_CURRENT_PROGRAM, &previousProgram);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &previousUnit);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previousTexture);

    glUseProgram(program);
    glBindTexture(GL_TEXTURE_2D, pass->texture);
    glUniform1i(glGetUniformLocation(program, "content"), 0);
    glUniform2f(glGetUniformLocation(program, "inverseTextureSize"), 1.0f / pass->width,
                1.0f / pass->height);
    glUniform2f(glGetUniformLocation(program, "layerSize"), size.width, size.height);
    glUniform1f(glGetUniformLocation(program, "extent"),
                cornerExtent(cornerRadius, size, continuous));
    glUniform1f(glGetUniformLocation(program, "exponent"),
                continuous ? kContinuousCornerExponent : 2);
    glUniform1f(glGetUniformLocation(program, "pixelsPerUnit"), pixelsPerUnit(matrix, frame));
    glUniform4f(glGetUniformLocation(program, "rounded"),
                (corners & kCALayerMinXMinYCorner) != 0, (corners & kCALayerMaxXMinYCorner) != 0,
                (corners & kCALayerMinXMaxYCorner) != 0, (corners & kCALayerMaxXMaxYCorner) != 0);

    const GLfloat vertices[4 * 2] = {0, 0, size.width, 0, 0, size.height, size.width, size.height};
    glVertexPointer(2, GL_FLOAT, 0, vertices);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

    glUseProgram(previousProgram);
    glBindTexture(GL_TEXTURE_2D, previousTexture);
    glActiveTexture(previousUnit);
    [self _keepOffscreen: pass];
}

static const char kBackdropVertexShader[] =
        "#version 120\n"
        "varying vec2 uv;\n"
        "void main() { gl_Position = gl_Vertex; uv = gl_MultiTexCoord0.xy; }\n";

#define CA_GAUSSIAN_SHADER(loop) \
        "#version 120\n" \
        "uniform sampler2D backdrop;\n" \
        "uniform vec2 pixelStep;\n" \
        "uniform float sigma;\n" \
        "uniform int samples;\n" \
        "varying vec2 uv;\n" \
        "void main() {\n" \
        "    vec4 sum = texture2D(backdrop, uv);\n" \
        "    float total = 1.0;\n" \
        loop \
        "        float distance = float(i) / sigma;\n" \
        "        float weight = exp(-0.5 * distance * distance);\n" \
        "        vec2 shift = pixelStep * float(i);\n" \
        "        sum += weight * (texture2D(backdrop, uv - shift) + texture2D(backdrop, uv + shift));\n" \
        "        total += 2.0 * weight;\n" \
        "    }\n" \
        "    gl_FragColor = sum / total;\n" \
        "}\n"

static const char kBackdropFragmentShader[] =
        CA_GAUSSIAN_SHADER("    for (int i = 1; i <= 24; ++i) {\n"
                           "        if (i > samples) break;\n");

static const char kShadowBlurFragmentShader[] =
        CA_GAUSSIAN_SHADER("    for (int i = 1; i <= samples; ++i) {\n");

static const char kMaskVertexShader[] =
        "#version 120\n"
        "void main() { gl_Position = gl_Vertex; }\n";

static const char kMaskFragmentShader[] =
        "#version 120\n"
        "uniform sampler2D content;\n"
        "uniform vec2 inverseTextureSize;\n"
        "uniform float opacity;\n"
        "void main() { gl_FragColor = texture2D(content, gl_FragCoord.xy * inverseTextureSize) * (opacity == 0.0 ? 1.0 : opacity); }\n";

- (GLuint) _maskProgram {
    if (NS_EXTRA(CARenderer, self)->_maskProgram == 0 && !NS_EXTRA(CARenderer, self)->_maskUnavailable) {
        GLuint program = linkShaders(kMaskVertexShader, kMaskFragmentShader);
        NS_EXTRA(CARenderer, self)->_maskProgram = program;
        NS_EXTRA(CARenderer, self)->_maskUnavailable = program == 0;
    }
    return NS_EXTRA(CARenderer, self)->_maskProgram;
}

// Returns to the previous drawing destination and draws the whole texture over it, pixel by pixel. Clip
// planes have already cut what is in the texture; the scissor box still applies.
static void drawBackdropQuad(CGRect position, CGRect coordinates);

- (void) _compositeOffscreen: (CARendererOffscreen *) pass sourceFactor: (GLenum) source
          destinationFactor: (GLenum) destination opacity: (CGFloat) opacity clip: (const CARendererClip *) clip {
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, pass->drawFramebuffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, pass->readFramebuffer);

    GLuint program = [self _maskProgram];
    GLint previousProgram, previousTexture, previousUnit;
    glGetIntegerv(GL_CURRENT_PROGRAM, &previousProgram);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &previousUnit);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previousTexture);
    glPushAttrib(GL_ENABLE_BIT | GL_COLOR_BUFFER_BIT);
    if (pass->backdropPass) {
        glPushClientAttrib(GL_CLIENT_VERTEX_ARRAY_BIT);
        glEnable(GL_BLEND);
        glDisable(GL_DEPTH_TEST);
        glBlendEquation(GL_FUNC_ADD);
        if (program != 0) {
            glUseProgram(program);
            glUniform1f(glGetUniformLocation(program, "opacity"), opacity == 1 ? 0 : opacity);
        }
    }
    for (GLint i = 0; i < clip->planes; i++)
        glDisable(GL_CLIP_PLANE0 + i);
    // A transparent pixel of a mask has to reach the destination.
    glDisable(GL_ALPHA_TEST);
    glBlendFunc(source, destination);

    glUseProgram(program);
    glBindTexture(GL_TEXTURE_2D, pass->texture);
    if (program != 0) {
        glUniform1i(glGetUniformLocation(program, "content"), 0);
        glUniform2f(glGetUniformLocation(program, "inverseTextureSize"), 1.0f / pass->width, 1.0f / pass->height);
        static const GLfloat vertices[] = {-1, -1, 1, -1, -1, 1, 1, 1};
        glVertexPointer(2, GL_FLOAT, 0, vertices);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    } else {
        GLint viewport[4], mode;
        glGetIntegerv(GL_VIEWPORT, viewport);
        glGetIntegerv(GL_MATRIX_MODE, &mode);
        glPushAttrib(GL_TEXTURE_BIT | GL_CURRENT_BIT);
        glEnable(GL_TEXTURE_2D);
        glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
        glColor4f(opacity, opacity, opacity, opacity);
        glClientActiveTexture(GL_TEXTURE0);
        glEnableClientState(GL_TEXTURE_COORD_ARRAY);
        glMatrixMode(GL_TEXTURE);
        glPushMatrix();
        glLoadIdentity();
        glMatrixMode(GL_PROJECTION);
        glPushMatrix();
        glLoadIdentity();
        glMatrixMode(GL_MODELVIEW);
        glPushMatrix();
        glLoadIdentity();
        CGRect uv = CGRectMake((CGFloat) viewport[0] / pass->width, (CGFloat) viewport[1] / pass->height,
                               (CGFloat) viewport[2] / pass->width, (CGFloat) viewport[3] / pass->height);
        drawBackdropQuad(CGRectMake(-1, -1, 2, 2), uv);
        glPopMatrix();
        glMatrixMode(GL_PROJECTION);
        glPopMatrix();
        glMatrixMode(GL_TEXTURE);
        glPopMatrix();
        glMatrixMode(mode);
        glPopAttrib();
    }

    if (pass->backdropPass) {
        if (program != 0 && opacity != 1)
            glUniform1f(glGetUniformLocation(program, "opacity"), 0);
        glPopClientAttrib();
    }
    glUseProgram(previousProgram);
    glPopAttrib();
    glBindTexture(GL_TEXTURE_2D, previousTexture);
    glActiveTexture(previousUnit);
}

- (void) _drawOffscreen: (CARendererOffscreen *) pass sourceFactor: (GLenum) source
     destinationFactor: (GLenum) destination opacity: (CGFloat) opacity clip: (const CARendererClip *) clip {
    [self _compositeOffscreen: pass sourceFactor: source destinationFactor: destination opacity: opacity clip: clip];
    [self _keepOffscreen: pass];
}

static void drawBackdropQuad(CGRect position, CGRect coordinates) {
    GLfloat x0 = CGRectGetMinX(position), x1 = CGRectGetMaxX(position);
    GLfloat y0 = CGRectGetMinY(position), y1 = CGRectGetMaxY(position);
    GLfloat u0 = CGRectGetMinX(coordinates), u1 = CGRectGetMaxX(coordinates);
    GLfloat v0 = CGRectGetMinY(coordinates), v1 = CGRectGetMaxY(coordinates);
    const GLfloat vertices[] = { x0, y0, x1, y0, x0, y1, x1, y1 };
    const GLfloat texture[] = { u0, v0, u1, v0, u0, v1, u1, v1 };
    glVertexPointer(2, GL_FLOAT, 0, vertices);
    glTexCoordPointer(2, GL_FLOAT, 0, texture);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

static void configureBackdropTexture(GLuint texture) {
    glBindTexture(GL_TEXTURE_2D, texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
}

- (GLuint) _backdropBlurProgram {
    if (NS_EXTRA(CARenderer, self)->_backdropBlurProgram == 0 &&
        !NS_EXTRA(CARenderer, self)->_backdropBlurUnavailable) {
        GLuint program = linkShaders(kBackdropVertexShader, kShadowBlurFragmentShader);
        NS_EXTRA(CARenderer, self)->_backdropBlurProgram = program;
        NS_EXTRA(CARenderer, self)->_backdropBlurUnavailable = program == 0;
    }
    return NS_EXTRA(CARenderer, self)->_backdropBlurProgram;
}

static const char kBackdropReduceFragmentShader[] =
        "#version 120\n"
        "uniform sampler2D backdrop;\n"
        "uniform vec2 pixelStep;\n"
        "uniform vec2 offset;\n"
        "uniform int pairs;\n"
        "uniform float factor;\n"
        "void main() {\n"
        "    vec2 corner = floor(gl_FragCoord.xy) * factor + offset;\n"
        "    vec4 sum = vec4(0.0);\n"
        "    for (int y = 0; y < 4; ++y) {\n"
        "        if (y >= pairs) break;\n"
        "        for (int x = 0; x < 4; ++x) {\n"
        "            if (x >= pairs) break;\n"
        "            vec2 at = corner + vec2(float(x), float(y)) * 2.0 + vec2(1.0);\n"
        "            sum += texture2D(backdrop, at * pixelStep);\n"
        "        }\n"
        "    }\n"
        "    gl_FragColor = sum / float(pairs * pairs);\n"
        "}\n";

static const char kBackdropMergeFragmentShader[] =
        "#version 120\n"
        "uniform sampler2D backdrop;\n"
        "uniform vec2 origin;\n"
        "uniform vec2 pixelStep;\n"
        "void main() {\n"
        "    gl_FragColor = texture2D(backdrop, (gl_FragCoord.xy + origin) * pixelStep);\n"
        "}\n";

static const char kBackdropPaintFragmentShader[] =
        "#version 120\n"
        "uniform sampler2D backdrop;\n"
        "uniform vec2 origin;\n"
        "uniform vec2 pixelStep;\n"
        "uniform bool sampled;\n"
        "uniform float saturation;\n"
        "uniform vec4 tint;\n"
        "uniform float opacity;\n"
        CA_ROUNDED_COVERAGE
        "void main() {\n"
        "    vec4 color = tint;\n"
        "    if (sampled) {\n"
        "        vec4 behind = texture2D(backdrop, (gl_FragCoord.xy - origin) * pixelStep);\n"
        "        vec3 gray = vec3(dot(behind.rgb, vec3(0.2126, 0.7152, 0.0722)));\n"
        "        behind.rgb = clamp(mix(gray, behind.rgb, saturation), 0.0, behind.a);\n"
        "        color += behind * (1.0 - tint.a);\n"
        "    }\n"
        "    gl_FragColor = color * (opacity * cornerCoverage());\n"
        "}\n";

static BOOL treeHasBackdrop(CALayer *layer) {
    if (layer.hidden)
        return NO;
    if ([layer isKindOfClass: [CABackdropLayer class]])
        return YES;
    for (CALayer *child in layer.sublayers)
        if (treeHasBackdrop(child))
            return YES;
    return layer.mask != nil && layer.mask != layer && treeHasBackdrop(layer.mask);
}

static unsigned long changeStampOfTree(CALayer *layer, BOOL sublayers);
static BOOL treeAnimates(CALayer *layer, CFTimeInterval parentTime, double rate, CFTimeInterval frameTime);

// Compare the same change stamps as damage tracking, in actual drawing order.
// A plain color leaf has a provable extent, including both sides of a move.
static void recordBackdropInput(CARendererFrameState *frame, CALayer *layer, CGRect bounds,
                                const GLdouble *matrix, BOOL animating) {
    if (frame->backdropsRest)
        return;
    CARendererBackdropCache *cache = frame->backdrop;
    NSUInteger offset = cache->inputCount++ * sizeof(CARendererBackdropInput);
    CARendererBackdropInput input = {[layer _shadowIdentity], changeStampOfTree(layer, layer.shadowOpacity > 0),
                                     [layer isKindOfClass: [CABackdropLayer class]] ? [(CABackdropLayer *) layer _darlingBlurRadius] : 0,
                                     CGRectInfinite};
    GLdouble box[4];
    if ([layer class] == [CALayer class] && layer.sublayers.count == 0 && layer.mask == nil &&
        layer.shadowOpacity == 0 && layer.contents == nil && layer.filters.count == 0 &&
        computeBoundsWindowBox(matrix, frame, bounds.size.width, bounds.size.height, box, NULL))
        input.extent = CGRectIntegral(CGRectInset(CGRectMake(box[0], box[1], box[2] - box[0], box[3] - box[1]), -1, -1));

    if (offset >= [cache->inputs length])
        [cache->inputs increaseLengthBy: sizeof(input)];
    CARendererBackdropInput *old = (CARendererBackdropInput *) ((char *) [cache->inputs mutableBytes] + offset);
    if (old->identity != input.identity)
        cache->changed = YES;
    else if (old->stamp != input.stamp || old->radius != input.radius || !CGRectEqualToRect(old->extent, input.extent)) {
        if (CGRectIsInfinite(old->extent) || CGRectIsInfinite(input.extent))
            cache->changed = YES;
        else
            cache->damage = CGRectUnion(cache->damage, CGRectUnion(old->extent, input.extent));
    }
    *old = input;
    // A renderer cannot prove the contents of an external surface or a mutable
    // filter from the layer's stamp alone.
    cache->uncacheable |= animating || CALayerWantsEveryFrame(layer) || layer.filters.count != 0 ||
                          [layer isKindOfClass: [CALayerHost class]] ||
                          [layer methodForSelector: @selector(_drawLayerContents:opacity:)] != defaultDrawLayerContentsIMP ||
                          [layer methodForSelector: @selector(_drawLayerContents:opacity:flipped:)] !=
                                  defaultDrawLayerContentsFlippedIMP;
}

- (CARendererBackdropCache *) _beginBackdropFrame: (CARendererFrameState *) frame {
    CGLContextObj context = CGLGetCurrentContext();
    if (context == NULL)
        return NULL;
    GLint destination;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &destination);
    CARendererBackdropCache *cache = NS_EXTRA(CARenderer, self)->_backdropCache;
    if (cache != NULL && cache->context != context) {
        [self _clearShadowCache];
        NS_EXTRA(CARenderer, self)->_roundedClipProgram = 0;
        NS_EXTRA(CARenderer, self)->_roundedClipUnavailable = NO;
        NS_EXTRA(CARenderer, self)->_backdropBlurProgram = 0;
        NS_EXTRA(CARenderer, self)->_backdropBlurUnavailable = NO;
        NS_EXTRA(CARenderer, self)->_maskProgram = 0;
        NS_EXTRA(CARenderer, self)->_maskUnavailable = NO;
        NS_EXTRA(CARenderer, self)->_filterProgram = 0;
        NS_EXTRA(CARenderer, self)->_filterUnavailable = NO;
        NS_EXTRA(CARenderer, self)->_backdropTexture = 0;
    }
    if (cache != NULL && (cache->context != context ||
                          memcmp(cache->viewport, frame->viewport, sizeof(cache->viewport)) != 0)) {
        [self _clearBackdropCache];
        cache = NULL;
    }
    if (cache == NULL) {
        cache = calloc(1, sizeof(*cache));
        if (cache == NULL)
            return NULL;
        cache->context = CGLRetainContext(context);
        cache->entries = [[NSMutableDictionary alloc] init];
        cache->inputs = [[NSMutableData alloc] init];
        memcpy(cache->viewport, frame->viewport, sizeof(cache->viewport));
        NS_EXTRA(CARenderer, self)->_backdropCache = cache;
    }
    cache->inputCount = 0;
    cache->damage = CGRectNull;
    BOOL transparent = NS_EXTRA(CARenderer, self)->_clearsToTransparent;
    cache->changed = destination != cache->destination || transparent != cache->clearsToTransparent ||
                     memcmp(cache->projection, frame->projection, sizeof(cache->projection)) != 0;
    cache->clearsToTransparent = transparent;
    GLboolean channels[4];
    glGetBooleanv(GL_COLOR_WRITEMASK, channels);
    cache->uncacheable = NS_EXTRA(CARenderer, self)->_backdropImage != NULL ||
                         NS_EXTRA(CARenderer, self)->_externalDamage || glIsEnabled(GL_STENCIL_TEST) ||
                         !channels[0] || !channels[1] || !channels[2] || !channels[3];
    cache->destination = destination;
    memcpy(cache->projection, frame->projection, sizeof(cache->projection));
    return cache;
}

static BOOL sizeBackdropTexture(CARendererBackdropTexture *image, GLint width, GLint height, GLenum format) {
    if (image->texture == 0) {
        glGenTextures(1, &image->texture);
        configureBackdropTexture(image->texture);
    } else {
        glBindTexture(GL_TEXTURE_2D, image->texture);
    }
    if (image->width != width || image->height != height) {
        glTexImage2D(GL_TEXTURE_2D, 0, format, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        GLint actualWidth, actualHeight;
        glGetTexLevelParameteriv(GL_TEXTURE_2D, 0, GL_TEXTURE_WIDTH, &actualWidth);
        glGetTexLevelParameteriv(GL_TEXTURE_2D, 0, GL_TEXTURE_HEIGHT, &actualHeight);
        image->width = actualWidth;
        image->height = actualHeight;
        if (actualWidth != width || actualHeight != height)
            return NO;
    }
    return YES;
}

static BOOL bindBackdropTarget(CARendererBackdropTexture *image, GLint width, GLint height) {
    if (!sizeBackdropTexture(image, width, height, GL_RGBA8))
        return NO;
    glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, image->texture, 0);
    return glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
}

static void mergeBackdropGroups(const CARendererOffscreen *group, GLuint program, CGRect capture) {
    if (group == NULL)
        return;
    mergeBackdropGroups(group->parent, program, capture);
    glUseProgram(program);
    glUniform2f(glGetUniformLocation(program, "origin"), capture.origin.x, capture.origin.y);
    glUniform2f(glGetUniformLocation(program, "pixelStep"), 1.0f / group->width, 1.0f / group->height);
    glBindTexture(GL_TEXTURE_2D, group->texture);
    drawBackdropQuad(CGRectMake(-1, -1, 2, 2), CGRectMake(0, 0, 1, 1));
}

// Rebuild the scene at this point in painter's order. Each group contributes
// its unattenuated pixels, over the earlier groups and the window.
static BOOL captureBackdrop(CARendererBackdropEntry *entry, int factor,
                            CARendererFrameState *frame, const CARendererClip *clip) {
    CARendererBackdropCache *cache = frame->backdrop;
    CGRect capture = entry->capture;
    GLint width = capture.size.width, height = capture.size.height;
    GLint limit;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &limit);
    if (width > limit || height > limit)
        return NO;
    GLuint blur = cache->blurProgram;
    if (blur == 0 || cache->paintProgram == 0 || (factor > 1 && cache->reduceProgram == 0) ||
        (frame->group != NULL && cache->mergeProgram == 0))
        return NO;

    GLint draw, read, program, unit, texture;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &draw);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGetIntegerv(GL_CURRENT_PROGRAM, &program);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &unit);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
    glPushAttrib(GL_ENABLE_BIT | GL_SCISSOR_BIT | GL_VIEWPORT_BIT | GL_COLOR_BUFFER_BIT);
    glPushClientAttrib(GL_CLIENT_VERTEX_ARRAY_BIT);

    if (cache->framebuffer == 0)
        glGenFramebuffers(1, &cache->framebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, cache->framebuffer);
    CARendererBackdropTexture *source = &cache->scratch[0];
    CGRect quad = CGRectMake(-1, -1, 2, 2), uv = CGRectMake(0, 0, 1, 1);
    BOOL made = NO;
    if (!bindBackdropTarget(source, width, height))
        goto restore;

    glBindFramebuffer(GL_READ_FRAMEBUFFER, frame->backdropDestination);
    GLint readBuffer;
    glGetIntegerv(GL_READ_BUFFER, &readBuffer);
    if (readBuffer == GL_NONE || glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
        goto restore;
    glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, capture.origin.x, capture.origin.y, width, height);
    glClientActiveTexture(GL_TEXTURE0);
    glEnableClientState(GL_VERTEX_ARRAY);
    glEnableClientState(GL_TEXTURE_COORD_ARRAY);
    glDisable(GL_ALPHA_TEST);
    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_STENCIL_TEST);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glDisable(GL_BLEND);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    for (GLint i = 0; i < clip->planes; i++)
        glDisable(GL_CLIP_PLANE0 + i);

    if (frame->group != NULL) {
        glViewport(0, 0, width, height);
        glEnable(GL_BLEND);
        glBlendEquation(GL_FUNC_ADD);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        mergeBackdropGroups(frame->group, cache->mergeProgram, capture);
        glDisable(GL_BLEND);
    }

    width = ((GLint) entry->filterRect.size.width + factor - 1) / factor;
    height = ((GLint) entry->filterRect.size.height + factor - 1) / factor;
    glViewport(0, 0, width, height);
    if (factor > 1) {
        if (!bindBackdropTarget(&cache->scratch[1], width, height))
            goto restore;
        glUseProgram(cache->reduceProgram);
        glUniform1i(glGetUniformLocation(cache->reduceProgram, "pairs"), factor / 2);
        glUniform1f(glGetUniformLocation(cache->reduceProgram, "factor"), factor);
        glUniform2f(glGetUniformLocation(cache->reduceProgram, "offset"),
                    entry->filterRect.origin.x - capture.origin.x, entry->filterRect.origin.y - capture.origin.y);
        glUniform2f(glGetUniformLocation(cache->reduceProgram, "pixelStep"),
                    1.0f / source->width, 1.0f / source->height);
        glBindTexture(GL_TEXTURE_2D, source->texture);
        drawBackdropQuad(quad, uv);
        source = &cache->scratch[1];
    }

    glUseProgram(blur);
    glUniform1i(glGetUniformLocation(blur, "backdrop"), 0);
    // Box reduction and linear enlargement contribute to the variance.
    CGFloat sigma = sqrt(entry->sigma * entry->sigma - (factor * factor - 1) / 4.0) / factor;
    glUniform1f(glGetUniformLocation(blur, "sigma"), sigma);
    glUniform1i(glGetUniformLocation(blur, "samples"), ceil(3 * sigma));
    GLint step = glGetUniformLocation(blur, "pixelStep");
    for (int pass = 0; pass < 2; pass++) {
        CARendererBackdropTexture *target = pass == 0 ? &cache->scratch[2] : &entry->image;
        if (!bindBackdropTarget(target, width, height))
            goto restore;
        glUniform2f(step, pass == 0 ? 1.0f / width : 0, pass == 0 ? 0 : 1.0f / height);
        glBindTexture(GL_TEXTURE_2D, source->texture);
        drawBackdropQuad(quad, uv);
        source = target;
    }
    made = YES;

restore:
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, draw);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, read);
    glUseProgram(program);
    glBindTexture(GL_TEXTURE_2D, texture);
    glActiveTexture(unit);
    glPopClientAttrib();
    glPopAttrib();
    return made;
}

static int backdropReduction(CGFloat sigma) {
    // Leave at least two texels of deviation after the variance adjustment.
    return sigma >= 16.5 ? 8 : sigma >= 8.25 ? 4 : sigma >= 4.1 ? 2 : 1;
}

// Continue the drawable's edge pixels before box filtering. Otherwise a
// reduced corner averages away the edge on both axes at once.
static CGRect backdropFilterRect(CGRect capture, CGRect drawable, CGFloat sigma, int factor) {
    if (factor == 1)
        return capture;
    CGFloat padding = ceil((3 * sigma + factor) / factor) * factor;
    CGFloat left = CGRectGetMinX(capture) == CGRectGetMinX(drawable) ? padding : 0;
    CGFloat right = CGRectGetMaxX(capture) == CGRectGetMaxX(drawable) ? padding : 0;
    CGFloat bottom = CGRectGetMinY(capture) == CGRectGetMinY(drawable) ? padding : 0;
    CGFloat top = CGRectGetMaxY(capture) == CGRectGetMaxY(drawable) ? padding : 0;
    return CGRectMake(capture.origin.x - left, capture.origin.y - bottom,
                      capture.size.width + left + right, capture.size.height + bottom + top);
}

static GLuint backdropPaintProgram(CARendererBackdropCache *cache) {
    if (!cache->paintAttempted) {
        cache->paintAttempted = YES;
        cache->paintProgram = linkShaders(kRoundedClipVertexShader, kBackdropPaintFragmentShader);
    }
    return cache->paintProgram;
}

- (CARendererBackdropEntry *) _prepareBackdrop: (CALayer *) layer bounds: (CGRect) bounds
                                          radius: (CGFloat) radius matrix: (const GLdouble *) matrix
                                           frame: (CARendererFrameState *) frame clip: (const CARendererClip *) clip {
    CARendererBackdropCache *cache = frame->backdrop;
    if (cache == NULL || frame->backdropsRest || !(bounds.size.width > 0 && bounds.size.height > 0))
        return nil;
    if (!frame->backdropReadable) {
        cache->changed = YES;
        return nil;
    }

    GLdouble box[4];
    if (!computeBoundsWindowBox(matrix, frame, bounds.size.width, bounds.size.height, box, NULL) ||
        !windowBoxIntersectsClip(box, clip, frame->viewport))
        return nil;
    if (!cache->attempted) {
        cache->blurProgram = linkShaders(kBackdropVertexShader, kBackdropFragmentShader);
        backdropPaintProgram(cache);
        cache->reduceProgram = linkShaders(kBackdropVertexShader, kBackdropReduceFragmentShader);
        cache->mergeProgram = linkShaders(kBackdropVertexShader, kBackdropMergeFragmentShader);
        cache->attempted = YES;
    }

    CGFloat sigma = fmin(radius * pixelsPerUnit(matrix, frame), 64);
    if (!(sigma > 0))
        return nil;
    int factor = backdropReduction(sigma);
    CGFloat padding = ceil(3 * sigma) + 2 * factor;
    CGRect drawable = CGRectMake(frame->viewport[0], frame->viewport[1], frame->viewport[2], frame->viewport[3]);
    CGFloat x = drawable.origin.x, y = drawable.origin.y;
    CGFloat left = x + floor((box[0] - x - padding) / factor) * factor;
    CGFloat bottom = y + floor((box[1] - y - padding) / factor) * factor;
    CGFloat right = x + ceil((box[2] - x + padding) / factor) * factor;
    CGFloat top = y + ceil((box[3] - y + padding) / factor) * factor;
    CGRect capture = CGRectIntersection(drawable, CGRectMake(left, bottom, right - left, top - bottom));
    if (CGRectIsEmpty(capture))
        return nil;

    NSNumber *key = [NSNumber numberWithUnsignedInt: [layer _shadowIdentity]];
    CARendererBackdropEntry *entry = [cache->entries objectForKey: key];
    if (entry == nil) {
        entry = [[[CARendererBackdropEntry alloc] init] autorelease];
        [cache->entries setObject: entry forKey: key];
    }
    uint64_t now = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
    BOOL reusable = !cache->changed && !cache->uncacheable && entry->valid && entry->frame + 1 == now &&
                    entry->prefixCount == cache->inputCount && !CGRectIntersectsRect(cache->damage, capture) &&
                    entry->sigma == sigma && CGRectEqualToRect(entry->bounds, bounds) &&
                    CGRectEqualToRect(entry->capture, capture) && memcmp(entry->matrix, matrix, sizeof(entry->matrix)) == 0;
    entry->frame = now;
    entry->prefixCount = cache->inputCount;
    if (!reusable) {
        entry->capture = capture;
        entry->filterRect = backdropFilterRect(capture, drawable, sigma, factor);
        entry->bounds = bounds;
        entry->sigma = sigma;
        memcpy(entry->matrix, matrix, sizeof(entry->matrix));
        entry->valid = captureBackdrop(entry, factor, frame, clip);
        // Later backdrops may sample this one.
        cache->changed = YES;
    }
    BOOL made = entry->valid;
    entry->valid &= !cache->uncacheable;
    return made ? entry : nil;
}

- (void) _paintBackdrop: (CARendererBackdropEntry *) entry saturation: (CGFloat) saturation layer: (CALayer *) layer
                   tint: (CGColorRef) tint cornerRadius: (CGFloat) radius bounds: (CGRect) bounds
                opacity: (CGFloat) opacity matrix: (const GLdouble *) matrix frame: (CARendererFrameState *) frame {
    GLuint shader = frame->backdrop->paintProgram;
    GLint previousProgram, unit, previousTexture;
    glGetIntegerv(GL_CURRENT_PROGRAM, &previousProgram);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &unit);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previousTexture);
    glPushAttrib(GL_CURRENT_BIT | GL_COLOR_BUFFER_BIT);
    glPushClientAttrib(GL_CLIENT_VERTEX_ARRAY_BIT);

    GLfloat color[4] = {0, 0, 0, 0};
    if (setPremultipliedColor(tint, 1))
        glGetFloatv(GL_CURRENT_COLOR, color);
    glUseProgram(shader);
    glBlendEquation(GL_FUNC_ADD);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glUniform1i(glGetUniformLocation(shader, "sampled"), entry != nil);
    if (entry != nil) {
        glBindTexture(GL_TEXTURE_2D, entry->image.texture);
        glUniform1f(glGetUniformLocation(shader, "saturation"), saturation);
        glUniform2f(glGetUniformLocation(shader, "origin"), entry->filterRect.origin.x, entry->filterRect.origin.y);
        int factor = backdropReduction(entry->sigma);
        glUniform2f(glGetUniformLocation(shader, "pixelStep"), 1.0f / (factor * entry->image.width),
                    1.0f / (factor * entry->image.height));
    }
    glUniform4fv(glGetUniformLocation(shader, "tint"), 1, color);
    glUniform1f(glGetUniformLocation(shader, "opacity"), opacity);

    BOOL continuous = hasContinuousCorners(layer);
    CACornerMask corners = layer.maskedCorners;
    glUniform2f(glGetUniformLocation(shader, "layerSize"), bounds.size.width, bounds.size.height);
    glUniform1f(glGetUniformLocation(shader, "extent"), cornerExtent(radius, bounds.size, continuous));
    glUniform1f(glGetUniformLocation(shader, "exponent"), continuous ? kContinuousCornerExponent : 2);
    glUniform1f(glGetUniformLocation(shader, "pixelsPerUnit"), pixelsPerUnit(matrix, frame));
    glUniform4f(glGetUniformLocation(shader, "rounded"),
                (corners & kCALayerMinXMinYCorner) != 0, (corners & kCALayerMaxXMinYCorner) != 0,
                (corners & kCALayerMinXMaxYCorner) != 0, (corners & kCALayerMaxXMaxYCorner) != 0);
    ensureModelviewLoaded(frame, matrix);
    const GLfloat vertices[] = {0, 0, bounds.size.width, 0, 0, bounds.size.height, bounds.size.width, bounds.size.height};
    glVertexPointer(2, GL_FLOAT, 0, vertices);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

    glUseProgram(previousProgram);
    glBindTexture(GL_TEXTURE_2D, previousTexture);
    glActiveTexture(unit);
    glPopClientAttrib();
    glPopAttrib();
}

// A layer's shadow with the values its animations give now.
typedef struct {
    CGFloat opacity;
    CGFloat radius; // the standard deviation of the blur, as measured on macOS 26.7.3
    CGSize offset;
    CGColorRef color;
    CGPathRef path;
} CARendererShadow;

// Returns NO for a layer without a shadow.
static BOOL currentShadow(CALayer *layer, BOOL hasAnims, CFTimeInterval currentTime, CARendererShadow *shadow) {
    shadow->opacity = interpolateFloatInLayerKey(layer, @"shadowOpacity", hasAnims,
                                                 layer.shadowOpacity, currentTime);
    if (!(shadow->opacity > 0) || [layer isKindOfClass: [CATransformLayer class]])
        return NO;
    shadow->radius = interpolateFloatInLayerKey(layer, @"shadowRadius", hasAnims,
                                                layer.shadowRadius, currentTime);
    shadow->offset = interpolateSizeInLayerKey(layer, @"shadowOffset", hasAnims,
                                               layer.shadowOffset, currentTime);
    shadow->color = interpolateColorInLayerKey(layer, @"shadowColor", hasAnims,
                                               layer.shadowColor, currentTime);
    // QUIRK: a shadow without a colour is black, like the default. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2). Test: tests/quartzcore-layer-shadow.m
    if (shadow->color == NULL)
        shadow->color = CGColorGetConstantColor(kCGColorBlack);
    shadow->path = interpolatePathInLayerKey(layer, @"shadowPath", hasAnims,
                                             layer.shadowPath, currentTime);
    return isfinite(shadow->radius) && isfinite(shadow->offset.width) && isfinite(shadow->offset.height);
}

// The standard deviation of the blur that the filters of the layer make now, 0 for none. Blurs one after the
// other are one blur. Core Image's CIGaussianBlur is the only filter that is drawn; a transform layer has none.
static CGFloat filterBlurRadius(CALayer *layer, CFTimeInterval currentTime) {
    NSArray *filters = layer.filters;
    if (filters == nil || [layer isKindOfClass: [CATransformLayer class]])
        return 0;

    // The ppc compiler cannot read CoreImage's headers, so the class and its attributes are used by name.
    Class gaussianBlur = NSClassFromString(@"CIGaussianBlur");
    BOOL hasAnims = [layer _hasAnyAnimations];
    CGFloat variance = 0;
    for (id filter in filters) {
        if (![filter isKindOfClass: gaussianBlur])
            continue;
        CGFloat enabled = [[filter valueForKey: @"enabled"] boolValue],
                radius = [[filter valueForKey: @"inputRadius"] doubleValue];
        if (hasAnims) {
            NSString *path = [@"filters." stringByAppendingString: [filter valueForKey: @"name"]];
            enabled = interpolateFloatInLayerKey(layer, [path stringByAppendingString: @".enabled"], YES,
                                                 enabled, currentTime);
            radius = interpolateFloatInLayerKey(layer, [path stringByAppendingString: @".inputRadius"], YES,
                                                radius, currentTime);
        }
        if (enabled != 0 && radius > 0 && isfinite(radius))
            variance += radius * radius;
    }
    return sqrt(variance);
}

// The depth of a sublayer as used for ordering siblings. A NaN counts as 0, the default
// zPosition, so every layer has a comparable depth.
static CGFloat siblingDepth(CALayer *child, CFTimeInterval currentTime) {
    CGFloat depth = interpolateFloatInLayerKey(child, @"zPosition", [child _hasAnyAnimations],
                                               child.zPosition, currentTime);

    return isnan(depth) ? 0 : depth;
}

// Returns the sublayers of `layer` back to front: ascending zPosition, so that a layer
// closer to the viewer is drawn after, and so over, the ones behind it. Layers at the same
// depth stay in their array order. The depth test is off, so this order alone decides which
// of two overlapping siblings is visible.
static NSArray *sublayersBackToFront(CALayer *layer, CFTimeInterval currentTime) {
    NSArray *sublayers = layer.sublayers;
    NSUInteger count = [sublayers count];
    if (count == 0)
        return nil;
    if (count == 1)
        return sublayers;
    BOOL inOrder = YES;
    CGFloat previous = 0;

    for (NSUInteger i = 0; i < count && inOrder; i++) {
        CGFloat depth = siblingDepth([sublayers objectAtIndex: i], currentTime);

        if (i > 0 && depth < previous)
            inOrder = NO;
        previous = depth;
    }
    if (inOrder)
        return sublayers;

    NSMutableData *depthStorage = [NSMutableData dataWithLength: count * sizeof(CGFloat)];
    CGFloat *depths = [depthStorage mutableBytes];
    NSMutableArray *indexes = [NSMutableArray arrayWithCapacity: count];

    for (NSUInteger i = 0; i < count; i++) {
        depths[i] = siblingDepth([sublayers objectAtIndex: i], currentTime);
        [indexes addObject: [NSNumber numberWithUnsignedInteger: i]];
    }
    // The array position is the tie-break, which makes the result independent of
    // whether the sort itself is stable.
    [indexes sortUsingFunction: compareDepths context: depths];

    NSMutableArray *result = [NSMutableArray arrayWithCapacity: count];

    for (NSNumber *index in indexes)
        [result addObject: [sublayers objectAtIndex: [index unsignedIntegerValue]]];
    return result;
}

// Layers are composited in painter's order: a layer's background and contents, its
// sublayers in ascending zPosition order (array order among equals), then its
// border. Opacity multiplies down the tree.
// parentFlipped says whether the parent's coordinate space is y-flipped on screen.
// currentTime is the superlayer's time.
- (void) _renderLayer: (CALayer *) layer
          currentTime: (CFTimeInterval) currentTime
        parentOpacity: (CGFloat) parentOpacity
        parentFlipped: (BOOL) parentFlipped
         parentMatrix: (const GLdouble *) parentMatrix
                frame: (CARendererFrameState *) frame
                 clip: (CARendererClip *) clip
{
    if (layer.hidden)
        return;
    if (frame->cullRect != NULL && frame->silhouette == nil && frame->windowFilterInput == nil &&
        [self _layer: layer isOutside: *frame->cullRect])
        return;

    CARendererTransition transition;
    CFTimeInterval parentTime = currentTime;

    currentTime = [layer _localTimeForParentTime: parentTime];
    if (currentTransition(layer, currentTime, &transition)) {
        [self _renderTransition: &transition
                        ofLayer: layer
                     parentTime: parentTime
                  parentOpacity: parentOpacity
                  parentFlipped: parentFlipped
                   parentMatrix: parentMatrix
                          frame: frame
                           clip: clip];
        return;
    }
    [self _renderLayerNow: layer
              currentTime: currentTime
            parentOpacity: parentOpacity
            parentFlipped: parentFlipped
             parentMatrix: parentMatrix
                    frame: frame
                     clip: clip];
}

// Draws the two states of a layer in a transition: the one it had when the
// transition was added and the one it has now.
- (void) _renderTransition: (const CARendererTransition *) transition
                   ofLayer: (CALayer *) layer
                parentTime: (CFTimeInterval) parentTime
             parentOpacity: (CGFloat) parentOpacity
             parentFlipped: (BOOL) parentFlipped
              parentMatrix: (const GLdouble *) parentMatrix
                     frame: (CARendererFrameState *) frame
                      clip: (CARendererClip *) clip
{
    CFTimeInterval currentTime = [layer _localTimeForParentTime: parentTime];
    CGFloat p = transition->progress;
    CGRect bounds = layer.bounds;
    CGPoint position = layer.position, anchorPoint = layer.anchorPoint;
    NSString *type = transition->type, *subtype = transition->subtype;
    // The direction the incoming content comes from, in the superlayer's
    // coordinates. GUESS: the subtypes name the sides as seen on screen.
    CGFloat up = parentFlipped ? -1 : 1;
    CGSize from = CGSizeMake(bounds.size.width, 0);

    if ([subtype isEqualToString: kCATransitionFromLeft])
        from = CGSizeMake(-bounds.size.width, 0);
    else if ([subtype isEqualToString: kCATransitionFromTop])
        from = CGSizeMake(0, up * bounds.size.height);
    else if ([subtype isEqualToString: kCATransitionFromBottom])
        from = CGSizeMake(0, -up * bounds.size.height);

    CGSize in = CGSizeZero, out = CGSizeZero;
    BOOL oldOnTop = NO, moves = YES;
    CGFloat oldOpacity = 1;

    if ([type isEqualToString: kCATransitionPush]) {
        in = CGSizeMake(from.width * (1 - p), from.height * (1 - p));
        out = CGSizeMake(-from.width * p, -from.height * p);
    } else if ([type isEqualToString: kCATransitionMoveIn]) {
        in = CGSizeMake(from.width * (1 - p), from.height * (1 - p));
    } else if ([type isEqualToString: kCATransitionReveal]) {
        out = CGSizeMake(-from.width * p, -from.height * p);
        oldOnTop = YES;
    } else {
        // fade, also for the types that are not known
        oldOnTop = YES;
        oldOpacity = 1 - p;
        moves = NO;
    }

    CARendererClip saved = *clip;
    // The sublayers are drawn away from their places
    const CGRect *cullRect = frame->cullRect;
    frame->cullRect = NULL;

    if (moves && bounds.size.width > 0 && bounds.size.height > 0) {
        GLdouble box[16];
        GLdouble minMax[4];
        BOOL aligned = NO;

        memcpy(box, parentMatrix, sizeof(box));
        mat4Translate(box, position.x, position.y, 0.0);
        mat4MultiplyCATransform3D(box, layer.transform);
        mat4Translate(box, -bounds.size.width * anchorPoint.x,
                      -bounds.size.height * anchorPoint.y, 0.0);

        BOOL inFront = computeBoundsWindowBox(box, frame, bounds.size.width,
                                              bounds.size.height, minMax, &aligned);
        pushBoundsClip(clip, frame, box, bounds.size.width, bounds.size.height,
                       inFront, minMax, aligned);
    } else {
        moves = NO;
    }

    for (int pass = 0; pass < 2; pass++) {
        BOOL old = (pass == 1) == oldOnTop;
        CGSize offset = old ? out : in;
        GLdouble matrix[16];

        memcpy(matrix, parentMatrix, sizeof(matrix));
        mat4Translate(matrix, offset.width, offset.height, 0.0);
        [self _renderLayerNow: old ? transition->snapshot : layer
                  currentTime: currentTime
                parentOpacity: old ? parentOpacity * oldOpacity : parentOpacity
                parentFlipped: parentFlipped
                 parentMatrix: matrix
                        frame: frame
                         clip: clip];
    }

    if (moves)
        popClip(clip, &saved);
    frame->cullRect = cullRect;
}

- (void) _renderLayerNow: (CALayer *) layer
             currentTime: (CFTimeInterval) currentTime
           parentOpacity: (CGFloat) parentOpacity
           parentFlipped: (BOOL) parentFlipped
            parentMatrix: (const GLdouble *) parentMatrix
                   frame: (CARendererFrameState *) frame
                    clip: (CARendererClip *) clip
{
    if (layer.hidden)
        return;

    BOOL hasAnims = [layer _hasAnyAnimations];
    CGPoint anchorPoint =
            interpolatePointInLayerKey(layer, @"anchorPoint", hasAnims,
                                       layer.anchorPoint, currentTime);
    CGPoint position =
            interpolatePointInLayerKey(layer, @"position", hasAnims,
                                       layer.position, currentTime);
    CGRect bounds =
            interpolateRectInLayerKey(layer, @"bounds", hasAnims,
                                      layer.bounds, currentTime);
    CGFloat opacity =
            interpolateFloatInLayerKey(layer, @"opacity", hasAnims,
                                       layer.opacity, currentTime) *
            parentOpacity;

    if (opacity <= 0)
        return;

    const CARendererBackdropGeometry *geometry = frame->parentGeometry;
    CALayer *cornerLayer = layer;
    BOOL followsParent = geometry != NULL && backdropFillsSuperlayer(layer);
    if (followsParent) {
        fitBackdrop(geometry->bounds, anchorPoint, &bounds, &position);
        cornerLayer = geometry->layer;
    }

    GLdouble localMatrix[16];
    memcpy(localMatrix, parentMatrix, sizeof(localMatrix));
    BOOL flipped = parentFlipped != layer.geometryFlipped;
    // A silhouette is drawn where the layer's own coordinates are and at full opacity.
    BOOL silhouette = frame->silhouette == layer;
    BOOL windowFilterInput = frame->windowFilterInput == layer;
    if (windowFilterInput) {
        memcpy(localMatrix, frame->windowFilterMatrix, sizeof(localMatrix));
        opacity = 1;
    } else if (silhouette) {
        opacity = 1;
    } else {
        // Position is the anchor in parent coordinates. Apply the layer transform
        // around it, then move local geometry so its anchor is at the origin.
        mat4Translate(localMatrix, position.x, position.y, 0.0);
        mat4MultiplyCATransform3D(localMatrix, interpolateTransformInLayerKey(
                layer, @"transform", hasAnims, layer.transform, currentTime));
        mat4Translate(localMatrix, -bounds.size.width * anchorPoint.x,
                      -bounds.size.height * anchorPoint.y, 0.0);
        if (layer.geometryFlipped) {
            mat4Translate(localMatrix, 0.0, bounds.size.height, 0.0);
            mat4ScaleYFlip(localMatrix);
        }
    }

    // A masking layer clips its contents and its sublayers to its bounds. A
    // transform layer renders only its sublayers and does not mask.
    BOOL isTransformLayer = [layer isKindOfClass: [CATransformLayer class]];
    BOOL isFilterInput = windowFilterInput || (silhouette && frame->isFilterInput);
    BOOL masks = [layer _clipsContents] && !isTransformLayer && !isFilterInput;
    CGFloat cornerRadius = interpolateFloatInLayerKey(layer, @"cornerRadius", hasAnims,
                                                      [layer _renderedCornerRadius], currentTime);
    if (followsParent)
        cornerRadius = geometry->rounded ? 0 : geometry->radius;
    CARendererClip saved = *clip;
    CARendererOffscreen offscreen, maskOffscreen, opacityOffscreen;
    CGFloat groupOpacity = opacity;
    BOOL grouped = NO, rounded = NO, masked = NO, inFront = NO, maskAligned = NO;
    GLdouble maskMinMax[4];
    if (masks) {
        if (!(bounds.size.width > 0 && bounds.size.height > 0))
            return;
        inFront = computeBoundsWindowBox(localMatrix, frame,
                                         bounds.size.width, bounds.size.height,
                                         maskMinMax, &maskAligned);
        if (inFront && !windowBoxIntersectsClip(maskMinMax, clip, frame->viewport))
            return;
    }
    // Draw the members at full opacity, then apply opacity once to the whole
    // group. At opacity 1 this is the same composition as drawing directly.
    if (frame->backdrop != NULL && opacity < 1 && layer.allowsGroupOpacity && treeHasBackdrop(layer) &&
        [self _beginBackdropGroup: &opacityOffscreen frame: frame clip: clip box: NULL]) {
        grouped = YES;
        opacity = 1;
    }

    // A layer with a mask is drawn into a texture, border included, which then takes the alpha of the mask.
    CALayer *mask = isTransformLayer || isFilterInput ? nil : layer.mask;
    if (mask != nil)
        masked = (frame->backdrop != NULL || [self _maskProgram] != 0) &&
                 [self _beginBackdropGroup: &maskOffscreen frame: frame clip: clip box: NULL];
    if (masks) {
        // A rounded clip is drawn through a texture (see -_endOffscreen:...).
        if (cornerRadius > 0 && layer.maskedCorners != 0 && [self _roundedClipProgram] != 0)
            rounded = [self _beginBackdropGroup: &offscreen frame: frame clip: clip box: inFront ? maskMinMax : NULL];
        pushBoundsClip(clip, frame, localMatrix, bounds.size.width, bounds.size.height,
                       inFront, maskMinMax, maskAligned);
    }

    CABackdropLayer *backdrop = [layer isKindOfClass: [CABackdropLayer class]] ? (CABackdropLayer *) layer : nil;
    CGFloat blurRadius = [backdrop _darlingBlurRadius];
    CARendererBackdropEntry *blurred = nil;
    // Take the sample before drawing the shadow from this same surface.
    if (blurRadius > 0 && !silhouette && (isFilterInput || !(filterBlurRadius(layer, currentTime) > 0)))
        blurred = [self _prepareBackdrop: layer bounds: bounds radius: blurRadius
                                   matrix: localMatrix frame: frame clip: clip];

    if (frame->backdrop != NULL) {
        BOOL changingMask = layer.mask != nil && layer.mask != layer &&
                            treeAnimates(layer.mask, currentTime, 1, currentTime);
        BOOL changingShadow = layer.shadowOpacity > 0 && layer.shadowPath == NULL &&
                              treeAnimates(layer, currentTime, 1, currentTime);
        recordBackdropInput(frame, layer, bounds, localMatrix, hasAnims || changingMask || changingShadow);
    }

    CARendererShadow shadow;
    BOOL drawsShadow = (hasAnims || layer.shadowOpacity > 0) && !silhouette && !isFilterInput &&
                       currentShadow(layer, hasAnims, currentTime, &shadow);
    // An explicit shadow path outlines the backdrop's mask from the outside.
    BOOL outerShadow = drawsShadow && blurRadius > 0 && masked && !masks && shadow.path != NULL;
    if (drawsShadow && !outerShadow)
        [self _drawShadow: &shadow ofLayer: layer bounds: bounds anchorPoint: anchorPoint
                  opacity: opacity parentFlipped: parentFlipped atTime: currentTime
                   matrix: localMatrix frame: frame clip: clip];

    // The filters apply to all that the layer and its sublayers draw, border included, before the
    // opacity, the clip and the mask.
    BOOL filtered = layer.filters != nil && !isFilterInput &&
                    [self _drawFilteredLayer: layer bounds: bounds anchorPoint: anchorPoint
                                     opacity: opacity parentFlipped: parentFlipped atTime: currentTime
                                      matrix: localMatrix frame: frame clip: clip];

    if (!isTransformLayer && !filtered) {
        CGColorRef background = interpolateColorInLayerKey(
                layer, @"backgroundColor", hasAnims, layer.backgroundColor, currentTime);
        if (background != NULL && layer.backgroundColor != NULL && frame->backdrop != NULL &&
            backdropReplacesBackground(layer))
            background = NULL;
        if (blurred != nil) {
            // Tint and blur take the same coverage, once, at the edge.
            [self _paintBackdrop: blurred saturation: [backdrop _darlingSaturation] layer: cornerLayer tint: background
                    cornerRadius: rounded ? 0 : cornerRadius
                          bounds: bounds opacity: opacity matrix: localMatrix frame: frame];
        } else {
            CGColorRef fallback = blurRadius > 0 ? backdrop.darlingFallbackColor : NULL;
            if (fallback != NULL)
                background = fallback;
            CGFloat radius = rounded && backdrop != nil ? 0 : cornerRadius;
            if (background != NULL && backdrop != nil && radius > 0 && frame->backdrop != NULL &&
                backdropPaintProgram(frame->backdrop) != 0)
                [self _paintBackdrop: nil saturation: 1 layer: cornerLayer tint: background cornerRadius: radius
                              bounds: bounds opacity: opacity matrix: localMatrix frame: frame];
            else if (background != NULL)
                [self _drawBackgroundOfLayer: cornerLayer color: background cornerRadius: radius
                                      bounds: bounds opacity: opacity matrix: localMatrix frame: frame];
        }

        // A layer that draws its own content (CAMetalLayer draws the texture the GPU
        // filled in) opts out of the contents path, which would otherwise upload
        // into the same texture it just drew from.
        BOOL drewCustomContents = NO;
        if ([layer methodForSelector: @selector(_drawLayerContents:opacity:)] != defaultDrawLayerContentsIMP ||
            [layer methodForSelector: @selector(_drawLayerContents:opacity:flipped:)] != defaultDrawLayerContentsFlippedIMP) {
            ensureModelviewLoaded(frame, localMatrix);
            drewCustomContents = [layer _drawLayerContents: bounds opacity: opacity flipped: flipped];
            frame->modelviewValid = NO;
        }
        if (!drewCustomContents)
            [self _drawContentsOfLayer: layer
                                bounds: bounds
                          cornerRadius: cornerRadius
                               opacity: opacity
                               flipped: flipped
                         hasAnimations: hasAnims
                                matrix: localMatrix
                                 frame: frame
                                atTime: currentTime];
    }

    NSArray *children = filtered ? nil : sublayersBackToFront(layer, currentTime);
    GLdouble sublayerMatrix[16];
    if (children != nil || masked) {
        // A child is positioned in this layer's coordinate system, whose origin is
        // bounds.origin, so it belongs that much further left and down than the matrix above
        // puts it. Only the recursion is offset: this layer's own contents already have the
        // origin removed from their image, so translating them too would double-count it.
        // The sublayer transform applies about the anchor point, in the layer's own
        // (possibly flipped) coordinates.
        memcpy(sublayerMatrix, localMatrix, sizeof(sublayerMatrix));
        mat4ApplySublayerTransform(sublayerMatrix, layer.sublayerTransform, anchorPoint, bounds);
        mat4Translate(sublayerMatrix, -bounds.origin.x, -bounds.origin.y, 0.0);
        CARendererBackdropGeometry childGeometry = {layer, bounds, cornerRadius, rounded};
        frame->parentGeometry = &childGeometry;
        for (CALayer *child in children)
            [self _renderLayer: child
                    currentTime: currentTime
                  parentOpacity: opacity
                  parentFlipped: flipped
                   parentMatrix: sublayerMatrix
                          frame: frame
                           clip: clip];
        frame->parentGeometry = geometry;
    }

    if (masks)
        popClip(clip, &saved);
    if (rounded) {
        endBackdropGroup(&offscreen, frame);
        [self _endOffscreen: &offscreen layer: layer cornerRadius: cornerRadius size: bounds.size
                     matrix: localMatrix frame: frame];
    }

    // The border covers the sublayers.
    if (!isTransformLayer && !filtered) {
        CGFloat borderWidth = interpolateFloatInLayerKey(layer, @"borderWidth", hasAnims,
                                                         layer.borderWidth, currentTime);
        CGColorRef borderColor = interpolateColorInLayerKey(layer, @"borderColor", hasAnims,
                                                            layer.borderColor, currentTime);

        if (borderWidth > 0 && borderColor != NULL)
            [self _drawBorderOfLayer: layer width: borderWidth color: borderColor
                        cornerRadius: cornerRadius bounds: bounds opacity: opacity
                              matrix: localMatrix frame: frame];
    }

    if (masked) {
        // QUIRK: the sublayer transform moves the mask as it moves a sublayer. Not documented.
        // Evidence: black-box observation on macOS 26.7.3 (tier 2), with CARenderer and -renderInContext:.
        // Test: quartzcore-layer-mask (sublayer-transform)
        CARendererOffscreen alpha;
        BOOL hasAlpha = [self _beginBackdropGroup: &alpha frame: frame clip: clip box: NULL];
        if (hasAlpha) {
            [self _renderLayer: mask
                    currentTime: currentTime
                  parentOpacity: 1
                  parentFlipped: flipped
                   parentMatrix: sublayerMatrix
                          frame: frame
                           clip: clip];
            endBackdropGroup(&alpha, frame);
            [self _compositeOffscreen: &alpha sourceFactor: GL_ZERO destinationFactor: GL_SRC_ALPHA
                            opacity: 1 clip: clip];
        }
        endBackdropGroup(&maskOffscreen, frame);
        if (outerShadow) {
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, maskOffscreen.drawFramebuffer);
            glBindFramebuffer(GL_READ_FRAMEBUFFER, maskOffscreen.readFramebuffer);
            CARendererOffscreen exterior;
            BOOL cutout = hasAlpha && [self _beginBackdropGroup: &exterior frame: frame clip: clip box: NULL];
            [self _drawShadow: &shadow ofLayer: layer bounds: bounds anchorPoint: anchorPoint
                      opacity: opacity parentFlipped: parentFlipped atTime: currentTime
                       matrix: localMatrix frame: frame clip: clip];
            if (cutout) {
                // Remove the inside of the shadow even when the sampled window was transparent.
                alpha.drawFramebuffer = exterior.framebuffer;
                alpha.readFramebuffer = exterior.framebuffer;
                [self _compositeOffscreen: &alpha sourceFactor: GL_ZERO destinationFactor: GL_ONE_MINUS_SRC_ALPHA
                                opacity: 1 clip: clip];
                endBackdropGroup(&exterior, frame);
                [self _drawOffscreen: &exterior sourceFactor: GL_ONE destinationFactor: GL_ONE_MINUS_SRC_ALPHA
                              opacity: 1 clip: clip];
            }
        }
        if (hasAlpha)
            [self _keepOffscreen: &alpha];
        [self _drawOffscreen: &maskOffscreen sourceFactor: GL_ONE destinationFactor: GL_ONE_MINUS_SRC_ALPHA
                      opacity: 1 clip: clip];
    }
    if (grouped) {
        endBackdropGroup(&opacityOffscreen, frame);
        [self _drawOffscreen: &opacityOffscreen sourceFactor: GL_ONE destinationFactor: GL_ONE_MINUS_SRC_ALPHA
                      opacity: groupOpacity clip: clip];
    }
}

// Maps a point of the layer's own coordinates (bounds origin removed, as its
// background and contents are drawn) into its superlayer's coordinates, the way
// the matrix in -_renderLayer: does.
static CATransform3D layerToSuperlayer(CGPoint position, CGPoint anchorPoint,
                                       CGRect bounds, CATransform3D transform,
                                       BOOL geometryFlipped)
{
    CATransform3D m = CATransform3DIdentity;
    if (geometryFlipped)
        m = CATransform3DConcat(
                CATransform3DMakeScale(1, -1, 1),
                CATransform3DMakeTranslation(0, bounds.size.height, 0));
    m = CATransform3DConcat(
            m, CATransform3DMakeTranslation(-bounds.size.width * anchorPoint.x,
                                            -bounds.size.height * anchorPoint.y,
                                            0));
    m = CATransform3DConcat(m, transform);
    return CATransform3DConcat(
            m, CATransform3DMakeTranslation(position.x, position.y, 0));
}

// The bounding box of rect under m (CATransform3D maps row vectors), or
// CGRectNull when no corner lies in front of the viewer.
static CGRect boundingBoxOfTransformedRect(CGRect rect, CATransform3D m) {
    const CGFloat xs[2] = {CGRectGetMinX(rect), CGRectGetMaxX(rect)};
    const CGFloat ys[2] = {CGRectGetMinY(rect), CGRectGetMaxY(rect)};
    CGFloat minX = INFINITY, minY = INFINITY, maxX = -INFINITY, maxY = -INFINITY;

    for (int i = 0; i < 4; i++) {
        CGFloat x = xs[i & 1], y = ys[i >> 1];
        CGFloat w = x * m.m14 + y * m.m24 + m.m44;
        if (!(w > 0))
            continue;
        CGFloat tx = (x * m.m11 + y * m.m21 + m.m41) / w;
        CGFloat ty = (x * m.m12 + y * m.m22 + m.m42) / w;
        minX = MIN(minX, tx);
        maxX = MAX(maxX, tx);
        minY = MIN(minY, ty);
        maxY = MAX(maxY, ty);
    }
    if (minX > maxX)
        return CGRectNull;
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

static CGRect unionOfRects(CGRect a, CGRect b) {
    if (CGRectIsNull(a))
        return b;
    if (CGRectIsNull(b))
        return a;
    CGFloat minX = MIN(CGRectGetMinX(a), CGRectGetMinX(b));
    CGFloat minY = MIN(CGRectGetMinY(a), CGRectGetMinY(b));
    CGFloat maxX = MAX(CGRectGetMaxX(a), CGRectGetMaxX(b));
    CGFloat maxY = MAX(CGRectGetMaxY(a), CGRectGetMaxY(b));
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

// What a layer was in the last frame, for finding what changed in the next one.
typedef struct {
    CGRect extent; // of the layer and its sublayers, what shows of it
    unsigned long stamp;
    CFTimeInterval next; // when its animations show something new, without another change
    CGSize reach; // of the blurs of its superlayers, in which it shows further away
    CGFloat backdropRadius;
} CARendererLayerState;

// The comparison of the layer tree with the previous frame.
typedef struct {
    CFDictionaryRef previous; // CALayer * (not retained, never followed) to CARendererLayerState *
    CFMutableDictionaryRef current;
    CGRect *update;
    CGRect *backdrops; // the layers that show what is behind them changed
    CGRect bounds; // of the renderer
    CFTimeInterval frameTime;
    // For drawing only what changed; captures is nil when that is not wanted
    NSMutableData *captures; // CGRects: what each blur of a backdrop is made from
    CGFloat pixelsPerPoint;
    BOOL *everything; // what changed cannot be told
    // Of the superlayer
    CGRect clip;
    double rate; // of its time against the absolute one
    CGSize reach; // of its blur and those of its superlayers
    BOOL rewound; // the frame is of an earlier time than the previous one
} CARendererComparison;

static CGRect visiblePart(CGRect rect, CGRect clip) {
    rect = CGRectIntersection(rect, clip);
    return CGRectIsEmpty(rect) ? CGRectNull : rect;
}

static CGRect spreadRect(CGRect rect, CGSize reach) {
    return CGRectIsNull(rect) ? rect : CGRectInset(rect, -reach.width, -reach.height);
}

// Each part is cut to the bounds before it is joined: one far outside must not stretch the update.
static void addToUpdate(const CARendererComparison *comparison, CGRect rect) {
    *comparison->update = unionOfRects(*comparison->update, visiblePart(rect, comparison->bounds));
}

// When the layer alone shows something new, in absolute time. rate is that of the layer's time. With
// steps, an animation that jumps from value to value waits for its next jump; without, it runs all the time.
static CFTimeInterval nextChangeOfLayer(CALayer *layer, CFTimeInterval localTime, double rate,
                                        CFTimeInterval frameTime, BOOL steps) {
    if (CALayerWantsEveryFrame(layer))
        return frameTime;
    if (rate == 0)
        return INFINITY;
    CFTimeInterval next = steps ? [layer _nextAnimationStepFrom: localTime] : [layer _nextAnimationTimeFrom: localTime];
    if (next == localTime)
        return frameTime;
    // One that waits is never reached when the time runs backwards
    return rate > 0 ? frameTime + (next - localTime) / rate : INFINITY;
}

static CFTimeInterval nextChangeOfTree(CALayer *layer, CFTimeInterval parentTime, double parentRate,
                                       CFTimeInterval frameTime, BOOL steps) {
    if (layer == nil)
        return INFINITY;

    CFTimeInterval localTime = [layer _localTimeForParentTime: parentTime];
    double rate = parentRate * layer.speed;
    CFTimeInterval next = nextChangeOfLayer(layer, localTime, rate, frameTime, steps);
    // Not MIN(), which evaluates the smaller argument twice: the time would double with every level.
    CALayer *mask = layer.mask;
    if (mask != nil && mask != layer)
        next = fmin(next, nextChangeOfTree(mask, localTime, rate, frameTime, steps));
    for (CALayer *child in layer.sublayers)
        next = fmin(next, nextChangeOfTree(child, localTime, rate, frameTime, steps));
    return next;
}

static BOOL treeAnimates(CALayer *layer, CFTimeInterval parentTime, double parentRate, CFTimeInterval frameTime) {
    return nextChangeOfTree(layer, parentTime, parentRate, frameTime, NO) <= frameTime;
}

// What a layer shows can also change without a message to the layer: in the pixels of a surface, and in the values of
// a filter. A layer that a backdrop below it stands in for the background of draws none.
static unsigned long changeStampOfLayer(CALayer *layer) {
    unsigned long stamp = CALayerChangeStamp(layer) * 1000003 + [layer _drawnContentsState];
#ifndef __ppc__
    id contents = layer.contents;
    if (contents != nil && CFGetTypeID((CFTypeRef) contents) == IOSurfaceGetTypeID()) {
        static unsigned long pendingWrites;
        IOSurfaceRef surface = (IOSurfaceRef) contents;
        stamp = stamp * 1000003 + IOSurfaceGetSeed(surface);
        if (_IOSurfaceHasPendingGPUWrite(surface))
            stamp = stamp * 1000003 + __atomic_add_fetch(&pendingWrites, 1, __ATOMIC_RELAXED);
    }
#endif /* __ppc__ */
    double values[3] = {0, 0, 0};
    if ([layer.filters count] > 0)
        values[0] = filterBlurRadius(layer, 0);
    if ([layer isKindOfClass: [CABackdropLayer class]]) {
        values[1] = [(CABackdropLayer *) layer _darlingBlurRadius];
        values[2] = [(CABackdropLayer *) layer _darlingSaturation];
    }
    for (int i = 0; i < 3; i++) {
        uint64_t bits;
        if (values[i] == 0)
            continue;
        memcpy(&bits, &values[i], sizeof(bits));
        stamp = stamp * 1000003 + (unsigned long) (bits ^ (bits >> 32));
    }
    // A translucent layer is drawn as a group when it has a backdrop in it, see -_renderLayerNow:.
    if (layer.opacity < 1 && layer.allowsGroupOpacity && treeHasBackdrop(layer))
        stamp = stamp * 1000003 + 2;
    return backdropReplacesBackground(layer) ? stamp * 1000003 + 1 : stamp;
}

// Differs from an earlier one if the layer or its mask changed, or with sublayers any layer below it.
static unsigned long changeStampOfTree(CALayer *layer, BOOL sublayers) {
    unsigned long stamp = changeStampOfLayer(layer);
    CALayer *mask = layer.mask;
    if (mask != nil && mask != layer)
        stamp = stamp * 1000003 + changeStampOfTree(mask, YES);
    if (sublayers)
        for (CALayer *child in layer.sublayers)
            stamp = stamp * 1000003 + changeStampOfTree(child, YES);
    return stamp;
}

static double rateOfSuperlayer(CALayer *layer) {
    double rate = 1;
    while ((layer = layer.superlayer) != nil)
        rate *= layer.speed;
    return rate;
}

// Whether a layer other than its sublayers can show at all.
static BOOL drawsAnythingItself(CALayer *layer) {
    CGColorRef background = layer.backgroundColor;
    return [layer class] != [CALayer class] || [layer _hasAnyAnimations] || layer.contents != nil ||
           (background != NULL && CGColorGetAlpha(background) > 0) || layer.borderWidth > 0 ||
           [layer.backgroundFilters count] > 0;
}

// Whether what the layer draws can lie anywhere: contents that are not fitted into the bounds, the frame
// of another context, the old and the new state of a transition, or a corner behind the viewer.
static BOOL drawsAnywhere(CALayer *layer, CATransform3D toRoot, CFTimeInterval localTime) {
    CARendererTransition transition;
    NSString *gravity = layer.contentsGravity;
    return toRoot.m14 != 0 || toRoot.m24 != 0 || currentTransition(layer, localTime, &transition) ||
           [layer isKindOfClass: [CALayerHost class]] ||
           ((layer.contents != nil || [layer class] != [CALayer class]) && ![layer _clipsContents] &&
            ![gravity isEqualToString: kCAGravityResize] && ![gravity isEqualToString: kCAGravityResizeAspect]);
}

// Records the state of a layer and adds what it showed and shows to the update when it changed.
// A change of a layer (its opacity, its transform) is one of its sublayers too.
static void compareLayer(const CARendererComparison *comparison, CALayer *layer, CGRect extent,
                         unsigned long stamp, CFTimeInterval next, BOOL replayed) {
    CGFloat radius = [layer isKindOfClass: [CABackdropLayer class]] ? [(CABackdropLayer *) layer _darlingBlurRadius] : 0;
    CARendererLayerState *state = malloc(sizeof(*state));
    if (state == NULL) {
        addToUpdate(comparison, CGRectInfinite);
        return;
    }
    state->extent = extent;
    state->stamp = stamp;
    state->next = next;
    state->reach = comparison->reach;
    state->backdropRadius = radius;

    if (radius > 0)
        *comparison->backdrops = unionOfRects(*comparison->backdrops, extent);

    const CARendererLayerState *old = comparison->previous != NULL ? CFDictionaryGetValue(comparison->previous, layer) : NULL;
    // An animation that began since the last frame may be over by now
    if (old == NULL || old->stamp != stamp || old->backdropRadius != radius ||
        (radius > 0 && !CGRectEqualToRect(old->extent, extent)) ||
        old->next <= comparison->frameTime || next <= comparison->frameTime || replayed) {
        addToUpdate(comparison, extent);
        if (old != NULL)
            addToUpdate(comparison, old->extent);
    }
    CFDictionarySetValue(comparison->current, layer, state);
}

static void releaseLayerState(CFAllocatorRef allocator, const void *state) {
    free((void *) state);
}

// For each layer of the previous frame; the key may be gone, so it is only compared.
static void addLayerThatWentAway(const void *layer, const void *data, void *context) {
    const CARendererComparison *comparison = context;
    if (!CFDictionaryContainsKey(comparison->current, layer)) {
        const CARendererLayerState *old = data;
        addToUpdate(comparison, spreadRect(old->extent, old->reach));
    }
}

static CGRect drawnExtentOfLayer(CALayer *layer, CATransform3D superlayerToRoot,
                                 CFTimeInterval parentTime, CGRect *frame, const CGRect *parentBounds,
                                 const CARendererComparison *comparison);

// Notes what the drawn blur of a backdrop is made from, as in -_prepareBackdrop:, or a little more.
static void noteBackdrop(const CARendererComparison *comparison, CALayer *layer, CGRect bounds,
                         CATransform3D toRoot, CFTimeInterval currentTime)
{
    CGFloat radius = [(CABackdropLayer *) layer _darlingBlurRadius];
    if (radius <= 0)
        return;
    if (toRoot.m14 != 0 || toRoot.m24 != 0 || comparison->reach.width > 0 || comparison->reach.height > 0 ||
        filterBlurRadius(layer, currentTime) > 0) {
        *comparison->everything = YES;
        return;
    }
    CGFloat scale = (hypot(toRoot.m11, toRoot.m12) + hypot(toRoot.m21, toRoot.m22)) / 2 * comparison->pixelsPerPoint;
    CGFloat sigma = fmin(radius * scale, 64);
    CGFloat padding = (ceil(3 * sigma) + 6 * backdropReduction(sigma) + 2) / comparison->pixelsPerPoint;
    CGRect capture = CGRectInset(
            boundingBoxOfTransformedRect(CGRectMake(0, 0, bounds.size.width, bounds.size.height), toRoot),
            -padding, -padding);
    [comparison->captures appendBytes: &capture length: sizeof(capture)];
}

// Where the layer and its sublayers draw, apart from the layer's own shadow and filters, in the
// coordinates toRoot maps the layer's own ones (from the corner of its bounds) to. With a comparison,
// only what shows, and the sublayers are compared with the previous frame.
static CGRect unfilteredExtentOfLayer(CALayer *layer, CGRect bounds, CGPoint anchorPoint, BOOL clips,
                                      CATransform3D toRoot, CFTimeInterval currentTime,
                                      const CARendererComparison *comparison)
{
    // A layer of zero area draws nothing itself, and a transform layer draws
    // only its sublayers.
    BOOL isTransformLayer = [layer isKindOfClass: [CATransformLayer class]];
    BOOL drawsItself = bounds.size.width > 0 && bounds.size.height > 0 && !isTransformLayer;
    if (comparison != NULL && !drawsAnythingItself(layer))
        drawsItself = NO;
    CGRect ownFrame = boundingBoxOfTransformedRect(CGRectMake(0, 0, bounds.size.width, bounds.size.height), toRoot);
    CGRect extent = drawsItself ? ownFrame : CGRectNull;

    // A layer whose content lies outside its bounds (a shape layer's path)
    // draws there too.
    CGRect contentsExtent = [layer _contentsExtent];
    if (!CGRectEqualToRect(contentsExtent, [layer bounds]) && !CGRectIsEmpty(contentsExtent) &&
        ![layer isKindOfClass: [CATransformLayer class]]) {
        CGRect inLayer = CGRectOffset(contentsExtent, -bounds.origin.x, -bounds.origin.y);
        extent = unionOfRects(extent, boundingBoxOfTransformedRect(inLayer, toRoot));
    }

    // The sublayers of a masking layer show only inside its bounds.
    if (clips && comparison == NULL)
        return extent;

    CARendererComparison inside;
    if (comparison != NULL) {
        BOOL anywhere = drawsAnywhere(layer, toRoot, currentTime);
        extent = anywhere ? comparison->clip : visiblePart(extent, comparison->clip);
        inside = *comparison;
        inside.rate *= layer.speed;
        if (clips && !anywhere)
            inside.clip = visiblePart(ownFrame, comparison->clip);
    }

    // Sublayers are positioned relative to the bounds origin, and the
    // sublayer transform applies about the anchor point, as in -_renderLayer:.
    CATransform3D sublayers = CATransform3DMakeTranslation(-bounds.origin.x, -bounds.origin.y, 0);
    CATransform3D sublayerTransform = layer.sublayerTransform;
    if (!CATransform3DIsIdentity(sublayerTransform)) {
        CGFloat ax = bounds.size.width * anchorPoint.x;
        CGFloat ay = bounds.size.height * anchorPoint.y;
        sublayers = CATransform3DConcat(sublayers, CATransform3DMakeTranslation(-ax, -ay, 0));
        sublayers = CATransform3DConcat(sublayers, sublayerTransform);
        sublayers = CATransform3DConcat(sublayers, CATransform3DMakeTranslation(ax, ay, 0));
    }
    CATransform3D sublayersToRoot = CATransform3DConcat(sublayers, toRoot);
    for (CALayer *child in layer.sublayers)
        extent = unionOfRects(extent, drawnExtentOfLayer(child, sublayersToRoot,
                                                         currentTime, NULL, &bounds,
                                                         comparison != NULL ? &inside : NULL));
    return extent;
}

// The blur ends at three standard deviations.
static const CGFloat kShadowBlurExtent = 3;

// The largest texel a blur is made with, in standard deviations (see kShadowMaximumSigma)
static const CGFloat kBlurTexel = 0.25;

// The comparison of a layer that a blur of the given reach is applied to: what changes in it changes
// the picture as far away as the blur reaches.
static CGRect compareFilteredLayer(CALayer *layer, CGRect bounds, CGPoint anchorPoint, BOOL clips, CGFloat blur,
                                   CATransform3D toRoot, CFTimeInterval currentTime,
                                   const CARendererComparison *comparison)
{
    CGRect clip = comparison->clip;
    BOOL perspective = toRoot.m14 != 0 || toRoot.m24 != 0;
    // The sublayers are drawn flat before the blur, wherever they are in depth.
    toRoot.m31 = toRoot.m32 = toRoot.m33 = toRoot.m34 = 0;
    if (clips && !drawsAnywhere(layer, toRoot, currentTime))
        clip = visiblePart(boundingBoxOfTransformedRect(CGRectMake(0, 0, bounds.size.width, bounds.size.height),
                                                        toRoot), clip);
    if (CGRectIsNull(clip))
        return clip;

    CATransform3D linear = toRoot;
    linear.m41 = linear.m42 = linear.m43 = 0;
    CGRect square = boundingBoxOfTransformedRect(CGRectMake(-blur, -blur, 2 * blur, 2 * blur), linear);
    // The texture of the blurred picture is filtered, which can reach the next texel.
    CGSize reach = CGSizeMake(square.size.width / 2 + 1, square.size.height / 2 + 1);

    CGRect changed = CGRectNull, backdrops = CGRectNull;
    CARendererComparison inside = *comparison;
    inside.update = &changed;
    inside.backdrops = &backdrops;
    inside.bounds = spreadRect(comparison->bounds, reach);
    inside.clip = spreadRect(clip, reach);
    inside.reach.width += reach.width;
    inside.reach.height += reach.height;
    CGRect extent = unfilteredExtentOfLayer(layer, bounds, anchorPoint, NO, toRoot, currentTime, &inside);
    if (perspective && !CGRectIsNull(changed))
        changed = clip;

    addToUpdate(comparison, visiblePart(spreadRect(changed, reach), clip));
    *comparison->backdrops = unionOfRects(*comparison->backdrops, visiblePart(spreadRect(backdrops, reach), clip));
    return visiblePart(spreadRect(extent, reach), clip);
}

// The same with the layer's filters.
static CGRect compositedExtentOfLayer(CALayer *layer, CGRect bounds, CGPoint anchorPoint,
                                      CATransform3D toRoot, CFTimeInterval currentTime,
                                      const CARendererComparison *comparison)
{
    BOOL clips = [layer _clipsContents] && ![layer isKindOfClass: [CATransformLayer class]];
    CGFloat radius = clips && comparison == NULL ? 0 : filterBlurRadius(layer, currentTime);
    if (!(radius > 0))
        return unfilteredExtentOfLayer(layer, bounds, anchorPoint, clips, toRoot, currentTime, comparison);
    if (comparison != NULL)
        return compareFilteredLayer(layer, bounds, anchorPoint, clips, (kShadowBlurExtent + kBlurTexel) * radius,
                                    toRoot, currentTime, comparison);

    CGRect inLayer = unfilteredExtentOfLayer(layer, bounds, anchorPoint, NO, CATransform3DIdentity, currentTime,
                                             NULL);
    if (CGRectIsNull(inLayer))
        return inLayer;
    return boundingBoxOfTransformedRect(
            CGRectInset(inLayer, -kShadowBlurExtent * radius, -kShadowBlurExtent * radius), toRoot);
}

// Where the layer has what casts its shadow, in its own coordinates from the corner of its bounds.
static CGRect silhouetteExtent(CALayer *layer, const CARendererShadow *shadow, CGRect bounds,
                               CGPoint anchorPoint, CFTimeInterval currentTime)
{
    if (shadow->path != NULL)
        return CGRectOffset(CGPathGetBoundingBox(shadow->path), -bounds.origin.x, -bounds.origin.y);
    return compositedExtentOfLayer(layer, bounds, anchorPoint, CATransform3DIdentity, currentTime, NULL);
}

static CGRect shadowExtent(const CARendererShadow *shadow, CGRect silhouette) {
    if (CGRectIsEmpty(silhouette))
        return CGRectNull;
    CGFloat blur = kShadowBlurExtent * MAX(shadow->radius, 0);
    return CGRectOffset(CGRectInset(silhouette, -blur, -blur), shadow->offset.width, shadow->offset.height);
}

// What -_renderLayer: draws for the layer and its sublayers, in the
// coordinates superlayerToRoot maps from. *frame, when not NULL, gets the
// layer's own frame there. With a comparison, the extent is only what shows,
// and each layer that does is compared with the previous frame.
static CGRect drawnExtentOfLayer(CALayer *layer, CATransform3D superlayerToRoot,
                                 CFTimeInterval parentTime, CGRect *frame, const CGRect *parentBounds,
                                 const CARendererComparison *comparison)
{
    // Before the animations and the geometry, so that a change made meanwhile on another thread counts next time
    unsigned long stamp = comparison != NULL ? changeStampOfTree(layer, NO) : 0, stampWithSublayers = 0;
    BOOL hasAnims = [layer _hasAnyAnimations];
    // The size of the picture a blur is made from depends on all the sublayers, and with it how the texture is filtered:
    // a change anywhere can round the pixels everywhere differently.
    BOOL redrawsBlur = comparison != NULL && comparison->captures != nil && [layer.filters count] > 0;
    if (comparison != NULL && (hasAnims || layer.shadowOpacity > 0 || redrawsBlur))
        stampWithSublayers = stamp * 1000003 + changeStampOfTree(layer, YES);
    CFTimeInterval currentTime = [layer _localTimeForParentTime: parentTime];
    CGPoint anchorPoint =
            interpolatePointInLayerKey(layer, @"anchorPoint", hasAnims,
                                       layer.anchorPoint, currentTime);
    CGPoint position =
            interpolatePointInLayerKey(layer, @"position", hasAnims,
                                       layer.position, currentTime);
    CGRect bounds = interpolateRectInLayerKey(layer, @"bounds", hasAnims,
                                              layer.bounds, currentTime);
    if (parentBounds != NULL && backdropFillsSuperlayer(layer))
        fitBackdrop(*parentBounds, anchorPoint, &bounds, &position);
    CATransform3D toRoot = CATransform3DConcat(
            layerToSuperlayer(position, anchorPoint, bounds,
                              interpolateTransformInLayerKey(layer, @"transform", hasAnims,
                                                             layer.transform, currentTime),
                              layer.geometryFlipped),
            superlayerToRoot);
    if (frame != NULL)
        *frame = boundingBoxOfTransformedRect(CGRectMake(0, 0, bounds.size.width, bounds.size.height), toRoot);

    if (layer.hidden)
        return CGRectNull;
    // A transition to an opacity of 0 still shows the old state
    if (interpolateFloatInLayerKey(layer, @"opacity", hasAnims, layer.opacity, currentTime) <= 0 &&
        (comparison == NULL || !drawsAnywhere(layer, toRoot, currentTime)))
        return CGRectNull;

    CGRect extent = compositedExtentOfLayer(layer, bounds, anchorPoint, toRoot, currentTime, comparison);
    BOOL followsSublayers = NO; // the shadow or the blur does
    CARendererShadow shadow;
    // A masking layer's own shadow shows only inside its bounds, where it can change but not add to the extent.
    BOOL clips = [layer _clipsContents];
    if ((!clips || comparison != NULL) && currentShadow(layer, hasAnims, currentTime, &shadow)) {
        CGRect inLayer = shadowExtent(&shadow, silhouetteExtent(layer, &shadow, bounds, anchorPoint, currentTime));
        if (!CGRectIsNull(inLayer)) {
            if (comparison != NULL) {
                CGFloat texel = kBlurTexel * MAX(shadow.radius, 0);
                inLayer = CGRectInset(inLayer, -texel, -texel);
            }
            CGRect inRoot = boundingBoxOfTransformedRect(inLayer, toRoot);
            if (comparison != NULL) {
                // The texture of the shadow is filtered, which can reach the next texel.
                inRoot = visiblePart(CGRectInset(inRoot, -1, -1), comparison->clip);
                if (clips)
                    inRoot = visiblePart(inRoot, boundingBoxOfTransformedRect(
                            CGRectMake(0, 0, bounds.size.width, bounds.size.height), toRoot));
            }
            extent = unionOfRects(extent, inRoot);
        }
        followsSublayers = shadow.path == NULL;
    }
    followsSublayers = followsSublayers || redrawsBlur;
    if (comparison != NULL) {
        CFTimeInterval now = comparison->frameTime;
        double rate = comparison->rate * layer.speed;
        CALayer *mask = layer.mask;
        CFTimeInterval next = nextChangeOfLayer(layer, currentTime, rate, now, NO);
        if (mask != nil && mask != layer)
            next = fmin(next, nextChangeOfTree(mask, currentTime, rate, now, NO));
        if (followsSublayers)
            for (CALayer *child in layer.sublayers)
                next = fmin(next, nextChangeOfTree(child, currentTime, rate, now, NO));
        compareLayer(comparison, layer, extent, followsSublayers ? stampWithSublayers : stamp, next,
                     comparison->rewound && hasAnims);
        if (comparison->captures != nil && !CGRectIsNull(extent)) {
            CARendererTransition transition;
            if ([layer isKindOfClass: [CABackdropLayer class]])
                noteBackdrop(comparison, layer, bounds, toRoot, currentTime);
            // The blurs of a mask, and those of the old state of a transition, are not noted
            if ((mask != nil && mask != layer && treeHasBackdrop(mask)) ||
                (hasAnims && currentTransition(layer, currentTime, &transition)))
                *comparison->everything = YES;
        }
    }
    return extent;
}

// Pixels per unit of the layer's coordinates along each of its axes, at the given point. Without a
// perspective this does not depend on where the layer is.
static BOOL pixelsPerAxisUnit(const GLdouble *m, const CARendererFrameState *frame, CGFloat x, CGFloat y,
                              CGFloat scale[2])
{
    GLdouble mvp[16], at[4];
    mat4Multiply(mvp, frame->projection, m);
    for (int i = 0; i < 4; i++)
        at[i] = mvp[i] * x + mvp[4 + i] * y + mvp[12 + i];
    if (!(at[3] > 0))
        return NO;
    for (int axis = 0; axis < 2; axis++) {
        const GLdouble *unit = &mvp[4 * axis];
        GLdouble dx = (unit[0] - unit[3] * at[0] / at[3]) / at[3] * frame->viewport[2] / 2;
        GLdouble dy = (unit[1] - unit[3] * at[1] / at[3]) / at[3] * frame->viewport[3] / 2;
        scale[axis] = hypot(dx, dy);
    }
    return scale[0] > 0 && scale[1] > 0 && isfinite(scale[0]) && isfinite(scale[1]);
}

// The texture a shadow is made in. It covers whole pixels of the layer's own coordinates, scaled to the
// size they have on the drawable, so that a transform of the layer applies to the blurred shadow.
typedef struct {
    CGFloat scale[2];   // pixels per unit of the layer's coordinates
    CGFloat sigma[2];   // of the blur, in texels
    GLint origin[2];    // the corner, in pixels from the corner of the layer's bounds
    GLint size[2];      // in pixels
    GLint level;        // a texel is 1 << level pixels wide and high
    CGSize shapeSize;   // the size of the smaller rectangle, zero for the layer's own
} CARendererShadowRaster;

// Where a shadow made for a smaller rectangle is stretched: along each axis the texels from middle on
// stand for stretch further ones, all alike.
typedef struct {
    GLint middle[2];
    GLint stretch[2];
} CARendererShadowSlice;

static BOOL shadowRasterMatchesEntry(const CARendererShadowRaster *raster,
                                     CARendererShadowCacheEntry *entry) {
    return raster->scale[0] == entry->_scale[0] && raster->scale[1] == entry->_scale[1] &&
           raster->sigma[0] == entry->_sigma[0] && raster->sigma[1] == entry->_sigma[1] &&
           raster->origin[0] == entry->_origin[0] && raster->origin[1] == entry->_origin[1] &&
           raster->size[0] == entry->_size[0] && raster->size[1] == entry->_size[1] &&
           raster->level == entry->_level;
}

static NSUInteger shadowTextureBytes(const CARendererShadowRaster *raster) {
    uint64_t pixels = (uint64_t) raster->size[0] * (uint64_t) raster->size[1];
    uint64_t bytes = pixels > UINT64_MAX / 16 ? UINT64_MAX : pixels * 16 / 3;

    return bytes > NSUIntegerMax ? NSUIntegerMax : (NSUInteger) bytes;
}

static BOOL shadowPathsEqual(CGPathRef a, CGPathRef b) {
    return a == b || (a != NULL && b != NULL && CGPathEqualToPath(a, b));
}

static const NSUInteger kShadowCacheLimit = 64 * 1024 * 1024;
static const uint64_t kShadowCacheUnusedFrames = 60;
static const uint64_t kShadowShapeUnusedFrames = 4;

// A strong blur is made from a halved silhouette: it leaves no detail that needs more than this.
static const CGFloat kShadowMaximumSigma = 8;

static BOOL shadowRaster(const CARendererShadow *shadow, CGRect silhouette, const CGFloat scale[2],
                         const CARendererFrameState *frame, CARendererShadowRaster *raster)
{
    // A silhouette far larger than the drawable is made at a lower resolution.
    GLint maximumSize;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maximumSize);
    const double maximumArea = MAX(2.0 * frame->viewport[2] * frame->viewport[3], 4e6);
    const CGFloat edges[2][2] = {{CGRectGetMinX(silhouette), CGRectGetMaxX(silhouette)},
                                 {CGRectGetMinY(silhouette), CGRectGetMaxY(silhouette)}};
    raster->scale[0] = scale[0];
    raster->scale[1] = scale[1];
    for (;; raster->scale[0] /= 2, raster->scale[1] /= 2) {
        double size[2], origin[2];

        for (int i = 0; i < 2; i++)
            raster->sigma[i] = MAX(shadow->radius, 0) * raster->scale[i];
        for (raster->level = 0; MIN(raster->sigma[0], raster->sigma[1]) > kShadowMaximumSigma; raster->level++) {
            raster->sigma[0] /= 2;
            raster->sigma[1] /= 2;
        }
        double texel = ldexp(1, raster->level);
        for (int i = 0; i < 2; i++) {
            // One more texel is transparent, for the filter that draws the texture.
            double margin = ceil(kShadowBlurExtent * raster->sigma[i]) + 1;
            origin[i] = floor(edges[i][0] * raster->scale[i] / texel) - margin;
            size[i] = (ceil(edges[i][1] * raster->scale[i] / texel) + margin - origin[i]) * texel;
            origin[i] *= texel;
        }
        if (!isfinite(size[0] * size[1]) || MAX(fabs(origin[0]), fabs(origin[1])) > INT_MAX)
            return NO;
        if (MAX(size[0], size[1]) <= maximumSize && size[0] * size[1] <= maximumArea) {
            for (int i = 0; i < 2; i++) {
                raster->origin[i] = origin[i];
                raster->size[i] = size[i];
            }
            return YES;
        }
    }
}

// Everything the texture of a shadow depends on when what casts it is a rectangle, rounded or not,
// drawn from the layer's background and border alone.
typedef struct {
    CGSize size;
    CGFloat cornerRadius, backgroundAlpha, borderWidth, borderAlpha, shadowRadius;
    CARendererShadowRaster raster;
    uint32_t corners;
    uint32_t continuous;
} CARendererShadowShape;

// The alpha a colour is drawn with: negative for a colour whose alpha does not say what it covers.
static CGFloat shadowColorAlpha(CGColorRef color) {
    if (color == NULL)
        return 0;
    CGColorSpaceModel model = CGColorSpaceGetModel(CGColorGetColorSpace(color));
    return model == kCGColorSpaceModelRGB || model == kCGColorSpaceModelMonochrome ? CGColorGetAlpha(color) : -1;
}

// Away from the corners and the ends a blurred rectangle does not change along its sides, so the
// picture of a smaller one, stretched there, is its picture. Makes the raster that of the smallest
// rectangle with the same corners and the same place against the texels. corner is how far the
// corners and the border reach from a side, in the layer's units.
static void sliceShadow(CGSize size, CGFloat corner, CARendererShadowRaster *raster, CARendererShadowSlice *slice) {
    const CGFloat texel = ldexp(1, raster->level);
    for (int i = 0; i < 2; i++) {
        CGFloat length = (i == 0 ? size.width : size.height) * raster->scale[i] / texel;
        GLint reach = (GLint) ceil(corner * raster->scale[i] / texel) + 1 +
                      (GLint) ceil(kShadowBlurExtent * raster->sigma[i]);
        CGFloat stretch = floor(length - (2 * reach + 4));
        if (!(stretch >= 4 && stretch < 1e9))
            continue;
        slice->stretch[i] = stretch;
        slice->middle[i] = -raster->origin[i] / (GLint) texel + reach + 1;
        raster->size[i] -= slice->stretch[i] * (GLint) texel;
        // rounded, so that rectangles that differ only in how often the middle repeats are one
        CGFloat pixels = round((length - stretch) * texel * 4096) / 4096;
        if (i == 0)
            raster->shapeSize.width = pixels / raster->scale[0];
        else
            raster->shapeSize.height = pixels / raster->scale[1];
    }
    if (slice->stretch[0] != 0 || slice->stretch[1] != 0) {
        if (slice->stretch[0] == 0)
            raster->shapeSize.width = size.width;
        if (slice->stretch[1] == 0)
            raster->shapeSize.height = size.height;
    }
}

// Draws the bound shadow texture where the raster has it, moved by offset: in one piece, or with
// the middle of a sliced one stretched.
static void drawShadowTexture(const CARendererShadowRaster *raster, const CARendererShadowSlice *slice,
                              CGSize offset)
{
    const CGFloat texel = ldexp(1, raster->level);
    // along each axis: where the pieces begin and end, in texels of the whole shadow and of the texture
    CGFloat at[2][3][4];
    int pieces[2];
    for (int i = 0; i < 2; i++) {
        CGFloat made = raster->size[i] >> raster->level, whole = made + slice->stretch[i];
        CGFloat middle = slice->middle[i], stretch = slice->stretch[i];
        if (stretch == 0) {
            pieces[i] = 1;
            memcpy(at[i][0], (const CGFloat[4]){0, whole, 0, 1}, sizeof(at[i][0]));
            continue;
        }
        pieces[i] = 3;
        memcpy(at[i][0], (const CGFloat[4]){0, middle, 0, middle / made}, sizeof(at[i][0]));
        memcpy(at[i][1], (const CGFloat[4]){middle, middle + stretch, (middle + 0.5) / made, (middle + 0.5) / made},
               sizeof(at[i][1]));
        memcpy(at[i][2], (const CGFloat[4]){middle + stretch, whole, middle / made, 1}, sizeof(at[i][2]));
    }
    for (int y = 0; y < pieces[1]; y++) {
        for (int x = 0; x < pieces[0]; x++) {
            const CGFloat *h = at[0][x], *v = at[1][y];
            CGFloat left = (raster->origin[0] + h[0] * texel) / raster->scale[0] + offset.width;
            CGFloat right = (raster->origin[0] + h[1] * texel) / raster->scale[0] + offset.width;
            CGFloat bottom = (raster->origin[1] + v[0] * texel) / raster->scale[1] + offset.height;
            CGFloat top = (raster->origin[1] + v[1] * texel) / raster->scale[1] + offset.height;
            const GLfloat vertices[] = { left, bottom, right, bottom, left, top, right, top };
            const GLfloat coordinates[] = { h[2], v[2], h[3], v[2], h[2], v[3], h[3], v[3] };
            glVertexPointer(2, GL_FLOAT, 0, vertices);
            glTexCoordPointer(2, GL_FLOAT, 0, coordinates);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }
    }
}

// The key of the layer's shape, or nil for a shadow that depends on more than that. The raster is
// made that of the smaller rectangle the shadow can be made from, as slice then tells.
static NSData *shadowShape(CALayer *layer, const CARendererShadow *shadow, CGRect bounds,
                           CFTimeInterval currentTime, CARendererShadowRaster *raster,
                           CARendererShadowSlice *slice)
{
    // Only a plain CALayer draws nothing but what is compared here.
    if (shadow->path != NULL || ![layer _canCacheRendererShadow] || [[layer sublayers] count] != 0 ||
        layer.mask != nil || [layer _clipsContents] || [[layer filters] count] != 0 ||
        [[layer backgroundFilters] count] != 0 || [layer compositingFilter] != nil)
        return nil;
    CGRect contentsRect = CGRectMake(0, 0, bounds.size.width, bounds.size.height);
    if ([layer _contentsForRendering: &contentsRect] != nil)
        return nil;

    BOOL hasAnims = [layer _hasAnyAnimations];
    CARendererShadowShape shape;
    memset(&shape, 0, sizeof(shape));
    shape.size = bounds.size;
    shape.cornerRadius = interpolateFloatInLayerKey(layer, @"cornerRadius", hasAnims,
                                                    [layer _renderedCornerRadius], currentTime);
    shape.borderWidth = interpolateFloatInLayerKey(layer, @"borderWidth", hasAnims,
                                                   layer.borderWidth, currentTime);
    shape.backgroundAlpha = shadowColorAlpha(interpolateColorInLayerKey(layer, @"backgroundColor", hasAnims,
                                                                        layer.backgroundColor, currentTime));
    shape.borderAlpha = shape.borderWidth > 0
            ? shadowColorAlpha(interpolateColorInLayerKey(layer, @"borderColor", hasAnims,
                                                          layer.borderColor, currentTime))
            : 0;
    if (shape.backgroundAlpha < 0 || shape.borderAlpha < 0)
        return nil;
    if (shape.cornerRadius > 0) {
        shape.corners = layer.maskedCorners;
        shape.continuous = hasContinuousCorners(layer);
    }
    CGFloat corner = shape.corners != 0 ? cornerExtent(shape.cornerRadius, bounds.size, shape.continuous) : 0;
    CARendererShadowRaster smaller = *raster;
    CARendererShadowSlice pieces = *slice;
    sliceShadow(bounds.size, MAX(corner, shape.borderWidth), &smaller, &pieces);
    // Corners are limited by the sides: only when the smaller rectangle has the same ones.
    if (!CGSizeEqualToSize(smaller.shapeSize, CGSizeZero) &&
        (shape.corners == 0 || cornerExtent(shape.cornerRadius, smaller.shapeSize, shape.continuous) == corner)) {
        *raster = smaller;
        *slice = pieces;
        shape.size = smaller.shapeSize;
    }
    shape.shadowRadius = shadow->radius;
    for (int i = 0; i < 2; i++) {
        shape.raster.scale[i] = raster->scale[i];
        shape.raster.sigma[i] = raster->sigma[i];
        shape.raster.origin[i] = raster->origin[i];
        shape.raster.size[i] = raster->size[i];
    }
    shape.raster.level = raster->level;
    return [NSData dataWithBytes: &shape length: sizeof(shape)];
}

static CALayer *newLayerOfShape(NSData *data) {
    const CARendererShadowShape *shape = [data bytes];
    return [[CARendererShapeLayer alloc] initWithSize: shape->size
                                         cornerRadius: shape->cornerRadius
                                              corners: shape->corners
                                           continuous: shape->continuous
                                      backgroundAlpha: shape->backgroundAlpha
                                          borderWidth: shape->borderWidth
                                          borderAlpha: shape->borderAlpha];
}

// Fills the path (nonzero winding, as documented for shadowPath) into the bound texture, one texel for
// each of the raster's.
static BOOL texImage2DShadowPath(CGPathRef path, CGPoint boundsOrigin, const CARendererShadowRaster *raster) {
    GLint width = raster->size[0] >> raster->level, height = raster->size[1] >> raster->level;
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, width, NULL,
                                                 (CGBitmapInfo) kCGImageAlphaOnly);
    if (context == NULL)
        return NO;
    // The first row in memory is the top of a bitmap and the bottom of a texture.
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, ldexp(1, -raster->level), -ldexp(1, -raster->level));
    CGContextTranslateCTM(context, -raster->origin[0], -raster->origin[1]);
    CGContextScaleCTM(context, raster->scale[0], raster->scale[1]);
    CGContextTranslateCTM(context, -boundsOrigin.x, -boundsOrigin.y);
    CGContextAddPath(context, path);
    CGContextFillPath(context);
    texImage2DClient(GL_ALPHA8, width, height, GL_ALPHA, GL_UNSIGNED_BYTE, width,
                     CGBitmapContextGetData(context));
    CGContextRelease(context);
    return YES;
}

// Leaves the bound texture, which has the raster's pixels, with a base level of the raster's texels.
static void reduceToTexels(const CARendererShadowRaster *raster) {
    if (raster->level > 0) {
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, raster->level);
        glGenerateMipmap(GL_TEXTURE_2D);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, raster->level);
    }
}

// Draws the layer and its sublayers into the bound texture, in the raster's pixels. Its alpha is
// the silhouette.
- (BOOL) _drawSilhouetteOfLayer: (CALayer *) layer
                  isFilterInput: (BOOL) isFilterInput
                         raster: (const CARendererShadowRaster *) raster
                        texture: (GLuint) texture
                  parentFlipped: (BOOL) parentFlipped
                         atTime: (CFTimeInterval) currentTime
                      allocated: (BOOL) allocated
{
    glBindTexture(GL_TEXTURE_2D, texture);
    if (!allocated)
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, raster->size[0], raster->size[1], 0, GL_RGBA,
                     GL_UNSIGNED_BYTE, NULL);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
        return NO;
    // The contents of a layer without a texture of its own go into the bound one.
    glBindTexture(GL_TEXTURE_2D, 0);
    glViewport(0, 0, raster->size[0], raster->size[1]);
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);

    CARendererFrameState frame = {
        .projection = {2 * raster->scale[0] / raster->size[0], 0, 0, 0,
                       0, 2 * raster->scale[1] / raster->size[1], 0, 0,
                       0, 0, 0, 0,
                       -2.0 * raster->origin[0] / raster->size[0] - 1,
                       -2.0 * raster->origin[1] / raster->size[1] - 1, 0, 1},
        .viewport = {0, 0, raster->size[0], raster->size[1]},
        .silhouette = layer,
        .isFilterInput = isFilterInput,
    };
    CARendererClip clip = {NO, {0, 0, 0, 0}, 0, 0};
    GLdouble identity[16];

    glGetIntegerv(GL_MAX_CLIP_PLANES, &clip.maxPlanes);
    mat4Identity(identity);
    glMatrixMode(GL_PROJECTION);
    glLoadMatrixd(frame.projection);
    glMatrixMode(GL_MODELVIEW);
    [self _renderLayerNow: layer
              currentTime: currentTime
            parentOpacity: 1
            parentFlipped: parentFlipped
             parentMatrix: identity
                    frame: &frame
                     clip: &clip];

    glBindTexture(GL_TEXTURE_2D, texture);
    return YES;
}

// A texture of the renderer's that making a shadow draws into, with room for width by height texels.
- (GLuint) _shadowScratch: (int) which width: (GLint) width height: (GLint) height {
    GLuint *texture = &NS_EXTRA(CARenderer, self)->_shadowScratch[which];
    int *size = NS_EXTRA(CARenderer, self)->_shadowScratchSize[which];
    if (*texture == 0)
        glGenTextures(1, texture);
    configureBackdropTexture(*texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, 0);
    if (size[0] != width || size[1] != height) {
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        size[0] = width;
        size[1] = height;
    }
    return *texture;
}

// Blurs source along x into between, and that along y into target, which is given storage unless
// it has it.
- (BOOL) _blurShadow: (const CARendererShadowRaster *) raster
              source: (GLuint) source
             between: (GLuint) between
              target: (GLuint) target
           allocated: (BOOL) allocated
              format: (GLenum) format
{
    GLuint program = [self _backdropBlurProgram];
    GLint width = raster->size[0] >> raster->level, height = raster->size[1] >> raster->level;
    if (program == 0)
        return NO;

    glDisable(GL_BLEND);
    glDisable(GL_ALPHA_TEST);
    glEnableClientState(GL_TEXTURE_COORD_ARRAY);
    glViewport(0, 0, width, height);
    glUseProgram(program);
    glUniform1i(glGetUniformLocation(program, "backdrop"), 0);
    for (int i = 0; i < 2; i++) {
        GLuint to = i == 0 ? between : target;
        if (i == 1) {
            glBindTexture(GL_TEXTURE_2D, target);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, 0);
            if (!allocated)
                glTexImage2D(GL_TEXTURE_2D, 0, format, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        }
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, to, 0);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
            return NO;
        glBindTexture(GL_TEXTURE_2D, i == 0 ? source : between);
        glUniform1f(glGetUniformLocation(program, "sigma"), raster->sigma[i]);
        glUniform1i(glGetUniformLocation(program, "samples"), (GLint) ceil(kShadowBlurExtent * raster->sigma[i]));
        glUniform2f(glGetUniformLocation(program, "pixelStep"), i == 0 ? 1.0f / width : 0, i == 0 ? 0 : 1.0f / height);
        drawBackdropQuad(CGRectMake(-1, -1, 2, 2), CGRectMake(0, 0, 1, 1));
    }
    return YES;
}

// The blur of a filter mixes light, not the encoded values: these change premultiplied sRGB values into
// linear ones, and those back.
static const char kFilterVertexShader[] =
        "#version 120\n"
        "uniform bool windowCoordinates;\n"
        "varying vec2 uv;\n"
        "void main() {\n"
        "    uv = gl_MultiTexCoord0.xy;\n"
        "    if (windowCoordinates) {\n"
        "        gl_Position = gl_Vertex;\n"
        "        gl_ClipVertex = gl_ProjectionMatrixInverse * gl_Vertex;\n"
        "    } else {\n"
        "        gl_ClipVertex = gl_ModelViewMatrix * gl_Vertex;\n"
        "        gl_Position = ftransform();\n"
        "    }\n"
        "}\n";

static const char kFilterFragmentShader[] =
        "#version 120\n"
        "uniform sampler2D content;\n"
        "uniform bool encode;\n"
        "uniform float opacity;\n"
        "varying vec2 uv;\n"
        "void main() {\n"
        "    vec4 color = texture2D(content, uv);\n"
        "    vec3 c = color.a > 0.0 ? clamp(color.rgb / color.a, 0.0, 1.0) : vec3(0.0);\n"
        "    if (encode)\n"
        "        c = mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));\n"
        "    else\n"
        "        c = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));\n"
        "    gl_FragColor = vec4(c, 1.0) * color.a * opacity;\n"
        "}\n";

- (GLuint) _filterProgram {
    if (NS_EXTRA(CARenderer, self)->_filterProgram == 0 && !NS_EXTRA(CARenderer, self)->_filterUnavailable) {
        GLuint program = linkShaders(kFilterVertexShader, kFilterFragmentShader);
        NS_EXTRA(CARenderer, self)->_filterProgram = program;
        NS_EXTRA(CARenderer, self)->_filterUnavailable = program == 0;
    }
    return NS_EXTRA(CARenderer, self)->_filterProgram;
}

// Draws the texture over the rectangle of the current coordinates.
- (void) _convertTexture: (GLuint) texture encode: (BOOL) encode opacity: (CGFloat) opacity rect: (CGRect) rect {
    GLuint program = [self _filterProgram];
    glUseProgram(program);
    glUniform1i(glGetUniformLocation(program, "content"), 0);
    glUniform1i(glGetUniformLocation(program, "encode"), encode);
    glUniform1f(glGetUniformLocation(program, "opacity"), opacity);
    glEnableClientState(GL_TEXTURE_COORD_ARRAY);
    glBindTexture(GL_TEXTURE_2D, texture);
    drawBackdropQuad(rect, CGRectMake(0, 0, 1, 1));
    glDisableClientState(GL_TEXTURE_COORD_ARRAY);
    glUseProgram(0);
}

// Makes the linear values of the drawn layer in `linear`, with the raster's texels.
- (BOOL) _linearize: (GLuint) drawn into: (GLuint) linear raster: (const CARendererShadowRaster *) raster
           allocated: (BOOL) allocated {
    glBindTexture(GL_TEXTURE_2D, linear);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, 0);
    if (!allocated)
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA16F_ARB, raster->size[0], raster->size[1], 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, linear, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
        return NO;
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glDisable(GL_BLEND);
    glDisable(GL_ALPHA_TEST);
    [self _convertTexture: drawn encode: NO opacity: 1 rect: CGRectMake(-1, -1, 2, 2)];
    glBindTexture(GL_TEXTURE_2D, linear);
    reduceToTexels(raster);
    return YES;
}

// Makes the blurred silhouette in the texture, whose alpha is what a shadow has of its colour.
// allocated says that the texture already has storage of the size the result needs. For a filter,
// the texture gets the linear values of the blurred layer.
- (BOOL) _makeShadow: (const CARendererShadow *) shadow
             ofLayer: (CALayer *) layer
           forFilter: (BOOL) forFilter
              bounds: (CGRect) bounds
       parentFlipped: (BOOL) parentFlipped
              atTime: (CFTimeInterval) currentTime
              raster: (const CARendererShadowRaster *) raster
             texture: (GLuint) texture
           allocated: (BOOL) allocated
               frame: (CARendererFrameState *) frame
                clip: (const CARendererClip *) clip
{
    GLint drawFramebuffer, readFramebuffer;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &drawFramebuffer);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &readFramebuffer);
    glPushAttrib(GL_ENABLE_BIT | GL_SCISSOR_BIT | GL_VIEWPORT_BIT | GL_COLOR_BUFFER_BIT | GL_TRANSFORM_BIT);
    glPushClientAttrib(GL_CLIENT_VERTEX_ARRAY_BIT);
    glDisable(GL_SCISSOR_TEST);
    for (GLint i = 0; i < clip->planes; i++)
        glDisable(GL_CLIP_PLANE0 + i);

    // A shadow of a sublayer is made while the silhouette it is part of is being drawn: it
    // cannot use what that one is drawn with.
    BOOL nested = NS_EXTRA(CARenderer, self)->_makingShadow;
    BOOL blurred = shadow->radius > 0;
    GLuint framebuffer, own[2] = {0, 0};
    if (nested) {
        glGenFramebuffers(1, &framebuffer);
    } else {
        if (NS_EXTRA(CARenderer, self)->_shadowFramebuffer == 0)
            glGenFramebuffers(1, &NS_EXTRA(CARenderer, self)->_shadowFramebuffer);
        framebuffer = NS_EXTRA(CARenderer, self)->_shadowFramebuffer;
        NS_EXTRA(CARenderer, self)->_makingShadow = YES;
        NS_EXTRA(CARenderer, self)->_shadowScratchFrame = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
    }
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    configureBackdropTexture(texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_BASE_LEVEL, 0);

    // A blurred silhouette is drawn beside the result, at full resolution.
    GLuint silhouette = texture, between = 0;
    BOOL ownTextures = nested || forFilter;
    if (blurred && shadow->path == NULL) {
        if (ownTextures) {
            glGenTextures(1, &own[0]);
            configureBackdropTexture(own[0]);
            silhouette = own[0];
        } else {
            silhouette = [self _shadowScratch: 0 width: raster->size[0] height: raster->size[1]];
        }
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, 1000);
    }

    BOOL made;
    if (shadow->path != NULL)
        made = texImage2DShadowPath(shadow->path, bounds.origin, raster);
    else {
        made = [self _drawSilhouetteOfLayer: layer isFilterInput: forFilter raster: raster texture: silhouette
                              parentFlipped: parentFlipped atTime: currentTime
                                  allocated: blurred ? !ownTextures : allocated];
        // A filter's input is reduced after it is made linear.
        if (made && forFilter)
            made = [self _linearize: silhouette into: texture raster: raster allocated: NO];
        else if (made)
            reduceToTexels(raster);
    }
    if (made && blurred) {
        GLint width = raster->size[0] >> raster->level, height = raster->size[1] >> raster->level;
        GLenum format = forFilter ? GL_RGBA16F_ARB : GL_RGBA8;
        if (ownTextures) {
            glGenTextures(1, &own[1]);
            configureBackdropTexture(own[1]);
            glTexImage2D(GL_TEXTURE_2D, 0, format, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
            between = own[1];
        } else {
            between = [self _shadowScratch: 1 width: width height: height];
        }
        // the upload of a path has given the result its storage
        made = [self _blurShadow: raster source: forFilter ? texture : silhouette between: between
                          target: texture allocated: allocated || shadow->path != NULL format: format];
    }

    glUseProgram(0);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawFramebuffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, readFramebuffer);
    glDeleteTextures(2, own);
    if (nested) {
        glDeleteFramebuffers(1, &framebuffer);
    } else {
        NS_EXTRA(CARenderer, self)->_makingShadow = NO;
    }
    glPopClientAttrib();
    glPopAttrib();
    glMatrixMode(GL_PROJECTION);
    glLoadMatrixd(frame->projection);
    glMatrixMode(GL_MODELVIEW);
    frame->modelviewValid = NO;
    return made;
}

- (CARendererShadowCacheEntry *) _findShadow: (const CARendererShadow *) shadow
                                       layer: (CALayer *) layer
                                      bounds: (CGRect) bounds
                               parentFlipped: (BOOL) parentFlipped
                                      raster: (const CARendererShadowRaster *) raster
{
    uint32_t identity = [layer _shadowIdentity];
    NSMutableArray *cache = NS_EXTRA(CARenderer, self)->_shadowCache;

    if (identity == 0)
        return nil;
    for (NSUInteger i = 0; i < [cache count]; i++) {
        CARendererShadowCacheEntry *entry = [cache objectAtIndex: i];
        if (entry->_shape != nil || entry->_identity != identity)
            continue;
        // A shadow with a path depends on nothing in the layer tree.
        if (shadowPathsEqual(entry->_path, shadow->path) &&
            (shadow->path != NULL || shadowLayerStateMatches(layer, entry->_state)) && entry->_radius == shadow->radius &&
            entry->_parentFlipped == parentFlipped &&
            CGPointEqualToPoint(entry->_boundsOrigin, bounds.origin) &&
            shadowRasterMatchesEntry(raster, entry)) {
            entry->_lastUse = ++NS_EXTRA(CARenderer, self)->_shadowCacheUse;
            entry->_lastFrame = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
            return entry;
        }
        // Its texture is likely the size of the one to be made.
        [self _setSpareShadowTexture: entry->_texture width: entry->_size[0] >> entry->_level
                              height: entry->_size[1] >> entry->_level];
        entry->_texture = 0;
        [self _removeShadowCacheEntryAtIndex: i];
        return nil;
    }
    return nil;
}

- (CARendererShadowCacheEntry *) _findShadowOfShape: (NSData *) shape {
    for (CARendererShadowCacheEntry *entry in NS_EXTRA(CARenderer, self)->_shadowCache) {
        if ([entry->_shape isEqualToData: shape]) {
            entry->_lastUse = ++NS_EXTRA(CARenderer, self)->_shadowCacheUse;
            entry->_lastFrame = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
            return entry;
        }
    }
    return nil;
}

- (NSMutableData *) _newShadowStateForLayer: (CALayer *) layer
                                shadowHasPath: (BOOL) shadowHasPath
{
    NSMutableData *state = [[NSMutableData alloc] init];

    if (!shadowHasPath && !appendShadowLayerState(layer, YES, state)) {
        [state release];
        return nil;
    }
    return state;
}

- (CARendererShadowCacheEntry *) _keepShadowTexture: (GLuint) texture
                                                state: (NSMutableData *) state
                                               shadow: (const CARendererShadow *) shadow
                                                layer: (CALayer *) layer
                                               bounds: (CGRect) bounds
                                        parentFlipped: (BOOL) parentFlipped
                                               raster: (const CARendererShadowRaster *) raster
{
    NSUInteger bytes = shadowTextureBytes(raster);
    NSMutableArray *cache = NS_EXTRA(CARenderer, self)->_shadowCache;

    if (bytes > kShadowCacheLimit)
        return nil;
    while (NS_EXTRA(CARenderer, self)->_shadowCacheBytes > kShadowCacheLimit - bytes) {
        NSUInteger oldest = 0;
        for (NSUInteger i = 1; i < [cache count]; i++) {
            CARendererShadowCacheEntry *a = [cache objectAtIndex: i];
            CARendererShadowCacheEntry *b = [cache objectAtIndex: oldest];
            if (a->_lastUse < b->_lastUse)
                oldest = i;
        }
        [self _removeShadowCacheEntryAtIndex: oldest];
    }
    if (![self _retainShadowCacheContext])
        return nil;

    CARendererShadowCacheEntry *entry = [[CARendererShadowCacheEntry alloc] init];
    entry->_identity = [layer _shadowIdentity];
    entry->_texture = texture;
    entry->_bytes = bytes;
    entry->_state = [state retain];
    entry->_path = shadow->path != NULL ? CGPathCreateCopy(shadow->path) : NULL;
    entry->_radius = shadow->radius;
    entry->_parentFlipped = parentFlipped;
    entry->_boundsOrigin = bounds.origin;
    for (int i = 0; i < 2; i++) {
        entry->_scale[i] = raster->scale[i];
        entry->_sigma[i] = raster->sigma[i];
        entry->_origin[i] = raster->origin[i];
        entry->_size[i] = raster->size[i];
    }
    entry->_level = raster->level;
    entry->_lastUse = ++NS_EXTRA(CARenderer, self)->_shadowCacheUse;
    entry->_lastFrame = NS_EXTRA(CARenderer, self)->_shadowCacheFrame;
    [cache addObject: entry];
    [entry release];
    NS_EXTRA(CARenderer, self)->_shadowCacheBytes += bytes;
    return [cache lastObject];
}

// Whether some of the rectangle can show.
static BOOL rasterIsVisible(CGRect extent, const GLdouble *matrix, CARendererFrameState *frame,
                            const CARendererClip *clip)
{
    GLdouble corner[16], minMax[4];
    memcpy(corner, matrix, sizeof(corner));
    mat4Translate(corner, extent.origin.x, extent.origin.y, 0.0);
    return !computeBoundsWindowBox(corner, frame, extent.size.width, extent.size.height, minMax, NULL) ||
           windowBoxIntersectsClip(minMax, clip, frame->viewport);
}

// The raster of the shadow in the layer's own coordinates.
static CGRect rasterRect(const CARendererShadowRaster *raster) {
    return CGRectMake(raster->origin[0] / raster->scale[0], raster->origin[1] / raster->scale[1],
                      raster->size[0] / raster->scale[0], raster->size[1] / raster->scale[1]);
}

// Draws the shadow of a layer; the layer itself is drawn over it.
- (void) _drawShadow: (const CARendererShadow *) shadow
             ofLayer: (CALayer *) layer
              bounds: (CGRect) bounds
         anchorPoint: (CGPoint) anchorPoint
             opacity: (CGFloat) opacity
       parentFlipped: (BOOL) parentFlipped
              atTime: (CFTimeInterval) currentTime
              matrix: (const GLdouble *) matrix
               frame: (CARendererFrameState *) frame
                clip: (const CARendererClip *) clip
{
    CGRect silhouette = silhouetteExtent(layer, shadow, bounds, anchorPoint, currentTime);
    CGRect extent = shadowExtent(shadow, silhouette);
    if (CGRectIsNull(extent))
        return;

    // Nothing is made for a shadow that does not show.
    if (!rasterIsVisible(extent, matrix, frame, clip))
        return;

    CGFloat scale[2];
    CARendererShadowRaster raster;
    memset(&raster, 0, sizeof(raster));
    if (!pixelsPerAxisUnit(matrix, frame, CGRectGetMidX(silhouette), CGRectGetMidY(silhouette), scale) ||
        !shadowRaster(shadow, silhouette, scale, frame, &raster))
        return;

    // Layers of one shape share their texture, whatever else about them changes.
    CARendererShadowSlice slice = {{0, 0}, {0, 0}};
    NSData *shape = shadowShape(layer, shadow, bounds, currentTime, &raster, &slice);
    CARendererShadowCacheEntry *entry =
            shape != nil ? [self _findShadowOfShape: shape]
                         : [self _findShadow: shadow layer: layer bounds: bounds
                               parentFlipped: parentFlipped raster: &raster];
    GLuint texture = entry != nil ? entry->_texture : 0;
    BOOL made = entry != nil;
    if (entry != nil) {
        // Match the matrix/program state left by -_makeShadow: so cache hits and
        // misses are indistinguishable to the rest of the traversal.
        glUseProgram(0);
        glMatrixMode(GL_PROJECTION);
        glLoadMatrixd(frame->projection);
        glMatrixMode(GL_MODELVIEW);
        frame->modelviewValid = NO;
    } else {
        NSMutableData *state = shape != nil ? nil : [self _newShadowStateForLayer: layer
                                                                   shadowHasPath: shadow->path != NULL];
        BOOL allocated = NS_EXTRA(CARenderer, self)->_shadowSpare != 0 &&
                         NS_EXTRA(CARenderer, self)->_shadowSpareSize[0] == raster.size[0] >> raster.level &&
                         NS_EXTRA(CARenderer, self)->_shadowSpareSize[1] == raster.size[1] >> raster.level;
        if (allocated) {
            texture = NS_EXTRA(CARenderer, self)->_shadowSpare;
            NS_EXTRA(CARenderer, self)->_shadowSpare = 0;
        } else {
            glGenTextures(1, &texture);
        }
        CALayer *drawn = shape != nil ? newLayerOfShape(shape) : [layer retain];
        // the context what is made here is deleted in
        made = [self _retainShadowCacheContext] &&
               [self _makeShadow: shadow ofLayer: drawn forFilter: NO bounds: bounds parentFlipped: parentFlipped
                          atTime: currentTime raster: &raster texture: texture allocated: allocated
                           frame: frame clip: clip];
        [drawn release];
        if (made && (state != nil || shape != nil)) {
            entry = [self _keepShadowTexture: texture state: state shadow: shadow layer: layer
                                      bounds: bounds parentFlipped: parentFlipped raster: &raster];
            if (entry != nil && shape != nil) {
                entry->_identity = 0;
                entry->_shape = [shape retain];
            }
        }
        [state release];
    }

    if (made &&
        setPremultipliedColor(shadow->color, MIN(shadow->opacity, 1) * opacity)) {
        ensureModelviewLoaded(frame, matrix);
        glEnable(GL_TEXTURE_2D);
        glEnableClientState(GL_TEXTURE_COORD_ARRAY);
        glBindTexture(GL_TEXTURE_2D, texture);
        scaleColorByTextureAlpha();
        drawShadowTexture(&raster, &slice, shadow->offset);
        glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
        glDisableClientState(GL_TEXTURE_COORD_ARRAY);
        glDisable(GL_TEXTURE_2D);
    }
    glBindTexture(GL_TEXTURE_2D, 0);
    if (entry == nil) {
        if (made)
            [self _setSpareShadowTexture: texture width: raster.size[0] >> raster.level
                                  height: raster.size[1] >> raster.level];
        else
            glDeleteTextures(1, &texture);
    }
}

- (BOOL) _drawWindowFilteredLayer: (CALayer *) layer radius: (CGFloat) radius
                        opacity: (CGFloat) opacity parentFlipped: (BOOL) flipped
                         atTime: (CFTimeInterval) time matrix: (const GLdouble *) matrix
                          frame: (CARendererFrameState *) frame clip: (const CARendererClip *) clip {
    CARendererOffscreen input;
    CARendererClip whole = {NO, {0, 0, 0, 0}, 0, clip->maxPlanes};
    glPushAttrib(GL_ENABLE_BIT | GL_SCISSOR_BIT | GL_COLOR_BUFFER_BIT | GL_VIEWPORT_BIT);
    glPushClientAttrib(GL_CLIENT_VERTEX_ARRAY_BIT);
    GLint program, unit, texture;
    glGetIntegerv(GL_CURRENT_PROGRAM, &program);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &unit);
    glActiveTexture(GL_TEXTURE0);
    glClientActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);

    BOOL made = NO;
    if (![self _beginBackdropGroup: &input frame: frame clip: &whole box: NULL]) {
        glPopAttrib();
        goto restore;
    }
    for (GLint i = 0; i < clip->planes; i++)
        glDisable(GL_CLIP_PLANE0 + i);
    glDisable(GL_STENCIL_TEST);

    CALayer *previousInput = frame->windowFilterInput;
    const GLdouble *previousMatrix = frame->windowFilterMatrix;
    frame->windowFilterInput = layer;
    frame->windowFilterMatrix = matrix;
    [self _renderLayerNow: layer currentTime: time parentOpacity: 1 parentFlipped: flipped
               parentMatrix: matrix frame: frame clip: &whole];
    frame->windowFilterInput = previousInput;
    frame->windowFilterMatrix = previousMatrix;
    endBackdropGroup(&input, frame);

    CARendererShadowRaster raster = {0};
    raster.size[0] = input.width;
    raster.size[1] = input.height;
    CGFloat sigma = fmin(radius * pixelsPerUnit(matrix, frame), 64);
    while (sigma > 8 && raster.level < 3 &&
           (input.width >> raster.level) % 2 == 0 && (input.height >> raster.level) % 2 == 0) {
        raster.level++;
        sigma /= 2;
    }
    raster.sigma[0] = raster.sigma[1] = sigma;

    CARendererBackdropTexture *textures = frame->backdrop->filter;
    GLint width = input.width >> raster.level, height = input.height >> raster.level;
    glViewport(0, 0, input.width, input.height);
    made = sizeBackdropTexture(&textures[0], input.width, input.height, GL_RGBA16F_ARB) &&
           sizeBackdropTexture(&textures[1], width, height, GL_RGBA16F_ARB) &&
           sizeBackdropTexture(&textures[2], width, height, GL_RGBA16F_ARB) &&
           [self _linearize: input.texture into: textures[0].texture raster: &raster allocated: YES] &&
           [self _blurShadow: &raster source: textures[0].texture between: textures[1].texture
                      target: textures[2].texture allocated: YES format: GL_RGBA16F_ARB];

    // The filter replaced the input attachment. Put the pooled texture back.
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, input.texture, 0);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, input.drawFramebuffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, input.readFramebuffer);
    glPopAttrib();

    glMatrixMode(GL_PROJECTION);
    glLoadMatrixd(frame->projection);
    glMatrixMode(GL_MODELVIEW);
    frame->modelviewValid = NO;
    if (made) {
        GLuint filter = [self _filterProgram];
        glUseProgram(filter);
        glUniform1i(glGetUniformLocation(filter, "encode"), YES);
        glUniform1i(glGetUniformLocation(filter, "windowCoordinates"), YES);
        glUniform1f(glGetUniformLocation(filter, "opacity"), opacity);
        glBindTexture(GL_TEXTURE_2D, textures[2].texture);
        glEnableClientState(GL_TEXTURE_COORD_ARRAY);
        const GLint *vp = frame->viewport;
        CGRect uv = CGRectMake((CGFloat) vp[0] / input.width, (CGFloat) vp[1] / input.height,
                               (CGFloat) vp[2] / input.width, (CGFloat) vp[3] / input.height);
        drawBackdropQuad(CGRectMake(-1, -1, 2, 2), uv);
        glUniform1i(glGetUniformLocation(filter, "windowCoordinates"), NO);
    }
    [self _keepOffscreen: &input];

restore:
    glUseProgram(program);
    glBindTexture(GL_TEXTURE_2D, texture);
    glActiveTexture(unit);
    glPopClientAttrib();
    return made;
}

// Draws the layer and its sublayers through the blur of its filters. NO if it has none now, or if that cannot
// be done.
- (BOOL) _drawFilteredLayer: (CALayer *) layer
                     bounds: (CGRect) bounds
                anchorPoint: (CGPoint) anchorPoint
                    opacity: (CGFloat) opacity
              parentFlipped: (BOOL) parentFlipped
                     atTime: (CFTimeInterval) currentTime
                     matrix: (const GLdouble *) matrix
                      frame: (CARendererFrameState *) frame
                       clip: (const CARendererClip *) clip
{
    CGFloat radius = filterBlurRadius(layer, currentTime);
    if (radius <= 0 || [self _filterProgram] == 0)
        return NO;
    if (frame->backdrop != NULL && treeHasBackdrop(layer))
        return [self _drawWindowFilteredLayer: layer radius: radius opacity: opacity parentFlipped: parentFlipped
                                       atTime: currentTime matrix: matrix frame: frame clip: clip];

    // A blurred layer is made as a shadow without an offset is, of the colours instead of the alpha.
    CARendererShadow blur = {.opacity = 1, .radius = radius};
    CGRect drawn = unfilteredExtentOfLayer(layer, bounds, anchorPoint, NO, CATransform3DIdentity, currentTime,
                                           NULL);
    CGRect extent = shadowExtent(&blur, drawn);
    if (CGRectIsNull(extent) || !rasterIsVisible(extent, matrix, frame, clip))
        return YES;

    CGFloat scale[2];
    CARendererShadowRaster raster;
    memset(&raster, 0, sizeof(raster));
    if (!pixelsPerAxisUnit(matrix, frame, CGRectGetMidX(drawn), CGRectGetMidY(drawn), scale) ||
        !shadowRaster(&blur, drawn, scale, frame, &raster))
        return NO;

    GLuint texture;
    glGenTextures(1, &texture);
    BOOL made = [self _retainShadowCacheContext] &&
                [self _makeShadow: &blur ofLayer: layer forFilter: YES bounds: bounds parentFlipped: parentFlipped
                           atTime: currentTime raster: &raster texture: texture allocated: NO
                            frame: frame clip: clip];
    if (made) {
        ensureModelviewLoaded(frame, matrix);
        [self _convertTexture: texture encode: YES opacity: opacity rect: rasterRect(&raster)];
    }
    glDeleteTextures(1, &texture);
    return made;
}

- (CGRect) _drawnExtentOfLayerTree: (CALayer *) layer
                         rootFrame: (CGRect *) rootFrame
                            atTime: (CFTimeInterval) time
{
    if (rootFrame != NULL)
        *rootFrame = CGRectNull;
    if (layer == nil)
        return CGRectNull;
    return drawnExtentOfLayer(layer, CATransform3DIdentity, timeOfSuperlayer(layer, time), rootFrame, NULL, NULL);
}

// Layers that draw their content (-drawInContext:, CATextLayer, CAShapeLayer,
// a drawing delegate) produce it when marked as needing display. This runs
// before any GL drawing: a delegate's -displayLayer: can run arbitrary code (an
// NSView delegate redisplays the view, which renders this layer tree again), and
// doing that in the middle of the traversal would clear the frame and reset the
// matrix stack under it.
static void displayLayerTreeIfNeeded(CALayer *layer, CATransform3D superlayerToRoot, CGRect frame,
                                     CFTimeInterval currentTime) {
    if (layer.hidden)
        return;

    currentTime = [layer _localTimeForParentTime: currentTime];

    BOOL hasAnims = [layer _hasAnyAnimations];
    CGPoint anchorPoint = interpolatePointInLayerKey(layer, @"anchorPoint", hasAnims, layer.anchorPoint, currentTime);
    CGPoint position = interpolatePointInLayerKey(layer, @"position", hasAnims, layer.position, currentTime);
    CGRect bounds = interpolateRectInLayerKey(layer, @"bounds", hasAnims, layer.bounds, currentTime);
    CATransform3D toRoot = CATransform3DConcat(
            layerToSuperlayer(position, anchorPoint, bounds,
                              interpolateTransformInLayerKey(layer, @"transform", hasAnims,
                                                             layer.transform, currentTime),
                              layer.geometryFlipped),
            superlayerToRoot);

    // A layer that can draw far beyond its bounds (a shape layer) is told which part of it
    // shows in the frame, when the geometry to the root is a plain 2D one.
    CGRect visible = CGRectNull;
    BOOL plane = toRoot.m13 == 0 && toRoot.m14 == 0 && toRoot.m23 == 0 && toRoot.m24 == 0 &&
                 toRoot.m31 == 0 && toRoot.m32 == 0 && toRoot.m34 == 0 && toRoot.m43 == 0 &&
                 toRoot.m33 == 1 && toRoot.m44 == 1;
    if (plane) {
        CGAffineTransform affine = CATransform3DGetAffineTransform(toRoot);
        if (fabs(affine.a * affine.d - affine.b * affine.c) > 1e-9) {
            visible = CGRectApplyAffineTransform(frame, CGAffineTransformInvert(affine));
            visible = CGRectOffset(visible, bounds.origin.x, bounds.origin.y);
        }
    }
    [layer _setVisibleRectHint: visible];
    [layer _displayIfNeededAtTime: currentTime];

    NSArray *layerSublayers = layer.sublayers;
    CALayer *mask = layer.mask;
    if ([layerSublayers count] > 0 || mask != nil) {
        // Sublayers are positioned relative to the bounds origin, and the sublayer transform
        // applies about the anchor point, as in -_renderLayer:.
        CATransform3D sublayers = CATransform3DMakeTranslation(-bounds.origin.x, -bounds.origin.y, 0);
        CATransform3D sublayerTransform = layer.sublayerTransform;
        if (!CATransform3DIsIdentity(sublayerTransform)) {
            CGFloat ax = bounds.size.width * anchorPoint.x;
            CGFloat ay = bounds.size.height * anchorPoint.y;
            sublayers = CATransform3DConcat(sublayers, CATransform3DMakeTranslation(-ax, -ay, 0));
            sublayers = CATransform3DConcat(sublayers, sublayerTransform);
            sublayers = CATransform3DConcat(sublayers, CATransform3DMakeTranslation(ax, ay, 0));
        }
        CATransform3D sublayersToRoot = CATransform3DConcat(sublayers, toRoot);

        // Copied: drawing code may add or remove sublayers.
        NSArray *sublayerList = [layerSublayers copy];
        for (CALayer *child in sublayerList)
            displayLayerTreeIfNeeded(child, sublayersToRoot, frame, currentTime);
        [sublayerList release];
        if (mask != nil)
            displayLayerTreeIfNeeded(mask, sublayersToRoot, frame, currentTime);
    }
}

- (void) _layOutAndDisplayLayers {
    CALayer *root = NS_EXTRA(CARenderer, self)->_rootLayer;

    [root layoutIfNeeded];
    displayLayerTreeIfNeeded(root, CATransform3DIdentity, NS_EXTRA(CARenderer, self)->_bounds,
                             timeOfSuperlayer(root, [self _renderTime]));
}

// What changed in the layers since the last comparison; the first one gives what the layers draw. For an
// earlier time, ended animations may run again, so every layer with an animation counts as changed.
- (CGRect) _compareLayers {
    return [self _compareLayersInBounds: NS_EXTRA(CARenderer, self)->_bounds pixelsPerPoint: 1 captures: nil everything: NULL];
}

// With captures, the layers that blur what is behind them are noted there, and are not part of the result.
- (CGRect) _compareLayersInBounds: (CGRect) bounds
                   pixelsPerPoint: (CGFloat) pixelsPerPoint
                         captures: (NSMutableData *) captures
                       everything: (BOOL *) everything
{
    static const CFDictionaryValueCallBacks stateCallBacks = {0, NULL, releaseLayerState, NULL, NULL};
    CALayer *root = NS_EXTRA(CARenderer, self)->_rootLayer;
    CFTimeInterval time = NS_EXTRA(CARenderer, self)->_frameTime;
    CFDictionaryRef previous = NS_EXTRA(CARenderer, self)->_layerStates;
    CFMutableDictionaryRef current = CFDictionaryCreateMutable(NULL, 0, NULL, &stateCallBacks);
    CGRect update = CGRectNull, backdrops = CGRectNull;
    BOOL rewound = previous != NULL && time < NS_EXTRA(CARenderer, self)->_comparedTime;
    CARendererComparison comparison = {previous, current, &update, &backdrops,
                                       bounds, time, captures, pixelsPerPoint, everything, CGRectInfinite,
                                       rateOfSuperlayer(root), CGSizeZero, rewound};

    if (root != nil)
        drawnExtentOfLayer(root, CATransform3DIdentity, timeOfSuperlayer(root, time), NULL, NULL, &comparison);
    if (previous != NULL)
        CFDictionaryApplyFunction(previous, addLayerThatWentAway, &comparison);
    if (!CGRectIsNull(update) && captures == nil)
        update = unionOfRects(update, backdrops);

    NS_EXTRA(CARenderer, self)->_comparedTime = time;
    [self _setLayerStates: current];
    return update;
}

// Lays out and displays the layers for the next -render, which then does not, and returns what they show otherwise
// than when this was called last, in the coordinates of the root's superlayer: CGRectInfinite when that cannot be told.
- (CGRect) _prepareFrameInRect: (CGRect) rect pixelsPerPoint: (CGFloat) pixelsPerPoint {
    BOOL done = NO, everything = NO;
    CGRect changed = CGRectNull;

    if (!NS_EXTRA(CARenderer, self)->_inFrame)
        NS_EXTRA(CARenderer, self)->_frameTime = CACurrentMediaTime();
    NS_EXTRA(CARenderer, self)->_prepared = YES;
    const uint64_t frame = CAFrameBegin(); // as in -render
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        if (!NS_EXTRA(CARenderer, self)->_compositesOnly)
            [self _layOutAndDisplayLayers];
        NSMutableData *captures = [[NSMutableData alloc] init];
        [NS_EXTRA(CARenderer, self)->_backdropCaptures release];
        NS_EXTRA(CARenderer, self)->_backdropCaptures = captures;
        changed = [self _compareLayersInBounds: rect pixelsPerPoint: pixelsPerPoint captures: captures everything: &everything];
        // Offscreen groups are composited in another way when there are backdrops, which rounds differently.
        BOOL hasBackdrop = treeHasBackdrop(NS_EXTRA(CARenderer, self)->_rootLayer);
        everything = everything || hasBackdrop != NS_EXTRA(CARenderer, self)->_comparedBackdrop;
        NS_EXTRA(CARenderer, self)->_comparedBackdrop = hasBackdrop;
        [pool drain];
        done = YES;
    } @finally {
        CAFrameEnd(frame);
        if (!done)
            NS_EXTRA(CARenderer, self)->_prepared = NO;
    }
    return everything ? CGRectInfinite : changed;
}

// Adds to a changed part of the prepared frame what is blurred from it. Such a blur needs all it is made from drawn.
- (CGRect) _spreadThroughBackdrops: (CGRect) rect {
    const CGRect *captures = [NS_EXTRA(CARenderer, self)->_backdropCaptures bytes];
    NSUInteger count = [NS_EXTRA(CARenderer, self)->_backdropCaptures length] / sizeof(CGRect);
    BOOL grew = !CGRectIsNull(rect) && !CGRectIsInfinite(rect);

    // Each pass that finds one takes in one more of them at least. The bound also ends it when a union is rounded to
    // a rectangle that contains one of its parts only nearly.
    for (NSUInteger pass = 0; grew && pass <= count; pass++) {
        grew = NO;
        for (NSUInteger i = 0; i < count; i++)
            if (CGRectIntersectsRect(rect, captures[i]) && !CGRectContainsRect(rect, captures[i])) {
                rect = unionOfRects(rect, captures[i]);
                grew = YES;
            }
    }
    return rect;
}

// Draws the prepared frame inside the scissor box, which the caller has set and which covers rect. The rest of the
// destination stays as it is.
- (void) _renderPreparedRect: (CGRect) rect {
    NS_EXTRA(CARenderer, self)->_partialRect = rect;
    @try {
        [self render];
    } @finally {
        NS_EXTRA(CARenderer, self)->_partialRect = CGRectNull;
    }
}

// The prepared frame is the one the destination holds.
- (void) _skipPreparedFrame {
    NS_EXTRA(CARenderer, self)->_prepared = NO;
}

// Whether nothing of the layer and its sublayers shows in rect in the prepared frame.
- (BOOL) _layer: (CALayer *) layer isOutside: (CGRect) rect {
    const CARendererLayerState *state = NS_EXTRA(CARenderer, self)->_layerStates != NULL
            ? CFDictionaryGetValue(NS_EXTRA(CARenderer, self)->_layerStates, layer) : NULL;
    return state != NULL && (CGRectIsNull(state->extent) || !CGRectIntersectsRect(state->extent, rect));
}

- (void) _computeUpdateBounds {
    CGRect changed = CGRectNull;

    if (NS_EXTRA(CARenderer, self)->_tracksUpdates)
        changed = NS_EXTRA(CARenderer, self)->_changedSinceCompared;
    NS_EXTRA(CARenderer, self)->_changedSinceCompared = CGRectNull;
    NS_EXTRA(CARenderer, self)->_tracksUpdates = YES;
    NS_EXTRA(CARenderer, self)->_updateComputed = YES;

    // Now, so that what the layers draw for themselves counts for this frame
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [self _layOutAndDisplayLayers];
        changed = unionOfRects(changed, [self _compareLayers]);
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }
    CGRect visible = visiblePart(changed, NS_EXTRA(CARenderer, self)->_bounds);
    if (!CGRectIsNull(visible))
        NS_EXTRA(CARenderer, self)->_updateBounds =
                unionOfRects(NS_EXTRA(CARenderer, self)->_updateBounds, CGRectIntegral(visible));
}

- (CGRect) updateBounds {
    if (!NS_EXTRA(CARenderer, self)->_inFrame)
        return CGRectNull;
    if (!NS_EXTRA(CARenderer, self)->_updateComputed)
        [self _computeUpdateBounds];
    return NS_EXTRA(CARenderer, self)->_updateBounds;
}

- (void) addUpdateRect: (CGRect) rect {
    if (NS_EXTRA(CARenderer, self)->_inFrame && !CGRectIsEmpty(rect)) {
        NS_EXTRA(CARenderer, self)->_externalDamage = YES;
        if (treeHasBackdrop(NS_EXTRA(CARenderer, self)->_rootLayer))
            rect = unionOfRects(rect, NS_EXTRA(CARenderer, self)->_bounds);
        NS_EXTRA(CARenderer, self)->_updateBounds =
                unionOfRects(NS_EXTRA(CARenderer, self)->_updateBounds, CGRectIntegral(rect));
    }
}

- (CFTimeInterval) _nextChangeWithSteps: (BOOL) steps {
    if (!NS_EXTRA(CARenderer, self)->_inFrame)
        return INFINITY;
    CALayer *root = NS_EXTRA(CARenderer, self)->_rootLayer;
    CFTimeInterval time = NS_EXTRA(CARenderer, self)->_frameTime;
    CFTimeInterval next = INFINITY;
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        next = nextChangeOfTree(root, timeOfSuperlayer(root, time), rateOfSuperlayer(root), time, steps);
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }
    return next;
}

- (CFTimeInterval) nextFrameTime {
    return [self _nextChangeWithSteps: NO];
}

- (CFTimeInterval) _nextStepTime {
    return [self _nextChangeWithSteps: YES];
}

- (void) render {
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [self _renderFrame];
        [pool drain];
    } @finally {
        NS_EXTRA(CARenderer, self)->_prepared = NO;
        CAFrameEnd(frame);
    }
}

- (void) _renderFrame {
    if (!NS_EXTRA(CARenderer, self)->_compositesOnly && !NS_EXTRA(CARenderer, self)->_prepared)
        [self _layOutAndDisplayLayers];
    // A layer changed since the update region was computed is drawn as it is now, and is in the
    // region of the next frame
    if (NS_EXTRA(CARenderer, self)->_inFrame && NS_EXTRA(CARenderer, self)->_updateComputed)
        NS_EXTRA(CARenderer, self)->_changedSinceCompared =
                unionOfRects(NS_EXTRA(CARenderer, self)->_changedSinceCompared, [self _compareLayers]);

    const CGRect partialRect = NS_EXTRA(CARenderer, self)->_partialRect;
    const BOOL partial = !CGRectIsNull(partialRect);
    BOOL culls = partial;
    const CGRect *captures = [NS_EXTRA(CARenderer, self)->_backdropCaptures bytes];
    NSUInteger captureCount = [NS_EXTRA(CARenderer, self)->_backdropCaptures length] / sizeof(CGRect);
    // A blur is kept while nothing before it in drawing order changed, so the frame that draws one goes through all
    // layers; one that draws none leaves the blurs, and the count of frames their use is measured in, alone.
    for (NSUInteger i = 0; i < captureCount && culls; i++)
        culls = !CGRectIntersectsRect(partialRect, captures[i]);
    if (!culls)
        NS_EXTRA(CARenderer, self)->_shadowCacheFrame++;

    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();

    // Masking layers narrow a scissor box the caller may already have set.
    CARendererClip clip = {NO, {0, 0, 0, 0}, 0, 0};
    GLboolean callerScissor = glIsEnabled(GL_SCISSOR_TEST);
    GLint callerBox[4];
    glGetIntegerv(GL_SCISSOR_BOX, callerBox);
    clip.scissor = callerScissor;
    memcpy(clip.box, callerBox, sizeof(callerBox));
    glGetIntegerv(GL_MAX_CLIP_PLANES, &clip.maxPlanes);

    CARendererFrameState frameState = {0};
    glGetDoublev(GL_PROJECTION_MATRIX, frameState.projection);
    glGetIntegerv(GL_VIEWPORT, frameState.viewport);
    mat4Identity(frameState.loadedModelview);
    frameState.modelviewValid = YES;

    if (culls)
        frameState.cullRect = &partialRect;

    CALayer *root = NS_EXTRA(CARenderer, self)->_rootLayer;
    CARendererBackdropCache *kept = NS_EXTRA(CARenderer, self)->_backdropCache;
    if (!treeHasBackdrop(root)) {
        [self _clearBackdropCache];
    } else if (culls && kept != NULL && kept->context == CGLGetCurrentContext() &&
               memcmp(kept->viewport, frameState.viewport, sizeof(kept->viewport)) == 0) {
        frameState.backdrop = kept;
        frameState.backdropsRest = YES;
    } else {
        frameState.backdrop = [self _beginBackdropFrame: &frameState];
    }

    CARendererOffscreen staging;
    BOOL staged = NO;
    if (frameState.backdrop != NULL) {
        frameState.backdropDestination = frameState.backdrop->destination;
        GLint samples, read, readBuffer;
        glGetIntegerv(GL_SAMPLE_BUFFERS, &samples);
        glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, frameState.backdropDestination);
        glGetIntegerv(GL_READ_BUFFER, &readBuffer);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, read);
        frameState.backdropReadable = samples == 0 && readBuffer != GL_NONE;
        const GLint *vp = frameState.viewport;
        if (callerScissor && !partial && (callerBox[0] > vp[0] || callerBox[1] > vp[1] ||
                             callerBox[0] + (GLdouble) callerBox[2] < vp[0] + (GLdouble) vp[2] ||
                             callerBox[1] + (GLdouble) callerBox[3] < vp[1] + (GLdouble) vp[3])) {
            // Replaying the whole scene in a clean buffer gives captures
            // their halo, including pixels outside the caller's damage.
            CARendererClip whole = clip;
            whole.scissor = NO;
            staged = [self _beginOffscreen: &staging clip: &whole box: NULL];
            frameState.backdropReadable = staged;
            if (staged) {
                frameState.backdropDestination = staging.framebuffer;
                clip = whole;
                glPushAttrib(GL_COLOR_BUFFER_BIT | GL_ENABLE_BIT | GL_SCISSOR_BIT);
                glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
                glDisable(GL_STENCIL_TEST);
                glDisable(GL_SCISSOR_TEST);
            }
        }
    }

    glClearColor(0, 0, 0, NS_EXTRA(CARenderer, self)->_clearsToTransparent ? 0 : 1);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    [self _drawBackdrop];

    // The traversal composites in painter's order.
    glDisable(GL_DEPTH_TEST);
    glEnableClientState(GL_VERTEX_ARRAY);
    glAlphaFunc(GL_GREATER, 0);
    glEnable(GL_ALPHA_TEST);

    GLdouble rootMatrix[16];
    mat4Identity(rootMatrix);

    [self _renderLayer: NS_EXTRA(CARenderer, self)->_rootLayer
            currentTime: timeOfSuperlayer(NS_EXTRA(CARenderer, self)->_rootLayer,
                                          [self _renderTime])
          parentOpacity: 1.0
          parentFlipped: [NS_EXTRA(CARenderer, self)->_rootLayer.superlayer contentsAreFlipped]
           parentMatrix: rootMatrix
                  frame: &frameState
                   clip: &clip];

    if (staged) {
        staging.backdropPass = YES;
        glPopAttrib();
        clip.scissor = YES;
        memcpy(clip.box, callerBox, sizeof(callerBox));
        glEnable(GL_SCISSOR_TEST);
        glScissor(callerBox[0], callerBox[1], callerBox[2], callerBox[3]);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, staging.drawFramebuffer);
        glClear(GL_DEPTH_BUFFER_BIT);
        [self _drawOffscreen: &staging sourceFactor: GL_ONE destinationFactor: GL_ZERO opacity: 1 clip: &clip];
    }
    if (frameState.backdrop != NULL && !frameState.backdropsRest) {
        CARendererBackdropCache *cache = frameState.backdrop;
        // Not all layers were recorded: the next frame has nothing to compare with
        if (culls)
            cache->inputCount = 0;
        for (NSNumber *key in [cache->entries allKeys]) {
            CARendererBackdropEntry *entry = [cache->entries objectForKey: key];
            if (entry->frame != NS_EXTRA(CARenderer, self)->_shadowCacheFrame) {
                glDeleteTextures(1, &entry->image.texture);
                [cache->entries removeObjectForKey: key];
            }
        }
        [cache->inputs setLength: cache->inputCount * sizeof(CARendererBackdropInput)];
    }

    NSMutableArray *shadowCache = NS_EXTRA(CARenderer, self)->_shadowCache;
    for (NSUInteger i = [shadowCache count]; i > 0; i--) {
        CARendererShadowCacheEntry *entry = [shadowCache objectAtIndex: i - 1];
        // A layer that changes shape every frame must not leave a texture for each.
        if (NS_EXTRA(CARenderer, self)->_shadowCacheFrame - entry->_lastFrame >
            (entry->_shape != nil ? kShadowShapeUnusedFrames : kShadowCacheUnusedFrames))
            [self _removeShadowCacheEntryAtIndex: i - 1];
    }
    // What making shadows reuses goes too once none has been made for as long.
    if (NS_EXTRA(CARenderer, self)->_shadowCacheFrame - NS_EXTRA(CARenderer, self)->_shadowScratchFrame >
        kShadowCacheUnusedFrames) {
        [self _deleteShadowScratch];
        [self _releaseShadowCacheContextIfUnused];
    }
    if (NS_EXTRA(CARenderer, self)->_shadowCacheFrame - NS_EXTRA(CARenderer, self)->_offscreenFrame >
        kShadowCacheUnusedFrames) {
        [self _deleteOffscreens];
        [self _releaseShadowCacheContextIfUnused];
    }

    glLoadIdentity();

    if (callerScissor)
        glScissor(callerBox[0], callerBox[1], callerBox[2], callerBox[3]);
    else
        glDisable(GL_SCISSOR_TEST);

    glFlush();
}

- (void) endFrame {
    NS_EXTRA(CARenderer, self)->_inFrame = NO;
}

@end
