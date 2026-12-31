#import "KTFrameInternal.h"
#import <CoreText/CTTypesetter.h>
#import <CoreText/CTLine.h>
#import "KTCoreTextInternal.h"
#import <Foundation/NSAttributedString.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#include <unicode/ubrk.h>
#include <unicode/uloc.h>
#include <pthread.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <stdlib.h>
#include <limits.h>

@interface _CTTypesetter : NSObject {
@public
    CFAttributedStringRef _string;
    CFDictionaryRef _options;
    UniChar *_characters;
    CFIndex _length;
    UBreakIterator *_lineBreakIter;
    UBreakIterator *_charBreakIter;
    uint64_t _lineBreakGen;
    uint64_t _charBreakGen;
    // For the lines: whether they need the bidirectional algorithm (-1 before the first), and its last paragraph.
    int _needsBidi;
    KTBidiParagraph _bidiParagraph;
    pthread_mutex_t _bidiLock;
}
@end

@implementation _CTTypesetter
- (CFTypeID)_cfTypeID {
    return CTTypesetterGetTypeID();
}

- (void)dealloc {
    if (_lineBreakIter) ubrk_close(_lineBreakIter);
    if (_charBreakIter) ubrk_close(_charBreakIter);
    free(_characters);
    KTCoreTextClearBidiParagraph(&_bidiParagraph);
    pthread_mutex_destroy(&_bidiLock);
    if (_string) CFRelease(_string);
    if (_options) CFRelease(_options);
    [super dealloc];
}
@end

CTTypesetterRef CTTypesetterCreateWithAttributedString(CFAttributedStringRef string) {
    return CTTypesetterCreateWithAttributedStringAndOptions(string, NULL);
}

CTTypesetterRef CTTypesetterCreateWithAttributedStringAndOptions(CFAttributedStringRef string, CFDictionaryRef options) {
    _CTTypesetter *ts = [[_CTTypesetter alloc] init];
    if (!ts) return NULL;
    ts->_needsBidi = -1;
    pthread_mutex_init(&ts->_bidiLock, NULL);
    if (string) {
        ts->_string = CFAttributedStringCreateCopy(kCFAllocatorDefault, string);
        if (!ts->_string) {
            [ts release];
            return NULL;
        }
    }
    if (options) ts->_options = CFRetain(options);
    return (CTTypesetterRef)ts;
}

CFAttributedStringRef KTCoreTextCreateAttributedStringWithProvider(CTUniCharProviderCallback provider,
                                                                  CTUniCharDisposeCallback dispose,
                                                                  void *refCon) {
    if (!provider) return NULL;
    CFMutableAttributedStringRef text = CFAttributedStringCreateMutable(kCFAllocatorDefault, 0);
    if (!text) return NULL;
    CFDictionaryRef none = CFDictionaryCreate(kCFAllocatorDefault, NULL, NULL, 0,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    bool failed = none == NULL;
    CFAttributedStringBeginEditing(text);
    // Pieces are asked for from the end of the text so far until the provider has no more.
    for (CFIndex index = 0; !failed;) {
        CFIndex count = 0;
        CFDictionaryRef attributes = NULL;
        const UniChar *characters = provider(index, &count, &attributes, refCon);
        if (characters == NULL) break;
        CFStringRef piece = count > 0 && count <= LONG_MAX - index
                ? CFStringCreateWithCharacters(kCFAllocatorDefault, characters, count) : NULL;
        if (dispose) dispose(characters, refCon);
        if (count <= 0) break;
        if (!piece) { failed = true; break; }
        CFAttributedStringReplaceString(text, CFRangeMake(index, 0), piece);
        CFRelease(piece);
        // Inserted text would take on the attributes before it; each piece has only its own.
        CFAttributedStringSetAttributes(text, CFRangeMake(index, count), attributes ? attributes : none, true);
        index += count;
    }
    CFAttributedStringEndEditing(text);
    if (none) CFRelease(none);
    CFAttributedStringRef result = failed ? NULL : CFAttributedStringCreateCopy(kCFAllocatorDefault, text);
    CFRelease(text);
    return result;
}

CTTypesetterRef CTTypesetterCreateWithUniCharProviderAndOptions(CTUniCharProviderCallback provider,
                                                                CTUniCharDisposeCallback dispose,
                                                                void *refCon, CFDictionaryRef options) {
    CFAttributedStringRef text = KTCoreTextCreateAttributedStringWithProvider(provider, dispose, refCon);
    if (!text) return NULL;
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedStringAndOptions(text, options);
    CFRelease(text);
    return typesetter;
}

CFAttributedStringRef KTTypesetterString(CTTypesetterRef typesetter) {
    return ((_CTTypesetter *)typesetter)->_string;
}

CTLineRef CTTypesetterCreateLine(CTTypesetterRef typesetter, CFRange stringRange) {
    _CTTypesetter *ts = (_CTTypesetter *)typesetter;
    if (!ts || !ts->_string) {
        return NULL;
    }
    CFIndex totalLen = CFAttributedStringGetLength(ts->_string);
    if (stringRange.location < 0 || stringRange.length < 0 ||
        stringRange.location > totalLen || stringRange.length > totalLen - stringRange.location)
        return NULL;
    if (stringRange.length == 0)
        stringRange.length = totalLen - stringRange.location;
    pthread_mutex_lock(&ts->_bidiLock);
    if (ts->_needsBidi < 0)
        ts->_needsBidi = KTCoreTextStringNeedsBidi(ts->_string);
    int needsBidi = ts->_needsBidi;
    if (!needsBidi) {
        pthread_mutex_unlock(&ts->_bidiLock);
        return KTCoreTextCreateLine(ts->_string, stringRange, false, NULL);
    }
    CTLineRef line = KTCoreTextCreateLine(ts->_string, stringRange, true, &ts->_bidiParagraph);
    pthread_mutex_unlock(&ts->_bidiLock);
    return line;
}

CTLineRef CTTypesetterCreateLineWithOffset(CTTypesetterRef typesetter, CFRange stringRange, double offset) {
    return CTTypesetterCreateLine(typesetter, stringRange);
}

#define KT_TYPESETTER_BREAK_BATCH 64

static pthread_mutex_t gBreakTemplateLock = PTHREAD_MUTEX_INITIALIZER;
static UBreakIterator *gLineBreakTemplate;
static UBreakIterator *gCharBreakTemplate;
static char gBreakTemplateLocale[ULOC_FULLNAME_CAPACITY];
static uint64_t gBreakTemplateGen;

static UBreakIterator *acquireBreakIterator(_CTTypesetter *typesetter, UBreakIteratorType kind,
                                            BOOL *outMustClose, UErrorCode *outStatus) {
    *outMustClose = NO;
    *outStatus = U_ZERO_ERROR;
    UBreakIterator **iterSlot = (kind == UBRK_LINE) ? &typesetter->_lineBreakIter : &typesetter->_charBreakIter;
    uint64_t *genSlot = (kind == UBRK_LINE) ? &typesetter->_lineBreakGen : &typesetter->_charBreakGen;
    UBreakIterator *clone = NULL;
    char locCopy[sizeof(gBreakTemplateLocale)];
    BOOL cacheable = NO;
    uint64_t gen = 0;

    pthread_mutex_lock(&gBreakTemplateLock);
    const char *loc = uloc_getDefault();
    if (!loc) loc = "";
    size_t locLen = strlen(loc);
    if (locLen < sizeof(gBreakTemplateLocale)) {
        cacheable = YES;
        memcpy(locCopy, loc, locLen + 1);
        if (strcmp(locCopy, gBreakTemplateLocale) != 0) {
            if (gLineBreakTemplate) { ubrk_close(gLineBreakTemplate); gLineBreakTemplate = NULL; }
            if (gCharBreakTemplate) { ubrk_close(gCharBreakTemplate); gCharBreakTemplate = NULL; }
            memcpy(gBreakTemplateLocale, locCopy, locLen + 1);
            gBreakTemplateGen++;
        }
        gen = gBreakTemplateGen;
        if (*iterSlot && *genSlot == gen) {
            UBreakIterator *cached = *iterSlot;
            pthread_mutex_unlock(&gBreakTemplateLock);
            return cached;
        }
        UBreakIterator **tmplSlot = (kind == UBRK_LINE) ? &gLineBreakTemplate : &gCharBreakTemplate;
        if (!*tmplSlot) {
            UErrorCode tmplErr = U_ZERO_ERROR;
            *tmplSlot = ubrk_open(kind, locCopy, NULL, 0, &tmplErr);
            if (U_FAILURE(tmplErr) || !*tmplSlot) {
                if (*tmplSlot) ubrk_close(*tmplSlot);
                *tmplSlot = NULL;
            }
        }
        if (*tmplSlot) {
            UErrorCode cloneErr = U_ZERO_ERROR;
            // ubrk_safeClone reports U_SAFECLONE_ALLOCATED_WARNING (negative) on heap allocation.
            clone = ubrk_safeClone(*tmplSlot, NULL, NULL, &cloneErr);
            if (U_FAILURE(cloneErr) || !clone) {
                if (clone) ubrk_close(clone);
                clone = NULL;
            }
        }
    }
    pthread_mutex_unlock(&gBreakTemplateLock);

    if (clone) {
        UErrorCode textErr = U_ZERO_ERROR;
        ubrk_setText(clone, typesetter->_characters, (int32_t)typesetter->_length, &textErr);
        if (U_FAILURE(textErr)) {
            ubrk_close(clone);
            clone = NULL;
        }
    }
    if (!clone) {
        clone = ubrk_open(kind, cacheable ? locCopy : NULL,
                          typesetter->_characters, (int32_t)typesetter->_length, outStatus);
        if (U_FAILURE(*outStatus) || !clone) {
            if (clone) ubrk_close(clone);
            return NULL;
        }
    }
    if (!cacheable) {
        *outMustClose = YES;
        return clone;
    }
    if (*iterSlot) ubrk_close(*iterSlot);
    *iterSlot = clone;
    *genSlot = gen;
    return clone;
}

static int32_t collectBreaks(_CTTypesetter *typesetter, UBreakIteratorType kind,
                             CFIndex cursor, int32_t outEnds[KT_TYPESETTER_BREAK_BATCH],
                             BOOL *outHitHard, UErrorCode *outStatus) {
    *outHitHard = NO;
    *outStatus = U_ZERO_ERROR;
    int32_t count = 0;
    @synchronized(typesetter) {
        if (!typesetter->_characters) {
            CFStringRef string = CFAttributedStringGetString(typesetter->_string);
            CFIndex length = CFStringGetLength(string);
            if (length > INT32_MAX) return -1;
            if (length <= 0) return 0;
            UniChar *characters = malloc((size_t)length * sizeof(*characters));
            if (!characters) return -2;
            CFStringGetCharacters(string, CFRangeMake(0, length), characters);
            typesetter->_characters = characters;
            typesetter->_length = length;
        }
        if (cursor >= typesetter->_length) return 0;

        BOOL mustClose = NO;
        UBreakIterator *iterator = acquireBreakIterator(typesetter, kind, &mustClose, outStatus);
        if (!iterator) return -3;

        for (int32_t end = ubrk_following(iterator, (int32_t)cursor);
             end != UBRK_DONE && end > cursor;
             end = ubrk_next(iterator)) {
            outEnds[count++] = end;
            if (kind == UBRK_LINE && ubrk_getRuleStatus(iterator) >= UBRK_LINE_HARD) {
                *outHitHard = YES;
                break;
            }
            if (count == KT_TYPESETTER_BREAK_BATCH) break;
        }
        if (mustClose) ubrk_close(iterator);
    }
    return count;
}

static double measureLineWidth(_CTTypesetter *typesetter, CFIndex start, int32_t end) {
    CTLineRef line = CTTypesetterCreateLine((CTTypesetterRef)typesetter, CFRangeMake(start, end - start));
    if (!line) {
        [NSException raise:NSInternalInconsistencyException format:@"Cannot measure typesetter line"];
    }
    double advance = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CFRelease(line);
    return advance;
}

static CFIndex suggestBreak(_CTTypesetter *typesetter, CFIndex start, double width, UBreakIteratorType kind) {
    if (!typesetter || !typesetter->_string || start < 0 || !(width > 0)) return 0;
    CFIndex totalLength = CFAttributedStringGetLength(typesetter->_string);
    if (start >= totalLength) return 0;
    CFIndex fit = 0;
    CFIndex cursor = start;
    int32_t batch[KT_TYPESETTER_BREAK_BATCH];

    for (;;) {
        BOOL hitHard = NO;
        UErrorCode status = U_ZERO_ERROR;
        int32_t count = collectBreaks(typesetter, kind, cursor, batch, &hitHard, &status);
        if (count == -1) {
            [NSException raise:NSInvalidArgumentException format:@"Typesetter string exceeds ICU index range"];
        }
        if (count == -2) {
            [NSException raise:NSMallocException format:@"Cannot allocate typesetter characters"];
        }
        if (count == -3) {
            [NSException raise:NSInternalInconsistencyException format:@"ICU typesetter boundary analysis failed: %d", status];
        }
        if (count <= 0) break;

        int32_t lo = 0;
        int32_t hi = count - 1;
        BOOL overflowed = NO;
        // Assumes typographic line width is non-decreasing with prefix length within a batch;
        // extreme negative kerning can select a later fitting prefix instead of stopping at the first overflow.
        // Gallop from the front on a full first batch so narrow wraps avoid measuring break 63 first.
        if (count == KT_TYPESETTER_BREAK_BATCH && cursor == start) {
            int32_t probe = 3;
            for (;;) {
                if (probe >= count) probe = count - 1;
                if (measureLineWidth(typesetter, start, batch[probe]) > width) {
                    hi = probe;
                    overflowed = YES;
                    break;
                }
                fit = batch[probe] - start;
                lo = probe + 1;
                if (probe == count - 1) break;
                probe = probe * 2 + 1;
            }
        } else if (measureLineWidth(typesetter, start, batch[count - 1]) > width) {
            overflowed = YES;
        } else {
            fit = batch[count - 1] - start;
        }

        if (overflowed) {
            while (lo < hi) {
                int32_t mid = lo + (hi - lo) / 2;
                if (measureLineWidth(typesetter, start, batch[mid]) > width) {
                    hi = mid;
                } else {
                    fit = batch[mid] - start;
                    lo = mid + 1;
                }
            }
            break;
        }
        cursor = batch[count - 1];
        if (hitHard || count < KT_TYPESETTER_BREAK_BATCH) break;
    }
    return fit;
}

CFIndex CTTypesetterSuggestLineBreak(CTTypesetterRef typesetter, CFIndex startIndex, double width) {
    CFIndex fit = suggestBreak((_CTTypesetter *)typesetter, startIndex, width, UBRK_LINE);
    return fit ? fit : suggestBreak((_CTTypesetter *)typesetter, startIndex, width, UBRK_CHARACTER);
}

CFIndex CTTypesetterSuggestLineBreakWithOffset(CTTypesetterRef typesetter, CFIndex startIndex, double width, double offset) {
    return CTTypesetterSuggestLineBreak(typesetter, startIndex, width);
}

CFIndex CTTypesetterSuggestClusterBreak(CTTypesetterRef typesetter, CFIndex startIndex, double width) {
    return suggestBreak((_CTTypesetter *)typesetter, startIndex, width, UBRK_CHARACTER);
}

CFIndex CTTypesetterSuggestClusterBreakWithOffset(CTTypesetterRef typesetter, CFIndex startIndex, double width, double offset) {
    return CTTypesetterSuggestClusterBreak(typesetter, startIndex, width);
}

// GUESS (rung 6): signature and semantics inferred from the name only; no public declaration found; a wrong guess can
// only affect line-break tolerance. Sets the per-process line-break epsilon and returns the previous value. The line
// breaker above compares widths strictly and has no tolerance of its own, so the value is stored and not read here.
static CGFloat lineBreakEpsilon;

CGFloat CTSwapLineBreakEpsilon(CGFloat newEpsilon) {
    CGFloat previous;
    __atomic_exchange(&lineBreakEpsilon, &newEpsilon, &previous, __ATOMIC_SEQ_CST);
    return previous;
}

// In Cocotron/Darling, CFTypeID for bridged/pseudo-CF classes
// is identified by the Objective-C Class pointer convention.
CFTypeID CTTypesetterGetTypeID(void) {
    return (CFTypeID)[_CTTypesetter self];
}
