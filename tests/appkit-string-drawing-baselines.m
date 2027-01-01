// A string drawing context that wants baselines gets the distances from the top of the text to the baselines of the
// first and the last line. SwiftUI's Text aligns itself with them. The ink of an "H", which stands on the baseline,
// has to end where they say. Black-box expectations, the same on macOS 26.7.3 (private properties of the context).
//
// Build: clang -framework AppKit appkit-string-drawing-baselines.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSStringDrawingContext (Private)
@property BOOL wantsBaselineOffset, wrapsForTruncationMode;
@property CGFloat baselineOffset, firstBaselineOffset;
@property NSInteger maximumNumberOfLines;
@end

#define WIDTH 400
#define HEIGHT 400

static int failures = 0;
static const NSStringDrawingOptions options = NSStringDrawingUsesLineFragmentOrigin;

static void expect(BOOL ok, NSString *what, CGFloat got, CGFloat wanted) {
    printf("%s %s: got %.3f, expected %.3f\n", ok ? "PASS" : "FAIL", [what UTF8String], got, wanted);
    if (!ok) failures++;
}

static NSAttributedString *text(NSString *string, NSString *font, CGFloat size, NSParagraphStyle *style) {
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    [attributes setObject: [NSFont fontWithName: font size: size] forKey: NSFontAttributeName];
    if (style != nil) [attributes setObject: style forKey: NSParagraphStyleAttributeName];
    return [[[NSAttributedString alloc] initWithString: string attributes: attributes] autorelease];
}

static NSStringDrawingContext *newContext(NSInteger lines) {
    NSStringDrawingContext *context = [[[NSStringDrawingContext alloc] init] autorelease];
    context.wantsBaselineOffset = YES;
    context.wrapsForTruncationMode = YES;
    context.maximumNumberOfLines = lines;
    return context;
}

// The rows below the top of the text where its first and its last run of inked rows end.
static void inkEnds(NSAttributedString *string, NSSize size, NSStringDrawingContext *context, BOOL flipped, int *first, int *last) {
    unsigned char *pixels = calloc(WIDTH * HEIGHT, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(pixels, WIDTH, HEIGHT, 8, WIDTH * 4, space, kCGImageAlphaPremultipliedLast);
    [NSGraphicsContext saveGraphicsState];
    if (flipped) {
        CGContextTranslateCTM(bitmap, 0, HEIGHT);
        CGContextScaleCTM(bitmap, 1, -1);
    }
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: bitmap flipped: flipped]];
    [string drawWithRect: NSMakeRect(0, flipped ? 0 : HEIGHT - size.height, size.width, size.height) options: options context: context];
    [NSGraphicsContext restoreGraphicsState];
    *first = *last = -1;
    BOOL before = NO;
    for (int y = 0; y < HEIGHT; y++) {
        BOOL ink = NO;
        for (int x = 0; x < WIDTH && !ink; x++) ink = pixels[(y * WIDTH + x) * 4 + 3] > 100;
        if (before && !ink) {
            if (*first < 0) *first = y;
            *last = y;
        }
        before = ink;
    }
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    free(pixels);
}

static void checkText(NSString *what, NSAttributedString *string, CGFloat width, NSInteger lines) {
    NSStringDrawingContext *context = newContext(lines);
    NSRect rect = [string boundingRectWithSize: NSMakeSize(width, 10000) options: options context: context];
    for (int flipped = 0; flipped < 2; flipped++) {
        NSString *name = flipped ? [what stringByAppendingString: @", flipped"] : what;
        NSStringDrawingContext *drawing = newContext(lines);
        int first, last;
        inkEnds(string, NSMakeSize(width, rect.size.height), drawing, flipped, &first, &last);
        expect(fabs(context.firstBaselineOffset - first) <= 1, [name stringByAppendingString: @", first"], context.firstBaselineOffset, first);
        expect(fabs(context.baselineOffset - last) <= 1, [name stringByAppendingString: @", last"], context.baselineOffset, last);
        expect(drawing.firstBaselineOffset == context.firstBaselineOffset && drawing.baselineOffset == context.baselineOffset,
               [name stringByAppendingString: @", drawing reports the same"], drawing.baselineOffset, context.baselineOffset);
    }
}

// An empty string has no width, and the height and descender of a line in its font. Black-box, macOS 26.7.3.
static void checkEmpty(void) {
    NSFont *font = [NSFont systemFontOfSize: 24];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName];
    for (int fragment = 0; fragment < 2; fragment++) {
        NSStringDrawingOptions how = fragment ? options : 0;
        NSRect none = [@"" boundingRectWithSize: NSZeroSize options: how attributes: attributes];
        NSRect one = [@"T" boundingRectWithSize: NSZeroSize options: how attributes: attributes];
        expect(none.size.width == 0, @"empty string, width", none.size.width, 0);
        expect(none.size.height == one.size.height, @"empty string, height", none.size.height, one.size.height);
        expect(none.origin.y == one.origin.y, @"empty string, descender", none.origin.y, one.origin.y);
    }
    CGFloat line = [@"T" sizeWithAttributes: attributes].height;
    NSSize size = [@"" sizeWithAttributes: attributes];
    expect(size.width == 0 && size.height == line, @"empty string, size", size.height, line);
    for (int wraps = 0; wraps < 2; wraps++) {
        NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @""] autorelease];
        [cell setFont: font];
        [cell setWraps: wraps];
        CGFloat none = [cell cellSizeForBounds: NSMakeRect(0, 0, 200, 1000)].height;
        [cell setStringValue: @"T"];
        CGFloat one = [cell cellSizeForBounds: NSMakeRect(0, 0, 200, 1000)].height;
        expect(none == one, wraps ? @"empty wrapping cell, height" : @"empty cell, height", none, one);
    }
}

int main(void) {
    @autoreleasepool {
        for (NSString *font in @[@"Helvetica", @"Times-Roman"]) {
            checkText([font stringByAppendingString: @" 13, one line"], text(@"H", font, 13, nil), 300, 0);
            checkText([font stringByAppendingString: @" 55.5, one line"], text(@"H", font, 55.5, nil), 300, 0);
            checkText([font stringByAppendingString: @" 20, two paragraphs"], text(@"H\nH", font, 20, nil), 300, 0);
        }
        checkEmpty();
        checkText(@"wrapped", text(@"HHHH HHHH HHHH", @"Helvetica", 20, nil), 80, 0);
        checkText(@"wrapped, two lines kept", text(@"HHHH HHHH HHHH HHHH", @"Helvetica", 20, nil), 80, 2);
        NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
        [style setLineSpacing: 5];
        checkText(@"line spacing", text(@"H\nH", @"Helvetica", 20, style), 300, 0);
        style = [[[NSMutableParagraphStyle alloc] init] autorelease];
        [style setLineBreakMode: NSLineBreakByTruncatingTail];
        checkText(@"truncated in the second line", text(@"HHHH HHHH HHHH HHHH", @"Helvetica", 20, style), 80, 2);
        NSMutableAttributedString *mixed = [[text(@"H", @"Helvetica", 13, nil) mutableCopy] autorelease];
        [mixed appendAttributedString: text(@"H\n", @"Helvetica", 30, nil)];
        [mixed appendAttributedString: text(@"H", @"Helvetica", 13, nil)];
        checkText(@"two sizes in a line", mixed, 300, 0);

        NSAttributedString *two = text(@"H\nH", @"Helvetica", 13, nil);
        NSStringDrawingContext *context = newContext(0);
        CGFloat height = [two boundingRectWithSize: NSMakeSize(300, 300) options: options context: context].size.height;
        CGFloat first = context.firstBaselineOffset, last = context.baselineOffset;
        expect(fabs(last - first - height / 2) < 0.01, @"the baselines are a line apart", last - first, height / 2);

        context.wantsBaselineOffset = NO;
        [two boundingRectWithSize: NSMakeSize(300, 300) options: options context: context];
        expect(context.firstBaselineOffset == 0, @"not wanted, first", context.firstBaselineOffset, 0);
        expect(context.baselineOffset == 0, @"not wanted, last", context.baselineOffset, 0);

        context = newContext(0);
        [text(@"H", @"Helvetica", 13, nil) boundingRectWithSize: NSZeroSize options: 0 context: context];
        expect(context.firstBaselineOffset == first, @"without a line fragment origin, first", context.firstBaselineOffset, first);
        expect(context.baselineOffset == first, @"without a line fragment origin, last", context.baselineOffset, first);

        context = newContext(0);
        context.wrapsForTruncationMode = NO;
        [text(@"HHHH HHHH HHHH", @"Helvetica", 13, style) boundingRectWithSize: NSMakeSize(60, 300) options: options context: context];
        expect(context.firstBaselineOffset == first, @"one truncated line, first", context.firstBaselineOffset, first);
        expect(context.baselineOffset == first, @"one truncated line, last", context.baselineOffset, first);
    }
    printf("%s: baselines of a string drawing context\n", failures == 0 ? "PASS" : "FAILED");
    return failures == 0 ? 0 : 1;
}
