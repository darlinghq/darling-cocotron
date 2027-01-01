/*
 * Copyright (C) 2026 Darling Contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Per-display gamma transfer state stored in-process per display ID; curves
 * are not pushed to host X11/Wayland hardware LUTs.
 */

#include <CoreGraphics/CGDirectDisplay.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define DISPLAY_GAMMA_CAPACITY 256u
#define DISPLAY_GAMMA_INITIAL_SLOTS 4u

typedef struct {
    CGGammaValue min;
    CGGammaValue max;
    CGGammaValue gamma;
} GammaFormula;

typedef struct {
    uint32_t size;
    GammaFormula formula;
    CGGammaValue values[DISPLAY_GAMMA_CAPACITY];
} GammaChannel;

typedef struct {
    CGDirectDisplayID display;
    GammaChannel red;
    GammaChannel green;
    GammaChannel blue;
} DisplayGammaEntry;

static pthread_mutex_t gGammaLock = PTHREAD_MUTEX_INITIALIZER;
static DisplayGammaEntry *gGammaEntries = NULL;
static size_t gGammaCount = 0;
static size_t gGammaCapacity = 0;

static CGGammaValue identitySample(uint32_t index, uint32_t count) {
    if (count <= 1)
        return 0.0f;
    return (CGGammaValue)index / (CGGammaValue)(count - 1);
}

static void initIdentityChannel(GammaChannel *ch) {
    ch->size = DISPLAY_GAMMA_CAPACITY;
    ch->formula = (GammaFormula){0.0f, 1.0f, 1.0f};
    for (uint32_t i = 0; i < DISPLAY_GAMMA_CAPACITY; i++)
        ch->values[i] = identitySample(i, DISPLAY_GAMMA_CAPACITY);
}

static void initIdentityEntry(DisplayGammaEntry *entry, CGDirectDisplayID display) {
    entry->display = display;
    initIdentityChannel(&entry->red);
    initIdentityChannel(&entry->green);
    initIdentityChannel(&entry->blue);
}

static DisplayGammaEntry *findEntryLocked(CGDirectDisplayID display, bool create) {
    for (size_t i = 0; i < gGammaCount; i++) {
        if (gGammaEntries[i].display == display)
            return &gGammaEntries[i];
    }
    if (!create)
        return NULL;
    if (gGammaCount == gGammaCapacity) {
        size_t nextCap = gGammaCapacity == 0 ? DISPLAY_GAMMA_INITIAL_SLOTS : gGammaCapacity * 2;
        if (nextCap <= gGammaCapacity || nextCap > SIZE_MAX / sizeof(DisplayGammaEntry))
            return NULL;
        DisplayGammaEntry *grown = realloc(gGammaEntries, nextCap * sizeof(DisplayGammaEntry));
        if (grown == NULL)
            return NULL;
        gGammaEntries = grown;
        gGammaCapacity = nextCap;
    }
    DisplayGammaEntry *entry = &gGammaEntries[gGammaCount++];
    initIdentityEntry(entry, display);
    return entry;
}

static void resampleIndex(uint32_t srcSize, uint32_t dstIndex, uint32_t dstSize,
                          uint32_t *lo, uint32_t *hi, double *frac) {
    if (srcSize <= 1 || dstSize <= 1) {
        *lo = 0;
        *hi = 0;
        *frac = 0.0;
        return;
    }
    double pos = (double)dstIndex * (double)(srcSize - 1) / (double)(dstSize - 1);
    uint32_t base = (uint32_t)floor(pos);
    if (base >= srcSize - 1) {
        *lo = srcSize - 1;
        *hi = srcSize - 1;
        *frac = 0.0;
        return;
    }
    *lo = base;
    *hi = base + 1;
    *frac = pos - (double)base;
}

static CGGammaValue resampleFloatAt(const CGGammaValue *src, uint32_t srcSize, uint32_t dstIndex, uint32_t dstSize) {
    uint32_t lo, hi;
    double frac;
    resampleIndex(srcSize, dstIndex, dstSize, &lo, &hi, &frac);
    if (lo == hi)
        return src[lo];
    return (CGGammaValue)((double)src[lo] * (1.0 - frac) + (double)src[hi] * frac);
}

static CGGammaValue resampleByteAt(const CGByteValue *src, uint32_t srcSize, uint32_t dstIndex, uint32_t dstSize) {
    uint32_t lo, hi;
    double frac;
    resampleIndex(srcSize, dstIndex, dstSize, &lo, &hi, &frac);
    if (lo == hi)
        return (CGGammaValue)src[lo] / 255.0f;
    double v0 = (double)src[lo] / 255.0;
    double v1 = (double)src[hi] / 255.0;
    return (CGGammaValue)(v0 * (1.0 - frac) + v1 * frac);
}

static void storeFormulaChannel(GammaChannel *ch, GammaFormula f) {
    ch->size = DISPLAY_GAMMA_CAPACITY;
    ch->formula = f;
    for (uint32_t i = 0; i < DISPLAY_GAMMA_CAPACITY; i++) {
        double t = (double)i / (double)(DISPLAY_GAMMA_CAPACITY - 1);
        double curved = (t == 0.0) ? 0.0 : pow(t, (double)f.gamma);
        ch->values[i] = (CGGammaValue)((double)f.min * (1.0 - curved) + (double)f.max * curved);
    }
}

static bool validateFloatTable(const CGGammaValue *table, uint32_t tableSize) {
    if (table == NULL)
        return true;
    for (uint32_t i = 0; i < tableSize; i++) {
        if (!isfinite(table[i]))
            return false;
    }
    return true;
}

static void storeFloatChannel(GammaChannel *ch, const CGGammaValue *src, uint32_t tableSize, uint32_t storedSize) {
    if (src == NULL)
        return;
    ch->size = storedSize;
    if (tableSize == storedSize) {
        memcpy(ch->values, src, storedSize * sizeof(CGGammaValue));
    } else {
        for (uint32_t i = 0; i < storedSize; i++)
            ch->values[i] = resampleFloatAt(src, tableSize, i, storedSize);
    }
    // GUESS: linear endpoint approximation when queried back via CGGetDisplayTransferByFormula.
    ch->formula.min = ch->values[0];
    ch->formula.max = ch->values[storedSize - 1];
    ch->formula.gamma = 1.0f;
}

static void storeByteChannel(GammaChannel *ch, const CGByteValue *src, uint32_t tableSize, uint32_t storedSize) {
    if (src == NULL)
        return;
    ch->size = storedSize;
    if (tableSize == storedSize) {
        for (uint32_t i = 0; i < storedSize; i++)
            ch->values[i] = (CGGammaValue)src[i] / 255.0f;
    } else {
        for (uint32_t i = 0; i < storedSize; i++)
            ch->values[i] = resampleByteAt(src, tableSize, i, storedSize);
    }
    // GUESS: linear endpoint approximation when queried back via CGGetDisplayTransferByFormula.
    ch->formula.min = ch->values[0];
    ch->formula.max = ch->values[storedSize - 1];
    ch->formula.gamma = 1.0f;
}

static void readChannel(CGGammaValue *dst, const GammaChannel *ch, uint32_t outCount) {
    if (dst == NULL)
        return;
    if (ch == NULL) {
        for (uint32_t i = 0; i < outCount; i++)
            dst[i] = identitySample(i, outCount);
        return;
    }
    if (ch->size == outCount) {
        memcpy(dst, ch->values, outCount * sizeof(CGGammaValue));
    } else {
        for (uint32_t i = 0; i < outCount; i++)
            dst[i] = resampleFloatAt(ch->values, ch->size, i, outCount);
    }
}

CGError CGSetDisplayTransferByFormula(CGDirectDisplayID display,
                                      CGGammaValue redMin, CGGammaValue redMax, CGGammaValue redGamma,
                                      CGGammaValue greenMin, CGGammaValue greenMax, CGGammaValue greenGamma,
                                      CGGammaValue blueMin, CGGammaValue blueMax, CGGammaValue blueGamma) {
    if (display == kCGNullDirectDisplay)
        return kCGErrorIllegalArgument;
    if (!isfinite(redMin) || !isfinite(redMax) || !isfinite(redGamma) ||
        !isfinite(greenMin) || !isfinite(greenMax) || !isfinite(greenGamma) ||
        !isfinite(blueMin) || !isfinite(blueMax) || !isfinite(blueGamma))
        return kCGErrorIllegalArgument;
    if (redGamma <= 0.0f || greenGamma <= 0.0f || blueGamma <= 0.0f)
        return kCGErrorIllegalArgument;

    pthread_mutex_lock(&gGammaLock);
    DisplayGammaEntry *entry = findEntryLocked(display, true);
    if (entry == NULL) {
        pthread_mutex_unlock(&gGammaLock);
        return kCGErrorFailure;
    }
    storeFormulaChannel(&entry->red, (GammaFormula){redMin, redMax, redGamma});
    storeFormulaChannel(&entry->green, (GammaFormula){greenMin, greenMax, greenGamma});
    storeFormulaChannel(&entry->blue, (GammaFormula){blueMin, blueMax, blueGamma});
    pthread_mutex_unlock(&gGammaLock);
    return kCGErrorSuccess;
}

CGError CGGetDisplayTransferByFormula(CGDirectDisplayID display,
                                      CGGammaValue *redMin, CGGammaValue *redMax, CGGammaValue *redGamma,
                                      CGGammaValue *greenMin, CGGammaValue *greenMax, CGGammaValue *greenGamma,
                                      CGGammaValue *blueMin, CGGammaValue *blueMax, CGGammaValue *blueGamma) {
    if (display == kCGNullDirectDisplay)
        return kCGErrorIllegalArgument;

    GammaFormula r = {0.0f, 1.0f, 1.0f};
    GammaFormula g = {0.0f, 1.0f, 1.0f};
    GammaFormula b = {0.0f, 1.0f, 1.0f};

    pthread_mutex_lock(&gGammaLock);
    DisplayGammaEntry *entry = findEntryLocked(display, false);
    if (entry != NULL) {
        r = entry->red.formula;
        g = entry->green.formula;
        b = entry->blue.formula;
    }
    pthread_mutex_unlock(&gGammaLock);

    if (redMin != NULL) *redMin = r.min;
    if (redMax != NULL) *redMax = r.max;
    if (redGamma != NULL) *redGamma = r.gamma;
    if (greenMin != NULL) *greenMin = g.min;
    if (greenMax != NULL) *greenMax = g.max;
    if (greenGamma != NULL) *greenGamma = g.gamma;
    if (blueMin != NULL) *blueMin = b.min;
    if (blueMax != NULL) *blueMax = b.max;
    if (blueGamma != NULL) *blueGamma = b.gamma;
    return kCGErrorSuccess;
}

CGError CGSetDisplayTransferByTable(CGDirectDisplayID display,
                                    uint32_t tableSize,
                                    const CGGammaValue *redTable,
                                    const CGGammaValue *greenTable,
                                    const CGGammaValue *blueTable) {
    if (display == kCGNullDirectDisplay || tableSize == 0)
        return kCGErrorIllegalArgument;
    if (redTable == NULL && greenTable == NULL && blueTable == NULL)
        return kCGErrorIllegalArgument;
    if (!validateFloatTable(redTable, tableSize) ||
        !validateFloatTable(greenTable, tableSize) ||
        !validateFloatTable(blueTable, tableSize))
        return kCGErrorIllegalArgument;

    uint32_t storedSize = tableSize <= DISPLAY_GAMMA_CAPACITY ? tableSize : DISPLAY_GAMMA_CAPACITY;

    pthread_mutex_lock(&gGammaLock);
    DisplayGammaEntry *entry = findEntryLocked(display, true);
    if (entry == NULL) {
        pthread_mutex_unlock(&gGammaLock);
        return kCGErrorFailure;
    }
    storeFloatChannel(&entry->red, redTable, tableSize, storedSize);
    storeFloatChannel(&entry->green, greenTable, tableSize, storedSize);
    storeFloatChannel(&entry->blue, blueTable, tableSize, storedSize);
    pthread_mutex_unlock(&gGammaLock);
    return kCGErrorSuccess;
}

CGError CGSetDisplayTransferByByteTable(CGDirectDisplayID display,
                                        uint32_t tableSize,
                                        const CGByteValue *redTable,
                                        const CGByteValue *greenTable,
                                        const CGByteValue *blueTable) {
    if (display == kCGNullDirectDisplay || tableSize == 0)
        return kCGErrorIllegalArgument;
    if (redTable == NULL && greenTable == NULL && blueTable == NULL)
        return kCGErrorIllegalArgument;

    uint32_t storedSize = tableSize <= DISPLAY_GAMMA_CAPACITY ? tableSize : DISPLAY_GAMMA_CAPACITY;

    pthread_mutex_lock(&gGammaLock);
    DisplayGammaEntry *entry = findEntryLocked(display, true);
    if (entry == NULL) {
        pthread_mutex_unlock(&gGammaLock);
        return kCGErrorFailure;
    }
    storeByteChannel(&entry->red, redTable, tableSize, storedSize);
    storeByteChannel(&entry->green, greenTable, tableSize, storedSize);
    storeByteChannel(&entry->blue, blueTable, tableSize, storedSize);
    pthread_mutex_unlock(&gGammaLock);
    return kCGErrorSuccess;
}

CGError CGGetDisplayTransferByTable(CGDirectDisplayID display,
                                    uint32_t capacity,
                                    CGGammaValue *redTable,
                                    CGGammaValue *greenTable,
                                    CGGammaValue *blueTable,
                                    uint32_t *sampleCount) {
    if (display == kCGNullDirectDisplay || capacity == 0 || sampleCount == NULL)
        return kCGErrorIllegalArgument;

    pthread_mutex_lock(&gGammaLock);
    DisplayGammaEntry *entry = findEntryLocked(display, false);
    if (entry == NULL) {
        pthread_mutex_unlock(&gGammaLock);
        uint32_t outCount = DISPLAY_GAMMA_CAPACITY <= capacity ? DISPLAY_GAMMA_CAPACITY : capacity;
        readChannel(redTable, NULL, outCount);
        readChannel(greenTable, NULL, outCount);
        readChannel(blueTable, NULL, outCount);
        *sampleCount = outCount;
        return kCGErrorSuccess;
    }

    uint32_t maxSize = 0;
    if (redTable == NULL && greenTable == NULL && blueTable == NULL) {
        maxSize = entry->red.size;
        if (entry->green.size > maxSize) maxSize = entry->green.size;
        if (entry->blue.size > maxSize) maxSize = entry->blue.size;
    } else {
        if (redTable != NULL && entry->red.size > maxSize) maxSize = entry->red.size;
        if (greenTable != NULL && entry->green.size > maxSize) maxSize = entry->green.size;
        if (blueTable != NULL && entry->blue.size > maxSize) maxSize = entry->blue.size;
    }
    uint32_t outCount = maxSize <= capacity ? maxSize : capacity;
    readChannel(redTable, &entry->red, outCount);
    readChannel(greenTable, &entry->green, outCount);
    readChannel(blueTable, &entry->blue, outCount);
    pthread_mutex_unlock(&gGammaLock);

    *sampleCount = outCount;
    return kCGErrorSuccess;
}

void CGDisplayRestoreColorSyncSettings(void) {
    pthread_mutex_lock(&gGammaLock);
    free(gGammaEntries);
    gGammaEntries = NULL;
    gGammaCount = 0;
    gGammaCapacity = 0;
    pthread_mutex_unlock(&gGammaLock);
}
