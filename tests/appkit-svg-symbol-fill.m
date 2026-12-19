// Copyright (C) 2026 Darling Developers
//
// Regression test: custom asset-catalog vector glyph symbols fill contours even when the
// compiled SVG specifies fill="none" with a stroke, and do not draw strokes (matching
// macOS 26.1 black-box observations P17/P18 for +imageWithSymbolName:variableValue: and
// -imageWithSymbolConfiguration:), while non-symbol SVG image renditions still render strokes.
// Build: clang -framework AppKit appkit-svg-symbol-fill.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void appendBE32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = { (uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v };
    [d appendBytes: b length: 4];
}
static void appendBE16(NSMutableData *d, uint16_t v) {
    uint8_t b[2] = { (uint8_t)(v >> 8), (uint8_t)v };
    [d appendBytes: b length: 2];
}
static void appendLE32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24) };
    [d appendBytes: b length: 4];
}
static void appendLE16(NSMutableData *d, uint16_t v) {
    uint8_t b[2] = { (uint8_t)v, (uint8_t)(v >> 8) };
    [d appendBytes: b length: 2];
}

static uint32_t addBlock(NSMutableArray *blocks, NSData *data) {
    [blocks addObject: data];
    return (uint32_t)([blocks count] - 1);
}

static NSData *makeLeafNode(NSMutableArray *blocks, NSArray *keys, NSArray *vals) {
    NSMutableData *n = [NSMutableData data];
    appendBE16(n, 1); // isLeaf
    appendBE16(n, (uint16_t)[keys count]);
    appendBE32(n, 0); // forward
    appendBE32(n, 0); // backward
    for (NSUInteger i = 0; i < [keys count]; i++) {
        uint32_t vb = addBlock(blocks, [vals objectAtIndex: i]);
        uint32_t kb = addBlock(blocks, [keys objectAtIndex: i]);
        appendBE32(n, vb);
        appendBE32(n, kb);
    }
    uint32_t leafBlock = addBlock(blocks, n);
    NSMutableData *tree = [NSMutableData data];
    [tree appendBytes: "tree" length: 4];
    appendBE32(tree, 1);
    appendBE32(tree, leafBlock);
    appendBE32(tree, 4096);
    appendBE32(tree, (uint32_t)[keys count]);
    uint8_t z = 0;
    [tree appendBytes: &z length: 1];
    return tree;
}

static void writeLE32(uint8_t *dst, uint32_t v) {
    dst[0] = (uint8_t)v;
    dst[1] = (uint8_t)(v >> 8);
    dst[2] = (uint8_t)(v >> 16);
    dst[3] = (uint8_t)(v >> 24);
}

static NSData *makeSVGRendition(const char *svgText, uint32_t w, uint32_t h) {
    uint8_t hdr[184];
    memset(hdr, 0, sizeof(hdr));
    memcpy(hdr, "ISTC", 4);
    writeLE32(hdr + 12, w);
    writeLE32(hdr + 16, h);
    writeLE32(hdr + 20, 100);
    writeLE32(hdr + 24, 0x53564720); // 'SVG '
    NSMutableData *d = [NSMutableData dataWithBytes: hdr length: sizeof(hdr)];
    [d appendBytes: "DWAR" length: 4];
    appendLE32(d, 0);
    size_t len = strlen(svgText);
    appendLE32(d, (uint32_t)len);
    [d appendBytes: svgText length: len];
    return d;
}

static NSData *buildTestCatalog(void) {
    struct Entry {
        const char *name;
        uint16_t ident;
        uint16_t glyphWeight;
        uint16_t glyphSize;
        uint32_t w, h;
        const char *svg;
    } entries[] = {
        {
            "frame0", 1, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.88 7.88\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0.04 7.84)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z M12-12L12-48L48-48L48-12Z\" "
            "fill=\"none\" stroke=\"black\" stroke-width=\"0.078\"/>"
            "</g></svg>"
        },
        {
            "stk4", 2, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 8.32 8.32\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0.26 8.06)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z\" fill=\"none\" stroke=\"black\" stroke-width=\"0.52\"/>"
            "</g></svg>"
        },
        {
            "line0", 3, 4, 2, 9, 1,
            "<svg version=\"1.1\" viewBox=\"0 0 8.84 1.04\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0.52 4.42)\">"
            "<path d=\"M0-30L60-30\" fill=\"none\" stroke=\"black\" stroke-width=\"1.04\"/>"
            "</g></svg>"
        },
        {
            "invis", 4, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.8 7.8\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0 7.8)\">"
            "<rect x=\"0\" y=\"-60\" width=\"60\" height=\"60\" fill=\"none\" stroke=\"none\"/>"
            "</g></svg>"
        },
        {
            "zerostroke", 5, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.8 7.8\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0 7.8)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z\" fill=\"none\" stroke=\"black\" stroke-width=\"0\"/>"
            "</g></svg>"
        },
        {
            "solid", 6, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.8 7.8\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0 7.8)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z\"/>"
            "</g></svg>"
        },
        {
            "plain_stroked", 7, 0, 0, 20, 20,
            "<svg version=\"1.1\" viewBox=\"0 0 20 20\">"
            "<rect x=\"2\" y=\"2\" width=\"16\" height=\"16\" fill=\"none\" stroke=\"black\" stroke-width=\"2\"/>"
            "</svg>"
        },
        {
            "defaultsw", 8, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.8 7.8\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0 7.8)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z\" fill=\"none\" stroke=\"black\"/>"
            "</g></svg>"
        },
        {
            "negsw", 9, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.8 7.8\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0 7.8)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z\" fill=\"none\" stroke=\"black\" stroke-width=\"-1\"/>"
            "</g></svg>"
        },
        {
            "evenodd", 10, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.88 7.88\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0.04 7.84)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z M12-12L48-12L48-48L12-48Z\" "
            "fill=\"none\" fill-rule=\"evenodd\" stroke=\"black\" stroke-width=\"0.078\"/>"
            "</g></svg>"
        },
        {
            "halfalpha", 11, 4, 2, 8, 8,
            "<svg version=\"1.1\" viewBox=\"0 0 7.8 7.8\">"
            "<g transform=\"matrix(0.13 0 0 0.13 0 7.8)\">"
            "<path d=\"M0 0L60 0L60-60L0-60Z\" fill=\"none\" stroke=\"black\" stroke-opacity=\"0.5\"/>"
            "</g></svg>"
        },
    };
    size_t count = sizeof(entries) / sizeof(entries[0]);

    NSMutableArray *blocks = [NSMutableArray arrayWithObject: [NSData data]];

    // KEYFORMAT: Identifier (17), GlyphWeight (26), GlyphSize (27)
    NSMutableData *kf = [NSMutableData data];
    [kf appendBytes: "tmfk" length: 4];
    appendLE32(kf, 1);
    appendLE32(kf, 3);
    appendLE32(kf, 17);
    appendLE32(kf, 26);
    appendLE32(kf, 27);
    uint32_t kfBlock = addBlock(blocks, kf);

    NSMutableArray *fKeys = [NSMutableArray array], *fVals = [NSMutableArray array];
    NSMutableArray *rKeys = [NSMutableArray array], *rVals = [NSMutableArray array];
    for (size_t i = 0; i < count; i++) {
        [fKeys addObject: [NSData dataWithBytes: entries[i].name length: strlen(entries[i].name)]];
        NSMutableData *fv = [NSMutableData data];
        appendLE16(fv, 0); appendLE16(fv, 0); appendLE16(fv, 1);
        appendLE16(fv, 17); appendLE16(fv, entries[i].ident);
        [fVals addObject: fv];

        NSMutableData *rk = [NSMutableData data];
        appendLE16(rk, entries[i].ident);
        appendLE16(rk, entries[i].glyphWeight);
        appendLE16(rk, entries[i].glyphSize);
        [rKeys addObject: rk];
        [rVals addObject: makeSVGRendition(entries[i].svg, entries[i].w, entries[i].h)];
    }

    uint32_t facetsBlock = addBlock(blocks, makeLeafNode(blocks, fKeys, fVals));
    uint32_t rendsBlock = addBlock(blocks, makeLeafNode(blocks, rKeys, rVals));

    NSMutableData *body = [NSMutableData data];
    NSMutableData *idx = [NSMutableData data];
    uint32_t numBlocks = (uint32_t)[blocks count];
    appendBE32(idx, numBlocks);
    appendBE32(idx, 0); appendBE32(idx, 0); // block 0
    for (uint32_t i = 1; i < numBlocks; i++) {
        NSData *b = [blocks objectAtIndex: i];
        appendBE32(idx, 32 + (uint32_t)[body length]);
        appendBE32(idx, (uint32_t)[b length]);
        [body appendData: b];
        while ([body length] % 4 != 0) {
            uint8_t z = 0;
            [body appendBytes: &z length: 1];
        }
    }
    appendBE32(idx, 0);
    uint8_t freeList[16] = { 0 };
    [idx appendBytes: freeList length: 16];

    NSMutableData *vars = [NSMutableData data];
    appendBE32(vars, 3);
    struct { const char *name; uint32_t blk; } vlist[3] = {
        { "FACETKEYS", facetsBlock },
        { "KEYFORMAT", kfBlock },
        { "RENDITIONS", rendsBlock },
    };
    for (int i = 0; i < 3; i++) {
        appendBE32(vars, vlist[i].blk);
        uint8_t nl = (uint8_t)strlen(vlist[i].name);
        [vars appendBytes: &nl length: 1];
        [vars appendBytes: vlist[i].name length: nl];
    }

    uint32_t idxOff = 32 + (uint32_t)[body length];
    uint32_t varsOff = idxOff + (uint32_t)[idx length];
    NSMutableData *car = [NSMutableData data];
    [car appendBytes: "BOMStore" length: 8];
    appendBE32(car, 1);
    appendBE32(car, numBlocks);
    appendBE32(car, idxOff);
    appendBE32(car, (uint32_t)[idx length]);
    appendBE32(car, varsOff);
    appendBE32(car, (uint32_t)[vars length]);
    [car appendData: body];
    [car appendData: idx];
    [car appendData: vars];
    return car;
}

static NSBitmapImageRep *renderImage2x(NSImage *img) {
    if (img == nil)
        return nil;
    NSSize sz = [img size];
    NSInteger pw = MAX(1, (NSInteger)ceil(sz.width * 2.0));
    NSInteger ph = MAX(1, (NSInteger)ceil(sz.height * 2.0));
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL pixelsWide: pw pixelsHigh: ph
                       bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: pw * 4 bitsPerPixel: 32] autorelease];
    [rep setSize: NSMakeSize(pw, ph)];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [img drawInRect: NSMakeRect(0, 0, pw, ph) fromRect: NSZeroRect
          operation: NSCompositeSourceOver fraction: 1.0];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static void scanAlpha(NSBitmapImageRep *rep, int *nzOut, int *maxAOut) {
    int nz = 0, maxA = 0;
    const unsigned char *d = [rep bitmapData];
    NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh], bpr = [rep bytesPerRow];
    for (NSInteger y = 0; y < ph; y++) {
        for (NSInteger x = 0; x < pw; x++) {
            int a = d[y * bpr + x * 4 + 3];
            if (a > 0) nz++;
            if (a > maxA) maxA = a;
        }
    }
    *nzOut = nz;
    *maxAOut = maxA;
}

static int alphaAt(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    return [rep bitmapData][y * [rep bytesPerRow] + x * 4 + 3];
}

static void test_main_bundle(void) {
    // 1. Compound hollow frame with fill="none" stroke="black" stroke-width="0.078"
    NSImage *frame = [NSImage imageWithSymbolName: @"frame0" variableValue: 1.0];
    CHECK(frame != nil);
    NSBitmapImageRep *fRep = renderImage2x(frame);
    CHECK(fRep != nil);
    int nz = 0, maxA = 0;
    if (fRep != nil) {
        scanAlpha(fRep, &nz, &maxA);
        CHECK(maxA > 240);
        CHECK(alphaAt(fRep, [fRep pixelsWide] / 2, [fRep pixelsHigh] / 2) == 0);
    }

    // Also via -imageWithSymbolConfiguration: at 26pt
    NSImageSymbolConfiguration *cfg26 = [NSImageSymbolConfiguration
            configurationWithPointSize: 26 weight: NSFontWeightRegular scale: NSImageSymbolScaleMedium];
    NSBitmapImageRep *f26 = renderImage2x([frame imageWithSymbolConfiguration: cfg26]);
    CHECK(f26 != nil);
    if (f26 != nil) {
        scanAlpha(f26, &nz, &maxA);
        CHECK(maxA > 240);
        CHECK(alphaAt(f26, [f26 pixelsWide] / 2, [f26 pixelsHigh] / 2) == 0);
    }

    // 2. Closed square with fill="none" stroke-width="0.52": filled solid
    NSImage *stk = [NSImage imageWithSymbolName: @"stk4" variableValue: 1.0];
    CHECK(stk != nil);
    NSBitmapImageRep *sRep = renderImage2x(stk);
    CHECK(sRep != nil);
    if (sRep != nil) {
        CHECK(alphaAt(sRep, [sRep pixelsWide] / 2, [sRep pixelsHigh] / 2) > 240);
    }

    // 3. Open line with fill="none" stroke-width="1.04": fill-only renders 0 pixels (matches macOS 26.1)
    NSImage *line = [NSImage imageWithSymbolName: @"line0" variableValue: 1.0];
    CHECK(line != nil);
    NSBitmapImageRep *lRep = renderImage2x(line);
    CHECK(lRep != nil);
    if (lRep != nil) {
        scanAlpha(lRep, &nz, &maxA);
        CHECK(nz == 0 && maxA == 0);
    }

    // 4. Invisible rect (fill="none" stroke="none"): stays invisible
    NSImage *invis = [NSImage imageWithSymbolName: @"invis" variableValue: 1.0];
    CHECK(invis != nil);
    NSBitmapImageRep *iRep = renderImage2x(invis);
    CHECK(iRep != nil);
    if (iRep != nil) {
        scanAlpha(iRep, &nz, &maxA);
        CHECK(nz == 0 && maxA == 0);
    }

    // 5. Explicitly zeroed or negative stroke-width with fill="none": stays invisible
    NSImage *zs = [NSImage imageWithSymbolName: @"zerostroke" variableValue: 1.0];
    CHECK(zs != nil);
    NSBitmapImageRep *zRep = renderImage2x(zs);
    CHECK(zRep != nil);
    if (zRep != nil) {
        scanAlpha(zRep, &nz, &maxA);
        CHECK(nz == 0 && maxA == 0);
    }

    NSImage *ns = [NSImage imageWithSymbolName: @"negsw" variableValue: 1.0];
    CHECK(ns != nil);
    NSBitmapImageRep *nRep = renderImage2x(ns);
    CHECK(nRep != nil);
    if (nRep != nil) {
        scanAlpha(nRep, &nz, &maxA);
        CHECK(nz == 0 && maxA == 0);
    }

    // 6. Omitted stroke-width defaults to 1.0 (filled), evenodd winding and stroke-opacity honored
    NSImage *dsw = [NSImage imageWithSymbolName: @"defaultsw" variableValue: 1.0];
    CHECK(dsw != nil);
    NSBitmapImageRep *dRep = renderImage2x(dsw);
    CHECK(dRep != nil);
    if (dRep != nil) {
        CHECK(alphaAt(dRep, [dRep pixelsWide] / 2, [dRep pixelsHigh] / 2) > 240);
    }

    NSImage *eo = [NSImage imageWithSymbolName: @"evenodd" variableValue: 1.0];
    CHECK(eo != nil);
    NSBitmapImageRep *eoRep = renderImage2x(eo);
    CHECK(eoRep != nil);
    if (eoRep != nil) {
        scanAlpha(eoRep, &nz, &maxA);
        CHECK(maxA > 240);
        CHECK(alphaAt(eoRep, [eoRep pixelsWide] / 2, [eoRep pixelsHigh] / 2) == 0);
    }

    NSImage *ha = [NSImage imageWithSymbolName: @"halfalpha" variableValue: 1.0];
    CHECK(ha != nil);
    NSBitmapImageRep *haRep = renderImage2x(ha);
    CHECK(haRep != nil);
    if (haRep != nil) {
        int midA = alphaAt(haRep, [haRep pixelsWide] / 2, [haRep pixelsHigh] / 2);
        CHECK(midA > 100 && midA < 155);
    }

    // 7. Normal filled symbol still renders solid
    NSImage *solid = [NSImage imageWithSymbolName: @"solid" variableValue: 1.0];
    CHECK(solid != nil);
    NSBitmapImageRep *soRep = renderImage2x(solid);
    CHECK(soRep != nil);
    if (soRep != nil) {
        CHECK(alphaAt(soRep, [soRep pixelsWide] / 2, [soRep pixelsHigh] / 2) > 240);
    }

    // 8. Non-symbol SVG image rendition still strokes (hollow interior, solid border)
    NSImage *plain = [NSImage imageNamed: @"plain_stroked"];
    CHECK(plain != nil);
    NSBitmapImageRep *pRep = renderImage2x(plain);
    CHECK(pRep != nil);
    if (pRep != nil) {
        CHECK(alphaAt(pRep, [pRep pixelsWide] / 2, [pRep pixelsHigh] / 2) == 0);
        // x=2pt -> px=4..5 on 40x40 @2x
        CHECK(alphaAt(pRep, 4, [pRep pixelsHigh] / 2) > 200);
    }
}

static void run_in_application(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"SVGSymbolFill-%d.app", getpid()]];
    NSString *macos = [dir stringByAppendingPathComponent: @"Contents/MacOS"];
    NSString *res = [dir stringByAppendingPathComponent: @"Contents/Resources"];
    [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: res withIntermediateDirectories: YES attributes: nil error: NULL];
    [buildTestCatalog() writeToFile: [res stringByAppendingPathComponent: @"Assets.car"] atomically: YES];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.svgsymbolfill", @"CFBundleIdentifier", @"SVGSymbolFill", @"CFBundleName",
            @"SVGSymbolFill", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    NSString *executable = [macos stringByAppendingPathComponent: @"SVGSymbolFill"];
    [fm copyItemAtPath: [[NSBundle mainBundle] executablePath] toPath: executable error: NULL];

    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath: executable];
    [task setArguments: [NSArray arrayWithObject: @"--main-bundle"]];
    [task setStandardError: pipe];
    [task launch];
    NSData *report = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        fwrite([report bytes], 1, [report length], stderr);
        fprintf(stderr, "FAIL: app exited with status %d\n", [task terminationStatus]);
        failures++;
    }
    [fm removeItemAtPath: dir error: NULL];
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    if (argc > 1 && strcmp(argv[1], "--main-bundle") == 0) {
        test_main_bundle();
        [pool release];
        return failures != 0;
    }
    run_in_application();
    [pool release];
    if (failures == 0)
        puts("PASS appkit-svg-symbol-fill");
    return failures != 0;
}
