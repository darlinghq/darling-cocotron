// CFLAGS: -framework AppKit -framework Foundation
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Braces, backslashes and semicolons are text in RTF when they are escaped (a semicolon needs no escape), and they
// survive writing and reading.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(NSString *got, NSString *want, const char *what) {
    BOOL ok = [got isEqualToString: want];

    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok && [got length] < 200)
        printf("  got:  %s\n  want: %s\n", [got UTF8String], [want UTF8String]);
    failures += !ok;
}

static NSString *textOf(NSData *rtf) {
    return [[[[NSAttributedString alloc] initWithRTF: rtf documentAttributes: NULL] autorelease] string];
}

static NSString *readBody(const char *body) {
    NSString *rtf = [NSString stringWithFormat: @"{\\rtf1\\ansi\\ansicpg1252{\\fonttbl\\f0\\fswiss Helvetica;}"
        @"{\\colortbl;\\red255\\green0\\blue0;}\\f0\\fs24 %s}", body];

    return textOf([rtf dataUsingEncoding: NSASCIIStringEncoding]);
}

static NSString *roundTrip(NSString *text) {
    NSAttributedString *string = [[[NSAttributedString alloc] initWithString: text] autorelease];

    return textOf([string RTFFromRange: NSMakeRange(0, [text length]) documentAttributes: [NSDictionary dictionary]]);
}

int main(void) {
    @autoreleasepool {
        NSString *code = @"if (a[0] == '{') { b; } // C:\\dir\\new; 100% caf\u00e9 {}\n\\\\{;}";
        NSMutableString *large = [NSMutableString string];

        expect(readBody("a\\{b\\}c\\\\d"), @"a{b}c\\d", "escaped braces and backslash");
        expect(readBody("a;b; c"), @"a;b; c", "semicolons");
        expect(readBody("a{\\b \\{x;\\}}y"), @"a{x;}y", "in a group");
        expect(readBody("\\u233\\{b"), @"\u00e9b", "an escaped brace as the substitute of \\u");
        expect(readBody("a\\u160\\~b\\u8209\\_c"), @"a\u00a0\u00a0b\u2011\u2011c", "a symbol after \\u is kept");
        expect(readBody("a\\~b\\_c"), @"a\u00a0b\u2011c", "no-break space and hyphen");
        expect(readBody("{\\*\\unknown x;\\{y\\}}z"), @"z", "in an ignored destination");
        expect(roundTrip(code), code, "writing and reading");

        while ([large length] < 4400000)
            [large appendString: @"0123456789 0123456789 0123456789 0123456789 0123456789 {\\}; \u20ac\n"];
        expect(roundTrip(large), large, "writing and reading a large text");
    }
    if (failures == 0)
        puts("PASSED");
    return failures != 0;
}
