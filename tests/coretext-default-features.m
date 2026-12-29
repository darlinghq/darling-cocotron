// Copyright (C) 2026 Lubos Dolezel
//
// The features a font has on by default in Core Text layout, and what the attributes and feature settings change about
// them. The expected values are those of Mac OS X 10.14.4 with the same font. Argument: the directory font-features.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
static CTFontRef font;

static const char *const names[] = { ".notdef", "space", "a", "b", "c", "d", "e", "f", "g", "i", "h", "j", "fi", "bb",
                                     "cc", "gg", "d.alt", "hh" };

static id number(double value)
{
    return [NSNumber numberWithDouble: value];
}

static id tag(NSString *name, int value)
{
    return [NSDictionary dictionaryWithObjectsAndKeys: name, (id) kCTFontOpenTypeFeatureTag, number(value),
            (id) kCTFontOpenTypeFeatureValue, nil];
}

static CTLineRef createLine(NSString *text, NSDictionary *more, id setting)
{
    CTFontRef used = (CTFontRef) CFRetain(font);
    if (setting != nil) {
        CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) [NSDictionary
                dictionaryWithObject: [NSArray arrayWithObject: setting] forKey: (id) kCTFontFeatureSettingsAttribute]);
        CFRelease(used);
        used = CTFontCreateCopyWithAttributes(font, 0, NULL, descriptor);
        CFRelease(descriptor);
    }
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObject: (id) used
                                                                         forKey: (id) kCTFontAttributeName];
    [attributes addEntriesFromDictionary: more];
    NSAttributedString *string = [[NSAttributedString alloc] initWithString: text attributes: attributes];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) string);
    [string release];
    CFRelease(used);
    return line;
}

// glyph@index:x of every glyph, and the width of the line
static void check(const char *label, NSDictionary *more, id setting, const char *width, const char *expected)
{
    CTLineRef line = createLine(@"fi bb cc gg hh ad ej", more, setting);
    NSMutableString *text = [NSMutableString string];
    for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
        for (CFIndex i = 0; i < CTRunGetGlyphCount((CTRunRef) run); i++) {
            CGGlyph glyph;
            CGPoint position;
            CFIndex index;
            CTRunGetGlyphs((CTRunRef) run, CFRangeMake(i, 1), &glyph);
            CTRunGetPositions((CTRunRef) run, CFRangeMake(i, 1), &position);
            CTRunGetStringIndices((CTRunRef) run, CFRangeMake(i, 1), &index);
            [text appendFormat: @"%s@%ld:%g ", glyph < 18 ? names[glyph] : "?", (long) index, position.x];
        }
    }
    NSString *wide = [NSString stringWithFormat: @"%g", CTLineGetTypographicBounds(line, NULL, NULL, NULL)];
    CFRelease(line);
    NSString *wanted = [[NSString stringWithUTF8String: expected] stringByAppendingString: @" "];
    if (![text isEqualToString: wanted] || ![wide isEqualToString: [NSString stringWithUTF8String: width]]) {
        printf("FAIL %s: w=%s %s\n", label, [wide UTF8String], [text UTF8String]);
        failures++;
    }
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    if (argc != 2) {
        printf("usage: %s font-features\n", argv[0]);
        return 2;
    }
    NSString *path = [NSString stringWithFormat: @"%s/DarlingDefaultsTest.ttf", argv[1]];
    CTFontManagerRegisterFontsForURL((CFURLRef) [NSURL fileURLWithPath: path], kCTFontManagerScopeProcess, NULL);
    font = CTFontCreateWithName(CFSTR("DarlingDefaultsTest-Regular"), 100, NULL);

    NSString *kern = (id) kCTKernAttributeName, *ligature = (id) kCTLigatureAttributeName;
    NSString *tracking = @"CTTracking";
    check("plain", nil, nil, "842",
          "fi@0:0 space@2:80 bb@3:105 space@5:195 c@6:220 c@7:272 space@8:324 gg@9:349 space@11:441 h@12:466 h@13:523 "
          "space@14:580 a@15:605 d.alt@16:655 space@17:725 e@18:750 j@19:784");
    check("kern 0", [NSDictionary dictionaryWithObject: number(0) forKey: kern], nil, "862",
          "fi@0:0 space@2:80 bb@3:105 space@5:195 c@6:220 c@7:272 space@8:324 gg@9:349 space@11:441 h@12:466 h@13:523 "
          "space@14:580 a@15:605 d.alt@16:655 space@17:725 e@18:750 j@19:804");
    check("kern 5", [NSDictionary dictionaryWithObject: number(5) forKey: kern], nil, "927",
          "fi@0:0 space@2:85 bb@3:115 space@5:210 c@6:240 c@7:297 space@8:354 gg@9:384 space@11:481 h@12:511 h@13:573 "
          "space@14:635 a@15:665 d.alt@16:720 space@17:795 e@18:825 j@19:864");
    check("ligature 0", [NSDictionary dictionaryWithObject: number(0) forKey: ligature], nil, "859",
          "f@0:0 i@1:55 space@2:85 b@3:110 b@4:161 space@5:212 c@6:237 c@7:289 space@8:341 gg@9:366 space@11:458 "
          "h@12:483 h@13:540 space@14:597 a@15:622 d.alt@16:672 space@17:742 e@18:767 j@19:801");
    check("ligature 1", [NSDictionary dictionaryWithObject: number(1) forKey: ligature], nil, "842",
          "fi@0:0 space@2:80 bb@3:105 space@5:195 c@6:220 c@7:272 space@8:324 gg@9:349 space@11:441 h@12:466 h@13:523 "
          "space@14:580 a@15:605 d.alt@16:655 space@17:725 e@18:750 j@19:784");
    check("ligature 2", [NSDictionary dictionaryWithObject: number(2) forKey: ligature], nil, "808",
          "fi@0:0 space@2:80 bb@3:105 space@5:195 cc@6:220 space@8:311 gg@9:336 space@11:428 hh@12:453 space@14:546 "
          "a@15:571 d.alt@16:621 space@17:691 e@18:716 j@19:750");
    check("tracking 0", [NSDictionary dictionaryWithObject: number(0) forKey: tracking], nil, "842",
          "fi@0:0 space@2:80 bb@3:105 space@5:195 c@6:220 c@7:272 space@8:324 gg@9:349 space@11:441 h@12:466 h@13:523 "
          "space@14:580 a@15:605 d.alt@16:655 space@17:725 e@18:750 j@19:784");
    check("tracking 5", [NSDictionary dictionaryWithObject: number(5) forKey: tracking], nil, "954",
          "f@0:0 i@1:60 space@2:95 b@3:125 b@4:181 space@5:237 c@6:267 c@7:324 space@8:381 gg@9:411 space@11:508 "
          "h@12:538 h@13:600 space@14:662 a@15:692 d.alt@16:747 space@17:822 e@18:852 j@19:891");
    check("tracking 5, ligature 2",
          [NSDictionary dictionaryWithObjectsAndKeys: number(5), tracking, number(2), ligature, nil], nil, "883",
          "fi@0:0 space@2:85 bb@3:115 space@5:210 cc@6:240 space@8:336 gg@9:366 space@11:463 hh@12:493 space@14:591 "
          "a@15:621 d.alt@16:676 space@17:751 e@18:781 j@19:820");
    check("liga off, ligature 2", [NSDictionary dictionaryWithObject: number(2) forKey: ligature], tag(@"liga", 0), "813",
          "f@0:0 i@1:55 space@2:85 bb@3:110 space@5:200 cc@6:225 space@8:316 gg@9:341 space@11:433 hh@12:458 "
          "space@14:551 a@15:576 d.alt@16:626 space@17:696 e@18:721 j@19:755");
    check("dlig on, ligature 0", [NSDictionary dictionaryWithObject: number(0) forKey: ligature], tag(@"dlig", 1), "846",
          "f@0:0 i@1:55 space@2:85 b@3:110 b@4:161 space@5:212 cc@6:237 space@8:328 gg@9:353 space@11:445 h@12:470 "
          "h@13:527 space@14:584 a@15:609 d.alt@16:659 space@17:729 e@18:754 j@19:788");
    check("calt off", nil, tag(@"calt", 0), "825",
          "fi@0:0 space@2:80 bb@3:105 space@5:195 c@6:220 c@7:272 space@8:324 gg@9:349 space@11:441 h@12:466 h@13:523 "
          "space@14:580 a@15:605 d@16:655 space@17:708 e@18:733 j@19:767");

    // inside a ligature the caret is at its share of the glyph
    CTLineRef line = createLine(@"afi bba", nil, nil);
    static const double offsets[] = { 0, 50, 90, 130, 155, 200, 245, 295 };
    for (CFIndex i = 0; i < 8; i++) {
        double offset = CTLineGetOffsetForStringIndex(line, i, NULL);
        if (offset != offsets[i]) {
            printf("FAIL caret %ld: %g\n", (long) i, offset);
            failures++;
        }
    }
    static const CFIndex hits[] = { 0, 0, 1, 1, 2, 2, 3, 3, 4, 5, 5, 5, 6, 6, 7, 7 };
    for (int i = 0; i < 16; i++) {
        CFIndex index = CTLineGetStringIndexForPosition(line, CGPointMake(i * 20, 0));
        if (index != hits[i]) {
            printf("FAIL hit %d: %ld\n", i * 20, (long) index);
            failures++;
        }
    }
    CFRelease(line);

    printf(failures == 0 ? "PASS\n" : "FAILED %d\n", failures);
    [pool drain];
    return failures != 0;
}
