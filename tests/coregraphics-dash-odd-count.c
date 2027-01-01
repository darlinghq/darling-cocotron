// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// A dash pattern with an odd number of lengths repeats with dashes and gaps swapped. Setting one with a negative length
// or with only zeros changes nothing. Observed on macOS 26.7.3.
// Usage: coregraphics-dash-odd-count
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

static int failures;

static const CGFloat *before; // two lengths to set first, or NULL

// strokes a line across the bitmap and compares its first 40 pixels: 1 for painted
static void expect(CGFloat phase, const CGFloat *lengths, size_t count, const char *want, const char *what) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 100, 20, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetLineWidth(c, 4);
    if (before)
        CGContextSetLineDash(c, 0, before, 2);
    CGContextSetLineDash(c, phase, lengths, count);
    CGContextMoveToPoint(c, 0, 10);
    CGContextAddLineToPoint(c, 100, 10);
    CGContextStrokePath(c);
    const unsigned char *row = (const unsigned char *)CGBitmapContextGetData(c) + 9 * CGBitmapContextGetBytesPerRow(c);
    char got[41] = { 0 };
    for (int x = 0; x < 40; x++)
        got[x] = row[x * 4 + 3] > 127 ? '1' : '0';
    int ok = strcmp(got, want) == 0;
    printf("%s %s %s\n", ok ? "ok  " : "FAIL", got, what);
    failures += !ok;
    CGContextRelease(c);
}

int main(void) {
    const CGFloat one[] = { 5 }, three[] = { 10, 5, 3 }, two[] = { 10, 5 }, gap[] = { 5, -5 }, dash[] = { -5, 5 },
                  zeros[] = { 0, 0 };
    expect(0, two, 2, "1111111111000001111111111000001111111111", "10 5");
    expect(0, one, 1, "1111100000111110000011111000001111100000", "5");
    expect(5, one, 1, "0000011111000001111100000111110000011111", "5, phase 5");
    expect(0, three, 3, "1111111111000001110000000000111110001111", "10 5 3");
    expect(18, three, 3, "0000000000111110001111111111000001110000", "10 5 3, phase 18");
    expect(0, gap, 2, "1111111111111111111111111111111111111111", "5 -5");
    expect(0, dash, 2, "1111111111111111111111111111111111111111", "-5 5");
    before = two;
    expect(3, gap, 2, "1111111111000001111111111000001111111111", "10 5, then 5 -5, phase 3");
    expect(3, zeros, 2, "1111111111000001111111111000001111111111", "10 5, then 0 0, phase 3");
    expect(3, one, 1, "1100000111110000011111000001111100000111", "10 5, then 5, phase 3");
    expect(0, NULL, 0, "1111111111111111111111111111111111111111", "10 5, then none");
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
