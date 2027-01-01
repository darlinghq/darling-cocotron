// Copyright (C) 2026 Lubos Dolezel
//
// Text drawn with -[NSString drawInRect:withAttributes:] in a view has to appear upright on screen whatever the view
// is: flipped or not, layer-backed or not, in a flipped or non-flipped superview, with a layer-backed superview or
// with the view layer-backed alone under the window's content view. Each view draws "T" (heavy bar on top), so
// upright text has far more ink in the top third of the rows it inks than in the bottom third. The result is read from what is shown:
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
// Leaf of buildFull: 0 the "T" view, 1 an Xcode-like cell labelled "No Selection" (plus a "TTTT" strip), 2 a cell "T".
static int gLeafKind;
// Level 4 of buildFull: 0 a plain view, else an NSClipView holding the next levels as non-document subviews. 1 unflipped
// document, 2 flipped one (later replaced by an unflipped one), 3 none (later an unflipped one), 4 unflipped (later flipped).
static int gClipMode;
static NSClipView *gClip;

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

@interface WULContainer : NSView {
    BOOL flipped;
}
- (instancetype) initFlipped: (BOOL) f frame: (NSRect) frame;
@end

@implementation WULContainer
- (instancetype) initFlipped: (BOOL) f frame: (NSRect) frame {
    self = [super initWithFrame: frame];
    flipped = f;
    return self;
}
- (BOOL) isFlipped { return flipped; }
- (BOOL) wantsUpdateLayer { return YES; }
- (void) updateLayer {}
@end

// An Xcode-like label: a flipped NSControl whose cell draws an attributed string in -drawInteriorWithFrame:inView:
// with a clip equal to the text rect.
@interface LtoCell : NSActionCell
@end

@implementation LtoCell
- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) view {
    NSMutableParagraphStyle *ps = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
    NSFont *font = [NSFont systemFontOfSize: gLeafKind == 2 ? 20 : 11];
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys: font, NSFontAttributeName, ps, NSParagraphStyleAttributeName,
                           [NSColor blackColor], NSForegroundColorAttributeName, nil];
    NSRect r = gLeafKind == 2 ? NSMakeRect(7, 2, 46, 24) : NSMakeRect(7, 7, 46, 12);
    NSString *text = gLeafKind == 2 ? @"T" : @"No Selection";
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(r);
    [[[[NSAttributedString alloc] initWithString: text attributes: attrs] autorelease] drawInRect: r];
    [NSGraphicsContext restoreGraphicsState];
    if (gLeafKind == 1) {
        NSRect strip = NSMakeRect(60, 7, 100, 12);
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(strip);
        [[[[NSAttributedString alloc] initWithString: @"TTTT" attributes: attrs] autorelease] drawInRect: strip];
        [NSGraphicsContext restoreGraphicsState];
    }
}
@end

@interface LtoControl : NSControl
@end

@implementation LtoControl
+ (Class) cellClass { return [LtoCell class]; }
- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    [self setCell: [[[LtoCell alloc] init] autorelease]];
    return self;
}
- (BOOL) isFlipped { return YES; }
- (void) drawRect: (NSRect) dirty {
    [[NSColor whiteColor] set];
    NSRectFill([self bounds]);
    [[self cell] drawWithFrame: [self bounds] inView: self];
}
@end

static BOOL isInk(const uint8_t *p) {
    return p[3] > 0 && (p[0] + p[1] + p[2]) / 3 < 128;
}

// Ink in the top and bottom thirds of the rows that have any, in a rectangle of an 8-bit RGBA, top row first buffer.
// Thirds of the ink and not of the rectangle: how far down a line of text sits in its rectangle depends on the
// metrics of the font, and says nothing about which way up it is.
static void countInkRect(const uint8_t *px, size_t stride, size_t x0, size_t y0, size_t w, size_t h, long *top, long *bottom) {
    size_t first = h, last = 0;
    *top = *bottom = 0;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            if (isInk(px + (y0 + y) * stride + (x0 + x) * 4)) {
                if (first == h) first = y;
                last = y;
                break;
            }
        }
    }
    if (first == h) return;
    size_t rows = last - first + 1;
    for (size_t y = first; y <= last; y++) {
        for (size_t x = 0; x < w; x++) {
            if (isInk(px + (y0 + y) * stride + (x0 + x) * 4)) {
                if (y - first < rows / 3) (*top)++;
                else if (last - y < rows / 3) (*bottom)++;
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

// Xcode's full view chain, root (level 18) down to the leaf (level 0), flips from the root. Levels 15 and 7 are
// DVTSplitViews (wantsUpdateLayer), level 13 is an NSVisualEffectView, levels 3 to 0 are the jump bar strip.
// With contentOf set, the root becomes that window's contentView; rootFlip >= 0 overrides the root's flip.
static NSView *buildFull(NSView *parent, NSWindow *contentOf, int rootFlip, NSRect rootFrame, BOOL vev, BOOL wul,
                         NSMutableArray *chain) {
    static const char *flips = "0101100100010001001";
    CGFloat W = rootFrame.size.width, H = rootFrame.size.height;
    NSView *cur = nil;
    for (int i = 0; i < 19; i++) {
        int level = 18 - i;
        BOOL f = (i == 0 && rootFlip >= 0) ? rootFlip == 1 : flips[i] == '1';
        BOOL isWul = wul && (level == 15 || level == 7);
        NSRect fr = NSMakeRect(0, 0, W, H);
        if (level == 3) fr = NSMakeRect(0, [cur isFlipped] ? 0 : H - 28, W, 28);
        else if (level == 2) fr = NSMakeRect(0, 0, W, 27);
        else if (level == 1) fr = NSMakeRect(72, 0, 265, 27);
        else if (level == 0) fr = NSMakeRect(0, 0, 265, 27);
        NSView *v;
        if (level == 0 && gLeafKind) v = [[[LtoControl alloc] initWithFrame: fr] autorelease];
        else if (level == 0) { v = [[[OrientView alloc] initFlipped: f] autorelease]; [v setFrame: fr]; }
        else if (level == 4 && gClipMode) {
            NSClipView *clip = [[[NSClipView alloc] initWithFrame: fr] autorelease];
            if (gClipMode != 3) {
                Container *doc = [[[Container alloc] initFlipped: gClipMode == 2 frame: [clip bounds]] autorelease];
                [clip setDocumentView: doc];
            }
            gClip = clip;
            v = clip;
        }
        else if (level == 13 && vev) v = [[[NSVisualEffectView alloc] initWithFrame: fr] autorelease];
        else if (isWul) v = [[[WULContainer alloc] initFlipped: f frame: fr] autorelease];
        else v = [[[Container alloc] initFlipped: f frame: fr] autorelease];
        if (i == 0) { [v setFrame: rootFrame]; [v setWantsLayer: YES];
            if (contentOf) [contentOf setContentView: v]; else [parent addSubview: v]; }
        else [cur addSubview: v];
        [chain addObject: v];
        cur = v;
    }
    return cur;
}

@interface ToolbarDelegate : NSObject <NSToolbarDelegate>
@end
@implementation ToolbarDelegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) t { return [NSArray arrayWithObject: NSToolbarFlexibleSpaceItemIdentifier]; }
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) t { return [NSArray arrayWithObject: NSToolbarFlexibleSpaceItemIdentifier]; }
- (NSToolbarItem *) toolbar: (NSToolbar *) t itemForItemIdentifier: (NSString *) i willBeInsertedIntoToolbar: (BOOL) f { return nil; }
@end

// mode 0: the chain hangs below a plain contentView. 1: the root is the contentView. 2: as 1 with a full size
// content view and a unified toolbar. 3: as 1 with a flipped root. Modes 1 to 3 stay open, stacked at x=1250.
static void runFull(const char *name, BOOL vev, BOOL wul, int mode) {
    NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
    if (mode == 2) mask |= NSWindowStyleMaskFullSizeContentView;
    NSRect cr = NSMakeRect(100, 100, 400, mode ? 150 : 120);
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: cr styleMask: mask backing: NSBackingStoreBuffered defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    if (mode == 2) {
        static ToolbarDelegate *delegate;
        if (!delegate) delegate = [[ToolbarDelegate alloc] init];
        NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"lto"] autorelease];
        [tb setDelegate: delegate];
        [window setToolbar: tb];
        if ([window respondsToSelector: @selector(setToolbarStyle:)])
            [window setToolbarStyle: NSWindowToolbarStyleUnified];
        [window setTitlebarAppearsTransparent: NO];
    }
    if (mode) {
        static int stacked;
        [window setFrameOrigin: NSMakePoint(1250, 800 - 200 * stacked++)];
    }
    NSMutableArray *chain = [NSMutableArray array];
    CGFloat saved = gFontSize;
    gFontSize = 20;
    NSRect rf = mode ? [[window contentView] frame] : NSMakeRect(0, 0, 400, 120);
    rf.origin = NSZeroPoint;
    NSView *leaf = buildFull([window contentView], mode ? window : nil, mode == 3 ? 1 : (mode ? 0 : -1), rf, vev, wul, chain);
    [window orderFront: nil];
    measure(name, window, leaf);
    gFontSize = saved;
    for (NSUInteger i = 0; i < [chain count]; i++) {
        char what[32];
        snprintf(what, sizeof what, "level%d", 18 - (int) i);
        printFlags(name, what, [chain objectAtIndex: i]);
    }
}

// shape 0: the leaf of the full chain; 1: directly in a layer-backed flipped root; 2: in a window without layers.
static void runCell(const char *name, int kind, int shape) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 150)
        styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing: NSBackingStoreBuffered defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSMutableArray *chain = [NSMutableArray array];
    gLeafKind = kind;
    gInkRect = kind == 1 ? NSMakeRect(60, 7, 100, 12) : NSZeroRect;
    NSView *leaf;
    if (shape == 0) leaf = buildFull([window contentView], nil, -1, NSMakeRect(0, 0, 400, 120), YES, YES, chain);
    else {
        Container *root = [[[Container alloc] initFlipped: YES frame: NSMakeRect(0, 0, 400, 150)] autorelease];
        [root setWantsLayer: shape == 1];
        [[window contentView] addSubview: root];
        leaf = [[[LtoControl alloc] initWithFrame: NSMakeRect(0, 0, 265, 27)] autorelease];
        [root addSubview: leaf];
        [chain addObject: root]; [chain addObject: leaf];
    }
    [window orderFront: nil];
    measure(name, window, leaf);
    for (NSUInteger i = 0; i < [chain count]; i++) {
        char what[32];
        snprintf(what, sizeof what, "view%lu", (unsigned long) i);
        printFlags(name, what, [chain objectAtIndex: i]);
    }
    gLeafKind = 0;
    gInkRect = NSZeroRect;
}

static void runClip(const char *name, int mode) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 120)
        styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing: NSBackingStoreBuffered defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSMutableArray *chain = [NSMutableArray array];
    CGFloat saved = gFontSize;
    gFontSize = 20;
    gClipMode = mode;
    NSView *leaf = buildFull([window contentView], nil, -1, NSMakeRect(0, 0, 400, 120), YES, YES, chain);
    gClipMode = 0;
    [window orderFront: nil];
    for (int i = 0; i < 3; i++) {
        [window displayIfNeeded];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
    if (mode == 2 || mode == 3 || mode == 4) {
        Container *doc = [[[Container alloc] initFlipped: mode == 4 frame: [gClip bounds]] autorelease];
        [gClip setDocumentView: doc];
        [gClip setNeedsDisplay: YES];
    }
    measure(name, window, leaf);
    gFontSize = saved;
    printFlags(name, "navbar(level3)", [chain objectAtIndex: 15]);
    printf("INFO %s clip.isFlipped=%d documentView=%s\n", name, (int) [gClip isFlipped],
           [gClip documentView] ? ([[gClip documentView] isFlipped] ? "flipped" : "unflipped") : "none");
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
        runFull("xcode-full", YES, YES, 0);
        runFull("xcode-full-noVEV", NO, YES, 0);
        runFull("xcode-full-noWUL", YES, NO, 0);
        runFull("xcode-full-plain", NO, NO, 0);
        runFull("root-content", YES, YES, 1);
        runFull("root-content-fsc", YES, YES, 2);
        runFull("root-content-flipped", YES, YES, 3);
        runCell("xcode-cell", 1, 0);
        runCell("xcode-cell-plain", 1, 1);
        runCell("xcode-cell-nolayer", 1, 2);
        runCell("xcode-cell-T", 2, 0);
        runClip("clip-navbar", 1);
        runClip("clip-navbar-flipdoc-then-unflipped", 2);
        runClip("clip-navbar-nodoc-then-doc", 3);
        runClip("clip-navbar-unflipped-then-flipdoc", 4);
        runChain("1001", YES);
        for (int i = 0; i < kChainCount; i++)
            runChain(kChains[i], NO);
    }
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    fflush(stdout);
    return failures != 0;
}
