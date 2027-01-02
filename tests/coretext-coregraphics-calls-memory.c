// Copyright (C) 2027 Lubos Dolezel
//
// The functions of Core Graphics and Core Text are C functions, and a program that calls them need not have an autorelease
// pool that is ever drained. What such a program gives back with the Release functions is all there is to give back: the calls
// repeated without a pool do not grow the heap. Prints PASS or FAIL; exits non-zero on failure.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <malloc/malloc.h>
#include <stdio.h>

enum { CALLS = 200, ROUNDS = 8 };

static CGContextRef newContext(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 64, 48, 8, 0, space, kCGImageAlphaPremultipliedFirst);

    CGColorSpaceRelease(space);
    return context;
}

static void bitmapContext(void) {
    CGContextRef context = newContext();

    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(1, 1, 20, 20));
    CGContextRelease(context);
}

static void clipToOval(void) {
    static CGContextRef context;

    if (context == NULL)
        context = newContext();
    CGContextSaveGState(context);
    CGContextAddEllipseInRect(context, CGRectMake(4, 4, 40, 30));
    CGContextClip(context);
    CGContextFillRect(context, CGRectMake(0, 0, 64, 48));
    CGContextRestoreGState(context);
}

static CTFontRef newFont(void) { return CTFontCreateWithName(CFSTR("Helvetica"), 13, NULL); }

static void drawLineIn(CTFontRef font) {
    static CGContextRef context;
    const void *keys[] = { kCTFontAttributeName }, *values[] = { font };
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef string = CFAttributedStringCreate(NULL, CFSTR("Some text"), attributes);
    CTLineRef line = CTLineCreateWithAttributedString(string);

    if (context == NULL)
        context = newContext();
    CGContextSetTextPosition(context, 2, 10);
    CTLineDraw(line, context);
    CFRelease(line);
    CFRelease(string);
    CFRelease(attributes);
}

static void namedFont(void) {
    CTFontRef font = newFont();

    drawLineIn(font);
    CFRelease(font);
}

static void uiFont(void) {
    CTFontRef font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 13, NULL);

    drawLineIn(font);
    CFRelease(font);
}

static void boldFont(void) {
    CTFontRef font = newFont();
    CTFontRef bold = CTFontCreateCopyWithSymbolicTraits(font, 0, NULL, kCTFontTraitBold, kCTFontTraitBold);

    if (bold != NULL)
        CFRelease(bold);
    CFRelease(font);
}

static void fontOfDescriptor(void) {
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithNameAndSize(CFSTR("Helvetica"), 14);
    CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
    CTFontRef copy = CTFontCreateCopyWithAttributes(font, 20, NULL, descriptor);
    CFDictionaryRef traits = CTFontCopyTraits(font);

    CFRelease(traits);
    CFRelease(copy);
    CFRelease(font);
    CFRelease(descriptor);
}

static void familyNames(void) { CFRelease(CTFontManagerCopyAvailableFontFamilyNames()); }

static size_t inUse(void) {
    malloc_statistics_t statistics;

    malloc_zone_statistics(NULL, &statistics);
    return statistics.size_in_use;
}

int main(void) {
    static const struct { const char *name; void (*call)(void); int calls; } cases[] = {
        { "a bitmap context", bitmapContext, CALLS }, { "a clip to an oval", clipToOval, CALLS },
        { "a line in a named font", namedFont, CALLS }, { "a line in the system font", uiFont, CALLS },
        { "a bold copy of a font", boldFont, 40 }, { "a font made from a descriptor", fontOfDescriptor, CALLS },
        { "the names of the families", familyNames, 10 },
    };
    int failures = 0;

    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        size_t least = (size_t) -1, most = 0;

        for (int k = 0; k < 10; k++)
            cases[i].call();
        for (int round = 0; round < ROUNDS; round++) {
            size_t before = inUse();

            for (int k = 0; k < cases[i].calls; k++)
                cases[i].call();
            size_t after = inUse();
            size_t grown = after > before ? after - before : 0;

            if (grown < least)
                least = grown;
            if (grown > most)
                most = grown;
        }
        // What a call leaves behind it leaves in every round; a cache that grows once shows in one of them,
        // and the allocator's own caches now and then move the number by a few kilobytes.
        int good = least / cases[i].calls < 16;
        printf("%s: %s, %lu to %lu bytes in %d calls\n", good ? "ok" : "FAIL", cases[i].name, (unsigned long) least,
               (unsigned long) most, cases[i].calls);
        failures += !good;
    }
    printf(failures ? "FAIL: %d of the calls grow the heap\n" : "PASS\n", failures);
    return failures != 0;
}
