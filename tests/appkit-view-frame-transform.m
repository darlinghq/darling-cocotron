/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSView frameTransform] / -setFrameTransform: and -[NSView maskView] / -setMaskView:, methods that are not in the
 * public headers and that SwiftUI sets on the views that render its display list (the transform of a view, the mask of
 * a view). Without them the call is an unrecognized selector inside SwiftUI's display list update and the window stays
 * empty.
 *
 * The frame transform turns the view about its frame origin (macOS 26.7.3 and 10.14.4 draw a 40 x 20 view at (100, 100) turned
 * by a quarter turn in x 80..100 and 40 points of y from the origin): the layer of a layer-backed view gets the transform,
 * mirrored in y for a view in a flipped superview of a program linked against SDK 10.7 or earlier (the layers of a program
 * linked against a later SDK have flipped coordinates of their own instead). The mask view becomes the mask of the layer of a layer-backed view.
 *
 * Needs a display. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <math.h>

extern uint32_t dyld_get_program_sdk_version(void);

@interface NSView (FrameTransformTestDeclaration)
- (CGAffineTransform) frameTransform;
- (void) setFrameTransform: (CGAffineTransform) transform;
- (NSView *) maskView;
- (void) setMaskView: (NSView *) view;
@end

static unsigned failures;
static void expectResult(BOOL pass, const char *name) {
    printf("%s %s\n", pass ? "PASS" : "FAIL", name); fflush(stdout);
    if (!pass) ++failures;
}

static BOOL near(CGFloat a, CGFloat b) { return fabs(a - b) < 1e-6; }
static BOOL nearPoint(CGPoint a, CGPoint b) { return near(a.x, b.x) && near(a.y, b.y); }
static BOOL nearTransform(CGAffineTransform a, CGAffineTransform b) {
    return near(a.a, b.a) && near(a.b, b.b) && near(a.c, b.c) && near(a.d, b.d) && near(a.tx, b.tx) && near(a.ty, b.ty);
}

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped { return YES; }
@end

static BOOL gMaskDeallocated;
@interface TrackedView : NSView
@end
@implementation TrackedView
- (void) dealloc { gMaskDeallocated = YES; [super dealloc]; }
@end

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 200, 200)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 40, 20)];
    [parent addSubview:view];
    [window setContentView:parent];
    [window orderFront:nil];

    CGAffineTransform quarterTurn = CGAffineTransformMakeRotation(M_PI_2);
    @try {
        expectResult(CGAffineTransformIsIdentity([view frameTransform]), "the frame transform is the identity at first");
        [view setFrameTransform:quarterTurn];
    } @catch (NSException *exception) {
        printf("FAIL the frame transform methods exist: %s\n", [[exception reason] UTF8String]); return 1;
    }
    expectResult(CGAffineTransformEqualToTransform([view frameTransform], quarterTurn), "the frame transform is returned");
    expectResult(NSEqualRects([view frame], NSMakeRect(10, 10, 40, 20)), "the frame is not changed by the transform");

    // A view without a layer keeps the transform and has nothing to show it with.
    expectResult([view layer] == nil, "the view has no layer");

    // A view that gets its layer later shows the transform in it, turning about the center of the view.
    [view setWantsLayer:YES];
    CALayer *layer = [view layer];
    expectResult(layer != nil, "the view has a layer");
    CGAffineTransform t = [layer affineTransform];
    expectResult([layer anchorPoint].x == 0 && [layer anchorPoint].y == 0, "the layer of a view in an unflipped superview is anchored at its origin");
    expectResult(nearTransform(t, quarterTurn), "the layer turns about the origin of the view");
    expectResult(nearPoint(CGPointApplyAffineTransform(CGPointMake(10, 0), t), CGPointMake(0, 10)), "a point right of the origin turns above it");

    // The transform does not depend on the size of the view.
    [view setFrameSize:NSMakeSize(80, 20)];
    expectResult(nearTransform([layer affineTransform], quarterTurn), "the transform is the same after the view grew");

    [view setFrameTransform:CGAffineTransformIdentity];
    expectResult(CGAffineTransformIsIdentity([layer affineTransform]), "the identity removes the transform from the layer");
    expectResult(CGAffineTransformIsIdentity([view frameTransform]), "the frame transform is the identity again");

    // The mask view.
    expectResult([view maskView] == nil, "no mask view at first");
    TrackedView *mask = [[TrackedView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    [view setMaskView:mask];
    expectResult([view maskView] == mask, "the mask view is returned");
    expectResult([mask layer] != nil && [layer mask] == [mask layer], "the layer of the mask view is the mask of the layer");
    expectResult(![[view subviews] containsObject:mask], "the mask view is not a subview");
    [mask release];
    expectResult(!gMaskDeallocated, "the view keeps the mask view");

    [view setMaskView:nil];
    expectResult([layer mask] == nil, "no mask view, no mask");
    expectResult(gMaskDeallocated, "the view released the mask view");

    // A mask view set before the layer exists is applied when the layer is created.
    NSView *plain = [[NSView alloc] initWithFrame:NSMakeRect(60, 60, 40, 20)];
    NSView *other = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    [plain setMaskView:other];
    [plain setFrameTransform:quarterTurn];
    [parent addSubview:plain];
    [plain setWantsLayer:YES];
    expectResult([plain layer] != nil && [[plain layer] mask] == [other layer] && [other layer] != nil,
                 "a mask view set before the layer is its mask");
    expectResult(!CGAffineTransformIsIdentity([[plain layer] affineTransform]), "a frame transform set before the layer is in it");

    // In a flipped superview a program linked against SDK 10.7 or earlier gets a layer anchored at its top (0,1), whose
    // transform is mirrored in y; one linked against a later SDK gets the layer and the transform of an unflipped superview
    // (the layer's own coordinates are flipped, see layersUseGeometryFlipped in NSView.m).
    BOOL oldLayout = dyld_get_program_sdk_version() < 0x000a0800;
    FlippedView *flipped = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    NSView *inFlipped = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 40, 20)];
    [flipped addSubview:inFlipped];
    [parent addSubview:flipped];
    [flipped setWantsLayer:YES];
    [inFlipped setFrameTransform:quarterTurn];
    CALayer *flippedLayer = [inFlipped layer];
    expectResult(flippedLayer != nil && [flippedLayer anchorPoint].y == (oldLayout ? 1 : 0),
                 oldLayout ? "the layer in a flipped view is anchored at its top" : "the layer in a flipped view is anchored at its origin");
    CGAffineTransform ft = [flippedLayer affineTransform];
    expectResult(nearTransform(ft, oldLayout ? CGAffineTransformMake(0, -1, 1, 0, 0, 0) : quarterTurn),
                 oldLayout ? "the transform is mirrored in y in a flipped view" : "the transform is the view's in a flipped view");
    // The transform is in the coordinates of the flipped superview (y down). With the old layout the layer's are y up: a
    // quarter turn that takes right to below on the screen takes right to the negative y of the layer.
    expectResult(nearPoint(CGPointApplyAffineTransform(CGPointMake(10, 0), ft), oldLayout ? CGPointMake(0, -10) : CGPointMake(0, 10)),
                 "a point right of the origin turns below it in a flipped view");
    [inFlipped setFrameTransform:CGAffineTransformMakeTranslation(0, 7)];
    expectResult(near([[inFlipped layer] affineTransform].ty, oldLayout ? -7 : 7) && near([[inFlipped layer] affineTransform].tx, 0),
                 "a translation down in a flipped view moves the layer down");
    [inFlipped setFrameTransform:CGAffineTransformIdentity];
    [view setFrameTransform:CGAffineTransformMakeTranslation(0, 7)];
    expectResult(near([layer affineTransform].ty, 7), "a translation in an unflipped view moves the layer up");
    [view setFrameTransform:CGAffineTransformIdentity];

    // Another mask view replaces the first one, and a view cannot mask itself.
    NSView *first = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    NSView *second = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    [view setMaskView:first];
    [view setMaskView:second];
    expectResult([layer mask] == [second layer] && [second layer] != nil, "a second mask view replaces the first one");
    BOOL raised = NO;
    @try { [view setMaskView:view]; } @catch (NSException *exception) { raised = YES; }
    expectResult(raised && [view maskView] == second, "a view cannot be its own mask view");

    // A mask view that is in a view hierarchy is taken out of it, as macOS 26.7.3 does (the view is not among the subviews of
    // its old superview afterwards); the content view of a window cannot be one.
    NSView *moving = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    [parent addSubview:moving];
    raised = NO;
    @try { [view setMaskView:moving]; } @catch (NSException *exception) { raised = YES; }
    expectResult(!raised && [view maskView] == moving && ![[parent subviews] containsObject:moving],
                 "a view in a view hierarchy becomes a mask view and leaves the hierarchy");
    [view setMaskView:second];
    [moving release];
    raised = NO;
    NSView *content = [window contentView];
    @try { [view setMaskView:content]; } @catch (NSException *exception) { raised = YES; }
    expectResult(raised && [view maskView] == second, "the content view of a window cannot be a mask view");

    // A layer set with -setLayer: gets the transform and the mask again.
    [view setFrameTransform:quarterTurn];
    CALayer *hosted = [CALayer layer];
    [view setLayer:hosted];
    expectResult([view layer] == hosted, "the view has the layer that was set");
    expectResult([hosted mask] == [second layer] && [second layer] != nil, "the layer that was set has the mask");
    expectResult(nearTransform([hosted affineTransform], quarterTurn), "the layer that was set has the transform");

    printf("%s\n", failures == 0 ? "ALL PASS" : "SOME FAILED");
    return failures == 0 ? 0 : 1;
} }
