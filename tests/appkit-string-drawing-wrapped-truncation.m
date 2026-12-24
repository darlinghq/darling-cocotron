// Copyright (C) 2026 Lubos Dolezel
//
// A string that is wrapped and ends its last visible line with an ellipsis keeps the lines before that one
// as they were, and the last line stays one line within the rect. Draws into a bitmap and reads the ink back.
// Covers NSStringDrawingTruncatesLastVisibleLine with word wrapping, and the head, middle and tail modes of a
// context that wraps for truncation (the private switch SwiftUI's Text uses).
//
// Build: clang -framework AppKit appkit-string-drawing-wrapped-truncation.m
#import <AppKit/AppKit.h>
#include <stdio.h>

#define WIDTH 150
#define HEIGHT 100

typedef struct { int count; int first[8]; int last[8]; } Lines;

// The first and last column with ink of each run of rows that has ink.
static Lines inkLines(NSAttributedString *text, NSSize size, NSStringDrawingOptions options, NSStringDrawingContext *context) {
    // Wider than the rect, so that ink past its right edge is seen.
    int width = WIDTH * 2;
    unsigned char *pixels = calloc(width * HEIGHT, 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(pixels, width, HEIGHT, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: bitmap flipped: NO]];
    [text drawWithRect: NSMakeRect(0, HEIGHT - size.height, size.width, size.height) options: options context: context];
    [NSGraphicsContext restoreGraphicsState];

    Lines lines = {0};
    BOOL inLine = NO;
    int first = width, last = -1;
    for (int y = 0; y <= HEIGHT && lines.count < 8; y++) {
        int rowFirst = width, rowLast = -1;
        for (int x = 0; y < HEIGHT && x < width; x++)
            if (pixels[(y * width + x) * 4 + 3] > 64) {
                if (x < rowFirst) rowFirst = x;
                rowLast = x;
            }
        if (rowLast >= 0) {
            inLine = YES;
            if (rowFirst < first) first = rowFirst;
            if (rowLast > last) last = rowLast;
        } else if (inLine) {
            lines.first[lines.count] = first;
            lines.last[lines.count] = last;
            lines.count++;
            first = width, last = -1, inLine = NO;
        }
    }
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    free(pixels);
    return lines;
}

static NSAttributedString *styled(NSString *string, NSLineBreakMode mode) {
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setLineBreakMode: mode];
    return [[[NSAttributedString alloc] initWithString: string attributes: @{
        NSFontAttributeName: [NSFont systemFontOfSize: 13], NSParagraphStyleAttributeName: style,
    }] autorelease];
}

static int failures;

// Measures the text in the rect, as a caller that sizes a view to its text does, then draws it in the measured
// size. The measured width must not exceed the offered one, and drawing in it must wrap the same way.
static void compare(const char *label, NSAttributedString *text, int height, NSStringDrawingOptions options,
                    NSStringDrawingContext *context, Lines wrapped) {
    NSSize size = [text boundingRectWithSize: NSMakeSize(WIDTH, height) options: options context: context].size;
    Lines got = inkLines(text, NSMakeSize(ceil(size.width), height), options, context);
    BOOL ok = size.width <= WIDTH && got.count == 2 && got.first[0] == wrapped.first[0] && got.last[0] == wrapped.last[0] &&
              got.last[1] < WIDTH && got.last[1] >= WIDTH * 7 / 10;
    printf("%s %s: width %g of %d, %d lines, first (%d, %d) against (%d, %d), last (%d, %d)\n", ok ? "ok:" : "FAIL:", label,
           size.width, WIDTH, got.count,
           got.first[0], got.last[0], wrapped.first[0], wrapped.last[0], got.first[1], got.last[1]);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *string = @"A fairly long line of text that does not fit in three hundred points and so has to be wrapped onto "
                           @"more lines than one, and then goes on for a good while longer so that even a generous limit of three "
                           @"lines still cuts it off before the end";
        NSAttributedString *wrapping = styled(string, NSLineBreakByWordWrapping);
        Lines wrapped = inkLines(wrapping, NSMakeSize(WIDTH, HEIGHT), NSStringDrawingUsesLineFragmentOrigin, nil);
        // A rect as tall as two lines.
        int two = (int) ceil([styled(@"x", NSLineBreakByWordWrapping)
                boundingRectWithSize: NSMakeSize(1000, 0) options: NSStringDrawingUsesLineFragmentOrigin].size.height) * 2;
        compare("truncates the last visible line", wrapping, two,
                NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine, nil, wrapped);

        NSStringDrawingContext *context = [[[NSStringDrawingContext alloc] init] autorelease];
        if ([context respondsToSelector: NSSelectorFromString(@"setWrapsForTruncationMode:")]) {
            [context setValue: @YES forKey: @"wrapsForTruncationMode"];
            [context setValue: @2 forKey: @"maximumNumberOfLines"];
            compare("head", styled(string, NSLineBreakByTruncatingHead), HEIGHT, NSStringDrawingUsesLineFragmentOrigin, context, wrapped);
            compare("middle", styled(string, NSLineBreakByTruncatingMiddle), HEIGHT, NSStringDrawingUsesLineFragmentOrigin, context, wrapped);
            compare("tail", styled(string, NSLineBreakByTruncatingTail), HEIGHT, NSStringDrawingUsesLineFragmentOrigin, context, wrapped);
        }
        printf(failures ? "FAIL: wrapped truncation\n" : "PASS: wrapped truncation\n");
    }
    return failures ? 1 : 0;
}
