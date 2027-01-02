// Tests AppKit symbols used by Xcode / OpenSwiftUI:
// - -[NSAttributedString isEmptyOrTerminatedByParagraphSeparator] (inherited by NSMutableAttributedString)
// - +[NSImage imageWithSystemSymbolName:accessibilityDescription:] for plus.app, zzz, xmark.octagon.fill
// Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSAttributedString (NSAttributedString_ParagraphSeparator)
- (BOOL) isEmptyOrTerminatedByParagraphSeparator;
@end

static int failures;

static void expectBool(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static BOOL imageDrawsNonTransparentPixel(NSImage *img) {
    const NSInteger size = 32;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes: NULL
                      pixelsWide: size
                      pixelsHigh: size
                   bitsPerSample: 8
                 samplesPerPixel: 4
                        hasAlpha: YES
                        isPlanar: NO
                  colorSpaceName: NSCalibratedRGBColorSpace
                     bytesPerRow: 0
                    bitsPerPixel: 0] autorelease];
    if (rep == nil)
        return NO;

    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    if (ctx == nil)
        return NO;

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: ctx];
    [img drawInRect: NSMakeRect(0, 0, size, size)
           fromRect: NSZeroRect
          operation: NSCompositeSourceOver
           fraction: 1.0];
    [NSGraphicsContext restoreGraphicsState];

    unsigned char *data = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    if (data == NULL || bpr < size * 4)
        return NO;
    for (NSInteger y = 0; y < size; y++) {
        const unsigned char *row = data + y * bpr;
        for (NSInteger x = 0; x < size; x++) {
            if (row[x * 4 + 3] != 0)
                return YES;
        }
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSAttributedString *empty = [[[NSAttributedString alloc] initWithString: @""] autorelease];
        expectBool([empty respondsToSelector: @selector(isEmptyOrTerminatedByParagraphSeparator)],
            "NSAttributedString responds to isEmptyOrTerminatedByParagraphSeparator");
        expectBool([empty isEmptyOrTerminatedByParagraphSeparator], "empty attributed string returns YES");

        NSAttributedString *plain = [[[NSAttributedString alloc] initWithString: @"hello"] autorelease];
        expectBool(![plain isEmptyOrTerminatedByParagraphSeparator], "plain attributed string returns NO");

        NSAttributedString *lf = [[[NSAttributedString alloc] initWithString: @"hello\n"] autorelease];
        expectBool([lf isEmptyOrTerminatedByParagraphSeparator], "LF-terminated returns YES");

        NSAttributedString *cr = [[[NSAttributedString alloc] initWithString: @"hello\r"] autorelease];
        expectBool([cr isEmptyOrTerminatedByParagraphSeparator], "CR-terminated returns YES");

        NSAttributedString *crlf = [[[NSAttributedString alloc] initWithString: @"hello\r\n"] autorelease];
        expectBool([crlf isEmptyOrTerminatedByParagraphSeparator], "CRLF-terminated returns YES");

        NSAttributedString *midLf = [[[NSAttributedString alloc] initWithString: @"a\nb"] autorelease];
        expectBool(![midLf isEmptyOrTerminatedByParagraphSeparator], "embedded LF returns NO");

        unichar psChar = 0x2029;
        NSAttributedString *ps = [[[NSAttributedString alloc]
            initWithString: [@"hello" stringByAppendingString: [NSString stringWithCharacters: &psChar length: 1]]] autorelease];
        expectBool([ps isEmptyOrTerminatedByParagraphSeparator], "U+2029-terminated returns YES");

        unichar lsChar = 0x2028;
        NSAttributedString *ls = [[[NSAttributedString alloc]
            initWithString: [@"hello" stringByAppendingString: [NSString stringWithCharacters: &lsChar length: 1]]] autorelease];
        expectBool(![ls isEmptyOrTerminatedByParagraphSeparator], "U+2028-terminated returns NO");

        unichar nelChar = 0x0085;
        NSAttributedString *nel = [[[NSAttributedString alloc]
            initWithString: [@"hello" stringByAppendingString: [NSString stringWithCharacters: &nelChar length: 1]]] autorelease];
        expectBool(![nel isEmptyOrTerminatedByParagraphSeparator], "U+0085-terminated returns NO");

        unichar surr[2] = { 0xD83D, 0xDE00 };
        NSAttributedString *emoji = [[[NSAttributedString alloc]
            initWithString: [@"hello" stringByAppendingString: [NSString stringWithCharacters: surr length: 2]]] autorelease];
        expectBool(![emoji isEmptyOrTerminatedByParagraphSeparator], "trailing surrogate pair returns NO");

        NSMutableAttributedString *mut = [[[NSMutableAttributedString alloc] initWithString: @"abc"] autorelease];
        expectBool([mut respondsToSelector: @selector(isEmptyOrTerminatedByParagraphSeparator)],
            "NSMutableAttributedString responds to isEmptyOrTerminatedByParagraphSeparator");
        expectBool(![mut isEmptyOrTerminatedByParagraphSeparator], "mutable plain returns NO");
        [[mut mutableString] appendString: @"\n"];
        expectBool([mut isEmptyOrTerminatedByParagraphSeparator], "mutable LF-terminated returns YES");

        NSString *symbols[] = { @"plus.app", @"zzz", @"xmark.octagon.fill" };
        for (size_t i = 0; i < sizeof(symbols) / sizeof(symbols[0]); i++) {
            NSImage *img = [NSImage imageWithSystemSymbolName: symbols[i] accessibilityDescription: nil];
            char msg[160];
            snprintf(msg, sizeof(msg), "system symbol '%s' resolves non-nil", [symbols[i] UTF8String]);
            expectBool(img != nil, msg);
            if (img != nil) {
                NSSize sz = [img size];
                snprintf(msg, sizeof(msg), "system symbol '%s' has positive size", [symbols[i] UTF8String]);
                expectBool(sz.width > 0 && sz.height > 0, msg);
                snprintf(msg, sizeof(msg), "system symbol '%s' draws non-transparent pixels", [symbols[i] UTF8String]);
                expectBool(imageDrawsNonTransparentPixel(img), msg);
            }
        }
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
