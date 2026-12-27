// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
// Host differential equivalence, call-count, leak, and benchmark harness for CoreText/CTLine.m.
#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "KTDefaultIgnorables.h"

#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define MIN(a, b) ((a) < (b) ? (a) : (b))

typedef long CFIndex;
typedef unsigned short UniChar;
typedef unsigned short CGGlyph;
typedef unsigned char UInt8;
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CFIndex location, length; } CFRange;

static inline CFRange CFRangeMake(CFIndex loc, CFIndex len) { return (CFRange){loc, len}; }
static const CGSize CGSizeZero = {0, 0};
static inline CGPoint CGPointMake(CGFloat x, CGFloat y) { return (CGPoint){x, y}; }

typedef const void *CFTypeRef;
typedef void *CFAllocatorRef;
typedef const void *CFStringRef;
typedef const void *CFDictionaryRef;
typedef void *CFMutableDictionaryRef;
typedef const void *CFArrayRef;
typedef void *CFMutableArrayRef;
typedef const void *CFDataRef;
typedef const void *CFCharacterSetRef;
typedef const void *CFAttributedStringRef;
typedef const void *CTFontRef;
typedef const void *CTLineRef;
typedef int CTFontOrientation;

static const CFAllocatorRef kCFAllocatorDefault = NULL;
static const CTFontOrientation kCTFontOrientationDefault = 0;
static const char *kCTFontAttributeName = "kCTFontAttributeName";
static const char *kCTKernAttributeName = "kCTKernAttributeName";
static const char *kCTTrackingAttributeName = "kCTTrackingAttributeName";
static const char *kCFCharacterSetNonBase = "kCFCharacterSetNonBase";
static const char *KTRunAttributesKey = "KTRunAttributesKey";
static const char *KTRunGlyphsKey = "KTRunGlyphsKey";
static const char *KTRunPositionsKey = "KTRunPositionsKey";
static const char *KTRunAdvancesKey = "KTRunAdvancesKey";
static const char *KTRunIndicesKey = "KTRunIndicesKey";
static const char *KTRunRangeLocationKey = "KTRunRangeLocationKey";
static const char *KTRunRangeLengthKey = "KTRunRangeLengthKey";
static const char *KTRunGlyphCountKey = "KTRunGlyphCountKey";
static const char *KTRunWidthKey = "KTRunWidthKey";
static const char *KTRunAscentKey = "KTRunAscentKey";
static const char *KTRunDescentKey = "KTRunDescentKey";
static const char *KTRunLeadingKey = "KTRunLeadingKey";

static int kCFTypeDictionaryKeyCallBacks;
static int kCFTypeDictionaryValueCallBacks;
static int kCFTypeArrayCallBacks;

#define CFSTR(s) ((CFStringRef)(s))

// --- Call & allocation counters ---
static long g_calls_get_attrs;
static long g_calls_get_chars;
static long g_calls_get_glyphs;
static long g_calls_get_glyphs_space;
static long g_calls_composed_range;
static long g_calls_pair_kern;
static long g_heap_allocs;
static long g_live_allocs;

static void reset_counters(void) {
    g_calls_get_attrs = 0;
    g_calls_get_chars = 0;
    g_calls_get_glyphs = 0;
    g_calls_get_glyphs_space = 0;
    g_calls_composed_range = 0;
    g_calls_pair_kern = 0;
    g_heap_allocs = 0;
}

static void *tracked_malloc(size_t n) {
    g_heap_allocs++;
    g_live_allocs++;
    return malloc(n);
}
static void *tracked_calloc(size_t c, size_t n) {
    g_heap_allocs++;
    g_live_allocs++;
    return calloc(c, n);
}
static void tracked_free(void *p) {
    if (p) g_live_allocs--;
    free(p);
}

// Track allocations strictly inside the extracted CTLine code.
#define malloc tracked_malloc
#define calloc tracked_calloc
#define free tracked_free

// --- Mock font & strings ---
typedef struct {
    bool missing_non_ascii;
    bool missing_u2028;
    bool missing_fe0f;
    bool missing_fe00;
    bool has_space;
    bool enable_kerning;
    CGFloat ascent, descent, leading;
} MockFont;

typedef struct {
    const UniChar *chars;
    CFIndex len;
} MockString;

typedef struct {
    CTFontRef font;
    bool has_explicit_kern;
} MockAttrs;

typedef struct {
    CFIndex start, end;
    MockAttrs attrs;
} AttrSpan;

typedef struct {
    MockString str;
    const AttrSpan *spans;
    size_t span_count;
} MockAttrString;

typedef struct {
    bool is_cluster;
    CFIndex loc, len;
    CFIndex glyph_count;
    CGGlyph glyphs[256];
    CGPoint positions[256];
    CGSize advances[256];
    CFIndex indices[256];
    CGFloat width;
    CGFloat ascent, descent, leading;
} CapturedRun;

typedef struct {
    CapturedRun runs[64];
    size_t run_count;
    CGFloat width, ascent, descent, leading;
    CFRange range;
} CapturedLine;

// Dummy dictionary/array/data wrappers backed by real structs without touching tracked malloc.
#undef malloc
#undef calloc
#undef free

typedef struct {
    const void *key;
    uint8_t bytes[4096];
    size_t len;
} MockData;

typedef struct {
    bool is_cluster;
    CFIndex loc, len, glyph_count;
    CGFloat width, ascent, descent, leading;
    MockData glyphs, positions, advances, indices;
    CTFontRef font;
    bool has_explicit_kern;
} MockRunDict;

typedef struct {
    MockRunDict *items[64];
    size_t count;
} MockRunArray;

static MockRunDict g_run_pool[64];
static size_t g_run_pool_used;
static MockRunArray g_array;
static CapturedLine g_captured;
static bool g_mojave_mode;

static bool lineSeparatorsHaveMojaveMetrics(void) { return g_mojave_mode; }
static bool separatorTakesSpaceAdvance(UniChar c) {
    return (c == 0x000A || c == 0x000D) && lineSeparatorsHaveMojaveMetrics();
}
static bool separatorTakesOwnRunWithoutGlyph(UniChar c) {
    return (c == 0x2028 || c == 0x2029) && lineSeparatorsHaveMojaveMetrics();
}

static bool isCombiningMark(UniChar c) {
    return (c >= 0x0300 && c <= 0x036F) || c == 0xFE0E || c == 0xFE0F || c == 0xFE00;
}

static const int kMockTranscodingHintLen[16] = {
    2, 3, 4, 4, 4, 4, 4, 2, 2, 2, 2, 4, 0, 0, 0, 0,
};

static bool isTranscodingHint(UniChar c) {
    return c >= 0xF860 && c <= 0xF86F;
}

static CFRange mockComposedRange(CFStringRef sref, CFIndex idx) {
    const MockString *s = (const MockString *)sref;
    assert(idx >= 0 && idx < s->len);
    CFIndex start = idx;
    CFIndex end = idx + 1;
    // Surrogate pair handling
    if (s->chars[idx] >= 0xDC00 && s->chars[idx] <= 0xDFFF && idx > 0 &&
        s->chars[idx - 1] >= 0xD800 && s->chars[idx - 1] <= 0xDBFF) {
        start = idx - 1;
    } else if (s->chars[idx] >= 0xD800 && s->chars[idx] <= 0xDBFF && idx + 1 < s->len &&
               s->chars[idx + 1] >= 0xDC00 && s->chars[idx + 1] <= 0xDFFF) {
        end = idx + 2;
    }
    // Combining marks / CGJ U+034F / variation selectors extend backwards and forwards
    while (start > 0 && isCombiningMark(s->chars[start])) {
        start--;
        if (start > 0 && s->chars[start] >= 0xDC00 && s->chars[start] <= 0xDFFF &&
            s->chars[start - 1] >= 0xD800 && s->chars[start - 1] <= 0xDBFF) {
            start--;
        }
    }
    while (end < s->len && isCombiningMark(s->chars[end])) {
        end++;
    }
    // U+034F joins the following character into the cluster as well (matching CFString.c behavior noted in CTLine.m).
    if (start > 0 && s->chars[start - 1] == 0x034F) {
        start--;
        while (start > 0 && (s->chars[start] == 0x034F || isCombiningMark(s->chars[start])))
            start--;
    }
    if (s->chars[end - 1] == 0x034F && end < s->len) {
        end++;
        while (end < s->len && isCombiningMark(s->chars[end]))
            end++;
    }
    // Prefix transcoding hints (matching CFString.c MAX_TRANSCODING_LENGTH + 1 == 5).
    for (CFIndex p = (end > 5 ? end - 5 : 0); p <= start; p++) {
        if (isTranscodingHint(s->chars[p])) {
            CFIndex hint_end = p + kMockTranscodingHintLen[s->chars[p] - 0xF860] + 1;
            if (hint_end >= end && hint_end <= s->len) {
                start = p;
                end = hint_end;
                break;
            }
        }
    }
    return CFRangeMake(start, end - start);
}

static CFRange CFStringGetRangeOfComposedCharactersAtIndex(CFStringRef s, CFIndex idx) {
    g_calls_composed_range++;
    return mockComposedRange(s, idx);
}

static CFCharacterSetRef CFCharacterSetGetPredefined(const char *name) { return name; }
static bool CFCharacterSetIsCharacterMember(CFCharacterSetRef set, UniChar c) {
    (void)set;
    return isCombiningMark(c);
}

static CFStringRef CFAttributedStringGetString(CFAttributedStringRef a) {
    return &((const MockAttrString *)a)->str;
}
static CFIndex CFAttributedStringGetLength(CFAttributedStringRef a) {
    return ((const MockAttrString *)a)->str.len;
}
static CFAttributedStringRef CFAttributedStringCreateCopy(CFAllocatorRef al, CFAttributedStringRef a) {
    (void)al;
    return a;
}
static CFDictionaryRef CFAttributedStringGetAttributes(CFAttributedStringRef a, CFIndex idx, CFRange *eff) {
    g_calls_get_attrs++;
    const MockAttrString *ms = (const MockAttrString *)a;
    for (size_t i = 0; i < ms->span_count; i++) {
        if (idx >= ms->spans[i].start && idx < ms->spans[i].end) {
            if (eff) *eff = CFRangeMake(ms->spans[i].start, ms->spans[i].end - ms->spans[i].start);
            return &ms->spans[i].attrs;
        }
    }
    return NULL;
}
static const void *CFDictionaryGetValue(CFDictionaryRef d, const void *key) {
    assert(d != NULL);
    const MockAttrs *ma = (const MockAttrs *)d;
    if (strcmp((const char *)key, kCTFontAttributeName) == 0) return ma->font;
    if (strcmp((const char *)key, "NSFontAttributeName") == 0) return NULL;
    if (strcmp((const char *)key, kCTKernAttributeName) == 0) return ma->has_explicit_kern ? (const void *)1 : NULL;
    return NULL;
}
// The kerning of a span that has one is 0.
static CGFloat KTCoreTextDictionaryGetFloat(CFDictionaryRef d, const void *key) {
    (void)d;
    (void)key;
    return 0;
}
static void CFStringGetCharacters(CFStringRef sref, CFRange r, UniChar *buf) {
    g_calls_get_chars++;
    const MockString *s = (const MockString *)sref;
    memcpy(buf, s->chars + r.location, (size_t)r.length * sizeof(UniChar));
}
static bool CTFontGetGlyphsForCharacters(CTFontRef fref, const UniChar *chars, CGGlyph *glyphs, CFIndex count) {
    g_calls_get_glyphs++;
    if (count == 1 && chars[0] == ' ') g_calls_get_glyphs_space++;
    const MockFont *f = (const MockFont *)fref;
    bool all = true;
    for (CFIndex i = 0; i < count; i++) {
        UniChar c = chars[i];
        CGGlyph g = 0;
        if (c == ' ') g = f->has_space ? 3 : 0;
        else if (c >= 0x20 && c < 0x7F) g = (CGGlyph)(c - 0x1D);
        else if (c == 0x2028) g = f->missing_u2028 ? 0 : 900;
        else if (c == 0xFE0F) g = f->missing_fe0f ? 0 : 901;
        else if (c == 0xFE00) g = f->missing_fe00 ? 0 : 902;
        else if (f->missing_non_ascii) g = 0;
        else if (c == 0x0301) g = 501;
        else if (c == 0x034F) g = 502;
        else g = (CGGlyph)(1000 + (c & 0xFF));
        glyphs[i] = g;
        if (g == 0) all = false;
    }
    return all;
}
static double CTFontGetAdvancesForGlyphs(CTFontRef fref, CTFontOrientation o, const CGGlyph *glyphs, CGSize *adv, CFIndex count) {
    (void)fref; (void)o;
    double sum = 0;
    for (CFIndex i = 0; i < count; i++) {
        CGFloat w = (glyphs[i] == 3) ? 4.0 : (glyphs[i] == 0 ? 0.0 : (CGFloat)(5 + (glyphs[i] % 7)));
        adv[i] = (CGSize){w, 0};
        sum += w;
    }
    return sum;
}
static CGFloat KTFontGetPairKerning(CTFontRef fref, CGGlyph a, CGGlyph b) {
    g_calls_pair_kern++;
    const MockFont *f = (const MockFont *)fref;
    if (!f->enable_kerning) return 0;
    if (a == (CGGlyph)('A' - 0x1D) && b == (CGGlyph)('V' - 0x1D)) return -1.5;
    if (a == (CGGlyph)('T' - 0x1D) && b == (CGGlyph)('o' - 0x1D)) return -0.75;
    return 0;
}
static CGFloat CTFontGetAscent(CTFontRef f) { return ((const MockFont *)f)->ascent; }
static CGFloat CTFontGetDescent(CTFontRef f) { return ((const MockFont *)f)->descent; }
static CGFloat CTFontGetLeading(CTFontRef f) { return ((const MockFont *)f)->leading; }
