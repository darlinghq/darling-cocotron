// CFLAGS: -framework AppKit -framework CoreText
// Copyright (C) 2026 Lubos Dolezel
//
// -fixAttributesInRange: puts a UIFont in the place of a UIFont and an NSFont in the place of an NSFont. Passes on
// macOS 27.3; the UIFont part has to be in a Mac Catalyst program there. Skipped without a font for the emoji.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

static int failures, substituted;

static void check(Class fonts, const char *name) {
    NSFont *font = [fonts fontWithName: @"Helvetica" size: 16];
    unichar text[] = {'a', 'b', 0xD83D, 0xDE00, 'c'};
    NSMutableAttributedString *string = [[[NSMutableAttributedString alloc]
            initWithString: [NSString stringWithCharacters: text length: 5]
                attributes: [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName]] autorelease];
    [string fixAttributesInRange: NSMakeRange(0, 5)];
    for (NSUInteger i = 0; i < 5; i++) {
        id now = [string attribute: NSFontAttributeName atIndex: i effectiveRange: NULL];
        if (![now isKindOfClass: fonts] || [now pointSize] != 16) {
            printf("FAIL %s: character %d has a %s\n", name, (int) i, object_getClassName(now));
            failures++;
        }
        if (i < 2 || i > 3 || [[now fontName] isEqualToString: @"Helvetica"])
            continue;
        substituted++;
        // CoreText takes the substitute as a CTFont.
        CGGlyph glyphs[2] = {0, 0};
        if (CTFontGetSize((CTFontRef) now) != 16 ||
            !(CTFontGetSymbolicTraits((CTFontRef) now) & kCTFontColorGlyphsTrait) ||
            !CTFontGetGlyphsForCharacters((CTFontRef) now, text + 2, glyphs, 2) || glyphs[0] == 0) {
            printf("FAIL %s: CoreText cannot use the font of character %d\n", name, (int) i);
            failures++;
        }
    }
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    check([NSFont class], "NSFont");
    Class uiFont = NSClassFromString(@"UIFont");
    if (uiFont != Nil)
        check(uiFont, "UIFont");
    if (failures == 0)
        puts(substituted ? "PASS" : "PASS (no font for the emoji)");
    [pool drain];
    return failures != 0;
}
