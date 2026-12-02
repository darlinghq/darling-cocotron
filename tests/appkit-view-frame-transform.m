/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSView frameTransform] / -setFrameTransform: and -[NSView maskView] / -setMaskView:, methods that are not in the
 * public headers and that SwiftUI sets on the views that render its display list (the transform of a view, the mask of
 * a view). Without them the call is an unrecognized selector inside SwiftUI's display list update and the window stays
 * empty.
 *
 * The frame transform turns the view about its center: the layer of a layer-backed view gets the transform, moved to the
 * layer's anchor point. The mask view becomes the mask of the layer of a layer-backed view.
 *
 * Needs a display. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <math.h>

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
    expectResult(CGRectEqualToRect([view frame], NSMakeRect(10, 10, 40, 20)), "the frame is not changed by the transform");

    // A view without a layer keeps the transform and has nothing to show it with.
    expectResult([view layer] == nil, "the view has no layer");

    // A view that gets its layer later shows the transform in it, turning about the center of the view.
    [view setWantsLayer:YES];
    CALayer *layer = [view layer];
    expectResult(layer != nil, "the view has a layer");
    CGPoint anchor = [layer anchorPoint];
    CGPoint center = CGPointMake(40 * (0.5 - anchor.x), 20 * (0.5 - anchor.y));
    CGAffineTransform t = [layer affineTransform];
    expectResult(nearPoint(CGPointApplyAffineTransform(center, t), center), "the center of the view stays in place");
    expectResult(nearPoint(CGPointApplyAffineTransform(CGPointMake(center.x + 10, center.y), t),
                           CGPointMake(center.x, center.y + 10)), "a point right of the center turns above it");

    // The transform follows a change of the size of the view.
    [view setFrameSize:NSMakeSize(80, 20)];
    anchor = [layer anchorPoint];
    center = CGPointMake(80 * (0.5 - anchor.x), 20 * (0.5 - anchor.y));
    expectResult(nearPoint(CGPointApplyAffineTransform(center, [layer affineTransform]), center),
                 "the center stays in place after the view grew");

    [view setFrameTransform:CGAffineTransformIdentity];
    expectResult(CGAffineTransformIsIdentity([layer affineTransform]), "the identity removes the transform from the layer");
    expectResult(CGAffineTransformIsIdentity([view frameTransform]), "the frame transform is the identity again");

    // The mask view.
    expectResult([view maskView] == nil, "no mask view at first");
    TrackedView *mask = [[TrackedView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)];
    [view setMaskView:mask];
    expectResult([view maskView] == mask, "the mask view is returned");
    expectResult([mask layer] != nil && [layer mask] == [mask layer], "the layer of the mask view is the mask of the layer");
    expectResult([mask superview] == nil, "the mask view is not a subview");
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

    // In a flipped superview the layer's anchor point is (0,1), and the view still turns about its center.
    FlippedView *flipped = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    NSView *inFlipped = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 40, 20)];
    [flipped addSubview:inFlipped];
    [parent addSubview:flipped];
    [flipped setWantsLayer:YES];
    [inFlipped setFrameTransform:quarterTurn];
    CALayer *flippedLayer = [inFlipped layer];
    expectResult(flippedLayer != nil && [flippedLayer anchorPoint].y == 1, "the layer in a flipped view is anchored at its top");
    CGPoint flippedAnchor = [flippedLayer anchorPoint];
    CGPoint flippedCenter = CGPointMake(40 * (0.5 - flippedAnchor.x), 20 * (0.5 - flippedAnchor.y));
    CGAffineTransform ft = [flippedLayer affineTransform];
    expectResult(nearPoint(CGPointApplyAffineTransform(flippedCenter, ft), flippedCenter), "the center stays in place in a flipped view");
    // The transform is in the coordinates of the flipped superview (y down), the layer's are y up: a quarter turn that takes
    // right to below on the screen takes right to the negative y of the layer.
    expectResult(nearPoint(CGPointApplyAffineTransform(CGPointMake(flippedCenter.x + 10, flippedCenter.y), ft),
                           CGPointMake(flippedCenter.x, flippedCenter.y - 10)), "a point right of the center turns below it in a flipped view");
    [inFlipped setFrameTransform:CGAffineTransformMakeTranslation(0, 7)];
    expectResult(near([[inFlipped layer] affineTransform].ty, -7) && near([[inFlipped layer] affineTransform].tx, 0),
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

    // A mask view in a view hierarchy or in a window would lose its place in the layer tree.
    raised = NO;
    @try { [view setMaskView:inFlipped]; } @catch (NSException *exception) { raised = YES; }
    expectResult(raised && [view maskView] == second, "a view in a view hierarchy cannot be a mask view");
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
    CGPoint hostedAnchor = [hosted anchorPoint];
    CGPoint hostedCenter = CGPointMake([view bounds].size.width * (0.5 - hostedAnchor.x), [view bounds].size.height * (0.5 - hostedAnchor.y));
    expectResult(nearPoint(CGPointApplyAffineTransform(hostedCenter, [hosted affineTransform]), hostedCenter)
                 && nearPoint(CGPointApplyAffineTransform(CGPointMake(hostedCenter.x + 10, hostedCenter.y), [hosted affineTransform]),
                              CGPointMake(hostedCenter.x, hostedCenter.y + 10)),
                 "the layer that was set has the transform about the center");

    printf("%s\n", failures == 0 ? "ALL PASS" : "SOME FAILED");
    return failures == 0 ? 0 : 1;
} }
