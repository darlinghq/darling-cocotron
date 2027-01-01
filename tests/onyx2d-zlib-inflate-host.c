// Host-side test of Onyx2D's zlib stream decoder (Onyx2D/O2zlib.m), which reads PDF FlateDecode streams and PNG
// data. Malformed input fails cleanly, truncated input gives at most the data it holds, and valid streams come back
// byte for byte. It needs no Darling:
//
//   cc -O2 -g -fsanitize=address,undefined -fno-sanitize-recover -I tests/onyx2d-zlib-host-shim -I Onyx2D/include \
//      tests/onyx2d-zlib-inflate-host.c -lz -o zlib-host && ./zlib-host
//
// Each case runs in its own process, so one crash does not hide the others.
#include "../Onyx2D/O2zlib.m"
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <zlib.h>

const char *__asan_default_options(void) {
    return "hard_rss_limit_mb=512:max_allocation_size_mb=256:allocator_may_return_null=1";
}

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "line %d: %s\n", __LINE__, #cond); exit(1); } } while (0)

static unsigned char stream[1 << 23];
static size_t bitCount;

// Deflate packs fields from the low bit up, and Huffman codes from their high bit.
static void bits(unsigned value, int n) {
    for (int i = 0; i < n; i++, bitCount++)
        stream[bitCount / 8] |= ((value >> i) & 1) << (bitCount % 8);
}
static void code(unsigned value, int n) {
    while (n-- > 0)
        bits(value >> n, 1);
}
static void begin(int type) {
    memset(stream, 0, 4096);
    stream[0] = 0x78;
    stream[1] = 0x9c;
    bitCount = 16;
    bits(1, 1); // final block
    bits(type, 2);
}
// The code length code of the dynamic cases: symbols 0-12 have 4 bits and 13-18 have 5, which is complete.
static void symbol(int s) {
    if (s < 13)
        code(s, 4);
    else
        code(26 + s - 13, 5);
}
static void dynamic(int literals, int distances) {
    static const int order[19] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
    begin(2);
    bits(literals - 257, 5);
    bits(distances - 1, 5);
    bits(15, 4);
    for (int i = 0; i < 19; i++)
        bits(order[i] < 13 ? 4 : 5, 3);
}

static void rejected(const unsigned char *in, int length) {
    int outLength = -1;
    CHECK(stbi_zlib_decode_malloc(in, length, &outLength) == NULL);
}
static void rejectedStream(void) {
    rejected(stream, (int) (bitCount + 7) / 8 + 16); // 16 zero bytes follow
}

static void repeatFirst(void) {
    dynamic(257, 1);
    symbol(16);
    bits(0, 2);
    rejectedStream();
}
static void tooManyLengths(void) {
    dynamic(288, 32);
    for (int i = 0; i < 319; i++)
        symbol(0);
    symbol(18);
    bits(127, 7); // 138 zeros with one length left, 457 in all
    rejectedStream();
}
static void oversubscribedLengthCode(void) {
    begin(2);
    bits(0, 14);
    for (int i = 0; i < 4; i++)
        bits(1, 3); // four codes of one bit
    rejectedStream();
}
static void codes(int first, int firstBits, int second, int secondBits) {
    dynamic(257, 1);
    for (int i = 0; i < 258; i++)
        symbol(i == first ? firstBits : i == second ? secondBits : 0);
    rejectedStream();
}
static void oversubscribedLiteralCode(void) {
    dynamic(257, 1);
    for (int i = 0; i < 258; i++)
        symbol(i == 0 || i == 1 || i == 256 ? 1 : 0);
    rejectedStream();
}
static void incompleteLiteralCode(void) { codes('A', 2, 256, 2); }
static void noEndOfBlockCode(void) { codes('A', 1, 'B', 1); }

// A fixed block: "A", then a match of the given length symbol and distance code.
static void match(int lengthSymbol, int distanceCode) {
    begin(1);
    code(0x30 + 'A', 8);
    if (lengthSymbol < 280)
        code(lengthSymbol - 256, 7);
    else
        code(0xc0 + lengthSymbol - 280, 8);
    code(distanceCode, 5);
    code(0, 7);
    rejectedStream();
}
static void distanceTooFar(void) { match(257, 1); }
static void distance30(void) { match(257, 30); }
static void distance31(void) { match(257, 31); }
static void length286(void) { match(286, 0); }
static void length287(void) { match(287, 0); }
static void blockType3(void) { begin(3); rejectedStream(); }

static void badHeaders(void) {
    static const unsigned char bad[][4] = {
        {0x78, 0x9d, 3, 0}, // check bits
        {0x78, 0x20, 3, 0}, // preset dictionary
        {0x79, 0x18, 3, 0}, // compression method
    };
    for (int i = 0; i < 3; i++)
        rejected(bad[i], 4);
    rejected(bad[0], 0);
    rejected(bad[0], 1);
    rejected(bad[0], -1);
    static const unsigned char storedMismatch[] = {0x78, 0x9c, 1, 1, 0, 0, 0, 'A'};
    rejected(storedMismatch, sizeof storedMismatch);
}

static unsigned long long state = 88172645463325252ULL;
static unsigned rnd(unsigned n) {
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (unsigned) ((state >> 11) % n);
}

static unsigned char plain[1 << 22];
static void fillPlain(void) {
    for (size_t i = 0; i < sizeof plain; i++)
        plain[i] = (i / 3000) % 2 ? rnd(256) : "the quick brown fox "[(i + rnd(8) / 7) % 20];
}
// A zlib stream of the first size bytes of plain, from the host zlib.
static int compressPlain(int size, int level, int strategy) {
    z_stream z = {0};
    CHECK(deflateInit2(&z, level, Z_DEFLATED, 15, 8, strategy) == Z_OK);
    z.next_in = plain;
    z.avail_in = size;
    z.next_out = stream;
    z.avail_out = sizeof stream;
    CHECK(deflate(&z, Z_FINISH) == Z_STREAM_END);
    deflateEnd(&z);
    return (int) z.total_out;
}

// Decodes a copy of exactly length bytes, so that reading past it is caught. Returns the output length, or -1.
static int decode(const unsigned char *in, int length, int size) {
    unsigned char *copy = malloc(length ? length : 1);
    memcpy(copy, in, length);
    int outLength = -1;
    unsigned char *out = stbi_zlib_decode_malloc(copy, length, &outLength);
    if (out != NULL && size >= 0) {
        CHECK(outLength <= size);
        CHECK(memcmp(out, plain, outLength) == 0);
    }
    free(out);
    free(copy);
    return out != NULL ? outLength : -1;
}

static void roundTrips(void) {
    static const int sizes[] = {0, 1, 8191, 8192, 8193, 16384, 100000, 1 << 22};
    static const int kinds[][2] = {{0, Z_DEFAULT_STRATEGY}, {1, Z_DEFAULT_STRATEGY}, {9, Z_DEFAULT_STRATEGY},
                                   {6, Z_FIXED}, {6, Z_RLE}, {6, Z_HUFFMAN_ONLY}};
    for (int k = 0; k < 6; k++)
        for (int i = 0; i < 8; i++) {
            int length = compressPlain(sizes[i], kinds[k][0], kinds[k][1]);
            CHECK(decode(stream, length, sizes[i]) == sizes[i]);
            // A wrong or missing Adler-32 trailer is tolerated.
            stream[length - 1] ^= 1;
            CHECK(decode(stream, length, sizes[i]) == sizes[i]);
            CHECK(decode(stream, length - 4, sizes[i]) == sizes[i]);
        }
}

static const int shapes[][2] = {{0, Z_DEFAULT_STRATEGY}, {9, Z_FIXED}, {9, Z_DEFAULT_STRATEGY}};
static int shape;

// Every prefix of a stored, a fixed and a dynamic stream holds no more than the data, and no less than a shorter one.
static void truncated(void) {
    int length = compressPlain(12000, shapes[shape][0], shapes[shape][1]);
    int previous = 0;
    for (int n = 0; n < length; n++) {
        int got = decode(stream, n, 12000);
        CHECK(n < 2 ? got == -1 : got >= previous);
        previous = got < 0 ? 0 : got;
    }
}

static void mutated(void) {
    static unsigned char valid[3][4096], copy[4096];
    int lengths[3];
    for (int i = 0; i < 3; i++) {
        lengths[i] = compressPlain(3500, shapes[i][0], shapes[i][1]);
        memcpy(valid[i], stream, lengths[i]);
    }
    for (int run = 0; run < 60000; run++) {
        int i = rnd(3), length = lengths[i];
        memcpy(copy, valid[i], length);
        for (int change = rnd(8); change >= 0; change--)
            copy[2 + rnd(rnd(2) ? 60 : length - 2)] ^= 1 + rnd(255);
        if (rnd(4) == 0)
            length = 2 + rnd(length - 2);
        decode(copy, length, -1);
    }
}

static int failures;
static void run(const char *name, void (*test)(void)) {
    fflush(stderr);
    pid_t child = fork();
    if (child == 0) {
        alarm(60);
        test();
        exit(0); // the leak check runs here
    }
    int status = 1;
    if (child < 0 || waitpid(child, &status, 0) != child || status != 0) {
        fprintf(stderr, "FAIL %s (status 0x%x)\n", name, status);
        failures++;
    }
}
#define RUN(test) run(#test, test)

int main(void) {
    fillPlain();
    RUN(repeatFirst);
    RUN(tooManyLengths);
    RUN(oversubscribedLengthCode);
    RUN(oversubscribedLiteralCode);
    RUN(incompleteLiteralCode);
    RUN(noEndOfBlockCode);
    RUN(distanceTooFar);
    RUN(distance30);
    RUN(distance31);
    RUN(length286);
    RUN(length287);
    RUN(blockType3);
    RUN(badHeaders);
    RUN(roundTrips);
    for (shape = 0; shape < 3; shape++)
        run(shape == 0 ? "truncated stored" : shape == 1 ? "truncated fixed" : "truncated dynamic", truncated);
    RUN(mutated);
    fprintf(stderr, "%s: %d failing cases\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
