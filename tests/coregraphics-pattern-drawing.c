// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// CGPattern drawing into a bitmap context, public API only. The expected pixels were read on macOS 26.7.3.
#include <CoreGraphics/CoreGraphics.h>
#include <float.h>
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

// 4 of 255: the coverage of a stroked edge comes out as 251 on i386
static int close2(int a, int b) { return a - b <= 4 && b - a <= 4; }

// rows from the top, separated by spaces: . clear, R G B W K opaque, r g b half red, green and blue,
// x y z quarter red, green and blue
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

static int calls, released;

// one red unit at (-1, -1)
static void before(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(-1, -1, 1, 1));
}

// two red units at (-5, -5)
static void farBefore(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(-5, -5, 2, 2));
}

// red all around, then a blue unit 15 units up and right of the origin
static void coveringTop(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(-32, -32, 64, 64));
    fillRect(c, 0, 0, 1, CGRectMake(15, 15, 1, 1));
}

// red all around, then a blue unit at the origin
static void covering(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(-32, -32, 64, 64));
    fillRect(c, 0, 0, 1, CGRectMake(0, 0, 1, 1));
}

static void dot(void *info, CGContextRef c) {
    fillRect(c, 1, 0, 0, CGRectMake(0, 0, 1, 1));
}

// 3000 wide and black, with one unit stripes of red, green and blue at its far end
static void stripes(void *info, CGContextRef c) {
    fillRect(c, 0, 0, 0, CGRectMake(0, 0, 3000, 4));
    for (int x = 2992; x < 3000; x++)
        fillRect(c, x % 3 == 0, x % 3 == 1, x % 3 == 2, CGRectMake(x, x & 1, 1, 2));
}

static void thirtieth(void *info, CGContextRef c) {
    calls++;
    fillRect(c, 1, 0, 0, CGRectMake(30, 0, 1, 1));
}

// sets a colour in the context that is being filled, which releases that context's pattern colour
static void replaces(void *info, CGContextRef c) {
    CGContextSetRGBFillColor((CGContextRef) info, 0, 1, 0, 1);
    fillRect(c, 1, 0, 0, CGRectMake(0, 0, 2, 1));
}

static void countRelease(void *info) { released++; }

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

// A shape that touches only what a cell draws before its origin: macOS leaves it out
static void besideTheCell(void) {
    CGContextRef c = begin();
    CGContextSetPatternPhase(c, CGSizeMake(6, 6));
    setPattern(c, make(farBefore, CGRectMake(0, 0, 2, 2), CGAffineTransformIdentity, 4096, 4096, true), 1);
    CGContextFillRect(c, CGRectMake(0, 0, 3, 3));
    expect(c, "large step, a shape beside the cell",
           "........ ........ ........ ........ ........ ........ ........ ........");
}

#define CLEAR "........ ........ ........ ........ ........ ........ ........ ........"
#define CORNER "........ ........ ........ ........ GBBB.... BBBB.... BBBB.... RRBB...."
#define LEFT "GBBB.... BBBB.... BBBB.... RRBB.... GBBB.... BBBB.... BBBB.... RRBB...."
#define BOTTOM "........ ........ ........ ........ GBBBGBBB BBBBBBBB BBBBBBBB RRBBRRBB"
#define STRIPES "KKKKKKKK KBKGKRKB GBRGBRGB GKRKBKGK KKKKKKKK KBKGKRKB GBRGBRGB GKRKBKGK"

// A cell drawn 40 pixels from the first step that reaches it, across a bitmap of 40 by 1
static void farCells(const char *name, CGFloat width) {
    unsigned char row[40 * 4] = {0};
    CGContextRef c = CGBitmapContextCreate(row, 40, 1, 8, sizeof(row), rgb, kCGImageAlphaPremultipliedLast);
    setPattern(c, make(thirtieth, CGRectMake(0, 0, width, 1), CGAffineTransformIdentity, 1, 1, true), 1);
    CGContextFillRect(c, CGRectMake(0, 0, 40, 1));
    for (int x = 30; x < 40; x++) {
        if (!close2(row[x * 4], 255) || !close2(row[x * 4 + 3], 255)) {
            printf("FAIL %s: pixel %d is not red\n", name, x);
            failures++;
            break;
        }
    }
    CGContextRelease(c);
}

// a fill in a pattern space that has no pattern to paint with
static void nothing(const char *name, bool based, CGPatternRef pattern) {
    CGContextRef c = begin();
    CGColorSpaceRef space = CGColorSpaceCreatePattern(based ? rgb : NULL);
    CGFloat green[4] = {0, 1, 0, 1};
    CGContextSetFillColorSpace(c, space);
    if (pattern != NULL) {
        CGContextSetFillPattern(c, pattern, green);
        CGPatternRelease(pattern);
    }
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    CGColorSpaceRelease(space);
    expect(c, name, CLEAR);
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

    // A step far beyond the bitmap shows the cell once, unchanged
    fill("step 4096", makeCell(id, 4096, 4096), id, CGSizeZero, CORNER);
    fill("step 32768", makeCell(id, 32768, 32768), id, CGSizeZero, CORNER);
    fill("step 1 << 22", makeCell(id, 1 << 22, 1 << 22), id, CGSizeZero, CORNER);
    fill("step CGFLOAT_MAX", makeCell(id, CGFLOAT_MAX, CGFLOAT_MAX), id, CGSizeZero, CORNER);
    fill("large step with a phase", makeCell(id, 4096, 4096), id, CGSizeMake(2, 1),
         "........ ........ ........ ..GBBB.. ..BBBB.. ..BBBB.. ..RRBB.. ........");
    fill("large step with a negative phase", makeCell(id, 1 << 22, 1 << 22), id, CGSizeMake(-2, -1),
         "........ ........ ........ ........ ........ BB...... BB...... BB......");
    fill("wide x step, small y step", makeCell(id, 1 << 22, 4), id, CGSizeZero, LEFT);
    fill("small x step, wide y step", makeCell(id, 4, 1 << 22), id, CGSizeZero, BOTTOM);
    fill("large step, matrix scale", makeCell(twice, 4096, 4096), id, CGSizeZero,
         "GGBBBBBB GGBBBBBB BBBBBBBB BBBBBBBB BBBBBBBB BBBBBBBB RRRRBBBB RRRRBBBB");
    fill("large step, drawing before the origin", make(before, CGRectMake(0, 0, 2, 2), id, 4096, 4096, true), id,
         CGSizeMake(2, 2), "........ ........ ........ ........ ........ ........ .R...... ........");
    besideTheCell();
    fill("large step, later steps lie on top", make(covering, CGRectMake(0, 0, 2, 2), id, 4096, 4096, true), id,
         CGSizeMake(2, 2), "RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRBRRRRR RRRRRRRR RRRRRRRR");
    fill("large step that is the bounds, nothing is clipped", make(before, CGRectMake(0, 0, 16, 16), id, 16, 16, true),
         id, CGSizeMake(4, 4), "........ ........ ........ ........ ...R.... ........ ........ ........");
    fill("large step, the step before is covered", make(coveringTop, CGRectMake(0, 0, 16, 16), id, 16, 16, true), id,
         CGSizeMake(4, 4), "RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR RRRRRRRR");
    fill("detail at the end of a large cell", make(stripes, CGRectMake(0, 0, 3000, 4), id, 3000, 4, true), id,
         CGSizeMake(-2992, 0), STRIPES);
    fill("fractional step", make(dot, CGRectMake(0, 0, 1, 1), twice, 2.5, 2.5, true), id, CGSizeZero,
         "........ RR...RR. RR...RR. ........ ........ ........ RR...RR. RR...RR.");
    fill("bounds that are the step clip the cell", make(covering, CGRectMake(0, 0, 4, 4), id, 4, 4, true), id,
         CGSizeZero, "RRRRRRRR RRRRRRRR RRRRRRRR BRRRBRRR RRRRRRRR RRRRRRRR RRRRRRRR BRRRBRRR");
    fill("zero step", makeCell(id, 0, 4), id, CGSizeZero, CLEAR);
    farCells("cells far before reach in", 32);
    farCells("more cells than are drawn", 2000);

    nothing("a pattern space without a pattern", false, NULL);
    nothing("a based pattern space without a pattern", true, NULL);
    nothing("a coloured pattern in a based space", true, makeCell(id, 4, 4));
    uncolored("uncoloured, in a space with a base", dot,
              "........ ........ ........ R...R... ........ ........ ........ R...R...");
    c = begin();
    space = CGColorSpaceCreatePattern(NULL);
    pattern = make(dot, CGRectMake(0, 0, 4, 4), id, 4, 4, false);
    CGContextSetFillColorSpace(c, space);
    CGContextSetFillPattern(c, pattern, &one);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    CGPatternRelease(pattern);
    CGColorSpaceRelease(space);
    expect(c, "uncoloured, in a space without a base",
           "........ ........ ........ R...R... ........ ........ ........ R...R...");

    // a layer
    c = begin();
    CGLayerRef layer = CGLayerCreateWithContext(c, CGSizeMake(6, 6), NULL);
    setPattern(CGLayerGetContext(layer), makeCell(id, 4, 4), 1);
    CGContextFillRect(CGLayerGetContext(layer), CGRectMake(0, 0, 6, 6));
    CGContextDrawLayerAtPoint(c, CGPointMake(1, 1), layer);
    CGLayerRelease(layer);
    expect(c, "layer", "........ .BBBBBB. .RRBBRR. .GBBBGB. .BBBBBB. .BBBBBB. .RRBBRR. ........");

    // an image is not painted with the fill colour, so its pattern is not run
    c = begin();
    calls = 0;
    setPattern(c, make(thirtieth, CGRectMake(0, 0, 4, 4), id, 4, 4, true), 1);
    pictured(NULL, c);
    CGContextScaleCTM(c, 4, 4);
    pictured(NULL, c);
    CGContextRelease(c);
    if (calls != 0) {
        printf("FAIL an image under a pattern fill: %d callbacks\n", calls);
        failures++;
    }

    // The callback replaces the colour that holds the pattern, which is still released just once. The bounds are two
    // steps wide, so that an implementation that calls back per cell uses the pattern again after that.
    c = begin();
    CGPatternCallbacks callbacks = {0, replaces, countRelease};
    pattern = CGPatternCreate(c, CGRectMake(0, 0, 8, 4), id, 4, 4, kCGPatternTilingConstantSpacing, true, &callbacks);
    setPattern(c, pattern, 1);
    CGContextFillRect(c, CGRectMake(0, 0, N, N));
    expect(c, "callback replaces the fill colour", BOTTOM_OF_EACH("RR..RR.."));
    if (released != 1) {
        printf("FAIL release callback: called %d times\n", released);
        failures++;
    }

    CGColorSpaceRelease(rgb);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
