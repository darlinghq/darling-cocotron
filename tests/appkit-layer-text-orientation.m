// Copyright (C) 2026 Lubos Dolezel
//
// Text drawn with -[NSString drawInRect:withAttributes:] in a view has to appear upright on screen whatever the view
// is: flipped or not, layer-backed or not, in a flipped or non-flipped superview, with a layer-backed superview or
// with the view layer-backed alone under the window's content view. Each view draws "T" (heavy bar on top), so
// upright text has far more ink in the top third than in the bottom third. The result is read from what is shown:
// the window as composited (CGWindowListCreateImage) when the system can capture it, else the layer's contents
// image for a layer-backed view, else the view rendered through -cacheDisplayInRect:. Every source that is available
// is printed; the exit status follows the first of them in that order. Build without ARC.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { kW = 120, kH = 40 };
static CGFloat gFontSize = 30;
// When not empty (view bounds coordinates, top-down), the ink is counted only inside it.
static NSRect gInkRect;

@interface OrientView : NSView {
    BOOL flipped;
}
- (instancetype) initFlipped: (BOOL) f;
@end

@implementation OrientView
- (instancetype) initFlipped: (BOOL) f {
    self = [super initWithFrame: NSMakeRect(20, 20, kW, kH)];
    flipped = f;
    return self;
}
- (BOOL) isFlipped { return flipped; }
- (void) drawRect: (NSRect) dirty {
    [[NSColor whiteColor] set];
    NSRectFill([self bounds]);
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSFont systemFontOfSize: gFontSize], NSFontAttributeName,
        [NSColor blackColor], NSForegroundColorAttributeName, nil];
    NSSize size = [@"T" sizeWithAttributes: attrs];
    NSRect r = NSMakeRect(([self bounds].size.width - size.width) / 2,
                          ([self bounds].size.height - size.height) / 2, size.width, size.height);
    [@"T" drawInRect: r withAttributes: attrs];
}
@end

@interface Container : NSView {
    BOOL flipped;
}
- (instancetype) initFlipped: (BOOL) f frame: (NSRect) frame;
@end

@implementation Container
- (instancetype) initFlipped: (BOOL) f frame: (NSRect) frame {
    self = [super initWithFrame: frame];
    flipped = f;
    return self;
}
- (BOOL) isFlipped { return flipped; }
@end

// Ink in the top and bottom thirds of a w x h, 8-bit RGBA, top row first buffer.
static void countInkRect(const uint8_t *px, size_t stride, size_t x0, size_t y0, size_t w, size_t h, long *top, long *bottom) {
    *top = *bottom = 0;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            const uint8_t *p = px + (y0 + y) * stride + (x0 + x) * 4;
            if (p[3] > 0 && (p[0] + p[1] + p[2]) / 3 < 128) {
                if (y < h / 3) (*top)++;
                else if (y >= h - h / 3) (*bottom)++;
            }
        }
    }
}

static void countInk(const uint8_t *px, size_t w, size_t h, size_t stride, long *top, long *bottom) {
    countInkRect(px, stride, 0, 0, w, h, top, bottom);
}

static BOOL clampScaledRect(NSRect rect, NSSize boundsSize, size_t pixW, size_t pixH,
                            size_t *x0Out, size_t *y0Out, size_t *wOut, size_t *hOut) {
    if (pixW == 0 || pixH == 0)
        return NO;
    double sx = boundsSize.width > 0 ? (double) pixW / boundsSize.width : 1.0;
    double sy = boundsSize.height > 0 ? (double) pixH / boundsSize.height : 1.0;
    double rx = rect.origin.x * sx, ry = rect.origin.y * sy;
    double rw = rect.size.width * sx, rh = rect.size.height * sy;
    if (rx < 0) { rw += rx; rx = 0; }
    if (ry < 0) { rh += ry; ry = 0; }
    if (rx >= (double) pixW || ry >= (double) pixH || rw <= 0 || rh <= 0)
        return NO;
    size_t x0 = (size_t) rx, y0 = (size_t) ry;
    size_t w = (size_t) rw, h = (size_t) rh;
    if (w == 0) w = 1;
    if (h == 0) h = 1;
    if (w > pixW - x0) w = pixW - x0;
    if (h > pixH - y0) h = pixH - y0;
    *x0Out = x0;
    *y0Out = y0;
    *wOut = w;
    *hOut = h;
    return YES;
}

static uint8_t toByte(CGFloat v) {
    if (v <= 0.0) return 0;
    if (v >= 1.0) return 255;
    return (uint8_t) (v * 255.0);
}

// Draws the sub-rectangle (x, y from the top, w, h) of img with the identity CTM into a buffer and counts the ink.
static BOOL inkOfImage(CGImageRef img, CGRect crop, long *top, long *bottom) {
    if (!img) return NO;
    size_t iw = CGImageGetWidth(img), ih = CGImageGetHeight(img);
    if (iw == 0 || ih == 0) return NO;
    if (crop.size.width <= 0 || crop.size.height <= 0)
        crop = CGRectMake(0, 0, iw, ih);
    CGRect bounds = CGRectMake(0, 0, iw, ih);
    crop = CGRectIntersection(crop, bounds);
    if (CGRectIsEmpty(crop) || crop.size.width < 1 || crop.size.height < 1)
        return NO;
    size_t w = (size_t) crop.size.width, h = (size_t) crop.size.height;
    if (w == 0 || h == 0 || h > SIZE_MAX / 4 / w)
        return NO;
    uint8_t *buf = calloc(w * h, 4);
    if (!buf)
        return NO;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = cs ? CGBitmapContextCreate(buf, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast) : NULL;
    if (cs)
        CGColorSpaceRelease(cs);
    if (!ctx) {
        free(buf);
        return NO;
    }
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
    // Image row 0 is its top; the buffer's row 0 is the top of the context, so an unflipped draw keeps the order.
    CGContextDrawImage(ctx, CGRectMake(-crop.origin.x, -(CGFloat) (ih - crop.origin.y - h), iw, ih), img);
    countInk(buf, w, h, w * 4, top, bottom);
    CGContextRelease(ctx);
    free(buf);
    return YES;
}

static void report(const char *name, const char *src, BOOL ok, long top, long bottom) {
    if (!ok) printf("INFO %s src=%s unavailable\n", name, src);
    else printf("INFO %s src=%s top=%ld bottom=%ld %s\n", name, src, top, bottom, top > bottom ? "UPRIGHT" : "MIRRORED");
}

static int failures;

static void measure(const char *name, NSWindow *window, NSView *view);
static void runCase(BOOL viewFlipped, BOOL layer, BOOL superFlipped, int placement) {
    // placement 0: view directly under a plain content view (only the view layer-backed when layer)
    // placement 1: view inside a layer-backed container
    char name[128];
    snprintf(name, sizeof name, "viewFlipped=%d wantsLayer=%d superFlipped=%d placement=%s", viewFlipped, layer, superFlipped,
             placement ? "layer-superview" : "direct");

    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
        styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing: NSBackingStoreBuffered defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSRect cr = [[window contentView] frame];
    Container *content = [[[Container alloc] initFlipped: superFlipped frame: cr] autorelease];
    [window setContentView: content];
    OrientView *view = [[[OrientView alloc] initFlipped: viewFlipped] autorelease];
    NSView *parent = content;
    if (placement == 1) {
        Container *mid = [[[Container alloc] initFlipped: superFlipped frame: NSMakeRect(0, 0, cr.size.width, cr.size.height)] autorelease];
        [mid setWantsLayer: YES];
        [content addSubview: mid];
        parent = mid;
    }
    [parent addSubview: view];
    [view setWantsLayer: layer];
    [window orderFront: nil];
    measure(name, window, view);
}

static void printFlags(const char *name, const char *what, NSView *view) {
    CALayer *l = [view layer];
    if (!l) { printf("INFO %s %s layer=none\n", name, what); return; }
    int gf = [l respondsToSelector: @selector(isGeometryFlipped)] ? (int) [l isGeometryFlipped] : -1;
    int cf = [l respondsToSelector: @selector(contentsAreFlipped)] ? (int) [l contentsAreFlipped] : -1;
    printf("INFO %s %s layer.geometryFlipped=%d layer.contentsAreFlipped=%d\n", name, what, gf, cf);
}

static void measure(const char *name, NSWindow *window, NSView *view) {
    for (int i = 0; i < 10; i++) {
        [window displayIfNeeded];
        [view display];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }

    if ([view layer]) {
        CALayer *l = [view layer];
        int gf = [l respondsToSelector: @selector(isGeometryFlipped)] ? (int) [l isGeometryFlipped] : -1;
        int cf = [l respondsToSelector: @selector(contentsAreFlipped)] ? (int) [l contentsAreFlipped] : -1;
        printf("INFO %s layer.geometryFlipped=%d layer.contentsAreFlipped=%d\n", name, gf, cf);
    }

    long lt = 0, lb = 0, wt = 0, wb = 0, ct = 0, cb = 0;
    BOOL haveLayer = NO, haveWindow = NO, haveCache = NO;

    if ([view layer]) {
        id contents = [[view layer] contents];
        if (contents && CFGetTypeID((CFTypeRef) contents) == CGImageGetTypeID()) {
            CGImageRef img = (CGImageRef) contents;
            CGRect crop = CGRectZero;
            size_t x0, y0, cw, ch;
            if (!NSIsEmptyRect(gInkRect) &&
                clampScaledRect(gInkRect, [view bounds].size, CGImageGetWidth(img), CGImageGetHeight(img),
                                &x0, &y0, &cw, &ch))
                crop = CGRectMake(x0, y0, cw, ch);
            haveLayer = NSIsEmptyRect(gInkRect) || !CGRectIsEmpty(crop)
                ? inkOfImage(img, crop, &lt, &lb) : NO;
        }
        report(name, "layer-contents", haveLayer, lt, lb);
    }

    CGWindowID wid = (CGWindowID) [window windowNumber];
    CGImageRef grab = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, wid,
                                              kCGWindowImageBoundsIgnoreFraming);
    if (grab) {
        NSRect vr = [view convertRect: [view bounds] toView: nil];
        NSRect fr = [window frame];
        CGFloat scale = fr.size.width > 0 ? (CGFloat) CGImageGetWidth(grab) / fr.size.width : 1;
        CGRect crop = CGRectMake(vr.origin.x * scale, (fr.size.height - vr.origin.y - vr.size.height) * scale,
                                 vr.size.width * scale, vr.size.height * scale);
        if (!NSIsEmptyRect(gInkRect))
            crop = CGRectMake(crop.origin.x + gInkRect.origin.x * scale, crop.origin.y + gInkRect.origin.y * scale,
                              gInkRect.size.width * scale, gInkRect.size.height * scale);
        haveWindow = inkOfImage(grab, crop, &wt, &wb);
        if (haveWindow && wt + wb == 0) haveWindow = NO;
        CGImageRelease(grab);
    }
    report(name, "window-grab", haveWindow, wt, wb);

    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    if (rep) {
        [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
        NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
        if (pw > 0 && ph > 0 && (size_t) ph <= SIZE_MAX / 4 / (size_t) pw) {
            size_t w = (size_t) pw, h = (size_t) ph;
            uint8_t *buf = calloc(w * h, 4);
            if (buf) {
                for (size_t y = 0; y < h; y++) {
                    for (size_t x = 0; x < w; x++) {
                        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace deviceRGBColorSpace]];
                        uint8_t *p = buf + (y * w + x) * 4;
                        if (c) {
                            p[0] = toByte([c redComponent]);
                            p[1] = toByte([c greenComponent]);
                            p[2] = toByte([c blueComponent]);
                            p[3] = toByte([c alphaComponent]);
                        }
                    }
                }
                if (NSIsEmptyRect(gInkRect)) {
                    countInk(buf, w, h, w * 4, &ct, &cb);
                    haveCache = YES;
                } else {
                    size_t x0, y0, cw, ch;
                    if (clampScaledRect(gInkRect, [view bounds].size, w, h, &x0, &y0, &cw, &ch)) {
                        countInkRect(buf, w * 4, x0, y0, cw, ch, &ct, &cb);
                        haveCache = YES;
                    }
                }
                free(buf);
            }
        }
    }
    report(name, "view-cache", haveCache, ct, cb);

    const char *src; long top, bottom;
    if (haveWindow) { src = "window-grab"; top = wt; bottom = wb; }
    else if (haveLayer) { src = "layer-contents"; top = lt; bottom = lb; }
    else if (haveCache) { src = "view-cache"; top = ct; bottom = cb; }
    else { src = "none"; top = bottom = 0; }
    BOOL pass = top > bottom && top + bottom > 0;
    printf("%s %s src=%s top=%ld bottom=%ld\n", pass ? "PASS" : "FAIL", name, src, top, bottom);
    if (!pass) failures++;
    [window orderOut: nil];
    [window close];
}

// Inherited-layer chain: only the root has wantsLayer. flips lists the flipped state of each view below the root,
// the last one being the leaf that draws the text. xcode: the frames of the Xcode jump bar chain (NB, BC, JB, PC).
static NSView *buildChain(NSView *parent, NSRect rootFrame, const char *flips, BOOL xcode, NSMutableArray *chain) {
    Container *root = [[[Container alloc] initFlipped: NO frame: rootFrame] autorelease];
    [root setWantsLayer: YES];
    [parent addSubview: root];
    [chain addObject: root];
    NSView *cur = root;
    size_t n = strlen(flips);
    NSRect xf[4] = { NSMakeRect(0, rootFrame.size.height - 28, 369, 28), NSMakeRect(0, 0, 369, 27),
                     NSMakeRect(72, 0, 265, 27), NSMakeRect(0, 0, 265, 27) };
    for (size_t i = 0; i < n; i++) {
        BOOL f = flips[i] == '1';
        NSView *v;
        if (i + 1 == n) {
            v = [[[OrientView alloc] initFlipped: f] autorelease];
            [v setFrame: xcode ? xf[i] : NSMakeRect(20, 20, kW, kH)];
        } else {
            v = [[[Container alloc] initFlipped: f frame: xcode ? xf[i] : [cur bounds]] autorelease];
        }
        [cur addSubview: v];
        [chain addObject: v];
        cur = v;
    }
    return cur;
}

static void runChain(const char *flips, BOOL xcode) {
    char name[128];
    snprintf(name, sizeof name, "%s[%s]", xcode ? "xcode-chain" : "chain", flips);
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, xcode ? 900 : 200)
        styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing: NSBackingStoreBuffered defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSMutableArray *chain = [NSMutableArray array];
    NSRect rf = xcode ? NSMakeRect(0, 0, 369, 900) : NSMakeRect(0, 0, 300, 200);
    NSView *leaf = buildChain([window contentView], rf, flips, xcode, chain);
    [window orderFront: nil];
    measure(name, window, leaf);
    for (NSUInteger i = 0; i < [chain count]; i++) {
        char what[32];
        snprintf(what, sizeof what, "view%lu", (unsigned long) i);
        printFlags(name, what, [chain objectAtIndex: i]);
    }
}

static const char *kChains[] = { "1", "11", "101", "1001", "01", "001" };
enum { kChainCount = 6 };

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int vf = 0; vf < 2; vf++)
            for (int sf = 0; sf < 2; sf++) {
                runCase(vf, NO, sf, 0);
                runCase(vf, YES, sf, 0);
                runCase(vf, YES, sf, 1);
            }
        for (int i = 0; i < kChainCount; i++)
            runChain(kChains[i], NO);
    }
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    fflush(stdout);
    return failures != 0;
}
