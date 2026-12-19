// QUIRK: removeFromSuperview on a layer-backed view re-sorts remaining subview layers (macOS 10.14.4 and 26.7.3,
// tier 2); further cases cover the other removal entry points and where an application's own sublayer ends.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdarg.h>
#include <stdio.h>

@interface OrderTagView : NSView {
    NSInteger _orderTag;
}
- (NSInteger) orderTag;
- (void) setOrderTag: (NSInteger) tag;
@end

@implementation OrderTagView
- (NSInteger) orderTag { return _orderTag; }
- (void) setOrderTag: (NSInteger) tag { _orderTag = tag; }
@end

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

static OrderTagView *makeTaggedView(NSInteger tag)
{
    OrderTagView *v = [[[OrderTagView alloc] initWithFrame: NSMakeRect(tag * 10, 0, 10, 10)] autorelease];
    [v setOrderTag: tag];
    [v setWantsLayer: YES];
    return v;
}

static void spinRunLoop(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

static NSString *subviewSequence(NSView *parent)
{
    NSMutableString *s = [NSMutableString string];
    for (OrderTagView *v in [parent subviews]) {
        if ([s length] > 0)
            [s appendString: @" "];
        [s appendFormat: @"%ld", (long) [v orderTag]];
    }
    return s;
}

static NSString *sublayerSequence(NSView *parent, CALayer *extraLayer)
{
    NSMutableString *s = [NSMutableString string];
    for (CALayer *layer in [[parent layer] sublayers]) {
        if ([s length] > 0)
            [s appendString: @" "];
        if (extraLayer != nil && layer == extraLayer) {
            [s appendString: @"X"];
            continue;
        }
        NSInteger found = -1;
        for (OrderTagView *v in [parent subviews]) {
            if ([v layer] == layer)
                found = [v orderTag];
        }
        [s appendFormat: @"%ld", (long) found];
    }
    return s;
}

static NSView *makePreparedParent(NSWindow **windowOut)
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 100, 100)
                                              styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setReleasedWhenClosed: NO];
    NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [parent setWantsLayer: YES];
    [w setContentView: parent];
    for (NSInteger i = 1; i <= 4; i++)
        [parent addSubview: makeTaggedView(i)];
    [w orderFront: nil];
    spinRunLoop(0.15);
    [parent layoutSubtreeIfNeeded];
    [w displayIfNeeded];
    spinRunLoop(0.05);
    CALayer *fourth = [[[parent subviews] objectAtIndex: 3] layer];
    if (fourth != nil)
        [[parent layer] insertSublayer: fourth atIndex: 0];
    *windowOut = w;
    return parent;
}

static void closeWindow(NSWindow *w)
{
    [w close];
    [w release];
}

// Observed on macOS 10.14.4 and 26.7.3 (black-box tier 2).
static void test_quirk_remove_from_superview_resorts_sublayers(void)
{
    NSWindow *w = nil;
    NSView *p = makePreparedParent(&w);
    expect([sublayerSequence(p, nil) isEqualToString: @"4 1 2 3"],
           "setup puts sublayers in manual order 4 1 2 3 (got %s)", [sublayerSequence(p, nil) UTF8String]);
    [[[p subviews] objectAtIndex: 1] removeFromSuperview];
    spinRunLoop(0.1);
    expect([subviewSequence(p) isEqualToString: @"1 3 4"] &&
           [sublayerSequence(p, nil) isEqualToString: @"1 3 4"],
           "removeFromSuperview re-sorts remaining sublayers to 1 3 4 (got subviews=%s layers=%s)",
           [subviewSequence(p) UTF8String], [sublayerSequence(p, nil) UTF8String]);
    closeWindow(w);
}

// Other removal paths, and where an application's own sublayer ends (observed on macOS 10.14.4 and 26.7.3).
static void test_other_removal_paths_and_layer_hosting(void)
{
    NSWindow *w = nil;
    NSView *p = makePreparedParent(&w);
    [[[p subviews] objectAtIndex: 1] removeFromSuperviewWithoutNeedingDisplay];
    spinRunLoop(0.05);
    expect([sublayerSequence(p, nil) isEqualToString: @"1 3 4"],
           "removeFromSuperviewWithoutNeedingDisplay re-sorts sublayers to 1 3 4 (got %s)",
           [sublayerSequence(p, nil) UTF8String]);
    closeWindow(w);

    p = makePreparedParent(&w);
    NSArray *sv = [p subviews];
    NSArray *kept = [NSArray arrayWithObjects:
                     [sv objectAtIndex: 0], [sv objectAtIndex: 2], [sv objectAtIndex: 3], nil];
    [p setSubviews: kept];
    spinRunLoop(0.05);
    expect([sublayerSequence(p, nil) isEqualToString: @"1 3 4"],
           "setSubviews dropping a subview without reordering survivors re-sorts sublayers to 1 3 4 (got %s)",
           [sublayerSequence(p, nil) UTF8String]);
    closeWindow(w);

    p = makePreparedParent(&w);
    NSView *other = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [other setWantsLayer: YES];
    OrderTagView *v2 = [[[p subviews] objectAtIndex: 1] retain];
    [other addSubview: v2];
    [v2 release];
    spinRunLoop(0.05);
    expect([sublayerSequence(p, nil) isEqualToString: @"1 3 4"] &&
           [[other subviews] count] == 1,
           "moving a subview to another superview re-sorts the old superview's sublayers to 1 3 4 (got %s)",
           [sublayerSequence(p, nil) UTF8String]);
    closeWindow(w);

    p = makePreparedParent(&w);
    CALayer *extra = [CALayer layer];
    [[p layer] insertSublayer: extra atIndex: 1];
    expect([sublayerSequence(p, extra) isEqualToString: @"4 X 1 2 3"],
           "setup with an application sublayer has 4 X 1 2 3 (got %s)",
           [sublayerSequence(p, extra) UTF8String]);
    [[[p subviews] objectAtIndex: 1] removeFromSuperview];
    spinRunLoop(0.05);
    expect([sublayerSequence(p, extra) isEqualToString: @"X 1 3 4"],
           "an application sublayer ends below the subview layers: X 1 3 4 (got %s)",
           [sublayerSequence(p, extra) UTF8String]);
    [p addSubview: makeTaggedView(5)];
    spinRunLoop(0.05);
    expect([sublayerSequence(p, extra) isEqualToString: @"X 1 3 4 5"],
           "adding a subview keeps the application sublayer below the subview layers: X 1 3 4 5 (got %s)",
           [sublayerSequence(p, extra) UTF8String]);
    while ([[p subviews] count] > 0)
        [[[p subviews] lastObject] removeFromSuperview];
    spinRunLoop(0.05);
    expect([sublayerSequence(p, extra) isEqualToString: @"X"],
           "removing all subviews leaves only the unowned layer (got %s)",
           [sublayerSequence(p, extra) UTF8String]);
    closeWindow(w);

    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
    CALayer *hostRoot = [CALayer layer];
    CALayer *appA = [CALayer layer];
    CALayer *appB = [CALayer layer];
    [hostRoot addSublayer: appA];
    [hostRoot addSublayer: appB];
    [host setLayer: hostRoot];
    [host setWantsLayer: YES];
    NSView *plainChild = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [host addSubview: plainChild];
    [plainChild removeFromSuperview];
    NSArray *hostSublayers = [[host layer] sublayers];
    expect([hostSublayers count] == 2 &&
           [hostSublayers objectAtIndex: 0] == appA &&
           [hostSublayers objectAtIndex: 1] == appB,
           "layer-hosting view keeps application-managed sublayer order when child view is removed");

    OrderTagView *detached = makeTaggedView(9);
    [detached removeFromSuperview];
    expect([detached superview] == nil, "removeFromSuperview on an unparented view is a no-op");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_quirk_remove_from_superview_resorts_sublayers();
        test_other_removal_paths_and_layer_hosting();
    }
    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    return failures != 0;
}
