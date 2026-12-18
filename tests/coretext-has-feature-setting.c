/* Copyright (C) 2026 Cristian Magherusan-Stanciu */
/* CTFontHasFeatureSettingWithTypeAndSelector is a private SPI that Notes reaches at launch; it was a not-implemented entry that
 * aborted the process (Notes guest launch, handover cl-notes-20261210.md nm-42). GUESS: the signature (font, int type, int
 * selector) -> bool is unverified and the arguments are ignored; false means the font has no such feature setting. The test
 * checks that the call returns false without aborting, for a real font and for NULL.
 * Build: clang -framework CoreText -framework CoreFoundation coretext-has-feature-setting.c
 * Not covered: the argument types, any font that does have the setting. */
#include <CoreText/CoreText.h>
#include <stdbool.h>
#include <stdio.h>

extern bool CTFontHasFeatureSettingWithTypeAndSelector(CTFontRef font, int type, int selector);

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    CHECK(font != NULL);
    CHECK(!CTFontHasFeatureSettingWithTypeAndSelector(font, 1, 0));
    CHECK(!CTFontHasFeatureSettingWithTypeAndSelector(font, 35, 3));
    CHECK(!CTFontHasFeatureSettingWithTypeAndSelector(NULL, 0, 0));
    if (font != NULL)
        CFRelease(font);
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
