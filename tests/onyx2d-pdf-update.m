// Incremental updates of PDF files by Onyx2D's O2PDFUpdate: the opened bytes stay a prefix, what was set is read back,
// and what cannot be written is refused. The files are our own, built below.
// CFLAGS: -F/System/Library/PrivateFrameworks -framework Onyx2D -framework Foundation
// With a folder as argument each base and update is written there, for a check with other readers:
//   cmp -n <size of base> NAME.base.pdf NAME.pdf && qpdf --check NAME.pdf && pdftotext NAME.pdf -
#import <Foundation/Foundation.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFObject_Integer.h>
#import <Onyx2D/O2PDFObject_Name.h>
#import <Onyx2D/O2PDFObject_R.h>
#import <Onyx2D/O2PDFObject_Real.h>
#import <Onyx2D/O2PDFStream.h>
#import <Onyx2D/O2PDFString.h>
#import <Onyx2D/O2PDFUpdate.h>
#import <Onyx2D/O2PDFxref.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// --- the fixtures, plain C ---

enum { kTable, kObjectStream, kHybrid };

typedef struct {
    char bytes[8192];
    size_t length;
} File;

// What object 6 lists besides its title.
static const char *informationExtra = "";

// What the catalog lists besides its pages.
static const char *catalogExtra = "";

static void put(File *file, const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    file->length += vsnprintf(file->bytes + file->length, sizeof(file->bytes) - file->length, format, arguments);
    va_end(arguments);
}

static void putEntry(File *file, int type, size_t offset, int generation) {
    unsigned char entry[7] = {type, offset >> 24, offset >> 16, offset >> 8, offset, generation >> 8, generation};
    memcpy(file->bytes + file->length, entry, sizeof(entry));
    file->length += sizeof(entry);
}

// Objects 1 catalog, 2 page tree, 3 page, 4 its text, 5 font, 6 information. Number 7 is free, number 8 an odd one with
// generation 3. With kObjectStream and kHybrid the page is in object stream 9, listed by the cross-reference stream 10.
static void build(File *file, int form, const char *trailerExtra) {
    static const char *const page = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Contents 4 0 R "
                                    "/Resources << /Font << /F 5 0 R >> >> >>";
    const char *text = "BT /F 12 Tf 20 50 Td (Fixture) Tj ET";
    size_t offsets[11] = {0}, xref, stream;

    file->length = 0;
    put(file, "%%PDF-1.5\n");
#define OBJECT(n, g, ...) (offsets[n] = file->length, put(file, "%d %d obj\n", n, g), put(file, __VA_ARGS__), \
                           put(file, "\nendobj\n"))
    OBJECT(1, 0, "<< /Type /Catalog /Pages 2 0 R /Odd 8 3 R %s>>", catalogExtra);
    OBJECT(2, 0, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    if (form == kTable)
        OBJECT(3, 0, "%s", page);
    OBJECT(4, 0, "<< /Length %zu >>\nstream\n%s\nendstream", strlen(text), text);
    OBJECT(5, 0, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>");
    OBJECT(6, 0, "<< /Title (before) %s>>", informationExtra);
    OBJECT(8, 3, "<< /A#20name#23 /B#2Fc /Half -0.5 /Flags [true false null] /Empty () >>");
    if (form != kTable) {
        OBJECT(9, 0, "<< /Type /ObjStm /N 1 /First 4 /Length %zu >>\nstream\n3 0 %s\nendstream", strlen(page) + 4, page);
        offsets[10] = stream = file->length;
        // A hybrid file's stream lists only what the table hides; otherwise it is the whole table.
        put(file, "10 0 obj\n<< /Type /XRef /W [1 4 2] /Size 11 /Root 1 0 R /Info 6 0 R %s%s/Length %d >>\nstream\n",
            trailerExtra, form == kHybrid ? "/Index [3 1] " : "", form == kHybrid ? 7 : 11 * 7);
        for (int n = form == kHybrid ? 3 : 0; n < (form == kHybrid ? 4 : 11); n++) {
            if (n == 3)
                putEntry(file, 2, 9, 0);
            else if (offsets[n] != 0)
                putEntry(file, 1, offsets[n], n == 8 ? 3 : 0);
            else
                putEntry(file, 0, 0, n == 0 ? 65535 : 1);
        }
        put(file, "\nendstream\nendobj\n");
    }
    xref = file->length;
    if (form != kObjectStream) {
        int count = form == kHybrid ? 11 : 9;
        put(file, "xref\n0 %d\n", count);
        for (int n = 0; n < count; n++)
            if (offsets[n] != 0)
                put(file, "%010zu %05d n \n", offsets[n], n == 8 ? 3 : 0);
            else
                // A hidden object is listed as free with generation 65535 (7.5.8.4).
                put(file, "0000000000 %05d f \n", n == 0 || (n == 3 && form == kHybrid) ? 65535 : 1);
        put(file, "trailer\n<< /Size %d /Root 1 0 R /Info 6 0 R %s", count, trailerExtra);
        put(file, ">>\n");
        // The usual hybrid layout: an update with an empty table that points at the stream.
        if (form == kHybrid) {
            size_t first = xref;
            put(file, "startxref\n%zu\n%%%%EOF\n", first);
            xref = file->length;
            put(file, "xref\n0 0\ntrailer\n<< /Size 11 /Root 1 0 R /Info 6 0 R /Prev %zu /XRefStm %zu >>\n", first,
                offsets[10]);
        }
    } else
        xref = offsets[10];
    put(file, "startxref\n%zu\n%%%%EOF\n", xref);
#undef OBJECT
}

// --- the tests ---

static int failures;
static const char *folder;

static void expect(const char *name, const char *what, BOOL ok) {
    if (!ok) {
        printf("FAIL %s: %s\n", name, what);
        failures++;
    }
}

static O2PDFDocument *open_(NSData *data) {
    return [[[O2PDFDocument alloc] initWithData: data] autorelease];
}

static void copyEntry(const char *key, O2PDFObject *value, void *info) {
    [(O2PDFDictionary *) info setObjectForKey: key value: value];
}

static O2PDFDictionary *copyOf(O2PDFDictionary *dictionary) {
    O2PDFDictionary *copy = [O2PDFDictionary pdfDictionary];
    [dictionary applyRawFunction: copyEntry info: copy];
    return copy;
}

static O2PDFObject_R *referenceTo(O2PDFDocument *document, O2PDFInteger number, O2PDFInteger generation) {
    return [O2PDFObject_R pdfObjectWithNumber: number generation: generation xref: [document xref]];
}

static O2PDFDictionary *dictionaryNumbered(O2PDFDocument *document, O2PDFInteger number, O2PDFInteger generation) {
    O2PDFDictionary *dictionary = nil;
    [referenceTo(document, number, generation) checkForType: kO2PDFObjectTypeDictionary value: &dictionary];
    return dictionary;
}

static BOOL isTable(O2PDFDocument *document, NSData *data) {
    return memcmp((const char *) [data bytes] + [[document xref] startxref], "xref", 4) == 0;
}

// Rotates the page, marks it, replaces the object of generation 3 by a copy and adds a stream.
static NSData *update(const char *name, NSData *base) {
    O2PDFDocument *document = open_(base);
    O2PDFUpdate *writer = [[[O2PDFUpdate alloc] initWithDocument: document] autorelease];
    if (writer == nil) {
        expect(name, "no writer", NO);
        return nil;
    }
    expect(name, "nothing set gives the base", [[writer data] isEqualToData: base]);

    O2PDFInteger mark = [writer reserveObjectNumber], blob = [writer reserveObjectNumber];
    O2PDFDictionary *page = copyOf(dictionaryNumbered(document, 3, 0));
    O2PDFArray *annotations = [O2PDFArray pdfArray];
    [annotations addObject: referenceTo(document, mark, 0)];
    [page setObjectForKey: "Annots" value: annotations];
    [page setIntegerForKey: "Rotate" value: 90];
    [writer setObject: page forNumber: 3];

    O2PDFDictionary *annotation = [O2PDFDictionary pdfDictionary];
    [annotation setNameForKey: "Subtype" value: "Highlight"];
    O2PDFReal rect[] = {20, 45, 120, 70}, quad[] = {20, 70, 120, 70, 20, 45, 120, 45};
    [annotation setObjectForKey: "Rect" value: [O2PDFArray pdfArrayWithNumbers: rect count: 4]];
    [annotation setObjectForKey: "QuadPoints" value: [O2PDFArray pdfArrayWithNumbers: quad count: 8]];
    // Rounds up into the whole part.
    [annotation setNumberForKey: "Near" value: -0.99999999999];
    [annotation setObjectForKey: "Contents"
                          value: [O2PDFString pdfObjectWithBytes: (const unsigned char *) "a)\\(\r\n\0z" length: 8]];
    [annotation setNumberForKey: "CA" value: 0.25];
    [annotation setObjectForKey: "Data" value: referenceTo(document, blob, 0)];
    [writer setObject: annotation forNumber: mark];
    [writer setObject: [O2PDFStream pdfStreamWithBytes: "x\0\nendstream\ny" length: 14] forNumber: blob];
    [writer setObject: copyOf(dictionaryNumbered(document, 8, 3)) forNumber: 8];

    NSData *output = [writer data];
    expect(name, "no output", output != nil);
    if (output == nil)
        return nil;
    expect(name, "the base is a prefix",
           [output length] > [base length] && memcmp([output bytes], [base bytes], [base length]) == 0);

    O2PDFDocument *reopened = open_(output);
    expect(name, "the new section is of the base's kind", isTable(reopened, output) == isTable(document, base));
    O2PDFDictionary *readPage = dictionaryNumbered(reopened, 3, 0), *readMark = dictionaryNumbered(reopened, mark, 0);
    O2PDFDictionary *odd = dictionaryNumbered(reopened, 8, 3);
    O2PDFInteger rotate = 0;
    O2PDFString *contents = nil;
    O2PDFStream *stream = nil;
    O2PDFReal alpha = 0, half = 0;
    const char *value = "";
    expect(name, "reopens with one page", reopened != nil && [reopened pageCount] == 1);
    expect(name, "Rotate", [readPage getIntegerForKey: "Rotate" value: &rotate] && rotate == 90);
    expect(name, "Contents", [readMark getStringForKey: "Contents" value: &contents] && [contents length] == 8 &&
                                     memcmp([contents bytes], "a)\\(\r\n\0z", 8) == 0);
    O2PDFReal near = 0;
    expect(name, "a rounded number", [readMark getNumberForKey: "Near" value: &near] && near == -1);
    expect(name, "CA", [readMark getNumberForKey: "CA" value: &alpha] && alpha == 0.25);
    expect(name, "stream", [readMark getStreamForKey: "Data" value: &stream] && [[stream data] length] == 14 &&
                                   memcmp([[stream data] bytes], "x\0\nendstream\ny", 14) == 0);
    expect(name, "odd names", [odd getNameForKey: "A name#" value: &value] && strcmp(value, "B/c") == 0 &&
                                      [odd getNumberForKey: "Half" value: &half] && half == -0.5);

    O2PDFObject *unknown = nil;
    if ([[[document xref] trailer] getObjectForKey: "Unknown" value: &unknown])
        expect(name, "an unknown trailer key stays", [[[reopened xref] trailer] getObjectForKey: "Unknown"
                                                                                         value: &unknown]);
    O2PDFArray *before, *after;
    if ([[[document xref] trailer] getArrayForKey: "ID" value: &before]) {
        O2PDFString *first = nil, *second = nil;
        expect(name, "the first identifier stays, the second is new",
               [[[reopened xref] trailer] getArrayForKey: "ID" value: &after] &&
                       [after getStringAtIndex: 0 value: &first] && [after getStringAtIndex: 1 value: &second] &&
                       [first length] == 2 && memcmp([first bytes], "\x01\x02", 2) == 0 && [second length] == 16);
    }

    if (folder != NULL) {
        [base writeToFile: [NSString stringWithFormat: @"%s/%s.base.pdf", folder, name] atomically: NO];
        [output writeToFile: [NSString stringWithFormat: @"%s/%s.pdf", folder, name] atomically: NO];
    }
    printf("ran %s\n", name);
    return output;
}

// A file that can be updated, of which Onyx2D reads the start of the update elsewhere than written.
static void taken(const char *name, NSData *base) {
    O2PDFUpdate *writer = [[[O2PDFUpdate alloc] initWithDocument: open_(base)] autorelease];
    [writer setObject: [O2PDFDictionary pdfDictionary] forNumber: 6];
    NSData *output = [writer data];
    expect(name, "not written", output != nil && [output length] > [base length]);
    expect(name, "does not reopen", [open_(output) pageCount] == 1);
    printf("ran %s\n", name);
}

// What the catalog says about permissions, as a program reads it before it saves.
static BOOL readPermissions(O2PDFDocument *document) {
    O2PDFDictionary *permissions = nil;
    return [[document catalog] getDictionaryForKey: "Perms" value: &permissions];
}

// Permissions nested deeper than is read: nothing is written, whether they are read before the writer is made or
// after.
static void unreadPermissions(NSData *base) {
    O2PDFDocument *document = open_(base);
    expect("unread permissions", "not opened", document != nil);
    expect("unread permissions", "told early", ![[document xref] limitReached]);
    expect("unread permissions", "read", !readPermissions(document));
    expect("unread permissions", "not told", [[document xref] limitReached]);
    expect("unread permissions", "a writer", [[[O2PDFUpdate alloc] initWithDocument: document] autorelease] == nil);

    document = open_(base);
    O2PDFUpdate *writer = [[[O2PDFUpdate alloc] initWithDocument: document] autorelease];
    expect("permissions read later", "no writer", writer != nil);
    [writer setObject: [O2PDFDictionary pdfDictionary] forNumber: 3];
    expect("permissions read later", "read", !readPermissions(document));
    expect("permissions read later", "written", [writer data] == nil);
    printf("ran unread permissions\n");
}

// The writer gives nil, whether for the document or for the object.
static void refused(const char *name, NSData *base, O2PDFInteger number, O2PDFObject *object) {
    O2PDFDocument *document = open_(base);
    expect(name, "does not open", document != nil);
    O2PDFUpdate *writer = [[[O2PDFUpdate alloc] initWithDocument: document] autorelease];
    [writer setObject: object forNumber: number];
    expect(name, "not refused", [writer data] == nil);
    printf("ran %s\n", name);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    static File file;
    folder = argc > 1 ? argv[1] : NULL;

#define DATA [NSData dataWithBytes: file.bytes length: file.length]
    const struct {
        const char *name;
        int form;
        const char *trailer;
    } fixtures[] = {{"table", kTable, ""},
                    {"identifier", kTable, "/ID [<0102> <0304>] /Unknown (kept) "},
                    {"stream", kObjectStream, ""},
                    {"stream-identifier", kObjectStream, "/ID [<0102> <0304>] /Unknown (kept) "},
                    {"hybrid", kHybrid, ""}};

    for (unsigned i = 0; i < sizeof(fixtures) / sizeof(fixtures[0]); i++) {
        build(&file, fixtures[i].form, fixtures[i].trailer);
        NSData *base = DATA;
        NSData *once = update(fixtures[i].name, base);
        // An update of the update.
        if (once != nil)
            update([[NSString stringWithFormat: @"%s-twice", fixtures[i].name] UTF8String], once);
        // The same file without the end of line after %%EOF.
        update([[NSString stringWithFormat: @"%s-open", fixtures[i].name] UTF8String],
               [base subdataWithRange: NSMakeRange(0, [base length] - 1)]);
    }

    O2PDFObject *null = [O2PDFDictionary pdfDictionary];
    build(&file, kTable, "");
    NSData *base = DATA;
    refused("a number neither in the file nor reserved", base, 40, null);
    refused("a free number", base, 7, null);
    refused("a reference into another document", base, 6, referenceTo(open_(base), 1, 0));
    refused("an infinite number", base, 6, [O2PDFObject_Real pdfObjectWithReal: INFINITY]);
    O2PDFDictionary *holder = [O2PDFDictionary pdfDictionary];
    [holder setObjectForKey: "S" value: [O2PDFStream pdfStreamWithBytes: "x" length: 1]];
    refused("a direct stream", base, 6, holder);
    // It leaks, being its own member.
    O2PDFArray *loop = [O2PDFArray pdfArray];
    [loop addObject: loop];
    refused("an array that holds itself", base, 6, loop);

    refused("a real too small to write", base, 6, [O2PDFObject_Real pdfObjectWithReal: 1e-12]);
    refused("a name with #00", base, 6, [O2PDFObject_Name pdfObjectWithCString: "a#00"]);
    refused("an integer the scanner could not hold", base, 6, [O2PDFObject_Integer pdfObjectWithInteger: NSIntegerMax]);

    O2PDFUpdate *writer = [[[O2PDFUpdate alloc] initWithDocument: open_(base)] autorelease];
    [writer reserveObjectNumber];
    expect("a reserved number left unset", "not refused", [writer data] == nil);
    printf("ran a reserved number left unset\n");

    build(&file, kTable, "/Encrypt << /Filter /Standard >> ");
    refused("an encrypted file", DATA, 6, null);
    build(&file, kTable, "/Encrypt 40 0 R ");
    refused("an Encrypt that leads nowhere", DATA, 6, null);
    build(&file, kTable, "/Encrypt null ");
    taken("an Encrypt of null", DATA);

    // The permissions are in object 6, which is read only when asked for; they nest one deeper than is read.
    static char deep[1200] = "/DocMDP ";
    size_t used = strlen(deep);
    memset(deep + used, '[', 500);
    memset(deep + used + 500, ']', 500);
    strcpy(deep + used + 1000, " ");
    catalogExtra = "/Perms 6 0 R ";
    informationExtra = deep;
    build(&file, kTable, "");
    unreadPermissions(DATA);
    catalogExtra = informationExtra = "";

    // A name too long to be held: what lists it is not written, and neither is another value in its place.
    static char longName[1200];
    longName[0] = '/';
    memset(longName + 1, 'a', 1100);
    strcpy(longName + 1101, " 1 ");
    build(&file, kTable, longName);
    refused("a trailer not read in full", DATA, 6, null);
    informationExtra = longName;
    build(&file, kTable, "");
    refused("a replaced object not read in full", DATA, 6, null);
    informationExtra = "";

    // The writer has nothing to object to; the check of its output does.
    build(&file, kTable, "");
    memcpy(strstr(file.bytes, "/Root"), "/Toor", 5);
    O2PDFDocument *rootless = open_(DATA);
    writer = [[[O2PDFUpdate alloc] initWithDocument: rootless] autorelease];
    [writer setObject: null forNumber: 6];
    expect("a trailer without Root", "not refused", rootless != nil && writer != nil && [writer data] == nil);
    printf("ran a trailer without Root\n");

    // /Size above every entry: new numbers start there.
    build(&file, kTable, "");
    char *size = strstr(file.bytes, "/Size 9") + 6;
    memmove(size + 1, size, file.bytes + file.length - size);
    memcpy(size, "30", 2);
    file.length++;
    writer = [[[O2PDFUpdate alloc] initWithDocument: open_(DATA)] autorelease];
    expect("Size above the entries", "a number below it", [writer reserveObjectNumber] == 30);
    printf("ran Size above the entries\n");

    // startxref names the end of line before the table.
    build(&file, kTable, "");
    char *start = strstr(file.bytes, "startxref\n") + 10;
    char digits[16];
    snprintf(digits, sizeof(digits), "%ld", strtol(start, NULL, 10) - 1);
    memcpy(start, digits, strlen(digits));
    taken("startxref before the table", DATA);

    // The entry of object 6 moved: the file still opens, the object is not where the table says.
    build(&file, kTable, "");
    char *entry = strstr(file.bytes, "xref\n0 9\n") + 9 + 6 * 20;
    entry[9]++;
    refused("a replaced object that is not where the file says", DATA, 6, null);

    printf("%s\n", failures ? "FAILED" : "PASSED");
    [pool drain];
    return failures != 0;
}
