// Copyright (C) 2027 Lubos Dolezel
// A thread of a C program has no autorelease pool that is drained while it runs. A program that goes over many font files
// on one (makes the descriptors of the data, makes a font and releases all of it) must not keep the data of all of them
// in memory. Passes on macOS 26.7.3.
#include <CoreText/CoreText.h>
#include <malloc/malloc.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

enum { kRounds = 40 };

static int failures;

static CFDataRef copyFontData(const char *path) {
    FILE *file = fopen(path, "rb");
    if (file == NULL)
        return NULL;
    fseek(file, 0, SEEK_END);
    long length = ftell(file);
    rewind(file);
    UInt8 *bytes = malloc((size_t) length);
    size_t count = fread(bytes, 1, (size_t) length, file);
    fclose(file);
    return CFDataCreateWithBytesNoCopy(NULL, bytes, (CFIndex) count, kCFAllocatorMalloc);
}

static size_t memoryInUse(void) {
    malloc_statistics_t statistics;
    malloc_zone_statistics(NULL, &statistics);
    return statistics.size_in_use;
}

static void oneRound(const char *path, int all) {
    CFDataRef data = copyFontData(path);
    if (all) {
        CFRelease(CTFontManagerCreateFontDescriptorsFromData(data));
    } else {
        CTFontDescriptorRef descriptor = CTFontManagerCreateFontDescriptorFromData(data);
        CFRelease(CTFontCreateWithFontDescriptor(descriptor, 12, NULL));
        CFRelease(descriptor);
    }
    CFRelease(data);
}

static void *run(void *argument) {
    const char *path = argument;
    CFDataRef data = copyFontData(path);
    if (data == NULL) {
        printf("SKIP: no font at %s\n", path);
        exit(77);
    }
    size_t length = (size_t) CFDataGetLength(data);
    CFRelease(data);
    for (int all = 0; all < 2; all++) {
        oneRound(path, all); // what is kept once
        size_t before = memoryInUse();
        for (int i = 0; i < kRounds; i++)
            oneRound(path, all);
        size_t after = memoryInUse();
        // a quarter of what it is when every round keeps the data
        if (after > before && after - before > length * kRounds / 4) {
            printf("FAIL: %s: %zu bytes more in use after %d rounds with %zu bytes of data\n",
                   all ? "CTFontManagerCreateFontDescriptorsFromData" : "CTFontManagerCreateFontDescriptorFromData",
                   after - before, (int) kRounds, length);
            failures++;
        }
    }
    return NULL;
}

int main(int argc, char *argv[]) {
    // the path of the font, by default one that both macOS and a prefix have
    char *path = argc > 1 ? argv[1] : "/System/Library/Fonts/HelveticaNeue.ttc";
    pthread_t thread;
    pthread_create(&thread, NULL, run, path);
    pthread_join(thread, NULL);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
