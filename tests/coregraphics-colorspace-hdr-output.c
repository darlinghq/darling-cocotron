// Copyright (C) 2026 Lubos Dolezel
//
// CGColorSpaceIsHDR and CGColorSpaceSupportsOutput for named color spaces.
// Expected answers were observed on macOS 26.7.3 (see the QUIRK comments).
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;

static void check(CFStringRef name, int hdr) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(name);
    if (space == NULL)
        return; // a space this implementation cannot create
    char buffer[64];
    CFStringGetCString(name, buffer, sizeof buffer, kCFStringEncodingUTF8);
    if (CGColorSpaceIsHDR(space) != hdr) {
        fprintf(stderr, "FAIL: CGColorSpaceIsHDR(%s) != %d\n", buffer, hdr);
        failures++;
    }
    if (!CGColorSpaceSupportsOutput(space)) {
        fprintf(stderr, "FAIL: CGColorSpaceSupportsOutput(%s) is false\n", buffer);
        failures++;
    }
    CGColorSpaceRelease(space);
}

static void checkRequiredRGB(CFStringRef name, int hdr, int hlg) {
    char buffer[64];
    CFStringGetCString(name, buffer, sizeof buffer, kCFStringEncodingUTF8);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(name);
    if (space == NULL) {
        fprintf(stderr, "FAIL: CGColorSpaceCreateWithName(%s) returned NULL\n", buffer);
        failures++;
        return;
    }
    CFStringRef gotName = CGColorSpaceGetName(space);
    if (gotName == NULL || !CFEqual(gotName, name)) {
        fprintf(stderr, "FAIL: CGColorSpaceGetName(%s) mismatch\n", buffer);
        failures++;
    }
    if (CGColorSpaceGetModel(space) != kCGColorSpaceModelRGB) {
        fprintf(stderr, "FAIL: CGColorSpaceGetModel(%s) != kCGColorSpaceModelRGB\n", buffer);
        failures++;
    }
    if (CGColorSpaceGetNumberOfComponents(space) != 3) {
        fprintf(stderr, "FAIL: CGColorSpaceGetNumberOfComponents(%s) != 3\n", buffer);
        failures++;
    }
    if (CGColorSpaceUsesITUR_2100TF(space) != hdr) {
        fprintf(stderr, "FAIL: CGColorSpaceUsesITUR_2100TF(%s) != %d\n", buffer, hdr);
        failures++;
    }
    if (CGColorSpaceIsHLGBased(space) != hlg) {
        fprintf(stderr, "FAIL: CGColorSpaceIsHLGBased(%s) != %d\n", buffer, hlg);
        failures++;
    }
    if (CGColorSpaceIsHDR(space) != hdr) {
        fprintf(stderr, "FAIL: CGColorSpaceIsHDR(%s) != %d\n", buffer, hdr);
        failures++;
    }
    if (!CGColorSpaceSupportsOutput(space)) {
        fprintf(stderr, "FAIL: CGColorSpaceSupportsOutput(%s) is false\n", buffer);
        failures++;
    }
    CGColorSpaceRelease(space);
}

int main(void) {
    check(kCGColorSpaceSRGB, 0);
    check(kCGColorSpaceGenericRGB, 0);
    check(kCGColorSpaceGenericGrayGamma2_2, 0);
    check(kCGColorSpaceAdobeRGB1998, 0);
    check(kCGColorSpaceDisplayP3, 0);
    check(kCGColorSpaceExtendedSRGB, 0);
    check(kCGColorSpaceLinearSRGB, 0);
    check(kCGColorSpaceITUR_709, 0);
    check(kCGColorSpaceITUR_2020, 0);
    check(kCGColorSpaceITUR_2100_PQ, 1);
    check(kCGColorSpaceITUR_2100_HLG, 1);
    check(kCGColorSpaceROMMRGB, 0);
    check(kCGColorSpaceDCIP3, 0);
    check(kCGColorSpaceGenericCMYK, 0);
    check(kCGColorSpaceGenericLab, 0);
    check(kCGColorSpaceGenericXYZ, 0);
    check(kCGColorSpaceACESCGLinear, 0);

    checkRequiredRGB(kCGColorSpaceDisplayP3_HLG, 1, 1);
    checkRequiredRGB(kCGColorSpaceDisplayP3_PQ, 1, 0);
    checkRequiredRGB(kCGColorSpaceITUR_2020_sRGBGamma, 0, 0);
    checkRequiredRGB(kCGColorSpaceITUR_709_PQ, 1, 0);
    checkRequiredRGB(kCGColorSpaceITUR_709_HLG, 1, 1);

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    if (CGColorSpaceIsHDR(rgb) || !CGColorSpaceSupportsOutput(rgb)) {
        fprintf(stderr, "FAIL: device RGB\n");
        failures++;
    }
    unsigned char table[3] = {0, 0, 0};
    CGColorSpaceRef indexed = CGColorSpaceCreateIndexed(rgb, 0, table);
    if (indexed != NULL && (CGColorSpaceSupportsOutput(indexed) || CGColorSpaceIsHDR(indexed))) {
        fprintf(stderr, "FAIL: an indexed space does not support output\n");
        failures++;
    }
    if (failures == 0)
        printf("PASS: color space HDR and output queries\n");
    return failures ? 1 : 0;
}
