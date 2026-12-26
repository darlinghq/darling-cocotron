// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
#include "coretext-typesetter-break-mock.h"

#include IFACE_INC

static CFTypeID CTTypesetterGetTypeID(void) { return (CFTypeID)[_CTTypesetter self]; }

@implementation _CTTypesetter
- (CFTypeID)_cfTypeID { return CTTypesetterGetTypeID(); }
#include DEALLOC_INC
@end

static CTLineRef CTTypesetterCreateLine(CTTypesetterRef typesetter, CFRange stringRange) {
    _CTTypesetter *ts = (_CTTypesetter *)typesetter;
    if (!ts || !ts->_string || __atomic_load_n(&g_fail_create_line, __ATOMIC_RELAXED)) return NULL;
    __atomic_fetch_add(&g_create_line_calls, 1, __ATOMIC_RELAXED);
    CFIndex total = ts->_string->len;
    if (stringRange.location < 0 || stringRange.length < 0 ||
        stringRange.location > total || stringRange.length > total - stringRange.location) {
        return NULL;
    }
    if (stringRange.length == 0) stringRange.length = total - stringRange.location;
    MockLine *line = malloc(sizeof(*line));
    if (!line) abort();
    line->advance = compute_mock_width(ts->_string->chars, stringRange.location, stringRange.length);
    return line;
}

static double CTLineGetTypographicBounds(CTLineRef line, double *ascent, double *descent, double *leading) {
    if (ascent) *ascent = 10.0;
    if (descent) *descent = 3.0;
    if (leading) *leading = 2.0;
    return line ? line->advance : 0.0;
}

// Single-evaluation CFRelease shim routing MockLine vs MockString inside extracted code.
#define CFRelease(x) do { \
    __typeof__(x) _cfx = (x); \
    if (_Generic(_cfx, CTLineRef: 1, default: 0)) mock_release_any((CTLineRef)_cfx); \
    else CFRelease((CFTypeRef)_cfx); \
} while (0)

#include CREATE_INC
#include IMPL_INC

#undef CFRelease

static CFIndex baseline_suggest_break(_CTTypesetter *typesetter, CFIndex start, double width, UBreakIteratorType kind) {
    if (!typesetter || !typesetter->_string || start < 0 || !(width > 0)) return 0;
    CFStringRef string = CFAttributedStringGetString(typesetter->_string);
    CFIndex length = CFStringGetLength(string);
    if (start >= length) return 0;
    UniChar *characters = malloc((size_t)length * sizeof(*characters));
    if (!characters) abort();
    CFStringGetCharacters(string, CFRangeMake(0, length), characters);
    UErrorCode status = U_ZERO_ERROR;
    UBreakIterator *iterator = ubrk_open(kind, NULL, characters, (int32_t)length, &status);
    if (U_FAILURE(status) || !iterator) abort();
    CFIndex fit = 0;
    for (int32_t end = ubrk_following(iterator, (int32_t)start); end != UBRK_DONE; end = ubrk_next(iterator)) {
        CTLineRef line = CTTypesetterCreateLine((CTTypesetterRef)typesetter, CFRangeMake(start, end - start));
        if (!line) abort();
        double advance = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        free(line);
        if (advance > width) break;
        fit = end - start;
        if (kind == UBRK_LINE && ubrk_getRuleStatus(iterator) >= UBRK_LINE_HARD) break;
    }
    ubrk_close(iterator);
    free(characters);
    return fit;
}

static CFIndex baseline_line_break(CTTypesetterRef ts, CFIndex start, double width) {
    CFIndex fit = baseline_suggest_break((_CTTypesetter *)ts, start, width, UBRK_LINE);
    return fit ? fit : baseline_suggest_break((_CTTypesetter *)ts, start, width, UBRK_CHARACTER);
}

static CFIndex baseline_cluster_break(CTTypesetterRef ts, CFIndex start, double width) {
    return baseline_suggest_break((_CTTypesetter *)ts, start, width, UBRK_CHARACTER);
}

#if RUN_BENCH
static void run_bench_case(const char *name, MockString *s, double width, int is_cluster, int iters) {
    enum { RUNS = 15 };
    double base_ns[RUNS], opt_ns[RUNS];
    long base_calls = 0, opt_calls = 0;
    CTTypesetterRef ts = CTTypesetterCreateWithAttributedStringAndOptions(s, NULL);
    volatile CFIndex sink = 0;
    for (int r = 0; r < RUNS; r++) {
        __atomic_store_n(&g_create_line_calls, 0, __ATOMIC_RELAXED);
        uint64_t t0 = now_ns();
        for (int i = 0; i < iters; i++) {
            sink += is_cluster ? baseline_cluster_break(ts, 0, width) : baseline_line_break(ts, 0, width);
        }
        base_ns[r] = (double)(now_ns() - t0) / iters;
        base_calls = __atomic_load_n(&g_create_line_calls, __ATOMIC_RELAXED) / iters;

        __atomic_store_n(&g_create_line_calls, 0, __ATOMIC_RELAXED);
        t0 = now_ns();
        for (int i = 0; i < iters; i++) {
            sink += is_cluster ? CTTypesetterSuggestClusterBreak(ts, 0, width)
                               : CTTypesetterSuggestLineBreak(ts, 0, width);
        }
        opt_ns[r] = (double)(now_ns() - t0) / iters;
        opt_calls = __atomic_load_n(&g_create_line_calls, __ATOMIC_RELAXED) / iters;
    }
    qsort(base_ns, RUNS, sizeof(double), cmp_double);
    qsort(opt_ns, RUNS, sizeof(double), cmp_double);
    double bmed = base_ns[RUNS / 2], omed = opt_ns[RUNS / 2];
    printf("BENCH %-24s base=%8.1f ns (calls=%2ld)  opt=%8.1f ns (calls=%2ld)  speedup=%.2fx\n",
           name, bmed, base_calls, omed, opt_calls, bmed / omed);
    (void)sink;
    [(_CTTypesetter *)ts release];
}
#else
static int g_pass;
static int g_fail;
#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); } \
} while (0)

static void check_diff_all_widths(const char *label, CTTypesetterRef ts, CFIndex len,
                                  const double *widths, size_t nwidths) {
    int ok = 1;
    for (size_t wi = 0; wi < nwidths && ok; wi++) {
        double w = widths[wi];
        CFIndex pos = 0;
        while (pos < len) {
            CFIndex a = CTTypesetterSuggestLineBreak(ts, pos, w);
            CFIndex b = baseline_line_break(ts, pos, w);
            CFIndex ca = CTTypesetterSuggestClusterBreak(ts, pos, w);
            CFIndex cb = baseline_cluster_break(ts, pos, w);
            if (a != b || ca != cb) {
                fprintf(stderr, "MISMATCH [%s] start=%ld w=%.1f line=%ld/%ld cluster=%ld/%ld\n",
                        label, pos, w, a, b, ca, cb);
                ok = 0;
                break;
            }
            pos += (a > 0 ? a : 1);
        }
    }
    CHECK(ok, label);
}

typedef struct ThreadArg {
    CTTypesetterRef ts;
    CFIndex len;
    int tid;
    int ok;
} ThreadArg;

static void *thread_worker(void *arg) {
    ThreadArg *ta = (ThreadArg *)arg;
    double widths[] = { 12.0, 28.0, 55.0, 110.0, 250.0, 1000.0 };
    ta->ok = 1;
    for (int iter = 0; iter < 6; iter++) {
        for (size_t wi = 0; wi < sizeof(widths) / sizeof(widths[0]); wi++) {
            double w = widths[wi];
            CFIndex start = (ta->tid * 7 + iter * 3) % (ta->len > 0 ? ta->len : 1);
            CTLineRef direct = CTTypesetterCreateLine(ta->ts, CFRangeMake(start, 1));
            if (!direct) { ta->ok = 0; return NULL; }
            mock_release_any(direct);
            if (CTTypesetterSuggestLineBreak(ta->ts, start, w) != baseline_line_break(ta->ts, start, w) ||
                CTTypesetterSuggestClusterBreak(ta->ts, start, w) != baseline_cluster_break(ta->ts, start, w)) {
                ta->ok = 0;
                return NULL;
            }
        }
    }
    return NULL;
}
#endif

int main(void) {
#if RUN_BENCH
    MockString *short_s = build_words(10);
    MockString *para_s = build_words(200);
    MockString *word_s = build_long_word(150);
    run_bench_case("short_label_10w", short_s, 10000.0, 0, 500);
    run_bench_case("wrap_paragraph_10lines", para_s, 120.0, 0, 500);
    run_bench_case("long_word_char_150c", word_s, 500.0, 1, 500);
    CFRelease(short_s);
    CFRelease(para_s);
    CFRelease(word_s);
    return 0;
#else
    char orig_loc[ULOC_FULLNAME_CAPACITY];
    const char *cur = uloc_getDefault();
    snprintf(orig_loc, sizeof(orig_loc), "%s", cur ? cur : "");

    // 1. Creation edge cases: NULL string, non-NULL options, copy failure, immutable copy.
    MockString *opts = mock_string_create_ascii("opts");
    CTTypesetterRef null_ts = CTTypesetterCreateWithAttributedStringAndOptions(NULL, opts);
    CHECK(null_ts != NULL && CTTypesetterSuggestLineBreak(null_ts, 0, 100.0) == 0, "NULL string + options");
    CHECK(opts->refcount == 2, "options retained");
    [(_CTTypesetter *)null_ts release];
    CHECK(opts->refcount == 1, "options released");
    CFRelease(opts);

    MockString *label = build_words(10);
    g_fail_copy = 1;
    CHECK(CTTypesetterCreateWithAttributedStringAndOptions(label, NULL) == NULL, "copy failure returns NULL");
    g_fail_copy = 0;

    int copies_before = g_copy_calls;
    CTTypesetterRef label_ts = CTTypesetterCreateWithAttributedStringAndOptions(label, NULL);
    CHECK(g_copy_calls == copies_before + 1, "immutable copy created");
    label->chars[0] = 'Z';
    CHECK(((_CTTypesetter *)label_ts)->_string->chars[0] == 'a', "caller mutation isolated");
    label->chars[0] = 'a';

    CHECK(CTTypesetterSuggestLineBreak(NULL, 0, 100.0) == 0, "NULL typesetter");
    CHECK(CTTypesetterSuggestLineBreak(label_ts, -1, 100.0) == 0, "negative start");
    CHECK(CTTypesetterSuggestLineBreak(label_ts, label->len, 100.0) == 0, "start == length");
    CHECK(CTTypesetterSuggestLineBreak(label_ts, 0, 0.0) == 0, "zero width");
    CHECK(CTTypesetterSuggestLineBreak(label_ts, 0, -10.0) == 0, "negative width");
    CHECK(CTTypesetterSuggestLineBreak(label_ts, 0, NAN) == 0, "NaN width");

    MockString *empty = mock_string_create_ascii("");
    CTTypesetterRef empty_ts = CTTypesetterCreateWithAttributedStringAndOptions(empty, NULL);
    CHECK(CTTypesetterSuggestLineBreak(empty_ts, 0, 100.0) == 0, "empty line break");
    CHECK(CTTypesetterSuggestClusterBreak(empty_ts, 0, 100.0) == 0, "empty cluster break");
    [(_CTTypesetter *)empty_ts release];
    CFRelease(empty);

    // 2. Single-line fast path (1 CreateLine call) and post-exception usability check.
    __atomic_store_n(&g_create_line_calls, 0, __ATOMIC_RELAXED);
    CHECK(CTTypesetterSuggestLineBreak(label_ts, 0, 10000.0) == label->len, "single-line fits all");
    CHECK(__atomic_load_n(&g_create_line_calls, __ATOMIC_RELAXED) == 1, "single-line uses 1 call");

    int caught = 0;
    g_exceptions_raised = 0;
    g_fail_create_line = 1;
    g_expect_exception = 1;
    if (setjmp(g_exception_jmp) == 0) {
        (void)CTTypesetterSuggestLineBreak(label_ts, 0, 100.0);
    } else {
        caught = 1;
    }
    g_expect_exception = 0;
    g_fail_create_line = 0;
    CHECK(caught == 1 && g_exceptions_raised == 1, "CreateLine NULL raises exception");
    CHECK(CTTypesetterSuggestLineBreak(label_ts, 0, 10000.0) == label->len, "usable after exception");

    // 3. Hard breaks: index 0, \n, \r\n, U+2028, U+2029, batch index 63, and batch 2.
    const UniChar hard_u[] = {
        '\n', 'o', 'n', 'e', ' ', 't', 'w', 'o', '\n',
        't', 'h', 'r', 'e', 'e', '\r', '\n',
        'f', 'o', 'u', 'r', 0x2028, 'f', 'i', 'v', 'e', 0x2029, 's', 'i', 'x'
    };
    MockString *hard_s = mock_string_create_utf16(hard_u, (CFIndex)(sizeof(hard_u) / sizeof(hard_u[0])));
    CTTypesetterRef hard_ts = CTTypesetterCreateWithAttributedStringAndOptions(hard_s, NULL);
    double hard_w[] = { 10.0, 20.0, 35.0, 50.0, 80.0, 200.0, 1000.0 };
    check_diff_all_widths("hard_breaks", hard_ts, hard_s->len, hard_w, sizeof(hard_w) / sizeof(hard_w[0]));
    [(_CTTypesetter *)hard_ts release];
    CFRelease(hard_s);

    // Build 70 words with a hard break at break index 63 (after word 63, count == 64) and another in batch 2.
    char hbuf[1024];
    size_t hoff = 0;
    for (int i = 0; i < 70; i++) {
        if (i == 64) hbuf[hoff++] = '\n';
        else if (i > 0) hbuf[hoff++] = ' ';
        hbuf[hoff++] = 'a';
        hbuf[hoff++] = 'b';
        if (i == 67) hbuf[hoff++] = '\n';
    }
    hbuf[hoff] = '\0';
    MockString *hb_s = mock_string_create_ascii(hbuf);
    CTTypesetterRef hb_ts = CTTypesetterCreateWithAttributedStringAndOptions(hb_s, NULL);
    double hb_w[] = { 20.0, 100.0, 500.0, 1000.0, 5000.0 };
    check_diff_all_widths("hard_break_batch_edge", hb_ts, hb_s->len, hb_w, sizeof(hb_w) / sizeof(hb_w[0]));
    [(_CTTypesetter *)hb_ts release];
    CFRelease(hb_s);

    // 4. Combining marks + surrogate pairs.
    const UniChar uni_u[] = {
        'e', 0x0301, ' ', 'a', 'e', 0x0301, 'b', ' ', 0xD83D, 0xDE00, 0xD83D, 0xDE00, 'x', 'y'
    };
    MockString *uni_s = mock_string_create_utf16(uni_u, (CFIndex)(sizeof(uni_u) / sizeof(uni_u[0])));
    CTTypesetterRef uni_ts = CTTypesetterCreateWithAttributedStringAndOptions(uni_s, NULL);
    double uni_w[] = { 4.0, 7.0, 12.0, 18.0, 24.0, 36.0, 60.0, 200.0 };
    check_diff_all_widths("combining_and_surrogate", uni_ts, uni_s->len, uni_w, sizeof(uni_w) / sizeof(uni_w[0]));
    [(_CTTypesetter *)uni_ts release];
    CFRelease(uni_s);

    // 5. 150-char word (multi-batch gallop + line->cluster fallback) and call-count check.
    MockString *long_w = build_long_word(150);
    CTTypesetterRef long_ts = CTTypesetterCreateWithAttributedStringAndOptions(long_w, NULL);
    double long_widths[] = { 5.0, 7.0, 35.0, 200.0, 448.0, 455.0, 600.0, 896.0, 903.0, 1200.0 };
    check_diff_all_widths("long_word_150c", long_ts, long_w->len, long_widths, sizeof(long_widths) / sizeof(long_widths[0]));
    CFIndex lw_base = baseline_cluster_break(long_ts, 0, 500.0);
    __atomic_store_n(&g_create_line_calls, 0, __ATOMIC_RELAXED);
    CHECK(CTTypesetterSuggestClusterBreak(long_ts, 0, 500.0) == lw_base, "long word matches baseline");
    CHECK(__atomic_load_n(&g_create_line_calls, __ATOMIC_RELAXED) <= 14, "long word uses gallop+bsearch");
    [(_CTTypesetter *)long_ts release];
    CFRelease(long_w);

    // 6. 200-word paragraph + narrow gallop probe=3 overflow call-count check.
    MockString *para = build_words(200);
    CTTypesetterRef para_ts = CTTypesetterCreateWithAttributedStringAndOptions(para, NULL);
    double para_widths[] = { 15.0, 40.0, 75.0, 120.0, 160.0, 250.0, 500.0, 1200.0, 5000.0 };
    check_diff_all_widths("paragraph_200w", para_ts, para->len, para_widths, sizeof(para_widths) / sizeof(para_widths[0]));
    CFIndex narrow_fit = CTTypesetterSuggestLineBreak(para_ts, 0, 120.0);
    CHECK(narrow_fit == baseline_line_break(para_ts, 0, 120.0), "narrow wrap matches baseline");
    // Re-measure opt only for call count.
    __atomic_store_n(&g_create_line_calls, 0, __ATOMIC_RELAXED);
    (void)CTTypesetterSuggestLineBreak(para_ts, 0, 120.0);
    CHECK(__atomic_load_n(&g_create_line_calls, __ATOMIC_RELAXED) == 3, "narrow wrap uses 3 calls via gallop");

    // 7. Non-monotonic negative kerning never overflows target width.
    g_nonmono_kerning = 1;
    MockString *kern_s = mock_string_create_ascii("alpha T. T. T. T. T. T. T. T. bravo");
    CTTypesetterRef kern_ts = CTTypesetterCreateWithAttributedStringAndOptions(kern_s, NULL);
    CFIndex kfit = CTTypesetterSuggestClusterBreak(kern_ts, 0, 45.0);
    double kw = compute_mock_width(kern_s->chars, 0, kfit);
    CHECK(kfit > 0 && kw <= 45.0, "non-monotonic kerning never overflows width");
    [(_CTTypesetter *)kern_ts release];
    CFRelease(kern_s);
    g_nonmono_kerning = 0;

    // 8. Thai/CJK + locale invalidation (checks both _lineBreakGen and _charBreakGen).
    const UniChar intl_u[] = {
        0x0E2A, 0x0E27, 0x0E31, 0x0E2A, 0x0E14, 0x0E35, 0x0E04, 0x0E23, 0x0E31, 0x0E1A, ' ',
        0x4F60, 0x597D, 0x4E16, 0x754C, 0x6771, 0x4EAC, 0x30C6, 0x30B9, 0x30C8
    };
    MockString *intl_s = mock_string_create_utf16(intl_u, (CFIndex)(sizeof(intl_u) / sizeof(intl_u[0])));
    CTTypesetterRef intl_ts = CTTypesetterCreateWithAttributedStringAndOptions(intl_s, NULL);
    double intl_w[] = { 10.0, 24.0, 36.0, 55.0, 90.0, 150.0, 400.0 };
    check_diff_all_widths("thai_and_cjk", intl_ts, intl_s->len, intl_w, sizeof(intl_w) / sizeof(intl_w[0]));

    const char *locales[] = { "en_US", "fr_FR", "ja_JP", "th_TH", "" };
    int loc_ok = 1;
    uint64_t prev_lgen = ((_CTTypesetter *)intl_ts)->_lineBreakGen;
    uint64_t prev_cgen = ((_CTTypesetter *)intl_ts)->_charBreakGen;
    for (size_t li = 0; li < sizeof(locales) / sizeof(locales[0]); li++) {
        UErrorCode lerr = U_ZERO_ERROR;
        uloc_setDefault(locales[li], &lerr);
        if (U_FAILURE(lerr)) { loc_ok = 0; break; }
        if (CTTypesetterSuggestLineBreak(intl_ts, 0, 55.0) != baseline_line_break(intl_ts, 0, 55.0) ||
            CTTypesetterSuggestClusterBreak(intl_ts, 0, 55.0) != baseline_cluster_break(intl_ts, 0, 55.0)) {
            loc_ok = 0;
            break;
        }
        uint64_t lg = ((_CTTypesetter *)intl_ts)->_lineBreakGen;
        uint64_t cg = ((_CTTypesetter *)intl_ts)->_charBreakGen;
        if (li > 0 && (lg <= prev_lgen || cg <= prev_cgen)) {
            fprintf(stderr, "GEN DID NOT ADVANCE loc=%s lgen=%llu->%llu cgen=%llu->%llu\n",
                    locales[li], (unsigned long long)prev_lgen, (unsigned long long)lg,
                    (unsigned long long)prev_cgen, (unsigned long long)cg);
            loc_ok = 0;
            break;
        }
        prev_lgen = lg;
        prev_cgen = cg;
    }
    UErrorCode rerr = U_ZERO_ERROR;
    uloc_setDefault(orig_loc, &rerr);
    CHECK(loc_ok, "locale invalidation advances both gens and matches baseline");
    [(_CTTypesetter *)intl_ts release];
    CFRelease(intl_s);

    // 9. 8-thread concurrent stress across 2 typesetter instances + concurrent CreateLine.
    CTTypesetterRef para_ts2 = CTTypesetterCreateWithAttributedStringAndOptions(para, NULL);
    enum { THREADS = 8 };
    pthread_t threads[THREADS];
    ThreadArg args[THREADS];
    for (int t = 0; t < THREADS; t++) {
        args[t].ts = (t % 2 == 0) ? para_ts : para_ts2;
        args[t].len = para->len;
        args[t].tid = t;
        args[t].ok = 0;
        if (pthread_create(&threads[t], NULL, thread_worker, &args[t]) != 0) abort();
    }
    int thr_ok = 1;
    for (int t = 0; t < THREADS; t++) {
        pthread_join(threads[t], NULL);
        if (!args[t].ok) thr_ok = 0;
    }
    CHECK(thr_ok, "8-thread concurrent stress (2 typesetters + CreateLine)");

    [(_CTTypesetter *)para_ts2 release];
    [(_CTTypesetter *)para_ts release];
    [(_CTTypesetter *)label_ts release];
    CFRelease(para);
    CFRelease(label);

    printf("SUMMARY: PASS=%d FAIL=%d\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
#endif
}
