// Checks that the text copied while reading a PDF document is limited. Run
// tests/onyx2d-pdf-text-limits.sh, which extracts the functions and methods
// under test from Onyx2D. The limit is lowered here to a few bytes.
// clang-format off

#include "onyx2d-pdf-limits-stubs.h"

#define NSIntegerMax __LONG_MAX__
#define CR 0x0d
#define LF 0x0a
#define FF 0x0c
#define NSLog(...)
#define debugTrace(...)
#define debugError(...) NO

typedef double O2PDFReal;
@interface NSString : Root @end
@implementation NSString @end
@interface O2PDFObject : Root @end
@implementation O2PDFObject @end
@interface O2PDFObject_const : Root
+ (id) pdfObjectArrayMark;
+ (id) pdfObjectArrayMarkEnd;
+ (id) pdfObjectDictionaryMark;
+ (id) pdfObjectDictionaryMarkEnd;
@end
@interface O2PDFObject_Integer : Root
+ (id) pdfObjectWithInteger: (O2PDFInteger) value;
@end
@interface O2PDFObject_Real : Root
+ (id) pdfObjectWithReal: (O2PDFReal) value;
@end
@interface O2PDFObject_Name : Root
+ (id) pdfObjectWithEncodedBytes: (const char *) bytes length: (unsigned) length;
@end
@interface O2PDFString : Root
+ (id) pdfObjectWithBytesNoCopyNoFree: (const unsigned char *) bytes length: (unsigned) length;
+ (id) pdfObjectWithBytes: (const unsigned char *) bytes length: (unsigned) length;
@end
@implementation O2PDFObject_const @end
@implementation O2PDFObject_Integer
+ (id) pdfObjectWithInteger: (O2PDFInteger) value { return [self alloc]; }
@end
@implementation O2PDFObject_Real @end
@implementation O2PDFObject_Name
+ (id) pdfObjectWithEncodedBytes: (const char *) bytes length: (unsigned) length { return [self alloc]; }
@end
@implementation O2PDFString
+ (id) pdfObjectWithBytesNoCopyNoFree: (const unsigned char *) bytes length: (unsigned) length {
    return [self alloc];
}
+ (id) pdfObjectWithBytes: (const unsigned char *) bytes length: (unsigned) length { return [self alloc]; }
@end

// A buffer that only keeps its length, and counts how many were started.
typedef struct {
    unsigned char bytes[64];
    unsigned length;
} O2PDFByteBuffer;
static O2PDFByteBuffer buffer;
static int buffers;
static O2PDFByteBuffer *O2PDFByteBufferCreate(void) {
    buffers++;
    buffer.length = 0;
    return &buffer;
}
static void O2PDFByteBufferFree(O2PDFByteBuffer *b) {}
static void O2PDFByteBufferAppend(O2PDFByteBuffer *b, char c) { b->bytes[b->length++] = c; }
static void O2PDFByteBufferAppendOctal(O2PDFByteBuffer *b, char c) { O2PDFByteBufferAppend(b, c); }
static void O2PDFByteBufferAddOctal(O2PDFByteBuffer *b, char c) {}
static BOOL O2PDFByteBufferAppendHighNibble(O2PDFByteBuffer *b, char c) {
    O2PDFByteBufferAppend(b, c);
    return c != 'x';
}
static BOOL O2PDFByteBufferAppendLowNibble(O2PDFByteBuffer *b, char c) { return c != 'x'; }
static id identifierObject(const char *name, unsigned length) { return [O2PDFObject alloc]; }

@interface O2PDFxref : Root {
  @public
    O2PDFxref *_limitOwner;
    O2PDFInteger _stringBytesLeft, _scanBytesLeft;
}
- (void) shareLimitsOf: (O2PDFxref *) newest;
- (BOOL) takeStringBytes: (O2PDFInteger) count;
- (BOOL) takeScannedBytes: (O2PDFInteger) count;
@end
@implementation O2PDFxref
#include "xref.inc"
@end

#include "scan.inc"

static O2PDFxref *document(long limit) {
    O2PDFxref *xref = [O2PDFxref alloc];
    xref->_stringBytesLeft = limit;
    xref->_scanBytesLeft = 1000;
    return xref;
}

static BOOL scan(const char *text, O2PDFxref *xref, BOOL tokensOnly) {
    O2PDFInteger end;
    id object = nil;
    return O2PDFScanObjectIn(text, strlen(text), 0, &end, &object, xref, tokensOnly) && object != nil;
}

int main(void) {
    static const char *const held[] = {"(abcd)", "(ab\\)d)", "<41424344>", "/Abcd ", "/Abcd", "Abcd ", "Abcd"};
    for (int i = 0; i < 7; i++) {
        O2PDFxref *xref = document(100);
        check("read", scan(held[i], xref, NO), i, i);
        check("counted", xref->_stringBytesLeft == 96, 100 - xref->_stringBytesLeft, 4);
    }

    O2PDFxref *newest = document(10), *older = document(10);
    [older shareLimitsOf: newest];
    check("within the limit", scan("(abcd)", newest, NO) && scan("(abcd)", older, NO), 0, 0);
    check("work limit 1", !scan("(abcd)", older, NO), 0, 0);
    buffers = 0;
    check("work limit 2", !scan("(a\\nb)", newest, NO) && !scan("<4142>", newest, NO) && buffers == 0, buffers, 0);
    check("number still read", scan("12 ", newest, NO), 0, 0);

    O2PDFxref *xref = document(100);
    scan("(ab\\cd", xref, NO);
    check("count 1", xref->_stringBytesLeft == 96, 100 - xref->_stringBytesLeft, 4);
    scan("<4142xx", xref, NO);
    check("count 2", xref->_stringBytesLeft < 96, 96 - xref->_stringBytesLeft, 1);

    buffers = 0;
    check("work limit 3", !scan("(a\\nb)", nil, YES) && !scan("<4142>", nil, YES) && !scan("/Abcd ", nil, YES) &&
          !scan("abcdefghijklmnopq ", nil, YES) && buffers == 0, buffers, 0);
    check("keyword read", scan("startxref ", nil, YES) && scan("12 ", nil, YES), 0, 0);

    O2PDFInteger end;
    id object = nil;
    static char before[] = "123 456 ";
    check("position 2",
          !O2PDFScanObjectIn(before + 4, 4, -4, &end, &object, nil, NO) && object == nil, 0, 0);

    return failures != 0;
}
