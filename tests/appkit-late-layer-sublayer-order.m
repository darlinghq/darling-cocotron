// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
// The sublayers of a layer-backed superview follow its subviews: the view that is last in -subviews has the last
// sublayer. That also holds for a view that gets its layer after the views that follow it did: through -setWantsLayer:
// (a layer is made for it) and through -setLayer: (the application supplies one). Reverse order of the layers' creation
// is the case: a view added first gets its layer last.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Needs no pixel reading; a display or window server is needed
// for the window.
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

static NSInteger indexOfLayer(NSView *superview, NSView *view)
{
    NSArray *sublayers = [[superview layer] sublayers];
    if (sublayers == nil || [view layer] == nil)
        return -1;
    NSUInteger idx = [sublayers indexOfObjectIdenticalTo: [view layer]];
    return idx == NSNotFound ? -1 : (NSInteger) idx;
}

static BOOL inOrder(NSView *superview, NSView *a, NSView *b, NSView *c)
{
    NSInteger ia = indexOfLayer(superview, a), ib = indexOfLayer(superview, b), ic = indexOfLayer(superview, c);
    return ia >= 0 && ib >= 0 && ic >= 0 && ia < ib && ib < ic;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                        styleMask: NSWindowStyleMaskBorderless
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO] autorelease];

        // Use layer-hosting parents (-setLayer: without -setWantsLayer:) so addSubview: does not
        // eagerly create child layers; children acquire layers late via -setWantsLayer: / -setLayer:.
        NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [[window contentView] addSubview: parent];
        [parent setLayer: [CALayer layer]];
        NSView *a = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *b = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *c = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [parent addSubview: a];
        [parent addSubview: b];
        [parent addSubview: c];
        expect([a layer] == nil && [b layer] == nil && [c layer] == nil,
               "layer-hosting parent leaves newly added subviews without layers");
        [c setWantsLayer: YES];
        [b setWantsLayer: YES];
        [a setWantsLayer: YES];
        expect(inOrder(parent, a, b, c), "layers made for the subviews in reverse order are in the order of the subviews");

        NSView *parent2 = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [[window contentView] addSubview: parent2];
        [parent2 setLayer: [CALayer layer]];
        CALayer *appLayer = [CALayer layer];
        [[parent2 layer] addSublayer: appLayer];
        NSView *d = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *plainMid = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *e = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *f = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [parent2 addSubview: d];
        [parent2 addSubview: plainMid];
        [parent2 addSubview: e];
        [parent2 addSubview: f];
        expect([d layer] == nil && [plainMid layer] == nil && [e layer] == nil && [f layer] == nil,
               "layer-hosting parent leaves subviews without layers across plain siblings");
        [f setLayer: [CALayer layer]];
        [e setLayer: [CALayer layer]];
        [d setLayer: [CALayer layer]];
        expect(inOrder(parent2, d, e, f),
               "layers the application supplies in reverse order stay ordered past plain siblings");
        expect([[[parent2 layer] sublayers] indexOfObjectIdenticalTo: appLayer] == 0,
               "application sublayer stays below view sublayers");

        NSView *parent3 = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [[window contentView] addSubview: parent3];
        [parent3 setLayer: [CALayer layer]];
        NSView *g = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *h = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        NSView *i = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [parent3 addSubview: g];
        [parent3 addSubview: h];
        [parent3 addSubview: i];
        [g setWantsLayer: YES];
        [h setWantsLayer: YES];
        [i setWantsLayer: YES];
        expect(inOrder(parent3, g, h, i), "layers made in the order of the subviews stay in that order");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
