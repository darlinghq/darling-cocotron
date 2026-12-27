// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
#ifndef ONYX2D_FT_GLYPH_RENDER_MOCK_H
#define ONYX2D_FT_GLYPH_RENDER_MOCK_H

#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef unsigned char BOOL;
#define YES 1
#define NO 0
#ifndef nil
#define nil ((id)0)
#endif
#ifndef MAX
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#endif
#ifndef MIN
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#endif
#define RI_INT_MIN(a, b) ((a) < (b) ? (a) : (b))
#define NSLog(...) do {} while (0)

typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef unsigned short O2Glyph;
typedef float O2Float;
typedef unsigned long CFTypeID;
typedef const void *CFTypeRef;
typedef const void *CFPropertyListRef;
typedef const void *CFStringRef;
typedef void *O2ColorSpaceRef;
typedef struct { O2Float x, y; } NSPoint;
typedef struct { O2Float width, height; } O2Size;
typedef struct { O2Float a, b, c, d, tx, ty; } O2AffineTransform;
typedef long FT_Fixed;
typedef void *FT_Face;

typedef struct { uint8_t b, g, r, a; } O2argb8u;
typedef struct { O2Float a, r, g, b; } O2argb32f; // Matches O2argb32f.h field order.
typedef struct { FT_Fixed xx, xy, yx, yy; } O2FreeTypeGlyphMatrix;
typedef struct { int width, rows, pitch; unsigned char *buffer; } FT_Bitmap;

// Matches Onyx2D/include/Onyx2D/O2Context.h enum values.
typedef enum {
    kO2BlendModeNormal = 0,
    kO2BlendModeMultiply = 1,
    kO2BlendModeClear = 16,
    kO2BlendModeCopy = 17,
    kO2BlendModeSourceIn = 18,
    kO2BlendModeSourceOut = 19,
    kO2BlendModeSourceAtop = 20,
    kO2BlendModeDestinationOver = 21,
    kO2BlendModeXOR = 25,
    kO2BlendModePlusDarker = 26,
    kO2BlendModePlusLighter = 27,
} O2BlendMode;

enum {
    kO2TextInvisible = 3,
    O2FreeTypeGlyphAntialiased = 1,
    COVERAGE_MULTIPLIER = 256,
};

typedef void (*O2BlendSpan_argb8u)(O2argb8u *src, O2argb8u *dst, int length);

static inline uint32_t inverseCoverage(uint32_t coverage) { return COVERAGE_MULTIPLIER - coverage; }
static inline uint32_t multiplyByCoverage(uint32_t value, uint32_t coverage) { return (value * coverage) / COVERAGE_MULTIPLIER; }
static inline uint32_t O2Image_16u_div_255(uint32_t t) { t = t + 0x80; return ((t >> 8) + t) >> 8; }
static inline uint8_t O2Image_8u_mul_8u_div_255(uint8_t c, uint8_t a) { return (uint8_t)O2Image_16u_div_255(c * a); }
static inline uint32_t Mul8x2(uint32_t pair, uint32_t alpha) {
    const uint32_t rbmask = 0x00FF00FF;
    pair &= rbmask;
    uint32_t i = alpha * pair + 0x800080;
    return (i + ((i >> 8) & rbmask)) >> 8 & rbmask;
}
static inline O2argb8u O2argb8uMultiplyByCoverageNoBypass(O2argb8u r, unsigned v) {
    r.r = (uint8_t)multiplyByCoverage(r.r, v);
    r.g = (uint8_t)multiplyByCoverage(r.g, v);
    r.b = (uint8_t)multiplyByCoverage(r.b, v);
    r.a = (uint8_t)multiplyByCoverage(r.a, v);
    return r;
}
static inline O2argb8u O2argb8uMultiplyByCoverage(O2argb8u r, unsigned v) {
    return (v != COVERAGE_MULTIPLIER) ? O2argb8uMultiplyByCoverageNoBypass(r, v) : r;
}
static inline O2argb8u O2argb8uAdd(O2argb8u a, O2argb8u b) {
    a.r = (uint8_t)RI_INT_MIN((unsigned)a.r + (unsigned)b.r, 255);
    a.g = (uint8_t)RI_INT_MIN((unsigned)a.g + (unsigned)b.g, 255);
    a.b = (uint8_t)RI_INT_MIN((unsigned)a.b + (unsigned)b.b, 255);
    a.a = (uint8_t)RI_INT_MIN((unsigned)a.a + (unsigned)b.a, 255);
    return a;
}
static inline O2argb32f O2argb32fInit(O2Float r, O2Float g, O2Float b, O2Float a) {
    O2argb32f c = { a, r, g, b }; return c;
}
static inline O2Float clamp01(O2Float v) { return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v); }
static inline O2argb32f O2argb32fClamp(O2argb32f c) {
    return O2argb32fInit(clamp01(c.r), clamp01(c.g), clamp01(c.b), clamp01(c.a));
}
static inline O2argb32f O2argb32fPremultiply(O2argb32f c) {
    return O2argb32fInit(c.r * c.a, c.g * c.a, c.b * c.a, c.a);
}
static inline O2argb8u O2argb8uFromO2argb32f(O2argb32f c) {
    O2argb8u r;
    r.r = (uint8_t)(c.r * 255.0f + 0.5f);
    r.g = (uint8_t)(c.g * 255.0f + 0.5f);
    r.b = (uint8_t)(c.b * 255.0f + 0.5f);
    r.a = (uint8_t)(c.a * 255.0f + 0.5f);
    return r;
}
static inline NSPoint NSMakePoint(O2Float x, O2Float y) { NSPoint p = { x, y }; return p; }
static inline O2Size O2SizeMake(O2Float w, O2Float h) { O2Size s = { w, h }; return s; }
static inline O2AffineTransform O2AffineTransformMakeScale(O2Float x, O2Float y) {
    O2AffineTransform t = { x, 0, 0, y, 0, 0 }; return t;
}
static inline NSPoint O2PointApplyAffineTransform(NSPoint p, O2AffineTransform t) {
    return NSMakePoint(t.a * p.x + t.c * p.y + t.tx, t.b * p.x + t.d * p.y + t.ty);
}
static inline O2Size O2SizeApplyAffineTransform(O2Size s, O2AffineTransform t) {
    return O2SizeMake(t.a * s.width + t.c * s.height, t.b * s.width + t.d * s.height);
}

// Color mock.
typedef struct { size_t count; O2Float comp[5]; int cmyk_ok; } MockColor;
typedef MockColor *O2ColorRef;
static size_t O2ColorGetNumberOfComponents(O2ColorRef c) { return c->count; }
static const O2Float *O2ColorGetComponents(O2ColorRef c) { return c->comp; }
static O2ColorSpaceRef O2ColorGetColorSpace(O2ColorRef c) { return c; }
static BOOL O2ColorConvertComponentsToDeviceRGB(O2ColorSpaceRef cs, const O2Float *in, O2Float *out) {
    MockColor *c = (MockColor *)cs;
    if (!c->cmyk_ok) return NO;
    O2Float k = 1.0f - in[3];
    out[0] = (1.0f - in[0]) * k; out[1] = (1.0f - in[1]) * k; out[2] = (1.0f - in[2]) * k; out[3] = in[4];
    return YES;
}

// Thread-safe immutable CFPreferences mock (zero writes inside CFPreferencesCopyValue).
#define kCFPreferencesAnyApplication ((CFStringRef)1)
#define kCFPreferencesCurrentUser ((CFStringRef)2)
#define kCFPreferencesAnyHost ((CFStringRef)3)
#define kCFNumberIntType 9
#define CFSTR(x) ((CFStringRef)(x))
typedef struct { CFTypeID type; } MockCFPref;
static const MockCFPref g_pref_num = { 42 };
static const MockCFPref g_pref_str = { 99 };
static int g_pref_present;
static int g_pref_is_number = 1;
static int g_pref_value = 2;
static int g_cfprefs_calls;
static int g_face_calls;
static int g_face_calls_at_cfprefs;
static int g_read_calls;
static int g_write_calls;

static CFTypeID CFNumberGetTypeID(void) { return 42; }
static CFTypeID CFGetTypeID(CFTypeRef p) { return ((const MockCFPref *)p)->type; }
static BOOL CFNumberGetValue(CFTypeRef p, int t, int *out) {
    (void)p; (void)t;
    *out = __atomic_load_n(&g_pref_value, __ATOMIC_RELAXED);
    return YES;
}
static void CFRelease(CFTypeRef p) { (void)p; }
static CFPropertyListRef CFPreferencesCopyValue(CFStringRef k, CFStringRef app, CFStringRef user, CFStringRef host) {
    (void)k; (void)app; (void)user; (void)host;
    __atomic_fetch_add(&g_cfprefs_calls, 1, __ATOMIC_RELAXED);
    __atomic_store_n(&g_face_calls_at_cfprefs, __atomic_load_n(&g_face_calls, __ATOMIC_RELAXED), __ATOMIC_RELAXED);
    if (!__atomic_load_n(&g_pref_present, __ATOMIC_RELAXED)) return NULL;
    return __atomic_load_n(&g_pref_is_number, __ATOMIC_RELAXED) ? &g_pref_num : &g_pref_str;
}

// Minimal refcounted ObjC runtime scaffolding.
id class_createInstance(Class cls, size_t extraBytes);
@interface NSString { Class isa; } @end
@implementation NSString @end
@interface NSObject { Class isa; int _refcount; }
+ (id)alloc;
- (id)init;
- (void)release;
- (void)dealloc;
@end
@implementation NSObject
+ (id)alloc { NSObject *o = class_createInstance(self, 0); if (o) o->_refcount = 1; return o; }
- (id)init { return self; }
- (void)release { if (__atomic_fetch_sub(&_refcount, 1, __ATOMIC_ACQ_REL) == 1) [self dealloc]; }
- (void)dealloc { free(self); }
@end

#if RUN_BENCH
@interface O2Paint_color : NSObject { @public O2argb8u _color; BOOL _opaque; }
- (id)initWithRed:(O2Float)r green:(O2Float)g blue:(O2Float)b alpha:(O2Float)a;
@end
@implementation O2Paint_color
- (id)initWithRed:(O2Float)r green:(O2Float)g blue:(O2Float)b alpha:(O2Float)a {
    if ((self = [super init]) != nil) {
        _opaque = (a == 1.0f);
        _color = O2argb8uFromO2argb32f(O2argb32fPremultiply(O2argb32fClamp(O2argb32fInit(r, g, b, a))));
    }
    return self;
}
@end
#endif

typedef struct O2Surface {
    int width, height;
    BOOL use_direct;
    O2argb8u *pixels;
    O2argb8u *(*_read_argb8u)(struct O2Surface *s, int x, int y, O2argb8u *buf, int len);
    pthread_mutex_t lock;
} O2Surface;

static inline O2Surface make_surface(int w, int h, BOOL direct, O2argb8u *px,
                                     O2argb8u *(*rd)(O2Surface *, int, int, O2argb8u *, int)) {
    O2Surface s;
    s.width = w; s.height = h; s.use_direct = direct; s.pixels = px; s._read_argb8u = rd;
    pthread_mutex_init(&s.lock, NULL);
    return s;
}
static inline void destroy_surface(O2Surface *s) { pthread_mutex_destroy(&s->lock); }

static O2argb8u *mock_read_argb8u(O2Surface *s, int x, int y, O2argb8u *buf, int len) {
    __atomic_fetch_add(&g_read_calls, 1, __ATOMIC_RELAXED);
    O2argb8u *row = s->pixels + (size_t)y * (size_t)s->width + (size_t)x;
    if (s->use_direct) return row;
    memcpy(buf, row, (size_t)len * sizeof(O2argb8u));
    return NULL;
}
static void O2SurfaceWriteSpan_argb8u_PRE(O2Surface *s, int x, int y, O2argb8u *buf, int len) {
    __atomic_fetch_add(&g_write_calls, 1, __ATOMIC_RELAXED);
    memcpy(s->pixels + (size_t)y * (size_t)s->width + (size_t)x, buf, (size_t)len * sizeof(O2argb8u));
}
static void O2SurfaceLock(O2Surface *s) { pthread_mutex_lock(&s->lock); }
static void O2SurfaceUnlock(O2Surface *s) { pthread_mutex_unlock(&s->lock); }
static O2Surface *O2LayerGetSurface(id layer) { (void)layer; return NULL; }

@interface LayerStackMock : NSObject @end
@implementation LayerStackMock
- (NSUInteger)count { return 0; }
- (id)lastObject { return nil; }
@end

@interface O2Font_freetype : NSObject { @public FT_Face _face; }
- (FT_Face)face;
- (BOOL)hasColorBitmaps;
@end
@implementation O2Font_freetype
- (FT_Face)face { __atomic_fetch_add(&g_face_calls, 1, __ATOMIC_RELAXED); return _face; }
- (BOOL)hasColorBitmaps { return NO; }
@end

@interface O2FreeTypeCachedGlyph : NSObject { @public FT_Bitmap bitmap; NSInteger left, top; } @end
@implementation O2FreeTypeCachedGlyph @end

@interface O2GState : NSObject {
@public
    O2ColorRef _fillColor;
    O2Float _alpha;
    O2BlendMode _blendMode;
    int _textDrawingMode;
    BOOL _shouldAntialias, _shouldSmoothFonts;
    O2Float _pointSize;
    O2Font_freetype *_font;
}
@end
@implementation O2GState @end

@interface O2Context_builtin : NSObject {
@public
    O2Surface *_surface;
    LayerStackMock *_layerStack;
    O2GState *_gState;
    int _vpx, _vpy, _vpwidth, _vpheight;
    BOOL _allowsAntialiasing, _allowsFontSmoothing;
    BOOL _allowsFontSubpixelPositioning, _shouldSubpixelPositionFonts;
    BOOL _allowsFontSubpixelQuantization, _shouldSubpixelQuantizeFonts;
    O2BlendSpan_argb8u _blend_argb8u_PRE;
}
- (void)establishFontStateInDeviceIfDirty;
- (BOOL)beginShadowGroup;
- (void)endTransparencyLayer;
- (BOOL)showColorGlyph: (O2Glyph)glyph;
@end
@implementation O2Context_builtin
- (void)establishFontStateInDeviceIfDirty {}
- (BOOL)beginShadowGroup { return NO; }
- (void)endTransparencyLayer {}
- (BOOL)showColorGlyph: (O2Glyph)glyph { return NO; }
@end

@interface O2Context_builtin_FT : O2Context_builtin { @public uint8_t _fontSmoothingCached; } @end

static O2GState *O2ContextCurrentGState(O2Context_builtin *c) { return c->_gState; }
static O2AffineTransform O2ContextGetTextRenderingMatrix(O2Context_builtin *c) {
    (void)c; O2AffineTransform t = { 1, 0, 0, -1, 0, 0 }; return t;
}
static O2Float O2GStatePointSize(O2GState *g) { return g->_pointSize; }
static NSUInteger O2FreeTypeSubpixelSteps(BOOL q) { return q ? 4 : 16; }
static void O2ContextGetDefaultAdvances(O2Context_builtin *c, const O2Glyph *g, O2Size *out, NSUInteger n) {
    (void)c; for (NSUInteger i = 0; i < n; i++) out[i] = O2SizeMake((O2Float)(g[i] % 13 + 3), 0);
}
static void O2ContextConcatAdvancesToTextMatrix(O2Context_builtin *c, const O2Size *adv, NSUInteger n) {
    (void)c; (void)adv; (void)n;
}
static unsigned g_last_smoothing;
static O2FreeTypeCachedGlyph *g_mock_glyph;
static O2FreeTypeCachedGlyph *O2FontFreeTypeRasterizeGlyphLocked(
        O2Font_freetype *font, O2Glyph glyph, O2Float pointSize,
        const O2FreeTypeGlyphMatrix *matrix, unsigned options,
        unsigned smoothing, unsigned subpixelIndex, unsigned subpixelSteps, BOOL *outOwned) {
    (void)font; (void)glyph; (void)pointSize; (void)matrix; (void)options; (void)subpixelIndex; (void)subpixelSteps;
    __atomic_store_n(&g_last_smoothing, smoothing, __ATOMIC_RELAXED);
    *outOwned = NO;
    return g_mock_glyph;
}
static uint64_t now_ns(void) __attribute__((unused));
static uint64_t now_ns(void) { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec; }
static int cmp_double(const void *a, const void *b) __attribute__((unused));
static int cmp_double(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }

#endif
