// Tests that AppKit assigns a layer-backed NSView as the delegate of its backing layer
// (https://developer.apple.com/documentation/appkit/nsview/makebackinglayer()), preserves
// layer-hosting delegates, and clears the unretained delegate when the backing layer is detached or outlives the view.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

@interface CustomBackingView : NSView {
@public
    int actionQueries;
    int drawRectCalls;
    int displayLayerCalls;
    int drawLayerCalls;
    BOOL wantsUpdate;
}
@end

@implementation CustomBackingView
- (CALayer *) makeBackingLayer
{
    return [CALayer layer];
}
- (BOOL) wantsUpdateLayer
{
    return wantsUpdate;
}
- (void) displayLayer: (CALayer *) layer
{
    (void) layer;
    displayLayerCalls++;
}
- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) ctx
{
    (void) layer;
    (void) ctx;
    drawLayerCalls++;
}
- (id<CAAction>) actionForLayer: (CALayer *) layer forKey: (NSString *) event
{
    (void) layer;
    actionQueries++;
    if ([event isEqualToString: @"opacity"])
        return (id<CAAction>) [NSNull null];
    return nil;
}
- (void) drawRect: (NSRect) dirtyRect
{
    (void) dirtyRect;
    drawRectCalls++;
}
@end

@interface PlainCountingView : NSView {
@public
    int drawRectCalls;
    int displayLayerCalls;
    int drawLayerCalls;
}
@end

@implementation PlainCountingView
- (void) drawRect: (NSRect) dirtyRect
{
    (void) dirtyRect;
    [[NSColor redColor] setFill];
    NSRectFill([self bounds]);
    drawRectCalls++;
}
- (void) displayLayer: (CALayer *) layer
{
    (void) layer;
    displayLayerCalls++;
}
- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) ctx
{
    (void) layer;
    (void) ctx;
    drawLayerCalls++;
}
@end

@interface ClientLayerDelegate : NSObject <CALayerDelegate>
@end

@implementation ClientLayerDelegate
@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    expect([NSView conformsToProtocol: @protocol(CALayerDelegate)],
           "NSView declares CALayerDelegate conformance");

    NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)] autorelease];
    [plain setWantsLayer: YES];
    expect([plain layer] != nil && [[plain layer] delegate] == plain,
           "default backing layer has its owning NSView as delegate");

    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(2, 2, 10, 10)] autorelease];
    [plain addSubview: child];
    expect([child layer] != nil && [[child layer] delegate] == child,
           "subview automatically layer-backed under a layered superview is its backing layer's delegate");

    CustomBackingView *custom = [[[CustomBackingView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)] autorelease];
    [custom setAlphaValue: 0.5];
    [custom setHidden: YES];
    [custom setWantsLayer: YES];
    expect([[custom layer] isMemberOfClass: [CALayer class]] &&
           [[custom layer] delegate] == custom,
           "custom -makeBackingLayer layer gets the owning NSView as delegate");
        expect(custom->actionQueries == 0,
               "initial backing-layer opacity/geometry/visibility setup does not fire -actionForLayer:forKey:");
        id<CAAction> act = [[custom layer] actionForKey: @"opacity"];
        expect(act == nil && custom->actionQueries == 1,
               "backing layer forwards CALayerDelegate -actionForLayer:forKey: to its owning NSView");

        ClientLayerDelegate *clientDel = [[[ClientLayerDelegate alloc] init] autorelease];
        CALayer *hostedNilDel = [CALayer layer];
        NSView *hostA = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)] autorelease];
        [hostA setLayer: hostedNilDel];
        [hostA setWantsLayer: YES];
        expect([hostA layer] == hostedNilDel && [hostedNilDel delegate] == nil,
               "layer-hosting view (-setLayer: with nil delegate then -setWantsLayer:YES) keeps nil delegate");

        CALayer *hostedSelfDel = [CALayer layer];
        NSView *hostSelf = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)] autorelease];
        [hostedSelfDel setDelegate: hostSelf];
        [hostSelf setLayer: hostedSelfDel];
        [hostSelf setWantsLayer: YES];
        [hostSelf setLayer: nil];
        expect([hostedSelfDel delegate] == hostSelf,
               "detaching a client-hosted layer whose delegate was explicitly set to the view keeps that delegate while view lives");
        [hostedSelfDel setDelegate: nil];

        CALayer *hostedClient = [[CALayer alloc] init];
        [hostedClient setDelegate: clientDel];
        NSAutoreleasePool *innerPool1 = [[NSAutoreleasePool alloc] init];
        {
            NSView *hostB = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)];
            [hostB setWantsLayer: YES];
            CALayer *oldBacking = [[hostB layer] retain];
            expect([oldBacking delegate] == hostB,
                   "pre-replacement backing layer has hostB as delegate");
            [hostB setLayer: hostedClient];
            expect([oldBacking delegate] == nil,
                   "replacing a backing layer via -setLayer: clears the old backing layer's delegate");
            expect([hostB layer] == hostedClient && [hostedClient delegate] == clientDel,
                   "replacing a backing layer via -setLayer: preserves the hosted layer's client delegate");
            [oldBacking release];
            [hostB release];
        }
        [innerPool1 release];
        expect([hostedClient delegate] == clientDel,
               "deallocating a layer-hosting view does not clear a client-owned delegate on an outliving layer");
        [hostedClient setDelegate: nil];
        [hostedClient release];

        CALayer *outlivingDefault = nil;
        CALayer *outlivingCustom = nil;
        NSAutoreleasePool *innerPool2 = [[NSAutoreleasePool alloc] init];
        {
            NSView *ephemeralPlain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
            [ephemeralPlain setWantsLayer: YES];
            outlivingDefault = [[ephemeralPlain layer] retain];
            [ephemeralPlain release];

            CustomBackingView *ephemeralCustom = [[CustomBackingView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
            [ephemeralCustom setWantsLayer: YES];
            outlivingCustom = [[ephemeralCustom layer] retain];
            [ephemeralCustom release];
        }
        [innerPool2 release];
        expect([outlivingDefault delegate] == nil,
               "deallocating a default layer-backed view clears delegate on an outliving backing layer");
        expect([outlivingCustom delegate] == nil,
               "deallocating a custom -makeBackingLayer view clears delegate on an outliving backing layer");
        [outlivingDefault release];
        [outlivingCustom release];

        NSView *toggled = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        [toggled setWantsLayer: YES];
        CALayer *toggledLayer = [[[toggled layer] retain] autorelease];
        [toggled setWantsLayer: NO];
        expect([toggled layer] == nil && [toggledLayer delegate] == nil,
               "setWantsLayer:NO on an unparented default view clears delegate on the detached backing layer");

        CustomBackingView *toggledCustom = [[[CustomBackingView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        [toggledCustom setWantsLayer: YES];
        CALayer *toggledCustomLayer = [[[toggledCustom layer] retain] autorelease];
        [toggledCustom setWantsLayer: NO];
        expect([toggledCustom layer] == nil && [toggledCustomLayer delegate] == nil,
               "setWantsLayer:NO on an unparented custom -makeBackingLayer view detaches layer and clears delegate");

        NSView *layeredParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
        [layeredParent setWantsLayer: YES];
        NSView *unlayeredParent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
        CustomBackingView *implicitCustom = [[[CustomBackingView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        [layeredParent addSubview: implicitCustom];
        CALayer *implicitCustomLayer = [[[implicitCustom layer] retain] autorelease];
        expect(implicitCustomLayer != nil && [implicitCustomLayer delegate] == implicitCustom &&
               implicitCustom->actionQueries == 0,
               "implicitly layer-backed custom -makeBackingLayer subview gets view as delegate without initial action queries");
        [unlayeredParent addSubview: implicitCustom];
        expect([implicitCustom layer] == nil && [implicitCustomLayer delegate] == nil,
               "moving implicitly layer-backed custom -makeBackingLayer subview to unlayered superview tears down backing layer and clears delegate");

        CustomBackingView *cleared = [[[CustomBackingView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        [cleared setWantsLayer: YES];
        CALayer *clearedLayer = [[[cleared layer] retain] autorelease];
        [cleared setLayer: nil];
        expect([cleared layer] == nil && [clearedLayer delegate] == nil,
               "setLayer:nil clears delegate on a backing layer owned by the view");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 60, 40)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setReleasedWhenClosed: NO];
        PlainCountingView *drawn = [[[PlainCountingView alloc] initWithFrame: NSMakeRect(0, 0, 60, 40)] autorelease];
        [drawn setWantsLayer: YES];
        [window setContentView: drawn];
        [window orderFront: nil];
        drawn->drawRectCalls = 0;
        drawn->displayLayerCalls = 0;
        drawn->drawLayerCalls = 0;
        [drawn setNeedsDisplay: YES];
        [window displayIfNeeded];
        expect(drawn->drawRectCalls == 1 && drawn->displayLayerCalls == 0 && drawn->drawLayerCalls == 0 && [[drawn layer] contents] != nil,
               "layer-backed view with view as backing layer delegate draws once via drawRect without double-drawing via CALayerDelegate (got rect=%d disp=%d draw=%d)",
               drawn->drawRectCalls, drawn->displayLayerCalls, drawn->drawLayerCalls);

        CustomBackingView *customDisp = [[[CustomBackingView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)] autorelease];
        customDisp->wantsUpdate = YES;
        [customDisp setWantsLayer: YES];
        [[customDisp layer] setNeedsDisplay];
        [[customDisp layer] displayIfNeeded];
        expect(customDisp->displayLayerCalls == 1,
               "custom -makeBackingLayer layer with view delegate forwards displayIfNeeded to -displayLayer: (got %d)",
               customDisp->displayLayerCalls);

        [window close];
        [window release];
    [pool release];
    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    return failures != 0;
}
