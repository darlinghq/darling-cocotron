// Tests NSEPSImageRep +canInitWithData:, -initWithData:, and -boundingBox.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

static BOOL rectNear(NSRect a, NSRect b, CGFloat tol) {
    return fabs(a.origin.x - b.origin.x) <= tol &&
           fabs(a.origin.y - b.origin.y) <= tol &&
           fabs(a.size.width - b.size.width) <= tol &&
           fabs(a.size.height - b.size.height) <= tol;
}

static NSData *asciiData(const char *s) {
    return [NSData dataWithBytes: s length: strlen(s)];
}

static NSData *makeBinaryEPSAtOffset(const char *ps, uint32_t psOffset, uint32_t psLength, uint32_t totalLen, BOOL includePs) {
    NSMutableData *data = [NSMutableData dataWithLength: totalLen];
    uint8_t *b = (uint8_t *) [data mutableBytes];
    b[0] = 0xC5;
    b[1] = 0xD0;
    b[2] = 0xD3;
    b[3] = 0xC6;
    b[4] = (uint8_t) (psOffset & 0xFF);
    b[5] = (uint8_t) ((psOffset >> 8) & 0xFF);
    b[6] = (uint8_t) ((psOffset >> 16) & 0xFF);
    b[7] = (uint8_t) ((psOffset >> 24) & 0xFF);
    b[8] = (uint8_t) (psLength & 0xFF);
    b[9] = (uint8_t) ((psLength >> 8) & 0xFF);
    b[10] = (uint8_t) ((psLength >> 16) & 0xFF);
    b[11] = (uint8_t) ((psLength >> 24) & 0xFF);
    if (includePs && psOffset < totalLen) {
        uint32_t psBytes = (uint32_t) strlen(ps);
        if (psBytes <= totalLen - psOffset)
            memcpy(b + psOffset, ps, psBytes);
    }
    return data;
}

static NSData *makeBinaryEPS(const char *ps, uint32_t psOffset, uint32_t psLength, BOOL includePs) {
    uint32_t psBytes = (uint32_t) strlen(ps);
    return makeBinaryEPSAtOffset(ps, psOffset, psLength, 30 + (includePs ? psBytes : 0), includePs);
}

int main(void) {
    @autoreleasepool {
        // 1. Standard BoundingBox
        NSData *simple = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%BoundingBox: 10 20 110 220\n"
            "%%EndComments\n");
        check([NSEPSImageRep canInitWithData: simple], "canInitWithData accepts ASCII EPS");
        NSEPSImageRep *rep = [NSEPSImageRep imageRepWithData: simple];
        check(rep != nil, "imageRepWithData returns rep for valid EPS");
        check(rectNear([rep boundingBox], NSMakeRect(10, 20, 100, 200), 0.001),
              "boundingBox parses 10 20 110 220");
        check(fabs([rep size].width - 100) <= 0.001 && fabs([rep size].height - 200) <= 0.001,
              "size matches boundingBox size");

        // 2. HiResBoundingBox overrides BoundingBox (even when appearing BEFORE it)
        NSData *hiRes = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\r\n"
            "%%HiResBoundingBox: 10.5 20.25 110.75 220.5\r\n"
            "%%BoundingBox: 10 20 110 220\r\n"
            "%%EndComments\r\n");
        NSEPSImageRep *hiRep = [NSEPSImageRep imageRepWithData: hiRes];
        check(rectNear([hiRep boundingBox], NSMakeRect(10.5, 20.25, 100.25, 200.25), 0.001),
              "HiResBoundingBox before BoundingBox still wins with CRLF endings");

        // 3. (atend) with CR-only Mac line endings and negative coordinates
        NSData *atEnd = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\r"
            "%%BoundingBox: (atend)\r"
            "%%EndComments\r"
            "%%Trailer\r"
            "%%BoundingBox: -5 -10 95 190\r"
            "%%EOF\r");
        NSEPSImageRep *atEndRep = [NSEPSImageRep imageRepWithData: atEnd];
        check(rectNear([atEndRep boundingBox], NSMakeRect(-5, -10, 100, 200), 0.001),
              "atend resolves trailer BoundingBox with CR endings and negative origin");

        // 3b. Body and post-EOF BoundingBox must not override header BoundingBox
        NSData *bodyOverride = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%BoundingBox: 1 2 31 42\n"
            "%%EndComments\n"
            "%%BoundingBox: 9 9 999 999\n"
            "%%HiResBoundingBox: 9.5 9.5 999.5 999.5\n"
            "%%Trailer\n"
            "%%BoundingBox: 8 8 888 888\n"
            "%%EOF\n"
            "%%HiResBoundingBox: 7 7 777 777\n");
        NSEPSImageRep *bodyRep = [NSEPSImageRep imageRepWithData: bodyOverride];
        check(rectNear([bodyRep boundingBox], NSMakeRect(1, 2, 30, 40), 0.001),
              "body, unrequested trailer, and post-EOF boxes do not override header");

        // 3c. Body box without (atend) is ignored even when header has no box
        NSData *bodyOnly = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%EndComments\n"
            "%%BoundingBox: 10 20 30 40\n"
            "%%Trailer\n"
            "%%BoundingBox: 10 20 30 40\n"
            "%%EOF\n");
        NSEPSImageRep *bodyOnlyRep = [NSEPSImageRep imageRepWithData: bodyOnly];
        check(bodyOnlyRep != nil && NSEqualRects([bodyOnlyRep boundingBox], NSZeroRect),
              "trailer/body box ignored without header (atend)");

        // 4. Nested BeginDocument / EndDocument bounding boxes are ignored
        NSData *nested = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%BoundingBox: 0 0 50 60\n"
            "%%BeginDocument: inner.eps\n"
            "%%BeginDocument: deeper.eps\n"
            "%%BoundingBox: 1 2 999 888\n"
            "%%HiResBoundingBox: 1.5 2.5 999.5 888.5\n"
            "%%EndDocument\n"
            "%%BoundingBox: 3 4 777 666\n"
            "%%EndDocument\n"
            "%%EOF\n");
        NSEPSImageRep *nestedRep = [NSEPSImageRep imageRepWithData: nested];
        check(rectNear([nestedRep boundingBox], NSMakeRect(0, 0, 50, 60), 0.001),
              "nested BeginDocument/EndDocument bounding boxes are ignored");

        // 5. DOS binary EPS header (valid at non-30 offset, overflow, bad magic, OOB)
        const char *binPS = "%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 4 8 64 48\n";
        uint32_t binPSLen = (uint32_t) strlen(binPS);
        NSData *binValid = makeBinaryEPSAtOffset(binPS, 40, binPSLen, 40 + binPSLen, YES);
        check([NSEPSImageRep canInitWithData: binValid], "canInitWithData accepts DOS binary EPS at offset 40");
        NSEPSImageRep *binRep = [NSEPSImageRep imageRepWithData: binValid];
        check(binRep != nil && rectNear([binRep boundingBox], NSMakeRect(4, 8, 60, 40), 0.001),
              "DOS binary EPS at offset 40 parses boundingBox");

        NSData *binBadMagic = makeBinaryEPSAtOffset("NOTPS-data-here-padding-123456", 30, 20, 60, YES);
        check(![NSEPSImageRep canInitWithData: binBadMagic], "rejects DOS binary EPS without %! magic at offset");

        NSData *binOverflow1 = makeBinaryEPS(binPS, 30, 0xFFFFFFFFu, YES);
        check(![NSEPSImageRep canInitWithData: binOverflow1], "rejects DOS binary EPS with 0xFFFFFFFF length");

        NSData *binOverflow2 = makeBinaryEPS(binPS, 0xFFFFFFF0u, 0x20u, YES);
        check(![NSEPSImageRep canInitWithData: binOverflow2], "rejects DOS binary EPS with overflowing offset+length");

        NSData *binOOB = makeBinaryEPS(binPS, 30, binPSLen + 10, YES);
        check(![NSEPSImageRep canInitWithData: binOOB], "rejects DOS binary EPS with out-of-bounds length");
        check([NSEPSImageRep imageRepWithData: binOOB] == nil, "initWithData returns nil for OOB DOS EPS");

        NSData *binBadOff = makeBinaryEPS(binPS, 10, binPSLen, YES);
        check(![NSEPSImageRep canInitWithData: binBadOff], "rejects DOS binary EPS with offset < 30");

        // 6. Minimal header compatibility (matches appkit-image-rep-subclass-copy.m)
        NSMutableData *minimal = [NSMutableData dataWithBytes: "%!PS-Adobe-3.0 EPSF-3.0" length: 23];
        NSEPSImageRep *minRep = [[NSEPSImageRep alloc] initWithData: minimal];
        check(minRep != nil, "minimal header creates rep");
        check(NSEqualRects([minRep boundingBox], NSZeroRect), "minimal header has NSZeroRect boundingBox");
        [minimal setLength: 0];
        check([[minRep EPSRepresentation] length] == 23, "initWithData copies input data");
        [minRep release];

        // 7. Invalid data, trailing garbage, hex floats, and inverted bbox
        check(![NSEPSImageRep canInitWithData: nil], "canInitWithData rejects nil");
        check(![NSEPSImageRep canInitWithData: asciiData("not eps data")], "canInitWithData rejects non-EPS");
        check([NSEPSImageRep imageRepWithData: asciiData("not eps data")] == nil, "initWithData returns nil for non-EPS");

        NSData *trailingJunk = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%BoundingBox: 1 2 3 4 junk\n");
        NSEPSImageRep *junkRep = [NSEPSImageRep imageRepWithData: trailingJunk];
        check(junkRep != nil && NSEqualRects([junkRep boundingBox], NSZeroRect),
              "trailing garbage rejected in BoundingBox");

        NSData *hexFloats = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%BoundingBox: 0x10 0x20 0x30 0x40\n");
        NSEPSImageRep *hexRep = [NSEPSImageRep imageRepWithData: hexFloats];
        check(hexRep != nil && NSEqualRects([hexRep boundingBox], NSZeroRect),
              "hex floats rejected in BoundingBox");

        NSData *inverted = asciiData(
            "%!PS-Adobe-3.0 EPSF-3.0\n"
            "%%BoundingBox: 100 50 10 20\n");
        NSEPSImageRep *invRep = [NSEPSImageRep imageRepWithData: inverted];
        check(invRep != nil && NSEqualRects([invRep boundingBox], NSZeroRect),
              "inverted boundingBox returns NSZeroRect");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
