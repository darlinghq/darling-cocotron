/* Copyright (C) 2026 Lubos Dolezel

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#ifndef O2_SOURCE_OVER_SSE2_H
#define O2_SOURCE_OVER_SSE2_H

#ifdef __SSE2__
#include <emmintrin.h>
#include <stdint.h>

/* Four premultiplied BGRA pixels over the four at `to`: s + d * (1 - a), at most 255. A pixel of alpha 0 is left out,
   whatever its color is. */
static inline void O2SourceOver4(__m128i s, uint32_t *to) {
    const __m128i zero = _mm_setzero_si128(), pair = _mm_set1_epi32(0x00FF00FF), half = _mm_set1_epi16(0x80);
    __m128i alpha = _mm_srli_epi32(s, 24);

    s = _mm_andnot_si128(_mm_cmpeq_epi32(alpha, zero), s);
    if (_mm_movemask_epi8(_mm_cmpeq_epi32(s, zero)) == 0xFFFF)
        return;
    __m128i keep = _mm_sub_epi32(_mm_set1_epi32(0xFF), alpha);
    if (_mm_movemask_epi8(_mm_cmpeq_epi32(keep, zero)) == 0xFFFF) {
        _mm_storeu_si128((__m128i *) to, s);
        return;
    }
    keep = _mm_or_si128(keep, _mm_slli_epi32(keep, 16));
    __m128i under = _mm_loadu_si128((const __m128i *) to);
    __m128i rb = _mm_add_epi16(_mm_mullo_epi16(_mm_and_si128(under, pair), keep), half);
    __m128i ag = _mm_add_epi16(_mm_mullo_epi16(_mm_srli_epi16(under, 8), keep), half);
    rb = _mm_srli_epi16(_mm_add_epi16(rb, _mm_srli_epi16(rb, 8)), 8);
    ag = _mm_andnot_si128(pair, _mm_add_epi16(ag, _mm_srli_epi16(ag, 8)));
    _mm_storeu_si128((__m128i *) to, _mm_adds_epu8(s, _mm_or_si128(rb, ag)));
}
#endif

#endif
