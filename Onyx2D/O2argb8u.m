#import <Onyx2D/O2argb8u.h>
#include <string.h>

#include "O2SourceOverSSE2.h"

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
#include <arm_neon.h>
#endif

void O2ApplyCoverageAndMaskToSpan_largb8u_PRE(O2argb8u *dst, uint32_t icoverage,
                                              uint8_t *mask, O2argb8u *src,
                                              int length)
{
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u r = src[i];
        O2argb8u d = dst[i];
        uint32_t cov = O2Image_16u_mul_8u_div_255(icoverage, mask[i]);
        uint32_t oneMinusCov = inverseCoverage(cov);

        dst[i] = O2argb8uAdd(O2argb8uMultiplyByCoverage(r, cov),
                             O2argb8uMultiplyByCoverage(d, oneMinusCov));
    }
}

void O2ApplyCoverageToSpan_largb8u_PRE(O2argb8u *dst, int coverage,
                                       O2argb8u *src, int length)
{
    int i;

    if (coverage == 256) {
        for (i = 0; i < length; i++, src++, dst++) {
            *dst = *src;
        }
    } else {
        int oneMinusCoverage = inverseCoverage(coverage);

        for (i = 0; i < length; i++, src++, dst++) {
            O2argb8u r = *src;
            O2argb8u d = *dst;

            *dst = O2argb8uAdd(
                    O2argb8uMultiplyByCoverageNoBypass(r, coverage),
                    O2argb8uMultiplyByCoverageNoBypass(d, oneMinusCoverage));
        }
    }
}

void O2argb8u_sover_by_coverage(O2argb8u *src, O2argb8u *dst, unsigned coverage,
                                int length)
{
#if 1
    // Passes Visual Test
    int i = 0;

    if (coverage == 256) {
#ifdef __SSE2__
        for (; i + 4 <= length; i += 4, src += 4, dst += 4)
            O2SourceOver4(_mm_loadu_si128((const __m128i *) src), (uint32_t *) dst);
#endif
        for (; i < length; i++, src++, dst++) {
            uint32_t srb = *(uint32_t *) src;

            if ((srb & 0xFF000000) == 0xFF000000)
                *dst = *src;
            else if ((srb & 0xFF000000) != 0x00000000) {
                uint32_t sag = srb >> 8;
                uint32_t drb = *(uint32_t *) dst;
                uint32_t dag = drb >> 8;

                uint32_t sa = 255 - (sag >> 16);

                srb &= 0x00FF00FF;
                drb &= 0x00FF00FF;
                srb += Mul8x2(drb, sa);

                sag &= 0x00FF00FF;
                dag &= 0x00FF00FF;
                sag += Mul8x2(dag, sa);

                // a premultiplied color above its alpha saturates, as on macOS
                if ((srb | sag) & 0x01000100) {
                    srb = O2SaturatePair(srb);
                    sag = O2SaturatePair(sag);
                }
                *(uint32_t *) dst = (sag << 8) | srb;
            }
        }
    } else {
        uint32_t oneMinusCoverage = inverseCoverage(coverage);

        for (; i < length; i++, src++, dst++) {
            uint32_t srb = *(uint32_t *) src;
            if ((srb & 0xFF000000) == 0)
                continue;
            uint32_t sag = srb >> 8;
            uint32_t drb = *(uint32_t *) dst;
            uint32_t dag = drb >> 8;
            O2argb8u r;

            uint32_t sa = 255 - (sag >> 16);

            srb &= 0x00FF00FF;
            drb &= 0x00FF00FF;
            srb += Mul8x2(drb, sa);

            sag &= 0x00FF00FF;
            dag &= 0x00FF00FF;
            sag += Mul8x2(dag, sa);

            sag = ((O2SaturatePair(sag) * coverage) >> 8) & 0x00FF00FF;
            srb = ((O2SaturatePair(srb) * coverage) >> 8) & 0x00FF00FF;
            dag = ((dag * oneMinusCoverage) >> 8) & 0x00FF00FF;
            drb = ((drb * oneMinusCoverage) >> 8) & 0x00FF00FF;

            r.a = RI_UINT32_MIN(sag + dag, 0x00FF0000) >> 16;
            r.g = RI_UINT32_MIN((sag + dag) & 0xFFFF, 255);
            r.r = RI_UINT32_MIN(srb + drb, 0x00FF0000) >> 16;
            r.b = RI_UINT32_MIN((srb + drb) & 0xFFFF, 255);

            *dst = r;
        }
    }

#else
    // Passes Visual Test
    int i;

    if (coverage == 256) {
        for (i = 0; i < length; i++, src++, dst++) {
            O2argb8u s = *src;
            O2argb8u r;

            if (s.a == 255)
                r = *src;
            else {
                O2argb8u d = *dst;
                uint32_t sa = 255 - s.a;

                r.a = RI_UINT32_MIN((uint32_t) s.a +
                                            O2Image_8u_mul_8u_div_255(d.a, sa),
                                    255);
                r.r = RI_UINT32_MIN((uint32_t) s.r +
                                            O2Image_8u_mul_8u_div_255(d.r, sa),
                                    255);
                r.g = RI_UINT32_MIN((uint32_t) s.g +
                                            O2Image_8u_mul_8u_div_255(d.g, sa),
                                    255);
                r.b = RI_UINT32_MIN((uint32_t) s.b +
                                            O2Image_8u_mul_8u_div_255(d.b, sa),
                                    255);
            }
            *dst = r;
        }
    } else {
        uint32_t oneMinusCoverage = inverseCoverage(coverage);

        for (i = 0; i < length; i++, src++, dst++) {
            O2argb8u s = *src;
            O2argb8u d = *dst;
            O2argb8u r;
            uint32_t sa = 255 - s.a;
            uint32_t tmp, dcomp;

            dcomp = s.a;
            tmp = ((uint32_t) s.a + O2Image_8u_mul_8u_div_255(dcomp, sa)) *
                  coverage;
            r.a = RI_UINT32_MIN((tmp + dcomp * oneMinusCoverage) /
                                        COVERAGE_MULTIPLIER,
                                255);

            dcomp = d.r;
            tmp = ((uint32_t) s.r + O2Image_8u_mul_8u_div_255(dcomp, sa)) *
                  coverage;
            r.r = RI_UINT32_MIN((tmp + dcomp * oneMinusCoverage) /
                                        COVERAGE_MULTIPLIER,
                                255);

            dcomp = d.g;
            tmp = ((uint32_t) s.g + O2Image_8u_mul_8u_div_255(dcomp, sa)) *
                  coverage;
            r.g = RI_UINT32_MIN((tmp + dcomp * oneMinusCoverage) /
                                        COVERAGE_MULTIPLIER,
                                255);

            dcomp = d.b;
            tmp = ((uint32_t) s.b + O2Image_8u_mul_8u_div_255(dcomp, sa)) *
                  coverage;
            r.b = RI_UINT32_MIN((tmp + dcomp * oneMinusCoverage) /
                                        COVERAGE_MULTIPLIER,
                                255);

            *dst = r;
        }
    }
#endif
}

void O2argb8u_sover_solid_by_coverage(O2argb8u source, O2argb8u *dst,
                                      unsigned coverage, int length)
{
    int i = 0;

    if (length <= 0)
        return;

    if (coverage == 256) {
        if (source.a == 255) {
            O2argb8u_copy_solid_by_coverage(source, dst, 256, length);
            return;
        }
        if (source.a == 0)
            return;

        uint32_t s_word;
        memcpy(&s_word, &source, sizeof(s_word));

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
        if (source.r <= source.a && source.g <= source.a &&
            source.b <= source.a) {
            uint16_t invA = (uint16_t)(255u - source.a);
            uint8x16_t vsrc = vreinterpretq_u8_u32(vdupq_n_u32(s_word));
            uint16x8_t vhalf = vdupq_n_u16(0x80u);
            for (; i + 8 <= length; i += 8) {
                uint8x16_t d0 = vld1q_u8((const uint8_t *)(dst + i));
                uint8x16_t d1 = vld1q_u8((const uint8_t *)(dst + i + 4));

                uint16x8_t t0l = vmlaq_n_u16(vhalf, vmovl_u8(vget_low_u8(d0)), invA);
                uint16x8_t t0h = vmlaq_n_u16(vhalf, vmovl_u8(vget_high_u8(d0)), invA);
                uint16x8_t t1l = vmlaq_n_u16(vhalf, vmovl_u8(vget_low_u8(d1)), invA);
                uint16x8_t t1h = vmlaq_n_u16(vhalf, vmovl_u8(vget_high_u8(d1)), invA);

                uint8x8_t r0l = vshrn_n_u16(vaddq_u16(t0l, vshrq_n_u16(t0l, 8)), 8);
                uint8x8_t r0h = vshrn_n_u16(vaddq_u16(t0h, vshrq_n_u16(t0h, 8)), 8);
                uint8x8_t r1l = vshrn_n_u16(vaddq_u16(t1l, vshrq_n_u16(t1l, 8)), 8);
                uint8x8_t r1h = vshrn_n_u16(vaddq_u16(t1h, vshrq_n_u16(t1h, 8)), 8);

                vst1q_u8((uint8_t *)(dst + i),
                         vqaddq_u8(vsrc, vcombine_u8(r0l, r0h)));
                vst1q_u8((uint8_t *)(dst + i + 4),
                         vqaddq_u8(vsrc, vcombine_u8(r1l, r1h)));
            }
            for (; i + 4 <= length; i += 4) {
                uint8x16_t d0 = vld1q_u8((const uint8_t *)(dst + i));
                uint16x8_t t0l = vmlaq_n_u16(vhalf, vmovl_u8(vget_low_u8(d0)), invA);
                uint16x8_t t0h = vmlaq_n_u16(vhalf, vmovl_u8(vget_high_u8(d0)), invA);
                uint8x8_t r0l = vshrn_n_u16(vaddq_u16(t0l, vshrq_n_u16(t0l, 8)), 8);
                uint8x8_t r0h = vshrn_n_u16(vaddq_u16(t0h, vshrq_n_u16(t0h, 8)), 8);
                vst1q_u8((uint8_t *)(dst + i),
                         vqaddq_u8(vsrc, vcombine_u8(r0l, r0h)));
            }
        }
#endif
        for (; i < length; i++) {
            uint32_t srb = s_word & 0x00FF00FFu;
            uint32_t sag = (s_word >> 8) & 0x00FF00FFu;
            uint32_t sa = 255u - (sag >> 16);
            uint32_t drb;
            memcpy(&drb, dst + i, sizeof(drb));
            uint32_t dag = (drb >> 8) & 0x00FF00FFu;
            drb &= 0x00FF00FFu;
            srb += Mul8x2(drb, sa);
            sag += Mul8x2(dag, sa);
            uint32_t out = (sag << 8) | srb;
            memcpy(dst + i, &out, sizeof(out));
        }
        return;
    }

    uint32_t oneMinusCoverage = inverseCoverage(coverage);
    uint32_t s_word;
    memcpy(&s_word, &source, sizeof(s_word));

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
    if (source.r <= source.a && source.g <= source.a && source.b <= source.a) {
        uint16_t invA = (uint16_t)(255u - source.a);
        uint16_t cov16 = (uint16_t)coverage;
        uint16_t omc16 = (uint16_t)oneMinusCoverage;
        uint8x16_t vsrc = vreinterpretq_u8_u32(vdupq_n_u32(s_word));
        uint16x8_t vhalf = vdupq_n_u16(0x80u);
        for (; i + 8 <= length; i += 8) {
            uint8x16_t d0 = vld1q_u8((const uint8_t *)(dst + i));
            uint8x16_t d1 = vld1q_u8((const uint8_t *)(dst + i + 4));

            uint16x8_t d0l = vmovl_u8(vget_low_u8(d0));
            uint16x8_t d0h = vmovl_u8(vget_high_u8(d0));
            uint16x8_t d1l = vmovl_u8(vget_low_u8(d1));
            uint16x8_t d1h = vmovl_u8(vget_high_u8(d1));

            uint16x8_t t0l = vmlaq_n_u16(vhalf, d0l, invA);
            uint16x8_t t0h = vmlaq_n_u16(vhalf, d0h, invA);
            uint16x8_t t1l = vmlaq_n_u16(vhalf, d1l, invA);
            uint16x8_t t1h = vmlaq_n_u16(vhalf, d1h, invA);

            uint8x8_t s0l = vshrn_n_u16(vaddq_u16(t0l, vshrq_n_u16(t0l, 8)), 8);
            uint8x8_t s0h = vshrn_n_u16(vaddq_u16(t0h, vshrq_n_u16(t0h, 8)), 8);
            uint8x8_t s1l = vshrn_n_u16(vaddq_u16(t1l, vshrq_n_u16(t1l, 8)), 8);
            uint8x8_t s1h = vshrn_n_u16(vaddq_u16(t1h, vshrq_n_u16(t1h, 8)), 8);

            uint8x16_t c0 = vqaddq_u8(vsrc, vcombine_u8(s0l, s0h));
            uint8x16_t c1 = vqaddq_u8(vsrc, vcombine_u8(s1l, s1h));

            uint8x8_t sc0l = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_low_u8(c0)), cov16), 8);
            uint8x8_t sc0h = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_high_u8(c0)), cov16), 8);
            uint8x8_t sc1l = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_low_u8(c1)), cov16), 8);
            uint8x8_t sc1h = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_high_u8(c1)), cov16), 8);

            uint8x8_t dc0l = vshrn_n_u16(vmulq_n_u16(d0l, omc16), 8);
            uint8x8_t dc0h = vshrn_n_u16(vmulq_n_u16(d0h, omc16), 8);
            uint8x8_t dc1l = vshrn_n_u16(vmulq_n_u16(d1l, omc16), 8);
            uint8x8_t dc1h = vshrn_n_u16(vmulq_n_u16(d1h, omc16), 8);

            vst1q_u8((uint8_t *)(dst + i),
                     vqaddq_u8(vcombine_u8(sc0l, sc0h), vcombine_u8(dc0l, dc0h)));
            vst1q_u8((uint8_t *)(dst + i + 4),
                     vqaddq_u8(vcombine_u8(sc1l, sc1h), vcombine_u8(dc1l, dc1h)));
        }
        for (; i + 4 <= length; i += 4) {
            uint8x16_t d0 = vld1q_u8((const uint8_t *)(dst + i));
            uint16x8_t d0l = vmovl_u8(vget_low_u8(d0));
            uint16x8_t d0h = vmovl_u8(vget_high_u8(d0));
            uint16x8_t t0l = vmlaq_n_u16(vhalf, d0l, invA);
            uint16x8_t t0h = vmlaq_n_u16(vhalf, d0h, invA);
            uint8x8_t s0l = vshrn_n_u16(vaddq_u16(t0l, vshrq_n_u16(t0l, 8)), 8);
            uint8x8_t s0h = vshrn_n_u16(vaddq_u16(t0h, vshrq_n_u16(t0h, 8)), 8);
            uint8x16_t c0 = vqaddq_u8(vsrc, vcombine_u8(s0l, s0h));
            uint8x8_t sc0l = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_low_u8(c0)), cov16), 8);
            uint8x8_t sc0h = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_high_u8(c0)), cov16), 8);
            uint8x8_t dc0l = vshrn_n_u16(vmulq_n_u16(d0l, omc16), 8);
            uint8x8_t dc0h = vshrn_n_u16(vmulq_n_u16(d0h, omc16), 8);
            vst1q_u8((uint8_t *)(dst + i),
                     vqaddq_u8(vcombine_u8(sc0l, sc0h), vcombine_u8(dc0l, dc0h)));
        }
    }
#endif
    for (; i < length; i++) {
        uint32_t srb = s_word & 0x00FF00FFu;
        uint32_t sag = (s_word >> 8) & 0x00FF00FFu;
        uint32_t sa = 255u - (sag >> 16);
        uint32_t drb;
        memcpy(&drb, dst + i, sizeof(drb));
        uint32_t dag = (drb >> 8) & 0x00FF00FFu;
        O2argb8u r;

        drb &= 0x00FF00FFu;
        srb += Mul8x2(drb, sa);
        sag += Mul8x2(dag, sa);

        sag = ((sag * coverage) >> 8) & 0x00FF00FFu;
        srb = ((srb * coverage) >> 8) & 0x00FF00FFu;

        dag = ((dag * oneMinusCoverage) >> 8) & 0x00FF00FFu;
        drb = ((drb * oneMinusCoverage) >> 8) & 0x00FF00FFu;

        r.a = RI_UINT32_MIN(sag + dag, 0x00FF0000u) >> 16;
        r.g = RI_UINT32_MIN((sag + dag) & 0xFFFFu, 255u);
        r.r = RI_UINT32_MIN(srb + drb, 0x00FF0000u) >> 16;
        r.b = RI_UINT32_MIN((srb + drb) & 0xFFFFu, 255u);

        dst[i] = r;
    }
}

void O2argb8u_copy_by_coverage(O2argb8u *src, O2argb8u *dst, unsigned coverage,
                               int length)
{
    // Passes Visual Test
    int i;

    if (coverage == 256) {
        for (i = 0; i < length; i++)
            dst[i] = src[i];
    } else {
        uint32_t oneMinusCoverage = inverseCoverage(coverage);

        for (i = 0; i < length; i++, src++, dst++) {
            uint32_t srb = *(uint32_t *) src;
            uint32_t sag = srb >> 8;
            uint32_t drb = *(uint32_t *) dst;
            uint32_t dag = drb >> 8;
            O2argb8u r;

            srb &= 0x00FF00FF;
            drb &= 0x00FF00FF;

            sag &= 0x00FF00FF;
            dag &= 0x00FF00FF;

            sag = ((O2SaturatePair(sag) * coverage) >> 8) & 0x00FF00FF;
            srb = ((O2SaturatePair(srb) * coverage) >> 8) & 0x00FF00FF;
            dag = ((dag * oneMinusCoverage) >> 8) & 0x00FF00FF;
            drb = ((drb * oneMinusCoverage) >> 8) & 0x00FF00FF;

            r.a = RI_UINT32_MIN(sag + dag, 0x00FF0000) >> 16;
            r.g = RI_UINT32_MIN((sag + dag) & 0xFFFF, 255);
            r.r = RI_UINT32_MIN(srb + drb, 0x00FF0000) >> 16;
            r.b = RI_UINT32_MIN((srb + drb) & 0xFFFF, 255);

            *dst = r;
        }
    }
}

// O2argb8u_copy_by_coverage for a span whose source is one colour: what depends on the source alone is worked out once.
void O2argb8u_copy_solid_by_coverage(O2argb8u source, O2argb8u *dst, unsigned coverage, int length) {
    int i = 0;

    if (length <= 0)
        return;

    if (coverage == 256) {
#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
        uint32_t s_word;
        memcpy(&s_word, &source, sizeof(s_word));
        uint8x16_t v8 = vreinterpretq_u8_u32(vdupq_n_u32(s_word));
        for (; i + 16 <= length; i += 16) {
            vst1q_u8((uint8_t *)(dst + i), v8);
            vst1q_u8((uint8_t *)(dst + i + 4), v8);
            vst1q_u8((uint8_t *)(dst + i + 8), v8);
            vst1q_u8((uint8_t *)(dst + i + 12), v8);
        }
        for (; i + 4 <= length; i += 4)
            vst1q_u8((uint8_t *)(dst + i), v8);
#endif
        for (; i < length; i++)
            dst[i] = source;
        return;
    }

    uint32_t oneMinusCoverage = inverseCoverage(coverage);
    uint32_t s_raw;
    memcpy(&s_raw, &source, sizeof(s_raw));
    uint32_t srb = s_raw & 0x00FF00FFu;
    uint32_t sag = (s_raw >> 8) & 0x00FF00FFu;

    sag = ((sag * coverage) >> 8) & 0x00FF00FFu;
    srb = ((srb * coverage) >> 8) & 0x00FF00FFu;

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
    uint32_t s_scaled_word = (sag << 8) | srb;
    uint8x16_t vs_scaled = vreinterpretq_u8_u32(vdupq_n_u32(s_scaled_word));
    uint16_t omc16 = (uint16_t)oneMinusCoverage;
    for (; i + 8 <= length; i += 8) {
        uint8x16_t d0 = vld1q_u8((const uint8_t *)(dst + i));
        uint8x16_t d1 = vld1q_u8((const uint8_t *)(dst + i + 4));

        uint8x8_t d0l = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_low_u8(d0)), omc16), 8);
        uint8x8_t d0h = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_high_u8(d0)), omc16), 8);
        uint8x8_t d1l = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_low_u8(d1)), omc16), 8);
        uint8x8_t d1h = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_high_u8(d1)), omc16), 8);

        vst1q_u8((uint8_t *)(dst + i), vqaddq_u8(vs_scaled, vcombine_u8(d0l, d0h)));
        vst1q_u8((uint8_t *)(dst + i + 4), vqaddq_u8(vs_scaled, vcombine_u8(d1l, d1h)));
    }
    for (; i + 4 <= length; i += 4) {
        uint8x16_t d0 = vld1q_u8((const uint8_t *)(dst + i));
        uint8x8_t d0l = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_low_u8(d0)), omc16), 8);
        uint8x8_t d0h = vshrn_n_u16(vmulq_n_u16(vmovl_u8(vget_high_u8(d0)), omc16), 8);
        vst1q_u8((uint8_t *)(dst + i), vqaddq_u8(vs_scaled, vcombine_u8(d0l, d0h)));
    }
#endif

    for (; i < length; i++) {
        uint32_t drb;
        memcpy(&drb, dst + i, sizeof(drb));
        uint32_t dag = (drb >> 8) & 0x00FF00FFu;
        O2argb8u r;

        drb &= 0x00FF00FFu;
        dag = ((dag * oneMinusCoverage) >> 8) & 0x00FF00FFu;
        drb = ((drb * oneMinusCoverage) >> 8) & 0x00FF00FFu;

        r.a = RI_UINT32_MIN(sag + dag, 0x00FF0000u) >> 16;
        r.g = RI_UINT32_MIN((sag + dag) & 0xFFFFu, 255u);
        r.r = RI_UINT32_MIN(srb + drb, 0x00FF0000u) >> 16;
        r.b = RI_UINT32_MIN((srb + drb) & 0xFFFFu, 255u);

        dst[i] = r;
    }
}

void O2BlendSpanNormal_8888(O2argb8u *src, O2argb8u *dst, int length) {
#if 1
    // Passes Visual Test
    int i;

    for (i = 0; i < length; i++, src++, dst++) {
        uint32_t srb = *(uint32_t *) src;
        if ((srb & 0xFF000000) == 0) {
            *src = *dst;
            continue;
        }
        uint32_t sag = srb >> 8;
        uint32_t drb = *(uint32_t *) dst;
        uint32_t dag = drb >> 8;
        O2argb8u r;

        uint32_t sa = 255 - (sag >> 16);

        srb &= 0x00FF00FF;
        drb &= 0x00FF00FF;
        srb += Mul8x2(drb, sa);

        sag &= 0x00FF00FF;
        dag &= 0x00FF00FF;
        sag += Mul8x2(dag, sa);

        r.a = RI_INT_MIN(sag >> 16, 255);
        r.r = RI_INT_MIN(srb >> 16, 255);
        r.g = RI_INT_MIN(sag & 0xFFFF, 255);
        r.b = RI_INT_MIN(srb & 0xFFFF, 255);

        *src = r;
    }
#else
    // Passes Visual Test
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u s = src[i];
        O2argb8u d = dst[i];
        O2argb8u r;
        unsigned char sa = 255 - s.a;

        r.r = RI_INT_MIN((unsigned) s.r + O2Image_8u_mul_8u_div_255(d.r, sa),
                         255);
        r.g = RI_INT_MIN((unsigned) s.g + O2Image_8u_mul_8u_div_255(d.g, sa),
                         255);
        r.b = RI_INT_MIN((unsigned) s.b + O2Image_8u_mul_8u_div_255(d.b, sa),
                         255);
        r.a = RI_INT_MIN((unsigned) s.a + O2Image_8u_mul_8u_div_255(d.a, sa),
                         255);

        src[i] = r;
    }
#endif
}

void O2BlendSpanClear_8888(O2argb8u *src, O2argb8u *dst, int length) {
    // Passes Visual Test
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u r;

        r.r = 0;
        r.g = 0;
        r.b = 0;
        r.a = 0;

        src[i] = r;
    }
}

void O2BlendSpanCopy_8888(O2argb8u *src, O2argb8u *dst, int length) {
    // Passes Visual Test
    // do nothing src already contains values
}

void O2BlendSpanSourceIn_8888(O2argb8u *src, O2argb8u *dst, int length) {
    // Passes Visual Test
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u s = src[i];
        O2argb8u d = dst[i];
        O2argb8u r;

        r.r = O2Image_8u_mul_8u_div_255(s.r, d.a);
        r.g = O2Image_8u_mul_8u_div_255(s.g, d.a);
        r.b = O2Image_8u_mul_8u_div_255(s.b, d.a);
        r.a = O2Image_8u_mul_8u_div_255(s.a, d.a);

        src[i] = r;
    }
}
void O2BlendSpanSourceAtop_8888(O2argb8u *src, O2argb8u *dst, int length) {
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u s = src[i];
        O2argb8u d = dst[i];
        O2argb8u r;
        unsigned invSa = 255 - (unsigned) s.a;

        r.r = RI_INT_MIN(((unsigned) s.r * (unsigned) d.a +
                          (unsigned) d.r * invSa + 127) /
                                 255,
                         255);
        r.g = RI_INT_MIN(((unsigned) s.g * (unsigned) d.a +
                          (unsigned) d.g * invSa + 127) /
                                 255,
                         255);
        r.b = RI_INT_MIN(((unsigned) s.b * (unsigned) d.a +
                          (unsigned) d.b * invSa + 127) /
                                 255,
                         255);
        r.a = d.a;

        src[i] = r;
    }
}
void O2BlendSpanXOR_8888(O2argb8u *src, O2argb8u *dst, int length) {
    // Passes Visual Test
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u s = src[i];
        O2argb8u d = dst[i];
        O2argb8u r;

        r.r = RI_INT_MIN(((unsigned) s.r * (255 - (unsigned) d.a) +
                          (unsigned) d.r * (255 - (unsigned) s.a)) /
                                 255,
                         255);
        r.g = RI_INT_MIN(((unsigned) s.g * (255 - (unsigned) d.a) +
                          (unsigned) d.g * (255 - (unsigned) s.a)) /
                                 255,
                         255);
        r.b = RI_INT_MIN(((unsigned) s.b * (255 - (unsigned) d.a) +
                          (unsigned) d.b * (255 - (unsigned) s.a)) /
                                 255,
                         255);
        r.a = RI_INT_MIN(((unsigned) s.a * (255 - (unsigned) d.a) +
                          (unsigned) d.a * (255 - (unsigned) s.a)) /
                                 255,
                         255);

        src[i] = r;
    }
}
void O2BlendSpanPlusLighter_8888(O2argb8u *src, O2argb8u *dst, int length) {
    // Passes Visual Test
    // Doc.s say: R = MIN(1, S + D). That works
    int i;

    for (i = 0; i < length; i++) {
        O2argb8u s = src[i];
        O2argb8u d = dst[i];
        O2argb8u r;

        r.r = RI_INT_MIN((unsigned) s.r + (unsigned) d.r, 255);
        r.g = RI_INT_MIN((unsigned) s.g + (unsigned) d.g, 255);
        r.b = RI_INT_MIN((unsigned) s.b + (unsigned) d.b, 255);
        r.a = RI_INT_MIN((unsigned) s.a + (unsigned) d.a, 255);

        src[i] = r;
    }
}
