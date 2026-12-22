// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* Threads that share a font ask for advances while its table is built, then use every method that reads the face.
 * Each must get the real advances, the table must be built once, a load that ran out of memory must not be kept,
 * and ThreadSanitizer must report no race. The .sh extracts the real code from Onyx2D. */
#include <limits.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef long NSInteger;
typedef unsigned short O2Glyph;
// Every mock FreeType call writes to the face, as FreeType may, so two unserialized calls are a data race.
typedef struct { struct { struct { long x; } advance; } slot, *glyph; long uses; } *FT_Face;
typedef int FT_Error;
typedef unsigned int FT_UInt;
typedef unsigned long FT_ULong;
#define FT_Err_Out_Of_Memory 0x40
#define FT_LOAD_NO_SCALE 1
#define FT_LOAD_NO_HINTING 2
#define FT_LOAD_IGNORE_TRANSFORM 4
#define NSLog(...)
// declared here: not every host runtime package ships objc/runtime.h
id class_createInstance(Class cls, size_t extraBytes);

enum { GLYPHS = 200, THREADS = 4 };

static FT_Error nextError; // what the next load returns, once

static FT_Error FT_Load_Glyph(FT_Face face, unsigned glyph, int flags) {
    FT_Error error = nextError;
    nextError = 0;
    usleep(20); // a slow face widens the window in which the table is incomplete
    face->glyph->advance.x = glyph + 1;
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
static void FT_Done_MM_Var(void *library, FT_MM_Var *master) {} static void *O2FontSharedFreeTypeLibrary(void) { return NULL; }
static NSString *variationAxisName(FT_Face face, unsigned name) { face->uses++; return nil; }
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
@interface Base { @public Class isa; }
@end
@implementation Base
+ (Class) class { return self; }
- (NSString *) copyPostScriptName { return nil; } - (NSString *) copyFullName { return nil; }
@end

@interface Font : Base {
@public
    NSInteger *_advances;
    size_t _numberOfGlyphs;
    FT_Face _face;
}
- (void) fetchAdvances;
@end

@implementation Font
#include FETCH_INC
#include METHODS_INC
@end

typedef Font *O2FontRef;
typedef signed char BOOL;
#define YES 1
#define NO 0
#include GET_INC

static Font *font;

static void *measure(void *unused) {
    long wrong = 0;
    O2Glyph glyphs[GLYPHS];
    int advances[GLYPHS];
    for (int i = 0; i < GLYPHS; i++)
        glyphs[i] = i;
    for (int round = 0; round < 50; round++) {
        O2FontGetGlyphAdvances(font, glyphs, GLYPHS, advances);
        for (int i = 0; i < GLYPHS; i++)
            wrong += advances[i] != i + 1;
        usleep(100);
    }
    return (void *) wrong;
}

static void useFace(void) {
    O2Glyph glyph;
    uint16_t code = 'A';
    [font copyVariationAxes];
    [font copyPostScriptName];
    [font copyFullName];
    [font copyTableTags];
    [font copyTableForTag: 1234];
    [font glyphWithGlyphName: [NSString alloc]];
    [font copyGlyphNameForGlyph: 1];
    [font getGlyphs: &glyph forCodePoints: &code length: 1];
}

static void *readFace(void *unused) {
    for (int round = 0; round < 200; round++) useFace();
    return NULL;
}
int main(void) {
    static __typeof__(*(FT_Face) 0) face;
    face.glyph = &face.slot;
    font = (Font *) class_createInstance([Font class], 0);
    font->_numberOfGlyphs = GLYPHS;
    font->_face = &face;

    pthread_t threads[THREADS];
    long wrong = 0;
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
    for (int i = 0; i < THREADS; i++)
        pthread_create(&threads[i], NULL, readFace, NULL);
    for (int i = 0; i < THREADS; pthread_join(threads[i++], NULL)) {}
    // A method called while the thread holds the font's lock, as the text drawing does, must not deadlock.
    alarm(60);
    @synchronized(font) {
        useFace();
    }

    // Out of memory: nothing is kept and the next call gets the advances. Another error belongs to the glyph.
    O2Glyph glyphs[2] = {0, 1};
    int advances[2] = {-1, -1};
    font->_advances = NULL;
    nextError = FT_Err_Out_Of_Memory;
    BOOL failed = !O2FontGetGlyphAdvances(font, glyphs, 2, advances);
    int retried = failed && advances[0] == 0 && advances[1] == 0 && font->_advances == NULL &&
                  O2FontGetGlyphAdvances(font, glyphs, 2, advances) && advances[0] == 1 && advances[1] == 2;
    font->_advances = NULL;
    nextError = 0x10; // an invalid glyph
    int kept = O2FontGetGlyphAdvances(font, glyphs, 2, advances) && advances[0] == 0 && advances[1] == 2 &&
               font->_advances != NULL;

    int bad = wrong != 0 || built != 1 || !retried || !kept;
    printf("%s: %ld wrong advances, %d tables allocated (want 1), out of memory retried %d, bad glyph kept %d\n",
           bad ? "FAIL" : "PASS", wrong, built, retried, kept);
    return bad;
}
