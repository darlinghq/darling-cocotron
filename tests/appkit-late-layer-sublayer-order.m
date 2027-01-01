// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
// The sublayers of a layer-backed or layer-hosting superview follow its subviews: the view that is last in -subviews
// has the last sublayer. That also holds for a view that gets its layer after the views that follow it did: through
// -setWantsLayer: (a layer is made for it) and through -setLayer: (the application supplies one), and when an earlier
// subview of a layer-backed superview loses its layer and gets one again.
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

static NSUInteger indexOfLayer(NSView *superview, NSView *view)
{
    CALayer *viewLayer = [view layer];
    NSArray *sublayers = [[superview layer] sublayers];
    if (viewLayer == nil || sublayers == nil)
        return NSNotFound;
    return [sublayers indexOfObjectIdenticalTo: viewLayer];
}

static BOOL inOrder(NSView *superview, NSView *a, NSView *b, NSView *c)
{
    NSUInteger ia = indexOfLayer(superview, a);
    NSUInteger ib = indexOfLayer(superview, b);
    NSUInteger ic = indexOfLayer(superview, c);
    return ia != NSNotFound && ib != NSNotFound && ic != NSNotFound && ia < ib && ib < ic;
}

static NSView *makeView(NSRect frame)
{
    return [[[NSView alloc] initWithFrame: frame] autorelease];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSRect half = NSMakeRect(0, 0, 50, 50);
        NSRect full = NSMakeRect(0, 0, 100, 100);

        // Layer-hosting parent (setLayer: without setWantsLayer:): adding subviews does not eagerly create layers.
        NSView *parent = makeView(full);
        [[window contentView] addSubview: parent];
        [parent setLayer: [CALayer layer]];
        NSView *a = makeView(half);
        NSView *b = makeView(half);
        NSView *c = makeView(half);
        [parent addSubview: a];
        [parent addSubview: b];
        [parent addSubview: c];
        expect([a layer] == nil && [b layer] == nil && [c layer] == nil,
               "subviews of a layer-hosting parent start without layers");
        [c setWantsLayer: YES];
        [b setWantsLayer: YES];
        [a setWantsLayer: YES];
        expect(inOrder(parent, a, b, c), "layers made for the subviews in reverse order are in the order of the subviews");

        NSView *parent2 = makeView(full);
        [[window contentView] addSubview: parent2];
        [parent2 setLayer: [CALayer layer]];
        NSView *d = makeView(half);
        NSView *e = makeView(half);
        NSView *f = makeView(half);
        [parent2 addSubview: d];
        [parent2 addSubview: e];
        [parent2 addSubview: f];
        expect([d layer] == nil && [e layer] == nil && [f layer] == nil,
               "subviews of the second layer-hosting parent start without layers");
        [f setLayer: [CALayer layer]];
        [e setLayer: [CALayer layer]];
        [d setLayer: [CALayer layer]];
        expect(inOrder(parent2, d, e, f), "layers the application supplies in reverse order are in the order of the subviews");

        NSView *parent3 = makeView(full);
        [[window contentView] addSubview: parent3];
        [parent3 setLayer: [CALayer layer]];
        NSView *g = makeView(half);
        NSView *h = makeView(half);
        NSView *i = makeView(half);
        [parent3 addSubview: g];
        [parent3 addSubview: h];
        [parent3 addSubview: i];
        expect([g layer] == nil && [h layer] == nil && [i layer] == nil,
               "subviews of the third layer-hosting parent start without layers");
        [g setWantsLayer: YES];
        [h setWantsLayer: YES];
        [i setWantsLayer: YES];
        expect(inOrder(parent3, g, h, i), "layers made in the order of the subviews stay in that order");

        // Layer-backed parent where an earlier subview loses its layer and gets a new one while later siblings already have layers.
        NSView *parent4 = makeView(full);
        [[window contentView] addSubview: parent4];
        [parent4 setWantsLayer: YES];
        NSView *j = makeView(half);
        NSView *k = makeView(half);
        NSView *l = makeView(half);
        [parent4 addSubview: j];
        [parent4 addSubview: k];
        [parent4 addSubview: l];
        [j setLayer: nil];
        expect([j layer] == nil && [k layer] != nil && [l layer] != nil,
               "clearing the first subview's layer leaves later siblings layered");
        [j setWantsLayer: YES];
        expect(inOrder(parent4, j, k, l), "re-creating the first subview's layer puts it back below later siblings");

        [window release];
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
