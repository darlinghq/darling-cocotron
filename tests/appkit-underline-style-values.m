// The underline style constants have the values AppKit publishes: None 0x00, Single 0x01, Thick 0x02,
// Double 0x09, with the line pattern in the second byte (Dot 0x100, Dash 0x200, DashDot 0x300,
// DashDotDot 0x400), so a style and a pattern combine by OR and Double keeps the Single bit. An attribute
// value stored by a document is that number, so the RTF reader stores 0x09 for \uldb and the RTF writer
// writes \uldb for 0x09 and not for 3, the value these constants had before.
// Built without ARC: clang -framework AppKit appkit-underline-style-values.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static NSInteger underlineOfRTF(NSString *body) {
    NSString *rtf = [NSString stringWithFormat: @"{\\rtf1\\ansi %@}", body];
    NSAttributedString *text = [[[NSAttributedString alloc]
            initWithRTF: [rtf dataUsingEncoding: NSASCIIStringEncoding]
     documentAttributes: NULL] autorelease];
    return [[text attribute: NSUnderlineStyleAttributeName atIndex: [text length] - 1 effectiveRange: NULL]
            integerValue];
}

static NSString *rtfOfUnderline(NSInteger style) {
    NSAttributedString *text = [[[NSAttributedString alloc]
            initWithString: @"x" attributes: @{NSUnderlineStyleAttributeName: @(style)}] autorelease];
    NSData *data = [text RTFFromRange: NSMakeRange(0, 1) documentAttributes: @{}];
    return [[[NSString alloc] initWithData: data encoding: NSASCIIStringEncoding] autorelease];
}

int main(void) {
    @autoreleasepool {
        EXPECT(NSUnderlineStyleNone == 0x00);
        EXPECT(NSUnderlineStyleSingle == 0x01);
        EXPECT(NSUnderlineStyleThick == 0x02);
        EXPECT(NSUnderlineStyleDouble == 0x09);
        EXPECT((NSUnderlineStyleDouble & ~NSUnderlineStyleSingle) == 0x08);
        EXPECT((NSUnderlineStyleDouble | NSUnderlinePatternDot) == 0x109);
        EXPECT((NSUnderlineStyleSingle | NSUnderlinePatternDashDotDot) == 0x401);

        EXPECT(underlineOfRTF(@"\\uldb x") == 0x09);
        EXPECT(underlineOfRTF(@"\\ulth x") == 0x02);
        EXPECT(underlineOfRTF(@"\\ul x") == 0x01);

        EXPECT([rtfOfUnderline(0x09) rangeOfString: @"\\uldb"].location != NSNotFound);
        EXPECT([rtfOfUnderline(0x02) rangeOfString: @"\\ulth"].location != NSNotFound);
        NSString *single = rtfOfUnderline(0x01);
        EXPECT([single rangeOfString: @"\\ul "].location != NSNotFound);
        EXPECT([single rangeOfString: @"\\uldb"].location == NSNotFound);
        EXPECT([rtfOfUnderline(0x03) rangeOfString: @"\\uldb"].location == NSNotFound);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
