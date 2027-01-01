// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.

// Baseline origin/master implementation for differential equivalence and benchmarking.
static CFDictionaryRef orig_createRun(CFAttributedStringRef attributedString,
                                      CFRange range, CGFloat *linePosition) {
    CFDictionaryRef attributes = CFAttributedStringGetAttributes(attributedString, range.location, NULL);
    CTFontRef font = fontForAttributes(attributes);
    if (font == NULL || range.length <= 0) return NULL;
    size_t count = (size_t)range.length;
    UniChar *characters = calloc(count, sizeof(*characters));
    CGGlyph *glyphs = calloc(count, sizeof(*glyphs));
    CGPoint *positions = calloc(count, sizeof(*positions));
    CGSize *advances = calloc(count, sizeof(*advances));
    CFIndex *indices = calloc(count, sizeof(*indices));
    CFStringGetCharacters(CFAttributedStringGetString(attributedString), range, characters);
    CTFontGetGlyphsForCharacters(font, characters, glyphs, range.length);
    UniChar space = ' ';
    CGGlyph blank = 0;
    CTFontGetGlyphsForCharacters(font, &space, &blank, 1);
    for (CFIndex index = 0; index < range.length; ++index) {
        if (isLineSeparator(characters[index]) || KTIsZeroWidthBlankCharacter(characters[index]))
            glyphs[index] = blank;
        else if (KTIsDeletedCharacter(characters[index]))
            glyphs[index] = KT_DELETED_GLYPH;
    }
    CTFontGetAdvancesForGlyphs(font, kCTFontOrientationDefault, glyphs, advances, range.length);
    for (CFIndex index = 0; index < range.length; ++index)
        if ((isLineSeparator(characters[index]) && !separatorTakesSpaceAdvance(characters[index])) ||
            KTIsDefaultIgnorableCharacter(characters[index]))
            advances[index] = CGSizeZero;

    CFStringRef string = CFAttributedStringGetString(attributedString);
    bool pairKerning = CFDictionaryGetValue(attributes, kCTKernAttributeName) == NULL;
    CFIndex previousBase = -1;
    CGFloat runWidth = 0;
    for (CFIndex index = 0; index < range.length; ++index) {
        CFIndex characterIndex = range.location + index;
        CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(string, characterIndex);
        bool joined = index > 0 && characters[index - 1] == 0x034F &&
                !CFCharacterSetIsCharacterMember(CFCharacterSetGetPredefined(kCFCharacterSetNonBase), characters[index]);
        if (!joined && cluster.location >= range.location && cluster.location < characterIndex) {
            CFIndex baseIndex = cluster.location - range.location;
            positions[index] = positions[baseIndex];
            advances[index] = CGSizeZero;
            indices[index] = cluster.location;
        } else {
            bool separator = isLineSeparator(characters[index]);
            bool ignorable = KTIsDefaultIgnorableCharacter(characters[index]);
            if (pairKerning && previousBase >= 0 && !separator && !ignorable) {
                CGFloat kerning = KTFontGetPairKerning(font, glyphs[previousBase], glyphs[index]);
                advances[previousBase].width += kerning;
                runWidth += kerning;
            }
            positions[index] = CGPointMake(*linePosition + runWidth, 0);
            indices[index] = characterIndex;
            runWidth += advances[index].width;
            if (!ignorable)
                previousBase = separator ? -1 : index;
        }
    }
    *linePosition += runWidth;
    size_t glyphCount = 0;
    for (size_t index = 0; index < count; ++index) {
        if (glyphCount > 0 && KTIsDeletedCharacter(characters[index]))
            continue;
        glyphs[glyphCount] = glyphs[index];
        positions[glyphCount] = positions[index];
        advances[glyphCount] = advances[index];
        indices[glyphCount] = indices[index];
        ++glyphCount;
    }
    CFMutableDictionaryRef run = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDataRef data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)glyphs, glyphCount * sizeof(*glyphs));
    CFDictionarySetValue(run, KTRunGlyphsKey, data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)positions, glyphCount * sizeof(*positions));
    CFDictionarySetValue(run, KTRunPositionsKey, data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)advances, glyphCount * sizeof(*advances));
    CFDictionarySetValue(run, KTRunAdvancesKey, data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)indices, glyphCount * sizeof(*indices));
    CFDictionarySetValue(run, KTRunIndicesKey, data);
    KTCoreTextDictionarySetIndex(run, KTRunRangeLocationKey, range.location);
    KTCoreTextDictionarySetIndex(run, KTRunRangeLengthKey, range.length);
    KTCoreTextDictionarySetIndex(run, KTRunGlyphCountKey, glyphCount);
    KTCoreTextDictionarySetFloat(run, KTRunWidthKey, runWidth);
    KTCoreTextDictionarySetFloat(run, KTRunAscentKey, CTFontGetAscent(font));
    KTCoreTextDictionarySetFloat(run, KTRunDescentKey, CTFontGetDescent(font));
    KTCoreTextDictionarySetFloat(run, KTRunLeadingKey, CTFontGetLeading(font));
    free(characters); free(glyphs); free(positions); free(advances); free(indices);
    return run;
}

static unsigned char *orig_createClusterRunFlags(CFAttributedStringRef attributedString, CFRange range, CTFontRef font) {
    if (font == NULL || range.length <= 0) return NULL;
    size_t count = (size_t)range.length;
    UniChar *characters = calloc(count, sizeof(*characters));
    CGGlyph *glyphs = calloc(count, sizeof(*glyphs));
    unsigned char *flags = calloc(count, sizeof(*flags));
    CFStringRef string = CFAttributedStringGetString(attributedString);
    CFStringGetCharacters(string, range, characters);
    CTFontGetGlyphsForCharacters(font, characters, glyphs, range.length);
    bool needed = false;
    for (CFIndex index = 0; index < range.length; ++index) {
        if (isLineSeparator(characters[index])) {
            if (glyphs[index] == 0 && separatorTakesOwnRunWithoutGlyph(characters[index])) {
                flags[index] = kRunFlagSeparator;
                needed = true;
            }
            continue;
        }
        bool selector = characters[index] == 0xFE0E || characters[index] == 0xFE0F;
        if (glyphs[index] == 0 && (selector || !KTIsDefaultIgnorableCharacter(characters[index]))) {
            CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(string, range.location + index);
            CFIndex from = MAX(cluster.location, range.location) - range.location;
            CFIndex to = MIN(cluster.location + cluster.length, range.location + range.length) - range.location;
            for (CFIndex mark = from; mark < to; ++mark)
                flags[mark] = kRunFlagCluster;
            needed = true;
        }
    }
    free(characters); free(glyphs);
    if (!needed) { free(flags); return NULL; }
    return flags;
}

static CTLineRef orig_createLine(CFAttributedStringRef attrString, CFRange stringRange) {
    CFIndex length = stringRange.location + stringRange.length;
    CFIndex cursor = stringRange.location;
    CGFloat width = 0, ascent = 0, descent = 0, leading = 0;
    while (cursor < length) {
        CFRange range;
        CFAttributedStringGetAttributes(attrString, cursor, &range);
        range = clippedStringRange(range, cursor, length);
        CFDictionaryRef attributes = CFAttributedStringGetAttributes(attrString, range.location, NULL);
        CTFontRef font = fontForAttributes(attributes);
        unsigned char *clusterFlags = orig_createClusterRunFlags(attrString, range, font);
        if (clusterFlags != NULL) {
            CFStringRef string = CFAttributedStringGetString(attrString);
            CFIndex rangeEnd = range.location + range.length;
            CFIndex spanStart = range.location, position = range.location;
            while (position <= rangeEnd) {
                unsigned char flag = position < rangeEnd ? clusterFlags[position - range.location] : kRunFlagNone;
                if (position == rangeEnd || flag != kRunFlagNone) {
                    if (position > spanStart)
                        appendRun(NULL, orig_createRun(attrString, CFRangeMake(spanStart, position - spanStart), &width), &ascent, &descent, &leading);
                    if (position == rangeEnd) break;
                    if (flag == kRunFlagSeparator) {
                        appendRun(NULL, orig_createRun(attrString, CFRangeMake(position, 1), &width), &ascent, &descent, &leading);
                        position = spanStart = position + 1;
                        continue;
                    }
                    CFRange sequence = clippedStringRange(CFStringGetRangeOfComposedCharactersAtIndex(string, position), position, rangeEnd);
                    appendRun(NULL, createClusterRun(attrString, attributes, sequence, font, &width), &ascent, &descent, &leading);
                    position = spanStart = sequence.location + sequence.length;
                } else {
                    ++position;
                }
            }
            free(clusterFlags);
        } else {
            appendRun(NULL, orig_createRun(attrString, range, &width), &ascent, &descent, &leading);
        }
        cursor = range.location + range.length;
    }
    return createLineObject(attrString, stringRange, NULL, width, ascent, descent, leading);
}

#undef malloc
#undef calloc
#undef free

#ifndef RUN_BENCH
static void assert_lines_equal(const char *name, const CapturedLine *a, const CapturedLine *b) {
    if (a->run_count != b->run_count || a->width != b->width ||
        a->ascent != b->ascent || a->descent != b->descent || a->leading != b->leading ||
        a->range.location != b->range.location || a->range.length != b->range.length) {
        fprintf(stderr, "FAIL %s line mismatch: runs %zu/%zu width %.3f/%.3f range (%ld,%ld)/(%ld,%ld)\n",
                name, a->run_count, b->run_count, a->width, b->width,
                a->range.location, a->range.length, b->range.location, b->range.length);
        exit(1);
    }
    for (size_t i = 0; i < a->run_count; i++) {
        const CapturedRun *ra = &a->runs[i], *rb = &b->runs[i];
        if (ra->is_cluster != rb->is_cluster || ra->loc != rb->loc || ra->len != rb->len ||
            ra->glyph_count != rb->glyph_count || ra->width != rb->width ||
            ra->ascent != rb->ascent || ra->descent != rb->descent || ra->leading != rb->leading) {
            fprintf(stderr, "FAIL %s run[%zu] meta mismatch: cluster %d/%d loc %ld/%ld len %ld/%ld gc %ld/%ld w %.3f/%.3f\n",
                    name, i, ra->is_cluster, rb->is_cluster, ra->loc, rb->loc, ra->len, rb->len,
                    ra->glyph_count, rb->glyph_count, ra->width, rb->width);
            exit(1);
        }
        for (CFIndex g = 0; g < ra->glyph_count; g++) {
            if (ra->glyphs[g] != rb->glyphs[g] ||
                ra->positions[g].x != rb->positions[g].x ||
                ra->positions[g].y != rb->positions[g].y ||
                ra->advances[g].width != rb->advances[g].width ||
                ra->advances[g].height != rb->advances[g].height ||
                ra->indices[g] != rb->indices[g]) {
                fprintf(stderr, "FAIL %s run[%zu] glyph[%ld] mismatch: g %u/%u x %.3f/%.3f y %.3f/%.3f adv (%.3f,%.3f)/(%.3f,%.3f) idx %ld/%ld\n",
                        name, i, g, ra->glyphs[g], rb->glyphs[g], ra->positions[g].x, rb->positions[g].x,
                        ra->positions[g].y, rb->positions[g].y, ra->advances[g].width, ra->advances[g].height,
                        rb->advances[g].width, rb->advances[g].height, ra->indices[g], rb->indices[g]);
                exit(1);
            }
        }
    }
}

static void run_case(const char *name, const UniChar *chars, CFIndex len, CFRange sub,
                     const MockFont *font, bool explicit_kern, bool mojave,
                     bool expect_ascii_fast_counts) {
    g_mojave_mode = mojave;
    AttrSpan span = {0, len, {font, explicit_kern}};
    MockAttrString ms = {{chars, len}, &span, 1};

    g_run_pool_used = 0;
    memset(&g_captured, 0, sizeof(g_captured));
    reset_counters();
    orig_createLine(&ms, sub);
    CapturedLine ref = g_captured;
    long orig_allocs = g_heap_allocs;
    long orig_composed = g_calls_composed_range;
    long orig_live = g_live_allocs;

    g_run_pool_used = 0;
    memset(&g_captured, 0, sizeof(g_captured));
    reset_counters();
    CTLineRef got_ref = KTCoreTextCreateLineWithRange(&ms, sub);
    assert(got_ref != NULL);
    CapturedLine got = g_captured;

    assert_lines_equal(name, &ref, &got);
    assert(g_live_allocs == orig_live);
    if (expect_ascii_fast_counts) {
        assert(g_calls_composed_range == 0);
        assert(g_calls_get_chars == 1);
        assert(g_calls_get_glyphs == 1);
        assert(g_calls_get_glyphs_space == 0);
        assert(g_calls_get_attrs == 1);
        if (sub.length <= 128)
            assert(g_heap_allocs == 0);
        if (explicit_kern)
            assert(g_calls_pair_kern == 0);
    }
    printf("PASS %-32s len=%ld runs=%zu allocs=%ld->%ld composed=%ld->%ld\n",
           name, sub.length, got.run_count, orig_allocs, g_heap_allocs, orig_composed, g_calls_composed_range);
}
#endif
