// Copyright (C) 2026 Lubos Dolezel
//
// The system font's faces keep their names however many fonts of them are made and freed, in any size and with other
// variation settings.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

static void checkName(CTFontRef font, NSString *wanted, const char *what, int round)
{
	NSString *name = CFBridgingRelease(CTFontCopyPostScriptName(font));
	NSString *family = CFBridgingRelease(CTFontCopyFamilyName(font));
	if ((![name isEqualToString: wanted] || [family length] == 0) && failures++ < 5)
		printf("FAIL: %s, round %d: name %s, family %s, expected %s\n", what, round, [name UTF8String],
		       [family UTF8String], [wanted UTF8String]);
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	NSString *regular, *bold;
	@autoreleasepool {
		CTFontRef font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 13, NULL);
		regular = (NSString *) CTFontCopyPostScriptName(font);
		CFRelease(font);
		font = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, 13, NULL);
		bold = (NSString *) CTFontCopyPostScriptName(font);
		CFRelease(font);
	}
	for (int round = 0; round < 200; round++) {
		@autoreleasepool {
			// Graphics fonts made by name are opened anew, and freed at the end of the round.
			CGFontRef graphics = CGFontCreateWithFontName((CFStringRef) regular);
			CTFontRef font = CTFontCreateWithGraphicsFont(graphics, 9 + round % 40, NULL, NULL);
			checkName(font, regular, "a font by name", round);

			// A copy with a weight of its own, at a size of its own.
			NSDictionary *weight = @{ (id) kCTFontVariationAttribute: @{ @((unsigned) 'wght'): @(300 + round % 400) } };
			CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) weight);
			CTFontRef varied = CTFontCreateCopyWithAttributes(font, 10 + round % 25 + 0.25 * (round % 4), NULL, descriptor);
			NSString *variedName = CFBridgingRelease(CTFontCopyPostScriptName(varied));
			if ([variedName length] == 0 && failures++ < 5)
				printf("FAIL: a varied font has no name, round %d\n", round);
			CFRelease(varied);
			CFRelease(descriptor);
			CFRelease(font);
			CGFontRelease(graphics);

			font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 8 + round % 33, NULL);
			checkName(font, regular, "the system font", round);
			CFRelease(font);
			font = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, 8 + round % 33, NULL);
			checkName(font, bold, "the bold system font", round);
			CFRelease(font);
		}
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
