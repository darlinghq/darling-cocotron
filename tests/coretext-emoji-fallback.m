// CFLAGS: -framework AppKit -framework CoreText
// Copyright (C) 2026 Lubos Dolezel
//
// Which characters are shown with a color font: those with emoji presentation (UTS #51), also where the given font
// has a glyph for them, and not those shown as text. Passes on macOS 26.7.3. Skipped without a color emoji font.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

static int failures;

static BOOL isColor(CTFontRef font) {
    return (CTFontGetSymbolicTraits(font) & kCTFontColorGlyphsTrait) != 0;
}

static void expect(CTFontRef font, NSString *string, BOOL color) {
    CTFontRef forString = CTFontCreateForString(font, (CFStringRef) string, CFRangeMake(0, [string length]));

    NSAttributedString *attributed = [[[NSAttributedString alloc] initWithString: string
            attributes: @{ (id) kCTFontAttributeName: (id) font }] autorelease];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) attributed);
    CTRunRef run = (CTRunRef) [(NSArray *) CTLineGetGlyphRuns(line) objectAtIndex: 0];
    CTFontRef inLine = (CTFontRef) [(NSDictionary *) CTRunGetAttributes(run) objectForKey: (id) kCTFontAttributeName];

    NSTextStorage *storage = [[[NSTextStorage alloc] initWithString: string
            attributes: @{ NSFontAttributeName: (id) font }] autorelease];
    [storage fixAttributesInRange: NSMakeRange(0, [storage length])];
    CTFontRef inStorage = (CTFontRef) [storage attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];

    if (isColor(forString) != color || isColor(inLine) != color || isColor(inStorage) != color) {
        printf("FAIL U+%04X...: color %d expected, for string %d, in a line %d, in a text storage %d\n",
               [string characterAtIndex: 0], color, isColor(forString), isColor(inLine), isColor(inStorage));
        failures++;
    }
    CFRelease(line);
    CFRelease(forString);
}

int main(void) {
    @autoreleasepool {
        CTFontRef emoji = CTFontCreateWithName(CFSTR("AppleColorEmoji"), 16, NULL);
        if (!isColor(emoji))
            emoji = CTFontCreateWithName(CFSTR("NotoColorEmoji"), 16, NULL);
        if (!isColor(emoji)) {
            printf("SKIP: no color emoji font\n");
            return 77;
        }
        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 16, NULL);
        // grinning face, rocket, check mark button, watch, flag, and characters made emoji by U+FE0F
        for (NSString *string in @[ @"\U0001F600", @"\U0001F680", @"\u2705", @"\u231A", @"\U0001F1E8\U0001F1FF",
                @"\u263A\uFE0F", @"\u2699\uFE0F", @"\u2764\uFE0F", @"\u00A9\uFE0F", @"1\uFE0F\u20E3" ])
            expect(font, string, YES);
        for (NSString *string in @[ @"\u263A", @"\u2699", @"\u2764", @"\u00A9", @"1", @"a" ])
            expect(font, string, NO);
        CFRelease(font);
        CFRelease(emoji);
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures ? 1 : 0;
}
