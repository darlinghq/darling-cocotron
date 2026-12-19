// Copyright (C) 2026 Darling Developers
//
// Verify NSDataAsset loads named data assets (payload and UTI) from a bundle's
// compiled Assets.car, supports NSCopying, and rejects invalid/flagged/wrapped renditions.
// Build: clang -framework AppKit appkit-nsdataasset.m (no ARC)
#import <AppKit/AppKit.h>
#import <AppKit/NSDataAsset.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fputc('\n', stderr); \
        failures++; \
    } \
} while (0)

static void appendBE16(NSMutableData *d, uint16_t v) { uint8_t b[2] = { (uint8_t)(v >> 8), (uint8_t)v }; [d appendBytes: b length: 2]; }
static void appendBE32(NSMutableData *d, uint32_t v) { uint8_t b[4] = { (uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v }; [d appendBytes: b length: 4]; }
static void appendLE16(NSMutableData *d, uint16_t v) { uint8_t b[2] = { (uint8_t)v, (uint8_t)(v >> 8) }; [d appendBytes: b length: 2]; }
static void appendLE32(NSMutableData *d, uint32_t v) { uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24) }; [d appendBytes: b length: 4]; }

static void writeLE16(uint8_t *dst, uint16_t v) {
    dst[0] = (uint8_t)v;
    dst[1] = (uint8_t)(v >> 8);
}

static void writeLE32(uint8_t *dst, uint32_t v) {
    dst[0] = (uint8_t)v;
    dst[1] = (uint8_t)(v >> 8);
    dst[2] = (uint8_t)(v >> 16);
    dst[3] = (uint8_t)(v >> 24);
}

static NSData *makeRendition(const void *payload, size_t payloadLen, const void *utiBytes, size_t utiLen,
                             const char *magic, uint32_t flags, uint32_t pf, uint16_t layout, uint32_t tlvOverride) {
    NSMutableData *tlv = [NSMutableData data];
    if (utiBytes != NULL) {
        // The type identifier entry as actool writes it: tag, entry length, then the length of the string, a reserved
        // word and the string itself (checked against a catalog compiled on macOS 10.14.4 and 26.7.3).
        appendLE32(tlv, 1005); // TLVUTI
        appendLE32(tlv, (uint32_t)(8 + utiLen));
        appendLE32(tlv, (uint32_t)utiLen);
        appendLE32(tlv, 0);
        [tlv appendBytes: utiBytes length: utiLen];
    }

    NSMutableData *raw = [NSMutableData data];
    [raw appendBytes: magic length: 4];
    appendLE32(raw, flags);
    appendLE32(raw, (uint32_t)payloadLen);
    if (payloadLen > 0)
        [raw appendBytes: payload length: payloadLen];

    NSMutableData *r = [NSMutableData dataWithLength: 184];
    uint8_t *h = (uint8_t *)[r mutableBytes];
    memcpy(h, "ISTC", 4);
    writeLE32(h + 20, 100);
    writeLE32(h + 24, pf);
    writeLE16(h + 36, layout);
    writeLE32(h + 168, tlvOverride != 0 ? tlvOverride : (uint32_t)[tlv length]);
    if (tlvOverride == 0xFFFFFF70u) {
        // 184 + 0xFFFFFF70 wraps to offset 40 on 32-bit size_t; place a valid DWAR header there
        // so an unpatched renditionData() succeeds and fails the nil check.
        memcpy(h + 40, "DWAR", 4);
        writeLE32(h + 44, 0);
        writeLE32(h + 48, 4);
        memcpy(h + 52, "WRAP", 4);
    }

    [r appendData: tlv];
    [r appendData: raw];
    return r;
}

static NSData *buildTestCar(void) {
    NSMutableArray<NSData *> *blocks = [NSMutableArray arrayWithObject: [NSData data]];
    NSInteger (^addBlock)(NSData *) = ^NSInteger(NSData *d) {
        [blocks addObject: d];
        return (NSInteger)[blocks count] - 1;
    };

    NSMutableData *kf = [NSMutableData data];
    [kf appendBytes: "tmfk" length: 4];
    appendLE32(kf, 1); appendLE32(kf, 2); appendLE32(kf, 12); appendLE32(kf, 17);
    NSInteger kfBlock = addBlock(kf);

    const char *text = "hello data asset";
    const uint8_t blob[] = { 0x00, 0x01, 0x02, 0x03 };
    const uint8_t badUtf8[] = { 0xff, 0xfe, 0x00 };
    const char nonul[] = "public.json";

    struct { const char *name; uint16_t ident; NSData *rendition; } cases[] = {
        { "greeting",   1, makeRendition(text, strlen(text), "public.utf8-plain-text", 23, "DWAR", 0, 0x44415441, 1000, 0) },
        { "rawblob",    2, makeRendition(blob, sizeof(blob), NULL, 0, "DWAR", 0, 0x44415441, 1000, 0) },
        { "empty",      3, makeRendition(NULL, 0, "public.data", 12, "DWAR", 0, 0x44415441, 1000, 0) },
        { "badutf8",    4, makeRendition(blob, sizeof(blob), badUtf8, sizeof(badUtf8), "DWAR", 0, 0x44415441, 1000, 0) },
        { "nonuluti",   5, makeRendition(blob, sizeof(blob), nonul, sizeof(nonul) - 1, "DWAR", 0, 0x44415441, 1000, 0) },
        { "flagged",    6, makeRendition(blob, sizeof(blob), NULL, 0, "DWAR", 1, 0x44415441, 1000, 0) },
        { "baddwar",    7, makeRendition(blob, sizeof(blob), NULL, 0, "NOPE", 0, 0x44415441, 1000, 0) },
        { "wraparound", 8, makeRendition(blob, sizeof(blob), NULL, 0, "DWAR", 0, 0x44415441, 1000, 0xFFFFFF70u) },
        { "nondata",    9, makeRendition(blob, sizeof(blob), NULL, 0, "DWAR", 0, 0x41524742, 12, 0) },
    };
    size_t count = sizeof(cases) / sizeof(cases[0]);

    NSMutableData *facetLeaf = [NSMutableData data];
    appendBE16(facetLeaf, 1); appendBE16(facetLeaf, (uint16_t)count);
    appendBE32(facetLeaf, 0); appendBE32(facetLeaf, 0);
    NSMutableData *rendLeaf = [NSMutableData data];
    appendBE16(rendLeaf, 1); appendBE16(rendLeaf, (uint16_t)count);
    appendBE32(rendLeaf, 0); appendBE32(rendLeaf, 0);

    for (size_t i = 0; i < count; i++) {
        NSMutableData *fk = [NSMutableData data];
        appendLE16(fk, 0); appendLE16(fk, 0);
        appendLE16(fk, 1); appendLE16(fk, 17); appendLE16(fk, cases[i].ident);
        appendBE32(facetLeaf, (uint32_t)addBlock(fk));
        appendBE32(facetLeaf, (uint32_t)addBlock([NSData dataWithBytes: cases[i].name length: strlen(cases[i].name)]));

        NSMutableData *rk = [NSMutableData data];
        appendLE16(rk, 1); appendLE16(rk, cases[i].ident);
        appendBE32(rendLeaf, (uint32_t)addBlock(cases[i].rendition));
        appendBE32(rendLeaf, (uint32_t)addBlock(rk));
    }

    NSInteger facetLeafBlock = addBlock(facetLeaf);
    NSMutableData *facetTree = [NSMutableData data];
    [facetTree appendBytes: "tree" length: 4];
    appendBE32(facetTree, 1); appendBE32(facetTree, (uint32_t)facetLeafBlock);
    appendBE32(facetTree, 4096); appendBE32(facetTree, (uint32_t)count); appendBE32(facetTree, 0);
    NSInteger facetTreeBlock = addBlock(facetTree);

    NSInteger rendLeafBlock = addBlock(rendLeaf);
    NSMutableData *rendTree = [NSMutableData data];
    [rendTree appendBytes: "tree" length: 4];
    appendBE32(rendTree, 1); appendBE32(rendTree, (uint32_t)rendLeafBlock);
    appendBE32(rendTree, 4096); appendBE32(rendTree, (uint32_t)count); appendBE32(rendTree, 0);
    NSInteger rendTreeBlock = addBlock(rendTree);

    const size_t headerSize = 512;
    NSMutableData *payload = [NSMutableData data];
    NSMutableArray<NSNumber *> *offsets = [NSMutableArray array];
    for (NSData *b in blocks) {
        [offsets addObject: [NSNumber numberWithUnsignedInteger: headerSize + [payload length]]];
        [payload appendData: b];
    }

    NSMutableData *indexData = [NSMutableData data];
    appendBE32(indexData, (uint32_t)[blocks count]);
    for (NSUInteger i = 0; i < [blocks count]; i++) {
        NSUInteger len = [[blocks objectAtIndex: i] length];
        appendBE32(indexData, len > 0 ? [[offsets objectAtIndex: i] unsignedIntValue] : 0);
        appendBE32(indexData, (uint32_t)len);
    }
    appendBE32(indexData, 0);

    uint32_t indexOffset = (uint32_t)(headerSize + [payload length]);
    uint32_t indexLength = (uint32_t)[indexData length];
    uint32_t varsOffset = indexOffset + indexLength;

    NSMutableData *varsData = [NSMutableData data];
    appendBE32(varsData, 3);
    struct { const char *name; NSInteger block; } vars[] = {
        { "FACETKEYS", facetTreeBlock },
        { "KEYFORMAT", kfBlock },
        { "RENDITIONS", rendTreeBlock },
    };
    for (int i = 0; i < 3; i++) {
        uint8_t nlen = (uint8_t)strlen(vars[i].name);
        appendBE32(varsData, (uint32_t)vars[i].block);
        [varsData appendBytes: &nlen length: 1];
        [varsData appendBytes: vars[i].name length: nlen];
    }

    NSMutableData *header = [NSMutableData dataWithLength: headerSize];
    uint8_t *hdr = (uint8_t *)[header mutableBytes];
    memcpy(hdr, "BOMStore", 8);
    uint32_t fields[5] = { 1, (uint32_t)[blocks count] - 1, indexOffset, indexLength, varsOffset };
    for (int i = 0; i < 5; i++) {
        uint32_t v = fields[i];
        hdr[8 + 4 * i + 0] = (uint8_t)(v >> 24);
        hdr[8 + 4 * i + 1] = (uint8_t)(v >> 16);
        hdr[8 + 4 * i + 2] = (uint8_t)(v >> 8);
        hdr[8 + 4 * i + 3] = (uint8_t)v;
    }

    NSMutableData *car = [NSMutableData data];
    [car appendData: header];
    [car appendData: payload];
    [car appendData: indexData];
    [car appendData: varsData];
    return car;
}

int main(void) {
    @autoreleasepool {
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"DataAssetFixture-%d.bundle", getpid()]];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"]
            withIntermediateDirectories: YES attributes: nil error: NULL];
        NSDictionary *info = @{
            @"CFBundleIdentifier": @"org.darlinghq.test.dataasset",
            @"CFBundleName": @"DataAssetFixture",
            @"CFBundlePackageType": @"BNDL",
        };
        [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: NO];
        [buildTestCar() writeToFile: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] atomically: NO];

        NSBundle *bundle = [NSBundle bundleWithPath: dir];
        CHECK(bundle != nil, "bundle created");

        NSDataAsset *greeting = [[NSDataAsset alloc] initWithName: @"greeting" bundle: bundle];
        CHECK(greeting != nil, "greeting asset loaded");
        CHECK([[greeting name] isEqualToString: @"greeting"], "greeting name");
        CHECK([[greeting typeIdentifier] isEqualToString: @"public.utf8-plain-text"],
              "greeting typeIdentifier %s", [[greeting typeIdentifier] UTF8String]);
        NSData *expectedGreeting = [NSData dataWithBytes: "hello data asset" length: 16];
        CHECK([[greeting data] isEqualToData: expectedGreeting], "greeting data");

        NSDataAsset *copy = [greeting copy];
        CHECK(copy != nil && [[copy name] isEqualToString: @"greeting"] &&
              [[copy data] isEqualToData: expectedGreeting] &&
              [[copy typeIdentifier] isEqualToString: @"public.utf8-plain-text"],
              "copy preserves name, data, and typeIdentifier");
        [copy release];
        [greeting release];

        NSDataAsset *rawblob = [[NSDataAsset alloc] initWithName: @"rawblob" bundle: bundle];
        CHECK(rawblob != nil && [[rawblob typeIdentifier] isEqualToString: @"public.data"], "rawblob default UTI");
        const uint8_t blob[] = { 0x00, 0x01, 0x02, 0x03 };
        CHECK([[rawblob data] isEqualToData: [NSData dataWithBytes: blob length: sizeof(blob)]], "rawblob data");
        [rawblob release];

        NSDataAsset *empty = [[NSDataAsset alloc] initWithName: @"empty" bundle: bundle];
        CHECK(empty != nil && [[empty data] length] == 0, "zero-length DWAR payload");
        [empty release];

        NSDataAsset *badutf8 = [[NSDataAsset alloc] initWithName: @"badutf8" bundle: bundle];
        CHECK(badutf8 != nil && [[badutf8 typeIdentifier] isEqualToString: @"public.data"], "invalid UTF-8 TLVUTI fallback");
        [badutf8 release];

        NSDataAsset *nonul = [[NSDataAsset alloc] initWithName: @"nonuluti" bundle: bundle];
        CHECK(nonul != nil && [[nonul typeIdentifier] isEqualToString: @"public.json"], "non-NUL-terminated TLVUTI");
        [nonul release];

        CHECK([[NSDataAsset alloc] initWithName: @"flagged" bundle: bundle] == nil, "non-zero DWAR flags rejected");
        CHECK([[NSDataAsset alloc] initWithName: @"baddwar" bundle: bundle] == nil, "malformed DWAR rejected");
        CHECK([[NSDataAsset alloc] initWithName: @"wraparound" bundle: bundle] == nil, "wraparound tlvLen rejected");
        CHECK([[NSDataAsset alloc] initWithName: @"nondata" bundle: bundle] == nil, "non-DATA rendition excluded");
        CHECK([[NSDataAsset alloc] initWithName: @"missing" bundle: bundle] == nil, "missing asset returns nil");
        CHECK([[NSDataAsset alloc] initWithName: @"" bundle: bundle] == nil, "empty name returns nil");
        // macOS 10.14.4 and 26.7.3: a nil name raises NSInternalInconsistencyException, -init raises NSInvalidArgumentException.
        NSDataAssetName nilName = nil;
        BOOL nilNameRaised = NO, initRaised = NO;
        @try {
            [[NSDataAsset alloc] initWithName: nilName bundle: bundle];
        } @catch (NSException *e) {
            nilNameRaised = [[e name] isEqualToString: NSInternalInconsistencyException];
        }
        CHECK(nilNameRaised, "nil name raises NSInternalInconsistencyException");
        @try {
            [[NSDataAsset alloc] performSelector: @selector(init)];
        } @catch (NSException *e) {
            initRaised = [[e name] isEqualToString: NSInvalidArgumentException];
        }
        CHECK(initRaised, "bare init raises NSInvalidArgumentException");
        CHECK([[NSDataAsset alloc] initWithName: @"greeting"] == nil, "missing from mainBundle returns nil");

        [fm removeItemAtPath: dir error: NULL];
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
