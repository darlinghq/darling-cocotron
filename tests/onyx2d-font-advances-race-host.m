// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* Threads that share a font ask for advances while its table is built. Then, for each method that reads the face,
 * all threads start together and call only that method, so no other method's lock orders them; the same for the
 * functions that create and destroy faces. Each thread must get the real advances, the table must be built once, a
 * load that ran out of memory must not be kept, and ThreadSanitizer must report no race. The .sh extracts the real
 * code from Onyx2D. */
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef long NSInteger;
typedef unsigned short O2Glyph;
typedef uint16_t unichar;
typedef signed char BOOL;
#define YES 1
#define NO 0
typedef long FT_Fixed;
typedef unsigned int FT_Encoding;
#define FT_ENCODING_UNICODE 0x756e6963u
typedef struct { FT_Encoding encoding; } FT_CharMapRec, *FT_CharMap;
// Every mock FreeType call writes to the face, as FreeType may, so two unserialized calls are a data race.
typedef struct { long horiBearingX, horiBearingY, width, height; } FT_Glyph_Metrics;
typedef struct { struct { struct { long x, y; } advance; FT_Glyph_Metrics metrics; } slot, *glyph; FT_CharMap charmap; long uses; unsigned short units_per_EM; } *FT_Face;
typedef int FT_Error;
typedef unsigned int FT_UInt;
typedef unsigned long FT_ULong;
#define FT_Err_Out_Of_Memory 0x40
#define FT_Err_Invalid_Face_Handle 0x23
#define FT_LOAD_NO_SCALE 1
#define FT_LOAD_NO_HINTING 2
#define FT_LOAD_IGNORE_TRANSFORM 4
#define FT_LOAD_VERTICAL_LAYOUT 8
#define FT_LOAD_BITMAP_METRICS_ONLY 16
typedef long FT_Long;
typedef struct { long faces; } *FT_Library;
#define NSLog(...)
// declared here: not every host runtime package ships objc/runtime.h
id class_createInstance(Class cls, size_t extraBytes);

enum { GLYPHS = 200, THREADS = 4, REPETITIONS = 5 };

static FT_Error nextError; // what the next load returns, once
static int nextErrorSkip;  // how many calls succeed before nextError fires
static int hasAdvanceOverride;
static FT_Fixed mockAdvanceOverride;

static FT_Error FT_Load_Glyph(FT_Face face, unsigned glyph, int flags) {
    FT_Error error = nextError;
    nextError = 0;
    usleep(20); // a slow face widens the window in which the table is incomplete
    face->glyph->advance.x = glyph + 1;
    return error;
}

static FT_Error FT_Get_Advance(FT_Face face, FT_UInt glyph, int flags, FT_Fixed *padvance) {
    FT_Error error = 0;
    if (nextError != 0) {
        if (nextErrorSkip > 0) {
            nextErrorSkip--;
        } else {
            error = nextError;
            nextError = 0;
        }
    }
    usleep(20); // a slow face widens the window in which the table is incomplete
    face->uses++;
    *padvance = hasAdvanceOverride ? mockAdvanceOverride : (FT_Fixed) (glyph + 1);
    return error;
}

static int tables; // -fetchAdvances allocates under the font's lock

static void *NSZoneMalloc(void *zone, size_t size) {
    tables++;
    return memset(malloc(size), 0xff, size);
}
static void NSZoneFree(void *zone, void *pointer) { free(pointer); }
// The rest of the face's users, with just enough of the types their bodies name.
typedef unsigned long NSUInteger;
typedef long CFIndex;
typedef const void *CFArrayRef, *CFDataRef;
typedef void NSData, NSArray;
#define NSUIntegerMax ULONG_MAX
#define kCFAllocatorDefault NULL
#define kCFAllocatorMalloc NULL
#define nil ((void *) 0)
#define TT_NAME_ID_FULL_NAME 4
#define FT_VAR_AXIS_FLAG_HIDDEN 1
#define FT_HAS_MULTIPLE_MASTERS(face) ((face)->uses++, 1)
__attribute__((objc_root_class))
@interface NSString { @public Class isa; const char *c; unsigned length; }
@end
@implementation NSString
+ (id) alloc { static NSString *one; return one ? one : (one = class_createInstance(self, 0)); }
+ (id) stringWithUTF8String: (const char *) bytes { return [self alloc]; }
- (id) initWithUTF8String: (const char *) bytes { return self; }
- (id) copy { return self; }
- (void) release {} - (const char *) cString { return "A"; }
- (signed char) isEqualToString: (NSString *) other { return 0; }
@end
typedef struct { double x, y, width, height; } O2Rect;
static O2Rect O2RectMake(double x, double y, double width, double height) { return (O2Rect) {x, y, width, height}; }
typedef void NSCharacterSet, *CFMutableCharacterSetRef;
typedef struct { long location, length; } CFRange;
static CFRange CFRangeMake(long location, long length) { return (CFRange) {location, length}; }
static CFMutableCharacterSetRef CFCharacterSetCreateMutable(void *allocator) { static int set; return &set; }
static void CFCharacterSetAddCharactersInRange(CFMutableCharacterSetRef set, CFRange range) {}
static FT_ULong FT_Get_First_Char(FT_Face face, FT_UInt *glyph) { face->uses++; *glyph = 1; return 'A'; }
static FT_ULong FT_Get_Next_Char(FT_Face face, FT_ULong code, FT_UInt *glyph) { face->uses++; *glyph = 0; return 0; }
// The library keeps a list of its faces: creating and destroying one writes to it.
static FT_Library mockLibrary;
static int FT_Init_FreeType(FT_Library *library) {
    static __typeof__(**library) one;
    *library = mockLibrary = &one;
    return 0;
}
static FT_Error FT_New_Face(FT_Library library, const char *path, FT_Long index, FT_Face *face) {
    library->faces++;
    return 0;
}
static FT_Error FT_New_Memory_Face(FT_Library library, const void *bytes, FT_Long n, FT_Long index, FT_Face *face) {
    library->faces++;
    return 0;
}
static void FT_Done_Face(FT_Face face) { mockLibrary->faces--; }
#include FACES_INC
// copyVariationAxes returns before it uses these, but they must compile.
#define MOCK_CLASS(name) __attribute__((objc_root_class)) @interface name @end @implementation name
MOCK_CLASS(NSNumber)
+ (id) numberWithUnsignedInt: (unsigned) value { return nil; }
+ (id) numberWithDouble: (double) value { return nil; } + (id) numberWithBool: (signed char) value { return nil; }
@end
MOCK_CLASS(NSMutableDictionary)
+ (id) dictionary { return nil; }
- (void) setObject: (id) object forKey: (id) key {}
@end
MOCK_CLASS(NSMutableArray)
+ (id) alloc { return nil; } - (id) init { return self; }
- (void) addObject: (id) object {}
- (NSUInteger) count { return 0; } - (void) release {}
@end
typedef struct { unsigned long tag; long minimum, maximum, def; unsigned strid; } FT_Var_Axis;
typedef struct { unsigned num_axis; FT_Var_Axis *axis; } FT_MM_Var;
static int FT_Get_MM_Var(FT_Face face, FT_MM_Var **master) { face->uses++; return 1; }
static void FT_Get_Var_Axis_Flags(FT_MM_Var *master, unsigned axis, unsigned *flags) {}
static void FT_Done_MM_Var(void *library, FT_MM_Var *master) {}
static NSString *variationAxisName(FT_Face face, unsigned name) { face->uses++; return nil; }
typedef char FT_String;
static const char *FT_Get_Postscript_Name(FT_Face face) { face->uses++; return "A"; }
static int FT_Sfnt_Table_Info(FT_Face face, unsigned index, FT_ULong *tag, FT_ULong *length) {
    face->uses++;
    if (tag != NULL) *tag = 1234;
    *length = tag != NULL ? 4 : 1;
    return 0;
}
static int FT_Load_Sfnt_Table(FT_Face f, FT_ULong tag, long offset, void *bytes, FT_ULong *n) { f->uses++;
    return memset(bytes, 0, *n) == NULL;
}
static CFArrayRef CFArrayCreate(void *a, const void **values, CFIndex count, void *callbacks) { return NULL; }
static CFDataRef CFDataCreateWithBytesNoCopy(void *a, void *bytes, CFIndex n, void *d) { free(bytes); return NULL; }
static unsigned FT_Get_Name_Index(FT_Face face, char *name) { face->uses++; return 1; }
static unsigned FT_Get_Char_Index(FT_Face face, unsigned code) { face->uses++; return code; }
static int FT_Get_Glyph_Name(FT_Face f, unsigned glyph, void *buffer, unsigned n) { f->uses++; memcpy(buffer, "A", 2); return 0; }

__attribute__((objc_root_class))
@interface Base {
@public
    Class isa;
    NSInteger *_advances;
    NSInteger _numberOfGlyphs;
    FT_Face _face;
    NSString *_name, *_systemFaceName;
    BOOL _tabularDigits;
}
- (FT_UInt) glyphForCodePoint: (FT_ULong) code;
- (void) fetchAdvances;
- (BOOL) getGlyphAdvances: (int *) advances
                forGlyphs: (const O2Glyph *) glyphs
                    count: (size_t) count;
@end
@implementation Base
+ (Class) class { return self; }
- (void) fetchAdvances {}
- (NSString *) copyFaceName { return nil; } - (NSString *) copyFullName { return nil; }
#include BASE_GET_INC
@end

// Stands for the function that loads a colour bitmap, which uses the face as every other load does.
static int loadColorBitmap(Base *self, FT_Face face, O2Glyph glyph, double pixelsPerEm, int flags, O2Rect *rect) {
    face->uses++;
    return -1;
}

@interface EagerFont : Base
@end

@implementation EagerFont
#include FETCH_INC
@end

@interface Font : EagerFont {
@public
    NSCharacterSet *_coveredCharSet;
    uint32_t *_lazyAdvances;
    O2Glyph _asciiGlyphs[128];
    int _asciiGlyphsReady;
    BOOL _hasKerning;
}
@end

@implementation Font
#include METHODS_INC
@end

typedef Base *O2FontRef;
#include GET_INC

static EagerFont *eagerFont;
static Font *font;
static Base *measuredFont;

static void *measure(void *unused) {
    long wrong = 0;
    O2Glyph glyphs[GLYPHS];
    int advances[GLYPHS];
    for (int i = 0; i < GLYPHS; i++)
        glyphs[i] = i;
    for (int round = 0; round < 50; round++) {
        O2FontGetGlyphAdvances(measuredFont, glyphs, GLYPHS, advances);
        for (int i = 0; i < GLYPHS; i++)
            wrong += advances[i] != i + 1;
        usleep(100);
    }
    return (void *) wrong;
}

static void call_fetchAdvances(void) { [font fetchAdvances]; }
static void call_getGlyphAdvances(void) {
    O2Glyph glyphs[4] = {0, 1, 2, 3};
    int advances[4];
    [font getGlyphAdvances: advances forGlyphs: glyphs count: 4];
}
static void call_getASCIIGlyphs(void) {
    O2Glyph glyphs[4];
    unichar chars[4] = {'A', 'B', 'C', 'D'};
    [font getASCIIGlyphs: glyphs forCharacters: chars length: 4];
}
static void call_hasKerning(void) { (void) [font hasKerning]; }
static void call_copyVariationAxes(void) { [font copyVariationAxes]; }
static void call_copyFaceName(void) { [font copyFaceName]; }
static void call_copyFullName(void) { [font copyFullName]; }
static void call_copyTableTags(void) { [font copyTableTags]; }
static void call_copyTableForTag(void) { [font copyTableForTag: 1234]; }
static void call_glyphWithGlyphName(void) { [font glyphWithGlyphName: [NSString alloc]]; }
static void call_copyGlyphNameForGlyph(void) { [font copyGlyphNameForGlyph: 1]; }
static void call_getGlyphs(void) { O2Glyph glyph; uint16_t code = 'A'; [font getGlyphs: &glyph forCodePoints: &code length: 1]; }
static void call_boundingRectForGlyph(void) { [font boundingRectForGlyph: 1]; }
static void call_verticalAdvanceForGlyph(void) { [font verticalAdvanceForGlyph: 1]; }
static void call_coveredCharacterSet(void) { [font coveredCharacterSet]; }
static void call_newFace(void) { FT_Face face = NULL; newFace("font", 0, &face); }
static void call_newMemoryFace(void) { FT_Face face = NULL; newMemoryFace("font", 4, 0, &face); }
static void call_doneFace(void) { doneFace(NULL); }
static void call_library(void) { O2FontSharedFreeTypeLibrary(); }
static void (*const calls[])(void) = {
    call_library, // first, so that the threads create the library
    call_fetchAdvances, call_getGlyphAdvances, call_getASCIIGlyphs, call_hasKerning,
    call_copyVariationAxes, call_copyFaceName, call_copyFullName,
    call_copyTableTags, call_copyTableForTag, call_glyphWithGlyphName,
    call_copyGlyphNameForGlyph, call_getGlyphs, call_boundingRectForGlyph,
    call_verticalAdvanceForGlyph, call_coveredCharacterSet,
    call_newFace, call_newMemoryFace, call_doneFace};

static pthread_barrier_t start;

static void *callAlone(void *index) {
    pthread_barrier_wait(&start);
    for (int round = 0; round < 20; round++)
        calls[(long) index]();
    return NULL;
}
int main(void) {
    static FT_CharMapRec unicodeCharmap = { FT_ENCODING_UNICODE };
    static __typeof__(*(FT_Face) 0) face;
    face.glyph = &face.slot;
    face.charmap = &unicodeCharmap;

    eagerFont = (EagerFont *) class_createInstance([EagerFont class], 0);
    eagerFont->_numberOfGlyphs = GLYPHS;
    eagerFont->_face = &face;

    font = (Font *) class_createInstance([Font class], 0);
    font->_numberOfGlyphs = GLYPHS;
    font->_face = &face;

    pthread_t threads[THREADS];
    long wrong = 0;
    measuredFont = eagerFont;
    for (int i = 0; i < THREADS; i++) {
        pthread_create(&threads[i], NULL, measure, NULL);
        usleep(500);
    }
    for (int i = 0; i < THREADS; i++) {
        void *result;
        pthread_join(threads[i], &result);
        wrong += (long) result;
    }
    int built = tables;

    measuredFont = font;
    for (int i = 0; i < THREADS; i++) {
        pthread_create(&threads[i], NULL, measure, NULL);
        usleep(500);
    }
    for (int i = 0; i < THREADS; i++) {
        void *result;
        pthread_join(threads[i], &result);
        wrong += (long) result;
    }
    int lazyBuilt = font->_lazyAdvances != NULL;

    pthread_barrier_init(&start, NULL, THREADS);
    for (int repetition = 0; repetition < REPETITIONS; repetition++)
        for (long call = 0; call < (long) (sizeof calls / sizeof *calls); call++) {
            free(font->_advances);
            font->_advances = NULL; // so that every repetition builds the table and the set again
            free(font->_lazyAdvances);
            font->_lazyAdvances = NULL;
            font->_asciiGlyphsReady = 0;
            font->_coveredCharSet = NULL;
            for (int i = 0; i < THREADS; i++)
                pthread_create(&threads[i], NULL, callAlone, (void *) call);
            for (int i = 0; i < THREADS; pthread_join(threads[i++], NULL)) {}
        }
    // A method called while the thread holds the font's lock, as the text drawing does, must not deadlock.
    alarm(60);
    @synchronized(font) {
        for (long call = 0; call < (long) (sizeof calls / sizeof *calls); call++)
            calls[call]();
    }

    // Eager path out of memory: nothing is kept and the next call gets the advances. Another error belongs to the glyph.
    O2Glyph glyphs[2] = {0, 1};
    int advances[2] = {-1, -1};
    free(eagerFont->_advances);
    eagerFont->_advances = NULL;
    nextErrorSkip = 0;
    nextError = FT_Err_Out_Of_Memory;
    BOOL failed = !O2FontGetGlyphAdvances(eagerFont, glyphs, 2, advances);
    int retried = failed && advances[0] == 0 && advances[1] == 0 && eagerFont->_advances == NULL &&
                  O2FontGetGlyphAdvances(eagerFont, glyphs, 2, advances) && advances[0] == 1 && advances[1] == 2;
    free(eagerFont->_advances);
    eagerFont->_advances = NULL;
    nextError = 0x10; // an invalid glyph
    int kept = O2FontGetGlyphAdvances(eagerFont, glyphs, 2, advances) && advances[0] == 0 && advances[1] == 2 &&
               eagerFont->_advances != NULL;

    // Lazy path: OOM at i=0 zeroes output and retries.
    free(font->_lazyAdvances);
    font->_lazyAdvances = NULL;
    advances[0] = -1;
    advances[1] = -1;
    nextErrorSkip = 0;
    nextError = FT_Err_Out_Of_Memory;
    int lazyOom0 = !O2FontGetGlyphAdvances(font, glyphs, 2, advances) &&
                   advances[0] == 0 && advances[1] == 0 &&
                   O2FontGetGlyphAdvances(font, glyphs, 2, advances) &&
                   advances[0] == 1 && advances[1] == 2;

    // Lazy path: OOM at i=1 zeroes the entire output array and retries.
    free(font->_lazyAdvances);
    font->_lazyAdvances = NULL;
    advances[0] = -1;
    advances[1] = -1;
    nextErrorSkip = 1;
    nextError = FT_Err_Out_Of_Memory;
    int lazyOom1 = !O2FontGetGlyphAdvances(font, glyphs, 2, advances) &&
                   advances[0] == 0 && advances[1] == 0 &&
                   O2FontGetGlyphAdvances(font, glyphs, 2, advances) &&
                   advances[0] == 1 && advances[1] == 2;

    // Lazy path: non-OOM error caches 0 with the XOR sentinel (0x80000000u).
    free(font->_lazyAdvances);
    font->_lazyAdvances = NULL;
    nextErrorSkip = 0;
    nextError = 0x10;
    int lazyBad = O2FontGetGlyphAdvances(font, glyphs, 2, advances) &&
                  advances[0] == 0 && advances[1] == 2 &&
                  font->_lazyAdvances != NULL &&
                  font->_lazyAdvances[0] == 0x80000000u;

    // Lazy path: negative advance is cached; INT32_MIN stays uncached and still returns INT32_MIN.
    free(font->_lazyAdvances);
    font->_lazyAdvances = NULL;
    hasAdvanceOverride = 1;
    mockAdvanceOverride = -42;
    O2Glyph gNeg = 0;
    int aNeg = 0;
    int lazyNeg = O2FontGetGlyphAdvances(font, &gNeg, 1, &aNeg) && aNeg == -42 &&
                  font->_lazyAdvances != NULL &&
                  font->_lazyAdvances[0] == (((uint32_t) -42) ^ 0x80000000u);
    mockAdvanceOverride = INT32_MIN;
    O2Glyph gMin = 1;
    int aMin = 0;
    int lazyMin = O2FontGetGlyphAdvances(font, &gMin, 1, &aMin) && aMin == INT32_MIN &&
                  font->_lazyAdvances != NULL &&
                  font->_lazyAdvances[1] == 0;
    hasAdvanceOverride = 0;
    // Re-query gNeg with override cleared to prove -42 came from the cache, while gMin re-queries.
    int lazyCacheCheck = O2FontGetGlyphAdvances(font, glyphs, 2, advances) &&
                         advances[0] == -42 && advances[1] == 2;

    // Non-Unicode charmap: getASCIIGlyphs: returns NO, sets -1, and getGlyphs: falls back properly.
    static FT_CharMapRec nonUnicodeCharmap = { 0 };
    face.charmap = &nonUnicodeCharmap;
    font->_asciiGlyphsReady = 0;
    unichar codeA = 'A';
    O2Glyph outG = 0;
    int nonUni = ![font getASCIIGlyphs: &outG forCharacters: &codeA length: 1] &&
                 font->_asciiGlyphsReady == -1;
    uint16_t code16 = 'B';
    [font getGlyphs: &outG forCodePoints: &code16 length: 1];
    nonUni = nonUni && outG == 'B';
    face.charmap = &unicodeCharmap;

    int bad = wrong != 0 || built != 1 || !lazyBuilt || !retried || !kept ||
              !lazyOom0 || !lazyOom1 || !lazyBad || !lazyNeg || !lazyMin || !lazyCacheCheck || !nonUni;
    printf("%s: %ld wrong, %d eager tables (want 1), lazy %d, eager oom %d bad %d, lazy oom0 %d oom1 %d bad %d neg %d min %d cache %d nonuni %d\n",
           bad ? "FAIL" : "PASS", wrong, built, lazyBuilt, retried, kept,
           lazyOom0, lazyOom1, lazyBad, lazyNeg, lazyMin, lazyCacheCheck, nonUni);
    return bad;
}
