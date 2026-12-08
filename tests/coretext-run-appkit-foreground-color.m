/*
 * Attributed strings built for the text system colour their text with an NSColor under NSForegroundColorAttributeName.
 * CTLineDraw, CTRunDraw and CTFrameDraw draw such a run in that colour, like a run with a CGColor in
 * kCTForegroundColorAttributeName; the CGColor wins when a run has both, and kCTForegroundColorFromContextAttributeName
 * still asks for the context's fill colour. Before, an NSColor was ignored and the text came out in the fill colour.
 * Pixel counts only; no window server needed.
 */
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) { fprintf(stderr, "FAIL: %s\n", what); failures++; }
}

static int count(const unsigned char *px, int w, int h, int r, int g, int b)
{
    int n = 0;
    for (int i = 0; i < w * h; i++)
        if (abs(px[i * 4] - r) < 60 && abs(px[i * 4 + 1] - g) < 60 && abs(px[i * 4 + 2] - b) < 60)
            n++;
    return n;
}

// Draws the text through a line (or a frame) into a white bitmap whose fill colour is blue, then a plain second line.
static void draw(NSAttributedString *text, BOOL asFrame, int *red, int *blue, int *green)
{
    int w = 200, h = 60;
    unsigned char *px = calloc(w * h, 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
    CGContextSetRGBFillColor(ctx, 0, 0, 1, 1);
    if (asFrame) {
        CTFramesetterRef fs = CTFramesetterCreateWithAttributedString((CFAttributedStringRef) text);
        CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, w, h), NULL);
        CTFrameRef frame = CTFramesetterCreateFrame(fs, CFRangeMake(0, 0), path, NULL);
        CTFrameDraw(frame, ctx);
        CFRelease(frame); CGPathRelease(path); CFRelease(fs);
    } else {
        CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) text);
        CGContextSetTextPosition(ctx, 5, 20);
        CTLineDraw(line, ctx);
        CFRelease(line);
        // the run colour must not leak into the context's fill colour
        CGContextSetTextPosition(ctx, 5, 45);
        NSAttributedString *plain = [[[NSAttributedString alloc] initWithString:@"HHH"
                attributes:@{ NSFontAttributeName: [text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] }] autorelease];
        CTLineRef second = CTLineCreateWithAttributedString((CFAttributedStringRef) plain);
        CTLineDraw(second, ctx);
        CFRelease(second);
    }
    *red = count(px, w, h, 255, 0, 0);
    *blue = count(px, w, h, 0, 0, 255);
    *green = count(px, w, h, 0, 255, 0);
    CGContextRelease(ctx); CGColorSpaceRelease(cs); free(px);
}

static NSAttributedString *make(NSString *string, NSDictionary *extra)
{
    NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithObject:[NSFont fontWithName:@"Helvetica" size:28]
                                                                    forKey:NSFontAttributeName];
    [attrs addEntriesFromDictionary:extra];
    return [[[NSAttributedString alloc] initWithString:string attributes:attrs] autorelease];
}

int main(void)
{
    @autoreleasepool {
        int r, b, g;
        NSColor *red = [NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1];
        NSColor *green = [NSColor colorWithCalibratedRed:0 green:1 blue:0 alpha:1];

        draw(make(@"HHH", @{ NSForegroundColorAttributeName: red }), NO, &r, &b, &g);
        expect(r > 50, "a run with an NSColor foreground is drawn in it");
        expect(b > 50 && r < 3 * b, "the NSColor did not replace the context's fill colour");

        draw(make(@"HHH", @{ NSForegroundColorAttributeName: red }), YES, &r, &b, &g);
        expect(r > 50 && b == 0, "a frame draws an NSColor run in its colour");

        draw(make(@"HHH", @{ NSForegroundColorAttributeName: red, (id) kCTForegroundColorFromContextAttributeName: @YES }),
             NO, &r, &b, &g);
        expect(r == 0, "kCTForegroundColorFromContextAttributeName keeps the fill colour over an NSColor");

        draw(make(@"HHH", @{ NSForegroundColorAttributeName: red, (id) kCTForegroundColorAttributeName: (id) [green CGColor] }),
             NO, &r, &b, &g);
        expect(g > 50 && r == 0, "a CGColor in kCTForegroundColorAttributeName wins over an NSColor");

        draw(make(@"HHH", @{}), NO, &r, &b, &g);
        expect(r == 0 && b > 50, "a run without a colour uses the fill colour");

        draw(make(@"HHH", @{ NSForegroundColorAttributeName: @"red" }), NO, &r, &b, &g);
        expect(r == 0 && b > 50, "a foreground value that is no colour is ignored");
        draw(make(@"HHH", @{ NSForegroundColorAttributeName: red, (id) kCTForegroundColorAttributeName: @"not a colour" }), NO, &r, &b, &g);
        expect(r > 50, "an NSColor is used when the CoreText key holds no colour");

        // A syntax coloured line: keyword red, the rest green.
        NSMutableAttributedString *code = [[make(@"let value", @{}) mutableCopy] autorelease];
        [code addAttribute:NSForegroundColorAttributeName value:red range:NSMakeRange(0, 3)];
        [code addAttribute:NSForegroundColorAttributeName value:green range:NSMakeRange(3, 6)];
        draw(code, YES, &r, &b, &g);
        expect(r > 20 && g > 20 && b == 0, "each run of a frame is drawn in its own NSColor");
    }
    return failures ? 1 : 0;
}
