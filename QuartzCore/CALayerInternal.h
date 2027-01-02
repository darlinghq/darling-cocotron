/*
 * This file is part of Darling.
 *
 * Copyright (C) 2022 Darling developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CARenderer.h>
#import <QuartzCore/CAShapeLayer.h>

@class CAArchiveWriter, CAArchiveReader;

@class CATransition;

// Where the selected part of the contents goes in rect (the layer's bounds,
// relative to their corner, in the layer's own orientation: y = 0 is the
// bounds origin, which is the bottom on screen unless the layer is flipped).
// size is the part's size in points. The gravity names refer to the layer's
// coordinates, so "top" is the maxY edge, which a flipped layer shows at the
// bottom of the screen.
__attribute__((visibility("hidden")))
CGRect CALayerContentsRectForGravity(NSString *gravity, CGRect rect, CGSize size);

#ifndef __ppc__ // no IOSurface on ppc (Mac OS X 10.6 API)
#import <IOSurface/IOSurface.h>
#import <IOSurface/IOSurfacePriv.h>

// Whether the surface holds something that was not there when its seed was `seed`. A GPU API
// that keeps a copy of the surface (a Metal texture without DMA-BUF) does not move the seed when
// it renders: the pixels reach the surface's memory, and the seed changes, at the next lock.
// Until then IOSurface knows the rendering as pending.
static inline BOOL CASurfaceChangedSince(IOSurfaceRef surface, uint32_t seed) {
    return IOSurfaceGetSeed(surface) != seed || _IOSurfaceHasPendingGPUWrite(surface);
}
#endif /* __ppc__ */

// How far a corner of the continuous curve reaches along the edges, in radii
#define CAContinuousCornerExtent 1.528665

@interface CAShapeLayer (CAShapeLayerAnimation)
// Gives a presentation copy the model's shape properties.
- (void) _copyShapeValuesTo: (CAShapeLayer *) copy;
// The presentation copy that -display draws while a shape property is animated, else nil.
- (void) _setDrawnValues: (CAShapeLayer *) values;
- (CGRect) _pathExtent;
@end

@interface CALayer (Internal)
// The layer stands for a window of its own (UIKit's sheets): nothing in it
// shows outside its bounds, whatever masksToBounds says.
- (void) _setOwnSurface: (BOOL) value;
// Whether rendering keeps the contents inside the bounds.
- (BOOL) _clipsContents;
// cornerRadius as drawn: a layer that stands for a window has the window's
// corners unless it sets its own.
- (CGFloat) _renderedCornerRadius;
// The layer's local time for a time of its superlayer (CAMediaTiming).
- (CFTimeInterval) _localTimeForParentTime: (CFTimeInterval) time;
// The copy of the layer tree taken when the running transition was added, and
// the transition; nil without one.
- (CALayer *) _transitionSnapshot: (CATransition **) transition;
- (CALayerContext *) _context;
- (void) _setContext: (CALayerContext *) context;
// Asks the layer's context for a frame; safe to call from any thread.
- (void) _startContextTimer;
// Asks for the action of a property that is about to change, and runs it.
- (void) _requestImplicitActionForKey: (NSString *) key;
- (NSNumber *) _textureId;
- (void) _setTextureId: (NSNumber *) value;
// The contents object last uploaded to the layer's texture.
- (id) _textureContents;
- (void) _setTextureContents: (id) value;
// The seed of the IOSurface contents at their last upload.
- (uint32_t) _textureSeed;
- (void) _setTextureSeed: (uint32_t) value;
// The pixel size of the image contents at their last upload.
- (CGSize) _texturePixelSize;
- (void) _setTexturePixelSize: (CGSize) value;
// For a layer whose content is not a CGImage (CAMetalLayer draws a texture the
// GPU filled in), draws the content into the current GL context. Called before
// the contents-based path, so a layer with a NULL contents is not skipped.
// Return YES if this drew the layer's content, which suppresses that path: it
// uploads into -_textureId, the very texture such a layer draws from.
- (BOOL) _drawLayerContents: (CGRect) bounds opacity: (CGFloat) opacity;
- (BOOL) _drawLayerContents: (CGRect) bounds
                    opacity: (CGFloat) opacity
                    flipped: (BOOL) flipped;
// For a layer that draws its own contents: another number when it draws others, or none, without having been changed.
- (unsigned long) _drawnContentsState;
// What CARenderer draws as the layer's contents, and where. The default is
// -contents across the bounds; *rect comes in as (0, 0, bounds size), in the
// layer's own coordinates. A CALayerHost draws the hosted context's frame
// instead, at that frame's size, where the hosted tree lies.
- (id) _contentsForRendering: (CGRect *) rect;
// -contents with a reference for the caller, for code that is not part of a frame. AppKit uses it too.
- (id) _copyContents;
// The rectangle, in the layer's own coordinates, that -display fills with content
// and CARenderer draws it over. The default is the bounds. A shape layer is not
// clipped to its bounds, so its extent is where its path lies.
- (CGRect) _contentsExtent;
// The pixels of the contents for each point: contentsScale, or less when -display had to make fewer for a very large layer
- (CGFloat) _pixelsPerPoint;
// Called by CARenderer before -display with the part of the layer, in the layer's own
// coordinates, that shows in the frame (CGRectNull: not known). A layer whose
// extent can be huge makes content for that part only. The default ignores it.
- (void) _setVisibleRectHint: (CGRect) rect;
// YES for a layer whose content is its own state (a path), which a delegate's
// -displayLayer: must not replace.
- (BOOL) _drawsOwnContent;
// What the layer draws in the extent, NULL if there is no bitmap for it. *scale gets its pixels for
// each point. The caller releases it.
- (CGImageRef) _newImageOf: (CALayer *) drawn extent: (CGRect) extent scale: (CGFloat *) scale;
// Whether the class draws its contents from the value, so that they are made again while it is
// animated: +needsDisplayForKey: and, for a layer that draws itself, its own properties.
+ (BOOL) _redrawsForAnimationOfKey: (NSString *) key;
// Called on a presentation copy to take the values the animations of the model give to the
// properties a subclass declares. The default does nothing.
- (void) _takeAnimatedValuesOf: (CALayer *) model atTime: (CFTimeInterval) time;
// Whether self is becoming the presentation copy of the layer that -initWithLayer: got. Only such
// a copy takes the values of the subclass's properties.
- (BOOL) _isPresentationCopyOf: (id) layer;
// Whether cornerRadius rounds the contents also without masksToBounds.
- (BOOL) _roundsOwnContent;
// Lock-free check for whether any animations are currently attached to the layer.
- (BOOL) _hasAnyAnimations;
// -displayIfNeeded, also for a layer to redraw because of its animations at its local time.
- (void) _displayIfNeededAtTime: (CFTimeInterval) time;
// Versions of the values that determine this layer's appearance in a shadow.
// Placement excludes the shadow root's transform, position, opacity, colour and offset.
- (uint32_t) _shadowIdentity;
- (uint32_t) _shadowGeneration;
- (uint32_t) _shadowRootGeneration;
- (void) _markShadowChanged;
- (void) _markShadowPlacementChanged;
// Subclasses may opt in only for their exact class when every visible change
// reaches the shadow versions above.
- (BOOL) _canCacheRendererShadow;
// Keyed archiving: subclasses call super, then write or read their own keys.
- (void) _encodeAttributes: (CAArchiveWriter *) writer;
- (void) _decodeAttributes: (CAArchiveReader *) reader;
@end

// A number that is different after each change to the layer that shows (CALayer.m).
__attribute__((visibility("hidden")))
unsigned long CALayerChangeStamp(CALayer *layer);

// Whether the layer can show something new in every frame without being changed: a Metal layer with
// presents waiting, an asynchronous OpenGL layer (CALayerContext.m).
__attribute__((visibility("hidden")))
BOOL CALayerWantsEveryFrame(CALayer *layer);

@interface CALayerContext (Internal)
// Draws the part of the tree that lies in rect into the framebuffer bound to
// the current context, one pixel per point, so the framebuffer is rect's size.
// rect is in the coordinates of the root layer's superlayer, where the root's
// position is. With topRowFirst, the picture is drawn upside down, so that
// reading the framebuffer back from row 0 gives its top row first.
- (void) _drawLayerTree: (CALayer *) layer
                 inRect: (CGRect) rect
            topRowFirst: (BOOL) topRowFirst;
@end

// Applies the values the model layer's animations have at the given time to
// another layer, the presentation copy (CARenderer.m).
void _CALayerApplyAnimations(CALayer *model, CALayer *presentation, CFTimeInterval time);

// What the animations of the layer give for a property at the given time, from its value (CARenderer.m).
// Objects are autoreleased. An array is one of numbers or of colours.
__attribute__((visibility("hidden"))) CGFloat _CALayerAnimatedNumber(CALayer *layer, NSString *key, CGFloat value, CFTimeInterval time);
__attribute__((visibility("hidden"))) CGPoint _CALayerAnimatedPoint(CALayer *layer, NSString *key, CGPoint value, CFTimeInterval time);
__attribute__((visibility("hidden"))) CGColorRef _CALayerAnimatedColor(CALayer *layer, NSString *key, CGColorRef value, CFTimeInterval time);
__attribute__((visibility("hidden"))) NSArray *_CALayerAnimatedArray(CALayer *layer, NSString *key, NSArray *value, CFTimeInterval time);

// Whether an animation that shows at the given time changes a key for which the class of the
// layer asks to redraw it (+_redrawsForAnimationOfKey:). *ended, if given, tells whether all of those
// have ended and only show their final values.
__attribute__((visibility("hidden"))) BOOL _CALayerRedrawsForAnimations(CALayer *layer, CFTimeInterval time, BOOL *ended);

// Reads (set NO) or writes a member of a transform named as in the key paths
// transform.rotation.z or transform.scale.x (CALayer.m).
BOOL CALayerTransformComponent(NSString *component, CATransform3D *transform, CGFloat *value, BOOL set);

// Key paths of a layer or an emitter cell that go through an array to the element with a name, such as
// emitterCells.<name>.birthRate. Return NO if the path does not lead through an array.
__attribute__((visibility("hidden"))) BOOL CALayerGetNamedElementPath(id object, NSString *path, id *value);
__attribute__((visibility("hidden"))) BOOL CALayerSetNamedElementPath(id object, NSString *path, id value);

// The part of a rect that a key path like contentsRect.size.width addresses after its first component.
// They return nil and NO if there is no such part.
__attribute__((visibility("hidden"))) id CALayerGetRectComponent(CGRect rect, NSString *component);
__attribute__((visibility("hidden"))) BOOL CALayerSetRectComponent(CGRect *rect, NSString *component, id value);

@interface CARenderer (Internal)
// Clear to transparent rather than opaque black before drawing, for frames
// that are composited again elsewhere.
- (void) _setClearsToTransparent: (BOOL) value;
// An image drawn over the cleared drawable before the layers, for a drawable that cannot
// blend with what is behind it (nil for none; retained). Fills the drawable.
// Returns whether it is another object than the last one; the same one is taken to have the same pixels.
- (BOOL) _setBackdropImage: (CGImageRef) image;
// While set, -render draws the tree as it is: it neither lays out the layers nor has them
// display, so no delegate or layer subclass code runs in the pass.
- (void) _setCompositesOnly: (BOOL) value;
- (CGRect) _prepareFrameInRect: (CGRect) rect pixelsPerPoint: (CGFloat) pixelsPerPoint;
- (CGRect) _spreadThroughBackdrops: (CGRect) rect;
- (void) _renderPreparedRect: (CGRect) rect;
- (void) _skipPreparedFrame;
// As -nextFrameTime, but an animation that jumps from value to value only counts with its next jump.
- (CFTimeInterval) _nextStepTime;
// The time -render draws the layers at: the one the frame began with, or now outside a frame.
- (CFTimeInterval) _renderTime;
// The area -render draws the tree into at the given time, in the coordinates
// of the root layer's superlayer (where its position is), or CGRectNull when
// it draws nothing: the frames of the visible layers, with their transforms,
// down to the layers that mask their sublayers to their bounds. Layers are not
// clipped to their superlayer's bounds otherwise. *rootFrame gets the root
// layer's own frame in the same coordinates, even when it is empty.
- (CGRect) _drawnExtentOfLayerTree: (CALayer *) layer
                         rootFrame: (CGRect *) rootFrame
                            atTime: (CFTimeInterval) time;
@end

NSDictionary *_CALayerValues(CALayer *self);
// nil removes it.
__attribute__((visibility("hidden"))) void _CALayerSetValue(CALayer *self, NSString *key, id value);
