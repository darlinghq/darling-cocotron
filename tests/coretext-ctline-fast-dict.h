// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
static CFMutableDictionaryRef CFDictionaryCreateMutable(CFAllocatorRef al, CFIndex cap, void *kcb, void *vcb) {
    (void)al; (void)cap; (void)kcb; (void)vcb;
    assert(g_run_pool_used < 64);
    MockRunDict *rd = &g_run_pool[g_run_pool_used++];
    memset(rd, 0, sizeof(*rd));
    return rd;
}
static CFMutableDictionaryRef CFDictionaryCreateMutableCopy(CFAllocatorRef al, CFIndex cap, CFDictionaryRef src) {
    (void)al; (void)cap; (void)src;
    return (CFMutableDictionaryRef)src;
}
static void CFDictionarySetValue(CFMutableDictionaryRef d, const void *k, const void *v) {
    if (strcmp((const char *)k, kCTFontAttributeName) == 0) return;
    MockRunDict *rd = (MockRunDict *)d;
    const MockData *md = (const MockData *)v;
    if (strcmp((const char *)k, KTRunGlyphsKey) == 0) rd->glyphs = *md;
    else if (strcmp((const char *)k, KTRunPositionsKey) == 0) rd->positions = *md;
    else if (strcmp((const char *)k, KTRunAdvancesKey) == 0) rd->advances = *md;
    else if (strcmp((const char *)k, KTRunIndicesKey) == 0) rd->indices = *md;
}
static CFDataRef CFDataCreate(CFAllocatorRef al, const UInt8 *bytes, size_t len) {
    (void)al;
    static MockData tmp;
    assert(len <= sizeof(tmp.bytes));
    memcpy(tmp.bytes, bytes, len);
    tmp.len = len;
    return &tmp;
}
static void KTCoreTextDictionarySetIndex(CFMutableDictionaryRef d, CFStringRef k, CFIndex v) {
    MockRunDict *rd = (MockRunDict *)d;
    if (strcmp((const char *)k, KTRunRangeLocationKey) == 0) rd->loc = v;
    else if (strcmp((const char *)k, KTRunRangeLengthKey) == 0) rd->len = v;
    else if (strcmp((const char *)k, KTRunGlyphCountKey) == 0) rd->glyph_count = v;
}
static void KTCoreTextDictionarySetFloat(CFMutableDictionaryRef d, CFStringRef k, CGFloat v) {
    MockRunDict *rd = (MockRunDict *)d;
    if (strcmp((const char *)k, KTRunWidthKey) == 0) rd->width = v;
    else if (strcmp((const char *)k, KTRunAscentKey) == 0) rd->ascent = v;
    else if (strcmp((const char *)k, KTRunDescentKey) == 0) rd->descent = v;
    else if (strcmp((const char *)k, KTRunLeadingKey) == 0) rd->leading = v;
}
static CFMutableArrayRef CFArrayCreateMutable(CFAllocatorRef al, CFIndex cap, void *cb) {
    (void)al; (void)cap; (void)cb;
    g_array.count = 0;
    return &g_array;
}
static void CFRelease(CFTypeRef r) { (void)r; }

static bool appendRun(CFMutableArrayRef runs, CFDictionaryRef run,
                      CGFloat *ascent, CGFloat *descent, CGFloat *leading) {
    (void)runs;
    if (run == NULL) return false;
    const MockRunDict *rd = (const MockRunDict *)run;
    assert(g_captured.run_count < 64);
    assert(rd->glyph_count >= 0 && rd->glyph_count <= 256);
    CapturedRun *cr = &g_captured.runs[g_captured.run_count++];
    cr->is_cluster = rd->is_cluster;
    cr->loc = rd->loc;
    cr->len = rd->len;
    cr->glyph_count = rd->glyph_count;
    cr->width = rd->width;
    cr->ascent = rd->ascent;
    cr->descent = rd->descent;
    cr->leading = rd->leading;
    memcpy(cr->glyphs, rd->glyphs.bytes, (size_t)rd->glyph_count * sizeof(CGGlyph));
    memcpy(cr->positions, rd->positions.bytes, (size_t)rd->glyph_count * sizeof(CGPoint));
    memcpy(cr->advances, rd->advances.bytes, (size_t)rd->glyph_count * sizeof(CGSize));
    memcpy(cr->indices, rd->indices.bytes, (size_t)rd->glyph_count * sizeof(CFIndex));
    *ascent = MAX(*ascent, rd->ascent);
    *descent = MAX(*descent, rd->descent);
    *leading = MAX(*leading, rd->leading);
    return true;
}

static CTFontRef fontForAttributes(CFDictionaryRef attributes);

static CTLineRef createLineObject(CFAttributedStringRef string, CFRange range, CFArrayRef runs,
                                  CGFloat width, CGFloat ascent, CGFloat descent, CGFloat leading) {
    (void)string; (void)runs;
    g_captured.range = range;
    g_captured.width = width;
    g_captured.ascent = ascent;
    g_captured.descent = descent;
    g_captured.leading = leading;
    return &g_captured;
}

static CFDictionaryRef createClusterRun(CFAttributedStringRef a, CFDictionaryRef attrs,
                                        CFRange sourceRange, CTFontRef baseFont, CGFloat *linePosition) {
    (void)a; (void)attrs;
    MockRunDict *rd = &g_run_pool[g_run_pool_used++];
    memset(rd, 0, sizeof(*rd));
    rd->is_cluster = true;
    rd->loc = sourceRange.location;
    rd->len = sourceRange.length;
    rd->glyph_count = 1;
    CGGlyph g = 777;
    CGPoint p = {*linePosition, 0};
    CGSize adv = {8.0, 0};
    CFIndex idx = sourceRange.location;
    memcpy(rd->glyphs.bytes, &g, sizeof(g));
    memcpy(rd->positions.bytes, &p, sizeof(p));
    memcpy(rd->advances.bytes, &adv, sizeof(adv));
    memcpy(rd->indices.bytes, &idx, sizeof(idx));
    rd->width = 8.0;
    rd->ascent = CTFontGetAscent(baseFont);
    rd->descent = CTFontGetDescent(baseFont);
    rd->leading = CTFontGetLeading(baseFont);
    *linePosition += 8.0;
    return rd;
}
