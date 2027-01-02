// The strict check of Onyx2D's PDF update, built on the host from the framework's source:
//   clang -x c -g -fsanitize=address,undefined -I Onyx2D/include tests/onyx2d-pdf-update-check.c -o /tmp/check && /tmp/check
// It accepts a well formed update, classic and with a cross-reference stream, and refuses every damaged copy below.
#include "../Onyx2D/O2PDFUpdateCheck.m"
#include <stdio.h>

static int failures;

// The base ends without an end of line after %%EOF. It has an object at 12 and "xref" at 32, which its startxref
// means by the end of line before it.
static const char base[] = "%PDF-1.4\n%a\n1 0 obj\nnull\nendobj\nxref\n0 1\n0000000000 65535 f \ntrailer\n"
                           "<</Size 5>>\nstartxref\n31\n%%EOF";
// The writer is asked for the first two; `asked` is more where an object has to be missed.
static const long numbers[] = {2, 4, 9};
static size_t asked = 2;

static char output[2048];
static size_t length;

// The damage asked for: the first `from` written after the base is written as `to`, and the offsets follow from that.
static const char *from, *to;

static void append(const void *bytes, size_t count) {
    size_t n = from != NULL && length > 0 ? strlen(from) : 0;
    for (size_t i = 0; n > 0 && i + n <= count; i++)
        if (memcmp((const char *) bytes + i, from, n) == 0) {
            from = NULL;
            append(bytes, i);
            append(to, strlen(to));
            append((const char *) bytes + i + n, count - i - n);
            return;
        }
    memcpy(output + length, bytes, count);
    length += count;
}

#define APPEND(...) (append(text, snprintf(text, sizeof(text), __VA_ARGS__)))

static void build(int stream) {
    size_t first, second, section;
    char text[256];

    length = 0;
    append(base, sizeof(base) - 1);
    APPEND("\n");
    first = length;
    APPEND("2 0 obj\n<< /A [ 1 0 R 2 -3.5 true null <0AFF> << /B#20 /C >> [ ] ] >>\nendobj\n");
    second = length;
    static const char object[] = "4 3 obj\n<< /Length 5 >>\nstream\nab\0cd\nendstream\nendobj\n";
    append(object, sizeof(object) - 1);
    section = length;
    if (stream) {
        unsigned char entries[21] = {0};
        size_t offsets[3] = {first, second, section};
        for (int i = 0; i < 3; i++) {
            entries[i * 7] = 1;
            entries[i * 7 + 3] = offsets[i] >> 8;
            entries[i * 7 + 4] = offsets[i];
            entries[i * 7 + 6] = i == 1 ? 3 : 0;
        }
        APPEND("5 0 obj\n<< /Index [ 2 1 4 2 ] /Length 21 /Type /XRef /W [ 1 4 2 ] /Root 1 0 R /Prev 32 /Size 6 >>\nstream\n");
        append(entries, sizeof(entries));
        APPEND("\nendstream\nendobj\n");
    } else {
        APPEND("xref\n2 1\n%010zu 00000 n\r\n4 1\n%010zu 00003 n\r\n", first, second);
        APPEND("trailer\n<< /Root 1 0 R /Prev 32 /Size 5 >>\n");
    }
    APPEND("startxref\n%zu\n%%%%EOF\n", section);
}

static const char *run(void) {
    // Copies of exactly the right size, so that a read past the end is seen.
    unsigned char *copy = malloc(length);
    memcpy(copy, output, length);
    const char *wrong = O2PDFUpdateCheckBytes(copy, length, (const unsigned char *) base, sizeof(base) - 1, numbers, asked);
    free(copy);
    return wrong;
}

// `reason` is a part of the refusal expected, NULL for an output that has to pass.
static void expect(const char *name, const char *reason) {
    const char *wrong = run();
    int ok = reason == NULL ? wrong == NULL : wrong != NULL && strstr(wrong, reason) != NULL;
    printf("%s %s: %s\n", ok ? "ok  " : "FAIL", name, wrong == NULL ? "accepted" : wrong);
    failures += !ok;
}

// The first `text` after the base; strstr would stop at the NUL bytes of a stream.
static char *find(const char *text) {
    char *at = output + sizeof(base) - 1;
    size_t n = strlen(text);
    while (memcmp(at, text, n) != 0)
        if (++at + n > output + length) {
            printf("FAIL no \"%s\" to damage\n", text);
            exit(1);
        }
    return at;
}

static void damaged(int stream, const char *name, const char *written, const char *instead, const char *reason) {
    from = written;
    to = instead;
    build(stream);
    if (from != NULL) {
        printf("FAIL %s: nothing to damage\n", name);
        failures++;
        from = NULL;
        return;
    }
    expect(name, reason);
}

// Drops `count` bytes of the section, which nothing points behind.
static void cut(const char *name, const char *text, size_t count, const char *reason) {
    build(0);
    char *at = find(text);
    memmove(at, at + count, output + length - (at + count));
    length -= count;
    expect(name, reason);
}

// The number after `before` made one smaller, so that it means the end of line in front of its target.
static void shifted(const char *name, const char *before, const char *reason) {
    build(0);
    char *at = find(before) + strlen(before);
    int width = strspn(at, "0123456789");
    char number[32];
    snprintf(number, sizeof(number), "%0*ld", width, strtol(at, NULL, 10) - 1);
    memcpy(at, number, strlen(number));
    expect(name, reason);
}

int main(void) {
    for (int stream = 0; stream < 2; stream++) {
        const char *kind = stream ? "stream" : "classic";
        printf("-- %s\n", kind);
        build(stream);
        expect("well formed", NULL);
        size_t whole = length;
        int accepted = 0;
        // No cut copy passes, and no changed byte makes the check read out of bounds.
        for (size_t n = 0; n < whole; n++) {
            build(stream);
            length = n;
            accepted += run() == NULL;
        }
        for (size_t at = sizeof(base) - 1; at < whole; at++)
            for (int value = 0; value < 256; value++) {
                build(stream);
                output[at] = value;
                run();
            }
        printf("%s truncations accepted: %d\n", accepted == 0 ? "ok  " : "FAIL", accepted);
        failures += accepted != 0;

        damaged(stream, "no end of line after the base", "\n", "", "no end of line after the base");
        damaged(stream, "wrong /Length", "/Length 5", "/Length 4", "not spelled");
        damaged(stream, "/Length past the end", "/Length 5", "/Length 999999999999", "not spelled");
        damaged(stream, "object with another number", "4 3 obj", "3 3 obj", "another number");
        damaged(stream, "no endobj", "endobj\n", "", "not spelled");
        damaged(stream, "name not escaped", "/B#20", "/B ", "not spelled");
        damaged(stream, "/Prev off by one", "/Prev 32", "/Prev 31", "Prev");
        damaged(stream, "/Prev outside the base", "/Prev 32", "/Prev 999999", "Prev");
        damaged(stream, "/Prev at another part of the base", "/Prev 32", "/Prev 12", "Prev");
        damaged(stream, "/Prev dropped", "/Prev 32 ", "", "Prev");
        damaged(stream, "no Root", "/Root 1 0 R ", "", "Root");
        damaged(stream, "Root twice", "/Root", "/Root 1 0 R /Root", "Root");
        damaged(stream, "Encrypt added", "/Prev", "/Encrypt 1 0 R /Prev", "Encrypt");
        damaged(stream, "/Size not above the highest number", "/Size ", "/Size 4 /Was ", "Size");
        damaged(stream, "/XRefStm carried", "/Prev", "/XRefStm 32 /Prev", "XRefStm");
        damaged(stream, "no newline at the end", "%%EOF\n", "%%EOF", "does not end");
        damaged(stream, "bytes after %%EOF", "%%EOF\n", "%%EOF\n\n", "does not end");
        build(stream);
        output[3] ^= 1;
        expect("a changed byte of the base", "not a prefix");
        build(stream);
        find("4 3 obj")[2] = '0';
        expect("generation unlike the entry", "does not point at its object");
    }
    asked = 3;
    build(0);
    expect("an object left out", "object is missing");
    asked = 2;
    damaged(0, "entry for another number", "4 1\n", "5 1\n", "not asked for");
    cut("last entry left out", "4 1\n", 24, "an entry is missing");
    damaged(0, "trailer spelled otherwise", "<< /Root", "<<  /Root", "bad trailer");
    damaged(0, "bytes after the trailer", "/Size 5 >>\n", "/Size 5 >>\n\n", "between the section");
    damaged(0, "no startxref keyword", "startxref", "startxrex", "no startxref");
    damaged(1, "Index names another number", "[ 2 1 4 2 ]", "[ 3 1 4 2 ]", "not asked for");
    damaged(0, "19-byte entry", " n\r\n", " n\n", "20 bytes");
    damaged(0, "entry omitted", "4 1\n", "", "subsection");
    damaged(0, "free entry", " n\r", " f\r", "20 bytes");
    shifted("entry offset on the end of line before", "xref\n2 1\n", "does not point at its object");
    shifted("startxref one byte early", "startxref\n", "point into the update");
    damaged(1, "short cross-reference stream", "/Length 21", "/Length 14", "neither xref");
    damaged(1, "Index lists fewer entries", "[ 2 1 4 2 ]", "[ 2 1 4 1 ]", "longer than Index");
    damaged(1, "filter on the stream", "/Length 21", "/Filter /A /Length 21", "stream dictionary");
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures != 0;
}
