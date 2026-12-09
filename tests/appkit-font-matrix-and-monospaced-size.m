/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Checks +[NSFont fontWithName:matrix:], +[NSFont monospacedSystemFontOfSize:weight:],
// CTFontCreateWithName(), and CTFontCreateUIFontForLanguage() with zero, negative,
// non-uniform/rotated, identity/NULL, and NaN sizes/matrices against macOS 26.1
// arm64 behavior. GCC/PPC-compatible Objective-C (no ARC, no literals/subscripts).
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL cond, const char *label) {
    printf("%s %s\n", cond ? "PASS" : "FAIL", label);
    if (!cond)
        failures++;
}

static BOOL sameMatrix(const CGFloat *m, const CGFloat expected[6]) {
    if (m == NULL)
        return NO;
    for (int i = 0; i < 6; i++) {
        if (isnan(expected[i])) {
            if (!isnan(m[i]))
                return NO;
        } else if (m[i] != expected[i]) {
            return NO;
        }
    }
    return YES;
}

static void checkMatrixFont(NSFont *font, CGFloat expectedSize, const CGFloat expected[6],
                            const char *label) {
    BOOL sizeOK = font != nil &&
            (isnan(expectedSize) ? isnan([font pointSize]) : [font pointSize] == expectedSize);
    BOOL matOK = font != nil && sameMatrix([font matrix], expected);
    if (!sizeOK || !matOK) {
        const CGFloat *m = font ? [font matrix] : NULL;
        printf("FAIL %s: font=%p pointSize=%g matrix=[%g,%g,%g,%g,%g,%g]\n",
               label, (void *) font, font ? [font pointSize] : -1.0,
               m ? m[0] : 0.0, m ? m[1] : 0.0, m ? m[2] : 0.0,
               m ? m[3] : 0.0, m ? m[4] : 0.0, m ? m[5] : 0.0);
        failures++;
    } else {
        printf("PASS %s\n", label);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);

    const CGFloat idExpected[6] = { 1, 0, 0, 1, 0, 0 };
    const CGFloat *nullMatrix = NULL;
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: nullMatrix],
                    1, idExpected, "fontWithName:matrix: NULL");
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: NSFontIdentityMatrix],
                    1, idExpected, "fontWithName:matrix: NSFontIdentityMatrix");
    const CGFloat idLiteral[6] = { 1, 0, 0, 1, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: idLiteral],
                    1, idExpected, "fontWithName:matrix: {1,0,0,1,0,0}");

    const CGFloat zeroMat[6] = { 0, 0, 0, 0, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: zeroMat],
                    0, zeroMat, "fontWithName:matrix: {0,0,0,0,0,0}");

    const CGFloat negMat[6] = { -12, 0, 0, -12, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: negMat],
                    -12, negMat, "fontWithName:matrix: {-12,0,0,-12,0,0}");

    const CGFloat rotMat[6] = { 0, 12, -12, 0, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: rotMat],
                    0, rotMat, "fontWithName:matrix: {0,12,-12,0,0,0}");

    const CGFloat nanMat[6] = { NAN, 0, 0, NAN, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: nanMat],
                    NAN, nanMat, "fontWithName:matrix: {NAN,0,0,NAN,0,0}");

    // The translation part of the matrix is dropped, and the point size is the
    // vertical scale (macOS 10.14.4 and 26.7.3).
    const CGFloat transMat[6] = { 12, 0, 0, 12, 5, 6 };
    const CGFloat transExpected[6] = { 12, 0, 0, 12, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: transMat],
                    12, transExpected, "fontWithName:matrix: {12,0,0,12,5,6} drops the translation");
    const CGFloat nonUniform[6] = { 12, 0, 0, 24, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" matrix: nonUniform],
                    24, nonUniform, "fontWithName:matrix: {12,0,0,24,0,0} has size 24");
    // Ensure non-scalar matrix fonts did not pollute the size-only cache.
    const CGFloat twelveMat[6] = { 12, 0, 0, 12, 0, 0 };
    checkMatrixFont([NSFont fontWithName: @"Helvetica" size: 0],
                    12, twelveMat, "fontWithName:size: 0 still cached as 12");
    // A nil name gives nil and does not raise (macOS 10.14.4 and 26.7.3).
    BOOL raised = NO;
    NSFont *nilNameFont = (NSFont *) 1;
    NSString *nilName = nil;
    @try {
        nilNameFont = [NSFont fontWithName: nilName matrix: idLiteral];
    } @catch (NSException *ex) {
        raised = YES;
    }
    expect(!raised && nilNameFont == nil, "fontWithName:nil matrix: returns nil");
    NSFont *fnNan = [NSFont fontWithName: @"Helvetica" size: NAN];
    expect(fnNan != nil && [fnNan pointSize] == 12, "fontWithName:size:NAN -> 12");
    NSFont *sysNan = [NSFont systemFontOfSize: NAN];
    expect(sysNan != nil && [sysNan pointSize] == 13, "systemFontOfSize:NAN -> 13");

    NSFont *m0 = [NSFont monospacedSystemFontOfSize: 0 weight: NSFontWeightRegular];
    expect(m0 != nil && [m0 pointSize] == 13, "monospacedSystemFontOfSize:0 -> 13");
    NSFont *mNeg = [NSFont monospacedSystemFontOfSize: -1 weight: NSFontWeightRegular];
    expect(mNeg != nil && [mNeg pointSize] == 13, "monospacedSystemFontOfSize:-1 -> 13");
    NSFont *mNan = [NSFont monospacedSystemFontOfSize: NAN weight: NSFontWeightRegular];
    expect(mNan != nil && [mNan pointSize] == 13, "monospacedSystemFontOfSize:NAN -> 13");
    NSFont *m14 = [NSFont monospacedSystemFontOfSize: 14 weight: NSFontWeightRegular];
    expect(m14 != nil && [m14 pointSize] == 14, "monospacedSystemFontOfSize:14 -> 14");

    CTFontRef ctNeg = CTFontCreateWithName(CFSTR("Helvetica"), -5, NULL);
    expect(ctNeg != NULL && CTFontGetSize(ctNeg) == 12, "CTFontCreateWithName(-5) -> 12");
    if (ctNeg != NULL)
        CFRelease(ctNeg);

    CTFontRef ctNan = CTFontCreateWithName(CFSTR("Helvetica"), NAN, NULL);
    expect(ctNan != NULL && isnan(CTFontGetSize(ctNan)), "CTFontCreateWithName(NAN) -> nan");
    if (ctNan != NULL)
        CFRelease(ctNan);

    CTFontRef uiZero = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
    expect(uiZero != NULL && CTFontGetSize(uiZero) == 13,
           "CTFontCreateUIFontForLanguage(system, 0) -> 13");
    if (uiZero != NULL)
        CFRelease(uiZero);

    CTFontRef uiNeg = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, -5, NULL);
    expect(uiNeg != NULL && CTFontGetSize(uiNeg) == 12,
           "CTFontCreateUIFontForLanguage(system, -5) -> 12");
    if (uiNeg != NULL)
        CFRelease(uiNeg);

    CTFontRef uiNan = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, NAN, NULL);
    expect(uiNan != NULL && CTFontGetSize(uiNan) == 12,
           "CTFontCreateUIFontForLanguage(system, NAN) -> 12");
    if (uiNan != NULL)
        CFRelease(uiNan);

    [pool release];
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
