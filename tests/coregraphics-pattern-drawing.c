// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// CGPattern drawing into a bitmap context, public API only. The expected pixels were read on macOS 26.7.3.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

#define N 8

static unsigned char pixels[N * N * 4];
static CGColorSpaceRef rgb;
static int failures;

typedef void (*Draw)(void *, CGContextRef);

static CGContextRef begin(void) {
    memset(pixels, 0, sizeof(pixels));
    return CGBitmapContextCreate(pixels, N, N, 8, N * 4, rgb, kCGImageAlphaPremultipliedLast);
}

static int close2(int a, int b) { return a - b <= 2 && b - a <= 2; }

// rows from the top, separated by spaces: . clear, R G B W K opaque, h half red, g half green, b half blue,
// and in lower case with a 2 in front the quarter values
static void expect(CGContextRef context, const char *name, const char *rows) {
    static const struct { char code; unsigned char c[4]; } codes[] = {
            {'.', {0, 0, 0, 0}},        {'R', {255, 0, 0, 255}},  {'G', {0, 255, 0, 255}},
            {'B', {0, 0, 255, 255}},    {'W', {255, 255, 255, 255}}, {'K', {0, 0, 0, 255}},
            {'r', {128, 0, 0, 128}},    {'g', {0, 128, 0, 128}},  {'b', {0, 0, 128, 128}},
            {'x', {64, 0, 0, 64}},      {'y', {0, 64, 0, 64}},    {'z', {0, 0, 64, 64}},
    };
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x++) {
            char code = rows[y * (N + 1) + x];
            const unsigned char *p = pixels + (y * N + x) * 4;
            size_t i = 0;
            while (codes[i].code != code)
                i++;
            if (!close2(p[0], codes[i].c[0]) || !close2(p[1], codes[i].c[1]) || !close2(p[2], codes[i].c[2]) ||
                !close2(p[3], codes[i].c[3])) {
                printf("FAIL %s: pixel (%d,%d) from the top is %02x%02x%02x%02x, expected '%c'\n", name, x, y, p[0],
                       p[1], p[2], p[3], code);
                failures++;
                CGContextRelease(context);
                return;
            }
        }
    }
    CGContextRelease(context);
}

static void fillRect(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGRect rect) {
    CGContextSetRGBFillColor(c, r, g, b, 1);
    CGContextFillRect(c, rect);
}

// blue 4 by 4, red 2 by 1 at the origin, green 1 by 1 at (0, 3)
static void cell(void *info, CGContextRef c) {
    fillRect(c, 0, 0, 1, CGRectMake(0, 0, 4, 4));
    fillRect(c, 1, 0, 0, CGRectMake(0, 0, 2, 1));
    fillRect(c, 0, 1, 0, CGRectMake(0, 3, 1, 1));
}

static void stencil(void *info, CGContextRef c) {
    CGContextFillRect(c, CGRectMake(0, 0, 2, 1));
}

static void stencilSetsRed(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(0, 0, 2, 1));
}

static void stencilStroke(void *info, CGContextRef c) {
    CGContextStrokeRect(c, CGRectMake(0.5, 0.5, 2, 2));
}

// reaches one unit outside the 2 by 2 bounds it is given
static void straddle(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(1, 1, 2, 2));
}

static void everywhere(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(-16, -16, 32, 32));
}

// a 2 by 2 image: red, green above blue, white
static void pictured(void *info, CGContextRef c) {
    static const unsigned char data[16] = {255, 0, 0, 255, 0,   255, 0,   255,
                                           0,   0, 255, 255, 255, 255, 255, 255};
    CFDataRef copy = CFDataCreate(NULL, data, sizeof(data));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(copy);
    CGImageRef image = CGImageCreate(2, 2, 8, 32, 8, rgb, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                     kCGRenderingIntentDefault);
    CGContextDrawImage(c, CGRectMake(0, 0, 2, 2), image);
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CFRelease(copy);
}

static CGPatternRef make(Draw draw, CGRect bounds, CGAffineTransform matrix, CGFloat xStep,
                         CGFloat yStep, bool colored) {
    CGPatternCallbacks callbacks = {0, draw, NULL};
    return CGPatternCreate(NULL, bounds, matrix, xStep, yStep, kCGPatternTilingConstantSpacing, colored, &callbacks);
}

static CGPatternRef makeCell(CGAffineTransform matrix, CGFloat xStep, CGFloat yStep) {
    return make(cell, CGRectMake(0, 0, 4, 4), matrix, xStep, yStep, true);
}

static void setPattern(CGContextRef c, CGPatternRef pattern, CGFloat alpha) {
    CGColorSpaceRef space = CGColorSpaceCreatePattern(NULL);
    CGContextSetFillColorSpace(c, space);
    CGContextSetFillPattern(c, pattern, &alpha);
    CGColorSpaceRelease(space);
    CGPatternRelease(pattern);
}

static void fill(const char *name, CGPatternRef pattern, CGAffineTransform ctm, CGSize phase, const char *rows) {
    CGContextRef c = begin();
    CGContextConcatCTM(c, ctm);
    CGContextSetPatternPhase(c, phase);
    setPattern(c, pattern, 1);
    CGContextFillRect(c, CGRectApplyAffineTransform(CGRectMake(0, 0, N, N), CGAffineTransformInvert(ctm)));
    expect(c, name, rows);
}

static void uncolored(const char *name, Draw draw, const char *rows) {
    CGContextRef c = begin();
    CGColorSpaceRef space = CGColorSpaceCreatePattern(rgb);
    CGPatternRef pattern = make(draw, CGRectMake(0, 0, 4, 4), CGAffineTransformIdentity, 4, 4, false);
    CGFloat green[4] = {0, 1, 0, 1};
    CGContextSetFillColorSpace(c, space);
    CGContextSetFillPattern(c, pattern, green);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    CGPatternRelease(pattern);
    CGColorSpaceRelease(space);
    expect(c, name, rows);
}

#define PLAIN "GBBBGBBB BBBBBBBB BBBBBBBB RRBBRRBB GBBBGBBB BBBBBBBB BBBBBBBB RRBBRRBB"
#define GAPS "BBBB..BB BBBB..BB RRBB..RR ........ GBBB..GB BBBB..BB BBBB..BB RRBB..RR"
#define SHIFTED "BBBBBBBB BRRBBRRB BGBBBGBB BBBBBBBB BBBBBBBB BRRBBRRB BGBBBGBB BBBBBBBB"
#define PICTURE "RGRGRGRG BWBWBWBW RGRGRGRG BWBWBWBW RGRGRGRG BWBWBWBW RGRGRGRG BWBWBWBW"
#define BOTTOM_OF_EACH(a) "........ ........ ........ " a " ........ ........ ........ " a

int main(void) {
    rgb = CGColorSpaceCreateDeviceRGB();
    const CGAffineTransform id = CGAffineTransformIdentity;
    const CGAffineTransform twice = CGAffineTransformMakeScale(2, 2);
    const CGAffineTransform moved = CGAffineTransformMakeTranslation(1, 2);

    fill("plain", makeCell(id, 4, 4), id, CGSizeZero, PLAIN);
    fill("the CTM does not move the pattern", makeCell(id, 4, 4), moved, CGSizeZero, PLAIN);
    fill("the CTM does not scale the pattern", makeCell(id, 4, 4), twice, CGSizeZero, PLAIN);
    fill("steps larger than the cell", makeCell(id, 6, 5), id, CGSizeZero, GAPS);
    fill("negative steps", makeCell(id, -6, -5), id, CGSizeZero, GAPS);
    fill("steps smaller than the cell", makeCell(id, 3, 3), id, CGSizeZero,
         "BBBBBBBB RRBRRBRR BBBBBBBB BBBBBBBB RRBRRBRR BBBBBBBB BBBBBBBB RRBRRBRR");
    fill("matrix scale", makeCell(twice, 4, 4), id, CGSizeZero,
         "GGBBBBBB GGBBBBBB BBBBBBBB BBBBBBBB BBBBBBBB BBBBBBBB RRRRBBBB RRRRBBBB");
    fill("matrix translation", makeCell(moved, 4, 4), id, CGSizeZero, SHIFTED);
    fill("matrix flip", makeCell(CGAffineTransformMakeScale(1, -1), 4, 4), id, CGSizeZero,
         "RRBBRRBB BBBBBBBB BBBBBBBB GBBBGBBB RRBBRRBB BBBBBBBB BBBBBBBB GBBBGBBB");
    fill("matrix rotation", makeCell(CGAffineTransformMake(0, 1, -1, 0, 0, 0), 4, 4), id, CGSizeZero,
         "BBBBBBBB BBBBBBBB BBBRBBBR GBBRGBBR BBBBBBBB BBBBBBBB BBBRBBBR GBBRGBBR");
    fill("phase", makeCell(id, 4, 4), id, CGSizeMake(1, 2), SHIFTED);
    fill("the CTM does not scale the phase", makeCell(id, 4, 4), twice, CGSizeMake(1, 2), SHIFTED);
    fill("the matrix does not scale the phase", makeCell(twice, 4, 4), id, CGSizeMake(1, 0),
         "BGGBBBBB BGGBBBBB BBBBBBBB BBBBBBBB BBBBBBBB BBBBBBBB BRRRRBBB BRRRRBBB");
    fill("cell bounds with an origin", make(cell, CGRectMake(2, 2, 4, 4), id, 4, 4, true), id, CGSizeZero,
         "..BB..BB ..BB..BB ........ ........ ..BB..BB ..BB..BB ........ ........");
    fill("drawing outside small bounds is kept", make(straddle, CGRectMake(0, 0, 2, 2), id, 4, 4, true), id,
         CGSizeZero, "........ .RR..RR. .RR..RR. ........ ........ .RR..RR. .RR..RR. ........");
    fill("the gaps can be drawn into", make(everywhere, CGRectMake(0, 0, 2, 2), id, 4, 4, true), id, CGSizeZero,
         "RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR");
    fill("image in the cell", make(pictured, CGRectMake(0, 0, 2, 2), id, 2, 2, true), id, CGSizeZero, PICTURE);
    fill("image in the cell, scaled context", make(pictured, CGRectMake(0, 0, 2, 2), id, 2, 2, true), twice,
         CGSizeZero, PICTURE);

    uncolored("uncoloured", stencil, BOTTOM_OF_EACH("GG..GG.."));
    uncolored("uncoloured, callback sets a colour", stencilSetsRed, BOTTOM_OF_EACH("RR..RR.."));
    uncolored("uncoloured stroke", stencilStroke,
              "........ GGG.GGG. G.G.G.G. GGG.GGG. ........ GGG.GGG. G.G.G.G. GGG.GGG.");

    CGContextRef c = begin();
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    setPattern(c, make(stencil, CGRectMake(0, 0, 4, 4), id, 4, 4, true), 1);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    expect(c, "a coloured callback starts black", BOTTOM_OF_EACH("KK..KK.."));

    c = begin();
    setPattern(c, makeCell(id, 4, 4), 0.5);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    expect(c, "pattern alpha", "gbbbgbbb bbbbbbbb bbbbbbbb rrbbrrbb gbbbgbbb bbbbbbbb bbbbbbbb rrbbrrbb");

    c = begin();
    CGContextSetAlpha(c, 0.5);
    setPattern(c, makeCell(id, 4, 4), 0.5);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    expect(c, "pattern and context alpha", "yzzzyzzz zzzzzzzz zzzzzzzz xxzzxxzz yzzzyzzz zzzzzzzz zzzzzzzz xxzzxxzz");

    c = begin();
    setPattern(c, makeCell(id, 4, 4), 1);
    CGContextSaveGState(c);
    CGContextSetRGBFillColor(c, 1, 1, 1, 1);
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(0, 0, 4, 4));
    expect(c, "restored with the graphics state",
           "........ ........ ........ ........ GBBB.... BBBB.... BBBB.... RRBB....");

    CGColorSpaceRef space = CGColorSpaceCreatePattern(NULL);
    CGPatternRef pattern = makeCell(id, 4, 4);
    CGFloat one = 1;
    c = begin();
    CGContextSetStrokeColorSpace(c, space);
    CGContextSetStrokePattern(c, pattern, &one);
    CGContextSetLineWidth(c, 4);
    CGContextStrokeRect(c, CGRectMake(2, 2, 4, 4));
    expect(c, "stroke", PLAIN);

    CGColorRef color = CGColorCreateWithPattern(space, pattern, &one);
    c = begin();
    CGContextSetFillColorWithColor(c, color);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    expect(c, "pattern colour", PLAIN);
    CGColorRelease(color);
    CGPatternRelease(pattern);
    CGColorSpaceRelease(space);

    CGColorSpaceRelease(rgb);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
