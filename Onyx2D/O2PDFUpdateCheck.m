// Plain C, so that a test builds it on the host.
#import <Onyx2D/O2PDFUpdateCheck.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const unsigned char *bytes;
    size_t length;
    size_t at;
} Reader;

static int take(Reader *r, const char *text) {
    size_t n = strlen(text);
    if (r->at > r->length || r->length - r->at < n || memcmp(r->bytes + r->at, text, n) != 0)
        return 0;
    r->at += n;
    return 1;
}

static int isHex(unsigned char c) {
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F');
}

// Digits only, and few enough of them that the value does not overflow.
static int takeInteger(Reader *r, unsigned long long *value) {
    size_t start = r->at;
    *value = 0;
    while (r->at < r->length && r->bytes[r->at] >= '0' && r->bytes[r->at] <= '9') {
        *value = *value * 10 + (r->bytes[r->at++] - '0');
        if (r->at - start > 18)
            return 0;
    }
    return r->at > start;
}

static int takeName(Reader *r) {
    if (!take(r, "/"))
        return 0;
    while (r->at < r->length) {
        unsigned char c = r->bytes[r->at];
        if (c <= 0x20 || c > 0x7E || strchr("()<>[]{}/%", c) != NULL)
            break;
        r->at++;
        if (c == '#') {
            if (r->length - r->at < 2 || !isHex(r->bytes[r->at]) || !isHex(r->bytes[r->at + 1]))
                return 0;
            r->at += 2;
        }
    }
    return 1;
}

// One value, its tokens separated by single spaces.
static int takeValue(Reader *r, int depth) {
    unsigned long long integer;

    if (depth > 100)
        return 0;
    if (take(r, "<< ")) {
        while (!take(r, ">>"))
            if (!takeName(r) || !take(r, " ") || !takeValue(r, depth + 1) || !take(r, " "))
                return 0;
        return 1;
    }
    if (take(r, "<")) {
        size_t start = r->at;
        while (r->at < r->length && isHex(r->bytes[r->at]))
            r->at++;
        return (r->at - start) % 2 == 0 && take(r, ">");
    }
    if (take(r, "[ ")) {
        while (!take(r, "]"))
            if (!takeValue(r, depth + 1) || !take(r, " "))
                return 0;
        return 1;
    }
    if (r->at < r->length && r->bytes[r->at] == '/')
        return takeName(r);
    if (take(r, "true") || take(r, "false") || take(r, "null"))
        return 1;
    if (take(r, "-"))
        return takeInteger(r, &integer) && (!take(r, ".") || takeInteger(r, &integer));
    if (!takeInteger(r, &integer))
        return 0;
    if (take(r, "."))
        return takeInteger(r, &integer);

    Reader reference = *r;
    if (take(&reference, " ") && takeInteger(&reference, &integer) && take(&reference, " R"))
        *r = reference;
    return 1;
}

// How often the dictionary at `dictionary`, already read by takeValue, has the key; *value reads the last one.
static int member(const Reader *dictionary, const char *key, Reader *value) {
    Reader r = *dictionary;
    size_t n = strlen(key);
    int found = 0;

    if (!take(&r, "<< "))
        return 0;
    while (!take(&r, ">>")) {
        size_t name = r.at + 1;
        if (!takeName(&r))
            return 0;
        int match = r.at - name == n && memcmp(r.bytes + name, key, n) == 0;
        if (!take(&r, " "))
            return 0;
        if (match) {
            found++;
            *value = r;
        }
        if (!takeValue(&r, 0) || !take(&r, " "))
            return 0;
    }
    return found;
}

static int integerMember(const Reader *dictionary, const char *key, unsigned long long *integer) {
    Reader value;
    return member(dictionary, key, &value) == 1 && takeInteger(&value, integer) && take(&value, " ");
}

static int textMember(const Reader *dictionary, const char *key, const char *text) {
    Reader value;
    return member(dictionary, key, &value) == 1 && take(&value, text) && take(&value, " ");
}

// "N G obj\n", a value, its stream if it has one, "endobj\n".
static int takeObject(Reader *r, unsigned long long *number, unsigned long long *generation, Reader *dictionary,
                      size_t *data, unsigned long long *dataLength) {
    if (!takeInteger(r, number) || !take(r, " ") || !takeInteger(r, generation) || !take(r, " obj\n"))
        return 0;
    *dictionary = *r;
    *data = 0;
    if (!takeValue(r, 0))
        return 0;
    if (take(r, "\nstream\n")) {
        if (!integerMember(dictionary, "Length", dataLength) || *dataLength > r->length - r->at)
            return 0;
        *data = r->at;
        r->at += *dataLength;
        if (!take(r, "\nendstream"))
            return 0;
    }
    return take(r, "\nendobj\n");
}

static void skipSpace(Reader *r) {
    while (r->at < r->length && memchr("\0\t\n\f\r ", r->bytes[r->at], 6) != NULL)
        r->at++;
}

// Where the base's last startxref leads, past the white space there; 0 when it has none.
static unsigned long long lastSection(const unsigned char *base, size_t length) {
    for (size_t at = length; at >= 9; at--)
        if (memcmp(base + at - 9, "startxref", 9) == 0) {
            Reader r = {base, length, at};
            unsigned long long offset;
            skipSpace(&r);
            if (!takeInteger(&r, &offset) || offset >= length)
                return 0;
            r.at = offset;
            skipSpace(&r);
            return r.at;
        }
    return 0;
}

// Whether the base has "xref" or "N G obj" exactly at the offset.
static int isSection(const unsigned char *base, size_t length, unsigned long long offset) {
    Reader r = {base, length, offset};
    unsigned long long integer;
    int i;

    if (offset >= length)
        return 0;
    if (take(&r, "xref"))
        return 1;
    for (i = 0; i < 2; i++) {
        if (!takeInteger(&r, &integer))
            return 0;
        size_t space = r.at;
        skipSpace(&r);
        if (r.at == space)
            return 0;
    }
    return take(&r, "obj");
}

typedef struct {
    unsigned long long offset, generation;
} Object;

// The entries list the numbers, then for a cross-reference stream the stream itself, each at its object.
static const char *checkSections(Reader r, size_t start, size_t end, const unsigned char *base, size_t baseLength,
                                 const long *numbers, size_t count, Object *objects) {
    Reader trailer, value;
    unsigned long long number, generation, size, previous, length, first, run, highest = 0;
    size_t i = 0, data = 0;

    r.at = start;
    while (r.at < end) {
        objects[i].offset = r.at;
        if (i == count || !takeObject(&r, &number, &objects[i].generation, &value, &data, &length))
            return "an object is not spelled as written, or there are more than asked for";
        if (numbers[i] <= 0 || (unsigned long long) numbers[i] != number || number <= highest)
            return "an object has another number than asked for";
        highest = number;
        i++;
    }
    if (i != count || r.at != end)
        return "an object is missing, or runs into the cross-reference section";

    if (take(&r, "xref\n")) {
        i = 0;
        while (!take(&r, "trailer\n")) {
            if (!takeInteger(&r, &first) || !take(&r, " ") || !takeInteger(&r, &run) || !take(&r, "\n") || run == 0)
                return "bad subsection header";
            for (; run > 0; run--, first++, i++) {
                Reader entry = r;
                unsigned long long offset;
                if (i == count || first != (unsigned long long) numbers[i])
                    return "an entry that was not asked for";
                if (!takeInteger(&entry, &offset) || entry.at != r.at + 10 || !take(&entry, " ") ||
                    !takeInteger(&entry, &generation) || entry.at != r.at + 16 || !take(&entry, " n\r\n"))
                    return "an entry is not 20 bytes of the classic form";
                if (offset != objects[i].offset || generation != objects[i].generation)
                    return "an entry does not point at its object";
                r = entry;
            }
        }
        if (i != count)
            return "an entry is missing";
        trailer = r;
        if (!takeValue(&r, 0) || !take(&r, "\n"))
            return "bad trailer dictionary";
    } else {
        if (!takeObject(&r, &number, &generation, &trailer, &data, &length) || data == 0 || generation != 0 ||
            number <= highest)
            return "neither xref nor a cross-reference stream at startxref";
        highest = number;
        if (!textMember(&trailer, "Type", "/XRef") || !textMember(&trailer, "W", "[ 1 4 2 ]") ||
            member(&trailer, "Filter", &value) != 0 || member(&trailer, "Index", &value) != 1 || !take(&value, "[ "))
            return "bad cross-reference stream dictionary";

        const unsigned char *entry = r.bytes + data, *entries = entry + length;
        i = 0;
        while (!take(&value, "]")) {
            if (!takeInteger(&value, &first) || !take(&value, " ") || !takeInteger(&value, &run) ||
                !take(&value, " ") || run == 0)
                return "bad Index";
            for (; run > 0; run--, first++, i++, entry += 7) {
                if (i > count || entries - entry < 7 ||
                    first != (i < count ? (unsigned long long) numbers[i] : number))
                    return "an entry that was not asked for";
                unsigned long long offset = (unsigned long long) entry[1] << 24 | entry[2] << 16 | entry[3] << 8 |
                                            entry[4];
                if (entry[0] != 1 || offset != (i < count ? objects[i].offset : end) ||
                    (unsigned) (entry[5] << 8 | entry[6]) != (i < count ? objects[i].generation : 0))
                    return "an entry does not point at its object";
            }
        }
        if (i != count + 1 || entry != entries)
            return "an entry is missing, or the stream is longer than Index says";
    }

    if (r.at != r.length)
        return "bytes between the section and startxref";
    if (!integerMember(&trailer, "Size", &size) || size <= highest)
        return "Size does not cover the object numbers";
    if (!integerMember(&trailer, "Prev", &previous) || previous != lastSection(base, baseLength) ||
        !isSection(base, baseLength, previous))
        return "Prev does not point at the last section of the base";
    if (member(&trailer, "Root", &value) != 1)
        return "not one Root in the trailer";
    if (member(&trailer, "Encrypt", &value) != 0)
        return "Encrypt in the trailer";
    if (member(&trailer, "XRefStm", &value) != 0)
        return "XRefStm in the trailer";
    return NULL;
}

const char *O2PDFUpdateCheckBytes(const unsigned char *output, size_t outputLength, const unsigned char *base,
                                  size_t baseLength, const long *numbers, size_t count) {
    unsigned long long start;
    size_t appended, tail;

    if (baseLength == 0 || outputLength <= baseLength || memcmp(output, base, baseLength) != 0)
        return "the base is not a prefix";
    appended = baseLength;
    // The first object must not join the last line of the base, which may be the %%EOF comment.
    if (base[baseLength - 1] != '\n' && base[baseLength - 1] != '\r') {
        if (output[appended++] != '\n')
            return "no end of line after the base";
    }

    if (outputLength - appended < 7 || memcmp(output + outputLength - 7, "\n%%EOF\n", 7) != 0)
        return "the file does not end with %%EOF";
    for (tail = outputLength - 7; tail > appended && output[tail - 1] >= '0' && output[tail - 1] <= '9'; tail--)
        ;
    Reader r = {output, outputLength - 7, tail};
    if (tail - appended < 10 || memcmp(output + tail - 10, "startxref\n", 10) != 0 || !takeInteger(&r, &start) ||
        r.at != r.length)
        return "no startxref before %%EOF";
    if (start < appended || start >= tail - 10 || (output[start - 1] != '\n' && output[start - 1] != '\r'))
        return "startxref does not point into the update";

    // The section ends where the startxref line begins.
    r.length = tail - 10;
    Object *objects = malloc((count + 1) * sizeof(Object));
    if (objects == NULL)
        return "no memory";
    const char *wrong = checkSections(r, appended, start, base, baseLength, numbers, count, objects);
    free(objects);
    return wrong;
}
