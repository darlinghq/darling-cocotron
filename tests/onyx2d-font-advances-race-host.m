// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* Threads that share a font ask for advances while its table is built. Each must get the real advances, the
 * table must be built once, and ThreadSanitizer must report no race. The .sh extracts the real code from Onyx2D. */
#include <pthread.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef long NSInteger;
typedef unsigned short O2Glyph;
typedef struct { struct { struct { long x; } advance; } slot, *glyph; } *FT_Face;
#define FT_LOAD_NO_SCALE 1
#define FT_LOAD_NO_HINTING 2
#define FT_LOAD_IGNORE_TRANSFORM 4
#define NSLog(...)
// declared here: not every host runtime package ships objc/runtime.h
id class_createInstance(Class cls, size_t extraBytes);

enum { GLYPHS = 200, THREADS = 4 };

static int FT_Load_Glyph(FT_Face face, unsigned glyph, int flags) {
    usleep(20); // a slow face widens the window in which the table is incomplete
    face->glyph->advance.x = glyph + 1;
    return 0;
}

static int tables; // -fetchAdvances allocates under the font's lock

static void *NSZoneMalloc(void *zone, size_t size) {
    tables++;
    return memset(malloc(size), 0xff, size);
}

__attribute__((objc_root_class))
@interface Font {
@public
    Class isa;
    NSInteger *_advances;
    size_t _numberOfGlyphs;
    FT_Face _face;
}
- (void) fetchAdvances;
@end

@implementation Font
+ (Class) class { return self; }
#include FETCH_INC
@end

typedef Font *O2FontRef;
typedef signed char BOOL;
#define YES 1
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
    int bad = wrong != 0 || tables != 1;
    printf("%s: %ld wrong advances, %d tables allocated (want 1)\n", bad ? "FAIL" : "PASS", wrong, tables);
    return bad;
}
