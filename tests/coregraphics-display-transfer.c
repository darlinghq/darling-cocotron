/*
 * Regression test for CoreGraphics per-display gamma transfer APIs.
 */

#include <CoreGraphics/CGDirectDisplay.h>
#include <float.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, (msg)); \
        exit(1); \
    } \
} while (0)

static int nearf(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static void *stressWorker(void *arg) {
    CGDirectDisplayID dispId = (CGDirectDisplayID)(uintptr_t)arg;
    CGGammaValue buf[64];
    uint32_t count = 0;
    for (int i = 0; i < 200; i++) {
        float g = 0.5f + (float)(i % 5) * 0.25f;
        CHECK(CGSetDisplayTransferByFormula(dispId, 0.0f, 1.0f, g, 0.0f, 1.0f, g, 0.0f, 1.0f, g) == kCGErrorSuccess, "thread set formula");
        CHECK(CGGetDisplayTransferByTable(dispId, 64, buf, NULL, NULL, &count) == kCGErrorSuccess, "thread get table");
        CHECK(count == 64 && isfinite(buf[0]) && isfinite(buf[63]), "thread table finite");
    }
    return NULL;
}

int main(void) {
    const CGDirectDisplayID d1 = 1;
    const CGDirectDisplayID d2 = 2;
    CGGammaValue r[512], g[512], b[512];
    CGGammaValue rMin, rMax, rGam, gMin, gMax, gGam, bMin, bMax, bGam;
    uint32_t count = 0xdeadbeefu;

    /* Restore on empty table is a safe no-op. */
    CGDisplayRestoreColorSyncSettings();

    /* Default identity table must overwrite sampleCount and be linear 0..1. */
    CHECK(CGGetDisplayTransferByTable(d1, 256, r, g, b, &count) == kCGErrorSuccess, "default get table");
    CHECK(count == 256, "default sampleCount == 256");
    CHECK(nearf(r[0], 0.0f, 1e-6f) && nearf(r[255], 1.0f, 1e-6f), "default red endpoints");
    CHECK(nearf(g[128], 128.0f / 255.0f, 1e-5f) && nearf(b[128], 128.0f / 255.0f, 1e-5f), "default midpoint");

    /* Default entry with capacity < 256 and sampleCount-only query. */
    count = 0xdeadbeefu;
    CHECK(CGGetDisplayTransferByTable(d1, 16, r, g, b, &count) == kCGErrorSuccess, "default capacity 16");
    CHECK(count == 16 && nearf(r[0], 0.0f, 1e-6f) && nearf(r[15], 1.0f, 1e-6f), "default resampled 16");
    count = 0xdeadbeefu;
    CHECK(CGGetDisplayTransferByTable(d1, 256, NULL, NULL, NULL, &count) == kCGErrorSuccess, "sampleCount-only default query");
    CHECK(count == 256, "sampleCount-only default == 256");

    /* Default formula is (0, 1, 1) and all-NULL output pointers succeed. */
    CHECK(CGGetDisplayTransferByFormula(d1, &rMin, &rMax, &rGam, &gMin, &gMax, &gGam, &bMin, &bMax, &bGam) == kCGErrorSuccess, "default get formula");
    CHECK(rMin == 0.0f && rMax == 1.0f && rGam == 1.0f, "default red formula");
    CHECK(gMin == 0.0f && gMax == 1.0f && gGam == 1.0f, "default green formula");
    CHECK(bMin == 0.0f && bMax == 1.0f && bGam == 1.0f, "default blue formula");
    CHECK(CGGetDisplayTransferByFormula(d1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL) == kCGErrorSuccess, "all-NULL get formula");

    /* Formula round-trip and table evaluation (including t==0 boundary and min>max). */
    CHECK(CGSetDisplayTransferByFormula(d1, 0.1f, 0.9f, 2.0f, 0.0f, 1.0f, 0.5f, 0.8f, 0.2f, 1.0f) == kCGErrorSuccess, "set formula");
    CHECK(CGGetDisplayTransferByFormula(d1, &rMin, &rMax, &rGam, NULL, NULL, NULL, NULL, NULL, NULL) == kCGErrorSuccess, "get partial formula");
    CHECK(nearf(rMin, 0.1f, 1e-6f) && nearf(rMax, 0.9f, 1e-6f) && nearf(rGam, 2.0f, 1e-6f), "red formula roundtrip");
    CHECK(CGGetDisplayTransferByTable(d1, 256, r, g, b, &count) == kCGErrorSuccess, "get formula table");
    CHECK(count == 256, "formula table size");
    CHECK(nearf(r[0], 0.1f, 1e-6f) && nearf(g[0], 0.0f, 1e-6f) && nearf(b[0], 0.8f, 1e-6f), "t==0 endpoints");
    CHECK(nearf(r[255], 0.9f, 1e-6f) && nearf(g[255], 1.0f, 1e-6f) && nearf(b[255], 0.2f, 1e-6f), "t==1 endpoints");
    float tMid = 128.0f / 255.0f;
    CHECK(nearf(r[128], 0.1f + 0.8f * (tMid * tMid), 1e-5f), "red gamma curve");
    CHECK(nearf(g[128], sqrtf(tMid), 1e-5f), "green gamma curve");
    CHECK(nearf(b[128], 0.8f - 0.6f * tMid, 1e-5f), "blue inverted linear curve");

    /* Huge finite min/max must not overflow to NaN/Inf in LUT. */
    CHECK(CGSetDisplayTransferByFormula(d2, -FLT_MAX, FLT_MAX, 1.0f, -FLT_MAX, FLT_MAX, 2.0f, FLT_MAX, -FLT_MAX, 0.5f) == kCGErrorSuccess, "huge finite formula");
    CHECK(CGGetDisplayTransferByTable(d2, 256, r, g, b, &count) == kCGErrorSuccess, "get huge finite table");
    CHECK(count == 256, "huge finite count");
    for (uint32_t i = 0; i < 256; i++)
        CHECK(isfinite(r[i]) && isfinite(g[i]) && isfinite(b[i]), "huge finite LUT entry");
    CHECK(r[0] == -FLT_MAX && r[255] == FLT_MAX && b[0] == FLT_MAX && b[255] == -FLT_MAX, "huge finite endpoints");

    /* Partial NULL in SetByTable leaves unspecified channels and formulas untouched. */
    CHECK(CGSetDisplayTransferByTable(d1, 4, (CGGammaValue[]){0.3f, 0.5f, 0.7f, 0.9f}, NULL, NULL) == kCGErrorSuccess, "partial set red only");
    CHECK(CGGetDisplayTransferByFormula(d1, &rMin, &rMax, &rGam, &gMin, &gMax, &gGam, &bMin, &bMax, &bGam) == kCGErrorSuccess, "formula after partial set");
    CHECK(nearf(rMin, 0.3f, 1e-6f) && nearf(rMax, 0.9f, 1e-6f) && rGam == 1.0f, "red formula updated");
    CHECK(nearf(gMin, 0.0f, 1e-6f) && nearf(gMax, 1.0f, 1e-6f) && nearf(gGam, 0.5f, 1e-6f), "green formula preserved");
    CHECK(nearf(bMin, 0.8f, 1e-6f) && nearf(bMax, 0.2f, 1e-6f) && nearf(bGam, 1.0f, 1e-6f), "blue formula preserved");
    CHECK(CGGetDisplayTransferByTable(d1, 256, r, NULL, NULL, &count) == kCGErrorSuccess, "get red-only size");
    CHECK(count == 4 && nearf(r[0], 0.3f, 1e-6f) && nearf(r[3], 0.9f, 1e-6f), "red-only 4 entries");
    CHECK(CGGetDisplayTransferByTable(d1, 1, r, NULL, NULL, &count) == kCGErrorSuccess, "capacity 1 on non-zero start");
    CHECK(count == 1 && nearf(r[0], 0.3f, 1e-6f), "capacity 1 returns 0.3f");
    CHECK(CGGetDisplayTransferByTable(d1, 256, NULL, NULL, NULL, &count) == kCGErrorSuccess, "all-NULL max size");
    CHECK(count == 256, "all-NULL reflects preserved 256-entry green/blue");

    /* Exact tableSize == 256 fast path (float and byte). */
    CGGammaValue f256[256];
    CGByteValue b256[256];
    for (int i = 0; i < 256; i++) {
        f256[i] = 1.0f - (float)i / 255.0f;
        b256[i] = (CGByteValue)(255 - i);
    }
    CHECK(CGSetDisplayTransferByTable(d1, 256, f256, f256, f256) == kCGErrorSuccess, "set 256 float fast path");
    CHECK(CGGetDisplayTransferByTable(d1, 256, r, g, b, &count) == kCGErrorSuccess, "get 256 float fast path");
    CHECK(count == 256 && nearf(r[0], 1.0f, 1e-6f) && nearf(r[255], 0.0f, 1e-6f), "256 float exact");
    CHECK(CGSetDisplayTransferByByteTable(d2, 256, b256, b256, b256) == kCGErrorSuccess, "set 256 byte fast path");
    CHECK(CGGetDisplayTransferByTable(d2, 256, r, g, b, &count) == kCGErrorSuccess, "get 256 byte fast path");
    CHECK(count == 256 && nearf(r[0], 1.0f, 1e-6f) && nearf(r[255], 0.0f, 1e-6f), "256 byte exact");

    /* tableSize == 1 (float and byte) preserves constant value and leaves NULL channels unchanged. */
    CGGammaValue oneF[1] = {0.42f};
    CGByteValue oneB[1] = {128};
    CHECK(CGSetDisplayTransferByTable(d1, 1, oneF, NULL, NULL) == kCGErrorSuccess, "set 1-entry float");
    CHECK(CGGetDisplayTransferByTable(d1, 4, r, NULL, NULL, &count) == kCGErrorSuccess, "get 1-entry float");
    CHECK(count == 1 && nearf(r[0], 0.42f, 1e-6f), "1-entry float value");
    CHECK(CGGetDisplayTransferByTable(d1, 4, NULL, g, NULL, &count) == kCGErrorSuccess, "green after 1-entry red");
    CHECK(count == 4 && nearf(g[0], 1.0f, 1e-6f), "green preserved after 1-entry red");
    CHECK(CGSetDisplayTransferByByteTable(d2, 1, oneB, NULL, NULL) == kCGErrorSuccess, "set 1-entry byte");
    CHECK(CGGetDisplayTransferByTable(d2, 1, r, NULL, NULL, &count) == kCGErrorSuccess, "get 1-entry byte");
    CHECK(count == 1 && nearf(r[0], 128.0f / 255.0f, 1e-6f), "1-entry byte value");

    /* Downsampling > 256 input (both float and byte). */
    CGGammaValue bigF[512];
    CGByteValue bigB[512];
    for (int i = 0; i < 512; i++) {
        bigF[i] = (float)i / 511.0f;
        bigB[i] = (CGByteValue)(i / 2);
    }
    CHECK(CGSetDisplayTransferByTable(d1, 512, bigF, bigF, bigF) == kCGErrorSuccess, "set 512 float");
    CHECK(CGGetDisplayTransferByTable(d1, 256, r, g, b, &count) == kCGErrorSuccess, "get 512->256 float");
    CHECK(count == 256 && nearf(r[0], 0.0f, 1e-6f) && nearf(r[255], 1.0f, 1e-6f), "512->256 float");
    CHECK(CGSetDisplayTransferByByteTable(d2, 512, bigB, bigB, bigB) == kCGErrorSuccess, "set 512 byte");
    CHECK(CGGetDisplayTransferByTable(d2, 256, r, g, b, &count) == kCGErrorSuccess, "get 512->256 byte");
    CHECK(count == 256 && nearf(r[0], 0.0f, 1e-6f) && nearf(r[255], 1.0f, 1e-6f) && nearf(r[128], 0.5f, 0.01f), "512->256 byte");

    /* SetByFormula after SetByTable resets sampleCount back to 256. */
    CHECK(CGSetDisplayTransferByTable(d1, 4, (CGGammaValue[]){0.0f, 0.25f, 0.75f, 1.0f},
                                      (CGGammaValue[]){0.0f, 0.25f, 0.75f, 1.0f},
                                      (CGGammaValue[]){0.0f, 0.25f, 0.75f, 1.0f}) == kCGErrorSuccess, "set 4 before formula");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, 1, 0, 1, 1, 0, 1, 1) == kCGErrorSuccess, "formula after table");
    CHECK(CGGetDisplayTransferByTable(d1, 256, NULL, NULL, NULL, &count) == kCGErrorSuccess && count == 256, "sampleCount reset to 256");

    /* Restore resets all displays to identity (table and formula). */
    CGDisplayRestoreColorSyncSettings();
    CHECK(CGGetDisplayTransferByFormula(d1, &rMin, &rMax, &rGam, &gMin, &gMax, &gGam, &bMin, &bMax, &bGam) == kCGErrorSuccess, "formula after restore");
    CHECK(rMin == 0.0f && rMax == 1.0f && rGam == 1.0f && gGam == 1.0f && bGam == 1.0f, "formula restored");
    CHECK(CGGetDisplayTransferByTable(d2, 256, r, g, b, &count) == kCGErrorSuccess && count == 256 && nearf(r[1], 1.0f / 255.0f, 1e-6f), "d2 restored");

    /* Error paths leave sentinel sampleCount and prior entry state untouched. */
    CHECK(CGSetDisplayTransferByTable(d1, 1, oneF, oneF, oneF) == kCGErrorSuccess, "seed d1 before errors");
    count = 0xdeadbeefu;
    CHECK(CGGetDisplayTransferByTable(0, 256, r, g, b, &count) == kCGErrorIllegalArgument && count == 0xdeadbeefu, "display 0 get table");
    CHECK(CGGetDisplayTransferByTable(d1, 0, r, g, b, &count) == kCGErrorIllegalArgument && count == 0xdeadbeefu, "capacity 0");
    CHECK(CGGetDisplayTransferByTable(d1, 256, r, g, b, NULL) == kCGErrorIllegalArgument, "NULL sampleCount");
    CHECK(CGGetDisplayTransferByFormula(0, &rMin, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL) == kCGErrorIllegalArgument, "display 0 get formula");
    CHECK(CGSetDisplayTransferByFormula(0, 0, 1, 1, 0, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "display 0 set formula");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, 0.0f, 0, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "gamma 0");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, -0.0f, 0, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "gamma -0.0");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, -1.0f, 0, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "gamma negative");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, INFINITY, 0, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "gamma Inf");
    CHECK(CGSetDisplayTransferByFormula(d1, NAN, 1, 1, 0, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "redMin NaN");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, 1, NAN, 1, 1, 0, 1, 1) == kCGErrorIllegalArgument, "greenMin NaN");
    CHECK(CGSetDisplayTransferByFormula(d1, 0, 1, 1, 0, 1, 1, 0, INFINITY, 1) == kCGErrorIllegalArgument, "blueMax Inf");
    CHECK(CGSetDisplayTransferByTable(0, 1, oneF, NULL, NULL) == kCGErrorIllegalArgument, "display 0 set table");
    CHECK(CGSetDisplayTransferByTable(d1, 0, oneF, NULL, NULL) == kCGErrorIllegalArgument, "tableSize 0");
    CHECK(CGSetDisplayTransferByTable(d1, 4, NULL, NULL, NULL) == kCGErrorIllegalArgument, "set all tables NULL");
    bigF[300] = NAN;
    CHECK(CGSetDisplayTransferByTable(d1, 512, NULL, bigF, NULL) == kCGErrorIllegalArgument, "green NaN past 256 rejected");
    bigF[300] = INFINITY;
    CHECK(CGSetDisplayTransferByTable(d1, 512, NULL, NULL, bigF) == kCGErrorIllegalArgument, "blue Inf past 256 rejected");
    CHECK(CGGetDisplayTransferByTable(d1, 4, r, g, b, &count) == kCGErrorSuccess && count == 1 && nearf(r[0], 0.42f, 1e-6f), "prior entry unchanged on error");
    CHECK(CGSetDisplayTransferByByteTable(0, 1, oneB, NULL, NULL) == kCGErrorIllegalArgument, "display 0 set byte table");
    CHECK(CGSetDisplayTransferByByteTable(d1, 0, oneB, NULL, NULL) == kCGErrorIllegalArgument, "byte tableSize 0");
    CHECK(CGSetDisplayTransferByByteTable(d1, 3, NULL, NULL, NULL) == kCGErrorIllegalArgument, "byte all NULL");

    /* Dynamic storage handles > 16 distinct displays cleanly. */
    for (CGDirectDisplayID dispId = 1; dispId <= 20; dispId++)
        CHECK(CGSetDisplayTransferByFormula(dispId, 0, 1, 1, 0, 1, 1, 0, 1, 1) == kCGErrorSuccess, "dynamic slot <= 20");
    CGDisplayRestoreColorSyncSettings();

    /* Concurrent access stress check. */
    pthread_t threads[4];
    for (uintptr_t i = 0; i < 4; i++)
        CHECK(pthread_create(&threads[i], NULL, stressWorker, (void *)(i + 1)) == 0, "pthread_create");
    for (int i = 0; i < 4; i++)
        CHECK(pthread_join(threads[i], NULL) == 0, "pthread_join");
    CGDisplayRestoreColorSyncSettings();

    puts("PASS coregraphics-display-transfer");
    return 0;
}
