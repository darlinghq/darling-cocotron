// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
#ifndef CORETEXT_TYPESETTER_BREAK_MOCK_H
#define CORETEXT_TYPESETTER_BREAK_MOCK_H

#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <setjmp.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unicode/ubrk.h>
#include <unicode/uloc.h>

typedef unsigned char BOOL;
#define YES 1
#define NO 0

typedef unsigned short UniChar;
typedef long CFIndex;
typedef unsigned long CFTypeID;
typedef struct { CFIndex location; CFIndex length; } CFRange;
typedef const void *CFTypeRef;
typedef const void *CFAllocatorRef;
typedef const void *CFDictionaryRef;
#define kCFAllocatorDefault NULL

typedef struct MockString {
    UniChar *chars;
    CFIndex len;
    int refcount;
} MockString;

typedef MockString *CFStringRef;
typedef MockString *CFAttributedStringRef;

typedef struct MockLine {
    double advance;
} MockLine;
// The host width model does not reorder text or allocate a bidi paragraph.
typedef struct { void *bidi; } KTBidiParagraph;
static void KTCoreTextClearBidiParagraph(KTBidiParagraph *paragraph) {
    if (paragraph->bidi != NULL) abort();
}

typedef MockLine *CTLineRef;
typedef void *CTTypesetterRef;

static inline CFRange CFRangeMake(CFIndex loc, CFIndex len) {
    CFRange r = { loc, len };
    return r;
}

static MockString *mock_string_create_utf16(const UniChar *chars, CFIndex len) {
    MockString *s = calloc(1, sizeof(*s));
    if (!s) abort();
    if (len > 0) {
        s->chars = malloc((size_t)len * sizeof(UniChar));
        if (!s->chars) abort();
        memcpy(s->chars, chars, (size_t)len * sizeof(UniChar));
    }
    s->len = len;
    s->refcount = 1;
    return s;
}

static MockString *mock_string_create_ascii(const char *ascii) {
    size_t n = strlen(ascii);
    UniChar *buf = n > 0 ? malloc(n * sizeof(UniChar)) : NULL;
    for (size_t i = 0; i < n; i++) buf[i] = (unsigned char)ascii[i];
    MockString *s = mock_string_create_utf16(buf, (CFIndex)n);
    free(buf);
    return s;
}

static CFTypeRef CFRetain(CFTypeRef ref) {
    MockString *s = (MockString *)ref;
    if (s) __atomic_fetch_add(&s->refcount, 1, __ATOMIC_RELAXED);
    return ref;
}

static void CFRelease(CFTypeRef ref) {
    MockString *s = (MockString *)ref;
    if (!s) return;
    if (__atomic_fetch_sub(&s->refcount, 1, __ATOMIC_ACQ_REL) == 1) {
        free(s->chars);
        free(s);
    }
}

static int g_copy_calls;
static int g_fail_copy;
static CFAttributedStringRef CFAttributedStringCreateCopy(CFAllocatorRef alloc, CFAttributedStringRef str) {
    if (!str || g_fail_copy) return NULL;
    __atomic_fetch_add(&g_copy_calls, 1, __ATOMIC_RELAXED);
    return mock_string_create_utf16(str->chars, str->len);
}

static CFStringRef CFAttributedStringGetString(CFAttributedStringRef str) { return str; }
static CFIndex CFAttributedStringGetLength(CFAttributedStringRef str) { return str ? str->len : 0; }
static CFIndex CFStringGetLength(CFStringRef str) { return str ? str->len : 0; }
static void CFStringGetCharacters(CFStringRef str, CFRange range, UniChar *buf) {
    if (range.length > 0) memcpy(buf, str->chars + range.location, (size_t)range.length * sizeof(UniChar));
}

// Minimal refcounted ObjC runtime scaffolding for GCC runtime.
id class_createInstance(Class cls, size_t extraBytes);

@interface NSString { Class isa; } @end
@implementation NSString @end

@interface NSObject {
    Class isa;
    int _refcount;
}
+ (id)alloc;
+ (id)self;
- (id)init;
- (id)retain;
- (void)release;
- (void)dealloc;
@end

@implementation NSObject
+ (id)alloc {
    NSObject *obj = class_createInstance(self, 0);
    if (obj) obj->_refcount = 1;
    return obj;
}
+ (id)self { return self; }
- (id)init { return self; }
- (id)retain {
    __atomic_fetch_add(&_refcount, 1, __ATOMIC_RELAXED);
    return self;
}
- (void)release {
    if (__atomic_fetch_sub(&_refcount, 1, __ATOMIC_ACQ_REL) == 1) {
        [self dealloc];
    }
}
- (void)dealloc { free(self); }
@end

@interface NSException : NSObject
+ (void)raise:(NSString *)name format:(NSString *)fmt, ...;
@end

static NSString *NSInvalidArgumentException = @"NSInvalidArgumentException";
static NSString *NSMallocException = @"NSMallocException";
static NSString *NSInternalInconsistencyException = @"NSInternalInconsistencyException";

static int g_exceptions_raised;
static int g_expect_exception;
static jmp_buf g_exception_jmp;
@implementation NSException
+ (void)raise:(NSString *)name format:(NSString *)fmt, ... {
    __atomic_fetch_add(&g_exceptions_raised, 1, __ATOMIC_RELAXED);
    if (g_expect_exception) longjmp(g_exception_jmp, 1);
    fprintf(stderr, "unexpected NSException raised\n");
    abort();
}
@end

static double char_advance(UniChar ch) {
    if (ch == ' ') return 4.0;
    if (ch == '\n' || ch == '\r' || ch == 0x2028 || ch == 0x2029) return 0.0;
    if (ch >= 0x0300 && ch <= 0x036F) return 0.0;
    if (ch >= 0xDC00 && ch <= 0xDFFF) return 0.0;
    if (ch >= 0xD800 && ch <= 0xDBFF) return 12.0;
    if (ch == 'i' || ch == 'l' || ch == '.' || ch == ',') return 4.5;
    if (ch == 'W' || ch == 'M') return 11.0;
    if (ch >= 0x0E00 && ch <= 0x0E7F) return 7.5;
    if (ch >= 0x3000) return 12.0;
    return 7.0;
}

static long g_create_line_calls;
static int g_fail_create_line;
static int g_nonmono_kerning;

static double compute_mock_width(const UniChar *chars, CFIndex loc, CFIndex len) {
    double w = 0.0;
    for (CFIndex i = 0; i < len; i++) {
        UniChar ch = chars[loc + i];
        w += char_advance(ch);
        if (g_nonmono_kerning && i > 0 && chars[loc + i - 1] == 'T' && ch == '.') {
            w -= 10.0;
        }
    }
    return w;
}

static void mock_release_any(CTLineRef line) { free(line); }
static uint64_t now_ns(void) __attribute__((unused));
static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}
static int cmp_double(const void *a, const void *b) __attribute__((unused));
static int cmp_double(const void *a, const void *b) {
    double da = *(const double *)a, db = *(const double *)b;
    return (da > db) - (da < db);
}

static MockString *build_words(int count) {
    const char *dict[] = { "alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel" };
    char *buf = malloc((size_t)count * 12 + 1);
    if (!buf) abort();
    size_t off = 0;
    for (int i = 0; i < count; i++) {
        if (i > 0) buf[off++] = ' ';
        const char *w = dict[i % 8];
        size_t wn = strlen(w);
        memcpy(buf + off, w, wn);
        off += wn;
    }
    buf[off] = '\0';
    MockString *s = mock_string_create_ascii(buf);
    free(buf);
    return s;
}

static MockString *build_long_word(int count) {
    char *buf = malloc((size_t)count + 1);
    if (!buf) abort();
    for (int i = 0; i < count; i++) buf[i] = (char)('a' + (i % 26));
    buf[count] = '\0';
    MockString *s = mock_string_create_ascii(buf);
    free(buf);
    return s;
}

#endif
