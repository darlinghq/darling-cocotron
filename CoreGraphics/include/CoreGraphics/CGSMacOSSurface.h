/* CoreGraphics macOS backend: OpenGL/surface drawable handle passed via -[CGSSurface nativeWindow].

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#ifndef CGSMACOSSURFACE_H
#define CGSMACOSSURFACE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CGS_MACOS_SURFACE_MAGIC 0x44484753u /* 'DHGS' */
#define CGS_MACOS_SURFACE_VERSION 1u

typedef int (*cgs_macos_surface_present_fn)(void *ctx, const void *bgra_pixels,
    uint32_t width, uint32_t height, uint32_t bytes_per_row, uint32_t opaque);

/* 8 x uint32_t = 32 bytes before pointers: naturally 8-byte aligned on i386/x86_64/arm64/ppc.
 * Callers must stop invoking present before the owning CGSSurface is released; invalidate waits
 * for any in-flight present call that has already entered the callback. */
typedef struct cgs_macos_surface {
    uint32_t magic;       /* CGS_MACOS_SURFACE_MAGIC */
    uint32_t version;     /* CGS_MACOS_SURFACE_VERSION */
    uint32_t width_px;    /* drawable width in physical pixels (>= 1) */
    uint32_t height_px;   /* drawable height in physical pixels (>= 1) */
    uint32_t scale_pct;   /* backing scale * 100 (e.g. 100, 200) */
    uint32_t opaque;      /* 1 = opaque (DH_ALPHA_OPAQUE_X), 0 = premul (DH_ALPHA_PREMUL) */
    uint32_t visible;     /* 1 = visible, 0 = hidden */
    uint32_t generation;  /* bumped on resize/scale change so OpenGL calls dh_gl_resize */
    cgs_macos_surface_present_fn present;
    void *ctx;
} cgs_macos_surface;

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L
_Static_assert(offsetof(cgs_macos_surface, present) == 32, "present offset");
_Static_assert(sizeof(cgs_macos_surface) == 32 + 2 * sizeof(void *), "cgs_macos_surface size");
#endif

#ifdef __cplusplus
}
#endif

#endif
