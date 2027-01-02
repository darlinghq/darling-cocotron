#import <Foundation/NSObject.h>
#import <Onyx2D/O2AffineTransform.h>
#import <Onyx2D/O2Geometry.h>

@class NSArray, NSMutableArray, O2Path, O2Image, O2ClipMask, O2ClipPhase;

typedef enum {
    O2ClipStateTypeNone,
    O2ClipStateTypeOneRect,
    O2ClipStateTypeOnePath,
    O2ClipStateTypeOneRectOnePath,
    O2ClipStateTypeOneRectManyPaths,
    O2ClipStateTypeManyPaths,
    O2ClipStateTypeManyPathsAndMasks,
} O2ClipStateType;

@interface O2ClipState : NSObject {
    O2ClipStateType _type;
    O2Rect _rect;
    BOOL _evenOdd;
    O2Path *_path;
    NSMutableArray *_phases;
    O2ClipPhase *_softMask;
    O2Rect _integralRect;
    O2ClipMask *_integralMask;
    id _raster;
}

O2ClipStateType O2ClipStateGetType(O2ClipState *self);

O2ClipState *O2ClipStateCreateCopy(O2ClipState *self);

void O2ClipStateReset(O2ClipState *self);

O2Path *O2ClipStateOnePath(O2ClipState *self);

O2Rect O2ClipStateIntegralRect(O2ClipState *self);
O2ClipMask *O2ClipStateIntegralMask(O2ClipState *self);

// What a context's rasterizer made of the first phases of this state, kept so that a restore need not make it again.
// Opaque here and never changed once set; copies of a state share it.
id O2ClipStateRaster(O2ClipState *self);
void O2ClipStateSetRaster(O2ClipState *self, id raster);

- (NSArray *) clipPhases;
- (O2ClipPhase *) softMask;
- (void) addNonZeroWindingPath: (O2Path *) path;
- (void) addEvenOddWindingPath: (O2Path *) path;
- (void) addMask: (O2Image *) image
           inRect: (O2Rect) rect
        transform: (O2AffineTransform) transform;
- (void) setSoftMask: (O2Image *) image
              inRect: (O2Rect) rect
           transform: (O2AffineTransform) transform;

@end
