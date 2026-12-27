/* Copyright (C) 2026 Lubos Dolezel */
/* CTFontCreateForString and ...WithLanguage give a font for any valid range,
 * also where no font has the characters (a text engine draws with the result
 * without checking it): the current font's size and matrix. U+0378 is
 * unassigned, so no font of the host matters; U+65E5 is only checked for a
 * result. Black box, macOS 26.7.3 (LastResort there, which Darling does not
 * have). */
#include <CoreText/CoreText.h>
#include <stdio.h>

static int failures;

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

static void checkFont(CTFontRef base, CTFontRef font, int line)
{
	if (font == NULL) {
		fprintf(stderr, "FAIL line %d: no font\n", line);
		failures++;
		return;
	}
	CGAffineTransform a = CTFontGetMatrix(base), b = CTFontGetMatrix(font);
	if (CTFontGetSize(font) != CTFontGetSize(base) || !CGAffineTransformEqualToTransform(a, b)) {
		fprintf(stderr, "FAIL line %d: size or matrix differs\n", line);
		failures++;
	}
	CFRelease(font);
}

static void checkText(CTFontRef base, const UniChar *characters, CFIndex length, int line)
{
	CFStringRef string = CFStringCreateWithCharacters(NULL, characters, length);
	CFRange range = CFRangeMake(0, length);
	checkFont(base, CTFontCreateForString(base, string, range), line);
	checkFont(base, CTFontCreateForStringWithLanguage(base, string, range, CFSTR("ja")), line);
	CFRelease(string);
}

int main(void)
{
	CGAffineTransform skew = CGAffineTransformMake(1, 0, 0.25, 1, 0, 0);
	CTFontRef bases[2] = { CTFontCreateWithName(CFSTR("Helvetica"), 13, NULL),
		CTFontCreateWithName(CFSTR("Courier"), 20, &skew) };

	for (int i = 0; i < 2; i++) {
		CTFontRef base = bases[i];
		CHECK(base != NULL);

		const UniChar unassigned[] = { 0x0378 };
		const UniChar privateUse[] = { 0xDB80, 0xDC00 }; /* U+F0000 */
		const UniChar noncharacter[] = { 0xFFFF };
		const UniChar loneSurrogate[] = { 0xD800 };
		const UniChar latinFirst[] = { 'a', 0x0378 };
		const UniChar latinLast[] = { 0x0378, 'a' };
		const UniChar cjk[] = { 0x65E5, 0x0378 };
		checkText(base, unassigned, 1, __LINE__);
		checkText(base, privateUse, 2, __LINE__);
		checkText(base, noncharacter, 1, __LINE__);
		checkText(base, loneSurrogate, 1, __LINE__);
		checkText(base, latinFirst, 2, __LINE__);
		checkText(base, latinLast, 2, __LINE__);
		checkText(base, cjk, 1, __LINE__);
		checkText(base, cjk, 2, __LINE__);

		/* What no font has does not count against a font that has the rest. */
		CFStringRef string = CFStringCreateWithCharacters(NULL, latinFirst, 2);
		CTFontRef same = CTFontCreateForString(base, string, CFRangeMake(0, 2));
		CHECK(same != NULL && CFEqual(same, base));
		if (same != NULL)
			CFRelease(same);
		CFRelease(string);

		/* A line of such text still takes room. */
		string = CFStringCreateWithCharacters(NULL, unassigned, 1);
		const void *keys[] = { kCTFontAttributeName };
		const void *values[] = { base };
		CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 1,
				&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFAttributedStringRef attributed = CFAttributedStringCreate(NULL, string, attributes);
		CTLineRef line = CTLineCreateWithAttributedString(attributed);
		CHECK(line != NULL && CTLineGetTypographicBounds(line, NULL, NULL, NULL) > 0);
		if (line != NULL)
			CFRelease(line);
		CFRelease(attributed);
		CFRelease(attributes);
		CFRelease(string);
		CFRelease(base);
	}

	if (failures == 0)
		puts("PASS");
	return failures != 0;
}
