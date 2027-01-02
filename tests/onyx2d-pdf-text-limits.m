// Checks that the work of parsing a PDF document is limited: the text copied,
// the bytes scanned and how deep objects lead into others. Run
// tests/onyx2d-pdf-text-limits.sh, which extracts the functions and methods
// under test from Onyx2D. The limits are lowered here.
// clang-format off

#include <limits.h>
#include "onyx2d-pdf-limits-stubs.h"

#define NSIntegerMax __LONG_MAX__
#define CR 0x0d
#define LF 0x0a
#define FF 0x0c
#define NSLog(...)
#define debugTrace(...)
#define debugError(...) NO
#define LLONG_MAX __LONG_LONG_MAX__
static int exactValues;

typedef double O2PDFReal;
typedef enum {
    kO2PDFObjectTypeNull, kO2PDFObjectTypeBoolean, kO2PDFObjectTypeInteger, kO2PDFObjectTypeReal,
    kO2PDFObjectTypeName, kO2PDFObjectTypeString, O2PDFObjectTypeMark_array_open,
    O2PDFObjectTypeMark_array_close, O2PDFObjectTypeMark_dictionary_open,
    O2PDFObjectTypeMark_dictionary_close, O2PDFObjectType_identifier, O2PDFObjectType_R, kO2PDFObjectTypeStream
} O2PDFObjectType;
typedef enum { O2PDFIdentifier_R, O2PDFIdentifierOther } O2PDFIdentifier;
typedef struct {
    NSUInteger location, length;
} NSRange;
static NSRange NSMakeRange(NSUInteger location, NSUInteger length) { return (NSRange){location, length}; }

@interface NSString : Root @end
@implementation NSString @end

// One class stands for every kind of object.
#define O2PDFObject_const O2PDFObject
#define O2PDFObject_Integer O2PDFObject
#define O2PDFObject_Real O2PDFObject
#define O2PDFObject_Name O2PDFObject
#define O2PDFObject_identifier O2PDFObject
#define O2PDFObject_R O2PDFObject
#define O2PDFString O2PDFObject
@class O2PDFxref;
@interface O2PDFObject : Root {
  @public
    O2PDFObjectType type;
    O2PDFInteger integer;
}
+ (id) make: (O2PDFObjectType) type;
- (O2PDFObjectType) objectType;
- (O2PDFObjectType) objectTypeNoParsing;
- (O2PDFIdentifier) identifier;
- (const char *) name;
- (id) realObject;
- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value;
@end
@implementation O2PDFObject
+ (id) make: (O2PDFObjectType) type {
    O2PDFObject *object = [self alloc];
    object->type = type;
    return object;
}
- (O2PDFObjectType) objectType { return type; }
- (O2PDFObjectType) objectTypeNoParsing { return type; }
- (O2PDFIdentifier) identifier { return O2PDFIdentifierOther; }
- (const char *) name { return ""; }
- (id) realObject { return self; }
- (BOOL) checkForType: (O2PDFObjectType) wanted value: (void *) value {
    if (type == kO2PDFObjectTypeName)
        *(const char **) value = "A";
    if (type == kO2PDFObjectTypeInteger && wanted == type)
        *(O2PDFInteger *) value = integer;
    if (type == kO2PDFObjectTypeStream && wanted == type)
        *(id *) value = self;
    return type == wanted;
}
+ (id) pdfObjectArrayMark { return [self make: O2PDFObjectTypeMark_array_open]; }
+ (id) pdfObjectArrayMarkEnd { return [self make: O2PDFObjectTypeMark_array_close]; }
+ (id) pdfObjectDictionaryMark { return [self make: O2PDFObjectTypeMark_dictionary_open]; }
+ (id) pdfObjectDictionaryMarkEnd { return [self make: O2PDFObjectTypeMark_dictionary_close]; }
+ (id) pdfObjectWithNull { return [self make: kO2PDFObjectTypeNull]; }
+ (id) pdfObjectWithMissingObject { return [self make: kO2PDFObjectTypeNull]; }
+ (id) pdfObjectWithInteger: (O2PDFInteger) value {
    O2PDFObject *object = [self make: kO2PDFObjectTypeInteger];
    object->integer = value;
    return object;
}
+ (id) pdfObjectWithInteger: (O2PDFInteger) value exactValue: (long long) exact {
    exactValues++;
    return [self make: kO2PDFObjectTypeInteger];
}
+ (id) pdfObjectWithReal: (O2PDFReal) value { return [self make: kO2PDFObjectTypeReal]; }
+ (id) pdfObjectWithEncodedBytes: (const char *) bytes length: (unsigned) length {
    return [self make: kO2PDFObjectTypeName];
}
+ (id) pdfObjectWithBytesNoCopyNoFree: (const unsigned char *) bytes length: (unsigned) length {
    return [self make: kO2PDFObjectTypeString];
}
+ (id) pdfObjectWithBytes: (const unsigned char *) bytes length: (unsigned) length {
    return [self make: kO2PDFObjectTypeString];
}
+ (id) pdfObjectWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation xref: (id) xref {
    return [self make: O2PDFObjectType_R];
}
@end

@interface NSMutableArray (Stack)
+ (id) array;
- (id) lastObject;
- (void) removeLastObject;
- (void) removeAllObjects;
- (void) removeObjectsInRange: (NSRange) range;
@end
@implementation NSMutableArray (Stack)
+ (id) array { return [self alloc]; }
- (id) lastObject { return used > 0 ? items[used - 1] : nil; }
- (void) removeLastObject { used--; }
- (void) removeAllObjects { used = 0; }
- (void) removeObjectsInRange: (NSRange) range { used = range.location; }
@end

@interface O2PDFArray : O2PDFObject
+ (id) pdfArray;
- (void) addObject: (id) object;
@end
@implementation O2PDFArray
+ (id) pdfArray { return [self alloc]; }
- (void) addObject: (id) object {}
@end

static int parsedEntries;
@interface O2PDFDictionary : O2PDFObject
+ (id) pdfDictionary;
- (void) setParsedObjectForKey: (const char *) key value: (id) value;
- (void) setObjectForKey: (const char *) key value: (id) value;
@end
@implementation O2PDFDictionary
+ (id) pdfDictionary { return [self alloc]; }
- (void) setParsedObjectForKey: (const char *) key value: (id) value { parsedEntries++; }
- (void) setObjectForKey: (const char *) key value: (id) value {}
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
static id identifierObject(const char *name, unsigned length) {
    return [O2PDFObject make: O2PDFObjectType_identifier];
}

@interface O2PDFxrefEntry (Reading)
- (O2PDFInteger) objectStream;
- (O2PDFInteger) position;
@end
@implementation O2PDFxrefEntry (Reading)
- (O2PDFInteger) objectStream { return -1; }
- (O2PDFInteger) position { return 0; }
@end

@interface O2PDFxref : Root {
  @public
    O2PDFxref *_limitOwner;
    O2PDFInteger _stringBytesLeft, _scanBytesLeft, _encryptObjectNumber;
    int _depth;
    BOOL _readingObjectStream, _limitReached;
    O2PDFInteger _decodedBytesLeft;
    NSMapTable *_entryToObject, *_objectStreams, *_objectStreamOffsets, *_countedStreams;
    id _data, _security;
}
- (void) shareLimitsOf: (O2PDFxref *) newest;
- (BOOL) takeStringBytes: (O2PDFInteger) count;
- (BOOL) takeScannedBytes: (O2PDFInteger) count;
- (id) entryWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
- (id) objectNumber: (O2PDFInteger) number inObjectStream: (O2PDFInteger) stream;
- (BOOL) mayDecodeObjectStream: (O2PDFInteger) number;
- (BOOL) allowScanOf: (O2PDFInteger) length ofObjectStream: (O2PDFInteger) number;
- (void) reachLimit;
- (BOOL) limitReached;
- (O2PDFObject *) objectAtNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
@end
@interface NSObject : Root
- (void) decryptWithSecurity: (id) security objectNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
@end
@implementation NSObject @end

@interface NSData : Root {
  @public
    const char *text;
}
+ (id) data;
- (const void *) bytes;
- (NSUInteger) length;
@end
@implementation NSData
+ (id) data { return [self alloc]; }
- (const void *) bytes { return text; }
- (NSUInteger) length { return text != NULL ? strlen(text) : 0; }
@end
// A stream: the contents of a page, or an object stream.
@interface O2PDFStream : O2PDFObject {
  @public
    O2PDFxref *document;
    NSData *contents;
    O2PDFInteger count, first;
}
- (O2PDFxref *) xref;
- (NSData *) data;
- (id) dictionary;
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value;
@end
static int decodings;
@implementation O2PDFStream
- (O2PDFxref *) xref { return document; }
- (NSData *) data {
    decodings++;
    return contents;
}
- (id) dictionary { return self; }
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value {
    *value = key[0] == 'N' ? count : first;
    return YES;
}
@end
static O2PDFStream *objectStream;

// Reading an object asks for the next one.
static int depth, deepest;
static int O2PDFParseIndirectObject(id data, O2PDFInteger position, O2PDFObject **object, O2PDFInteger number,
                                    O2PDFInteger generation, O2PDFxref *xref) {
    if (number >= 5000) {
        *object = objectStream;
        return 1;
    }
    if (++depth > deepest)
        deepest = depth;
    if (number < 1000)
        [xref objectAtNumber: number + 1 generation: 0];
    depth--;
    *object = [O2PDFObject make: kO2PDFObjectTypeInteger];
    return 1;
}

#include "depth.inc"

BOOL O2PDFScanInteger(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *lastPosition,
                      O2PDFInteger *value);
BOOL O2PDFParseObject(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *lastPosition,
                      O2PDFObject **objectp, O2PDFxref *xref);

@implementation O2PDFxref
- (id) entryWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation {
    return [O2PDFxrefEntry alloc];
}
#include "xref.inc"
@end

#include "scan.inc"

// The reader of page contents.
@interface NSAutoreleasePool : Root
- (id) init;
- (void) drain;
@end
@implementation NSAutoreleasePool
- (id) init { return self; }
- (void) drain {}
@end
typedef void (*O2PDFOperatorCallback)(id scanner, void *info);
@interface O2PDFOperatorTable : Root
- (O2PDFOperatorCallback) callbackForName: (const char *) name;
@end
@implementation O2PDFOperatorTable
- (O2PDFOperatorCallback) callbackForName: (const char *) name { return NULL; }
@end
static BOOL O2PDFScannerDumpStream;
static O2PDFInteger inlineImageLength(id stack, O2PDFInteger rest) { return -1; }
static BOOL findInlineImageEnd(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger size,
                               O2PDFInteger *end) { return NO; }
static BOOL isWhiteSpace(char c) { return c == ' '; }
@interface O2PDFScanner : Root {
  @public
    O2PDFInteger _position;
    NSMutableArray *_stack;
    O2PDFOperatorTable *_operatorTable;
    void *_info;
    NSData *_streamData;
    NSRange _imageRange;
}
- (BOOL) scanStream: (O2PDFStream *) stream;
@end
@implementation O2PDFScanner
#include "content.inc"
@end

static O2PDFxref *document(long text, long scanned) {
    O2PDFxref *xref = [O2PDFxref alloc];
    xref->_stringBytesLeft = text;
    xref->_scanBytesLeft = scanned;
    xref->_entryToObject = O2PDFCreateIntegerMapTable(0);
    xref->_objectStreams = O2PDFCreateIntegerMapTable(0);
    xref->_objectStreamOffsets = O2PDFCreateIntegerMapTable(0);
    xref->_countedStreams = O2PDFCreateIntegerMapTable(0);
    xref->_decodedBytesLeft = 1000000;
    return xref;
}

static BOOL scan(const char *text, O2PDFxref *xref, BOOL tokensOnly) {
    O2PDFInteger end;
    id object = nil;
    return O2PDFScanObjectIn(text, strlen(text), 0, &end, &object, xref, tokensOnly) && object != nil;
}

#define HELD 1000
#define OBJECT "(abcdefghijklmnopqrstuvwxyz)"

// An object stream of HELD strings, much longer decoded than the limit it starts under.
static long streamLength, headerLength;
static void makeObjectStream(void) {
    static char text[64 * HELD];
    long used = 0;
    for (int i = 0; i < HELD; i++)
        used += sprintf(text + used, "%d %d ", i + 1, i * (int) strlen(OBJECT " "));
    headerLength = used - 1;
    objectStream = [O2PDFStream make: kO2PDFObjectTypeStream];
    objectStream->count = HELD;
    objectStream->first = used;
    for (int i = 0; i < HELD; i++)
        used += sprintf(text + used, OBJECT " ");
    streamLength = used;
    objectStream->contents = [NSData data];
    objectStream->contents->text = text;
}

// The number of objects read, when the stream is decoded anew.
static int readAll(O2PDFxref *xref) {
    int read = 0;
    xref->_objectStreams = O2PDFCreateIntegerMapTable(0);
    xref->_objectStreamOffsets = O2PDFCreateIntegerMapTable(0);
    xref->_entryToObject = O2PDFCreateIntegerMapTable(0);
    for (int i = 0; i < HELD; i++) {
        O2PDFObject *object = [xref objectNumber: i + 1 inObjectStream: 5000];
        read += object != nil && object->type == kO2PDFObjectTypeString;
    }
    return read;
}

static BOOL parse(const char *text, O2PDFxref *xref) {
    O2PDFInteger end;
    O2PDFObject *object = nil;
    return O2PDFParseObject(text, strlen(text), 0, &end, &object, xref);
}

int main(void) {
    static const char *const held[] = {"(abcd)", "(ab\\)d)", "<41424344>", "/Abcd ", "/Abcd", "Abcd ", "Abcd"};
    for (int i = 0; i < 7; i++) {
        O2PDFxref *xref = document(100, 1000);
        check("read", scan(held[i], xref, NO), i, i);
        check("counted", xref->_stringBytesLeft == 96, 100 - xref->_stringBytesLeft, 4);
        check("nothing left out", ![xref limitReached], i, i);
    }

    O2PDFxref *newest = document(10, 1000), *older = document(10, 1000);
    [older shareLimitsOf: newest];
    check("within the limit", scan("(abcd)", newest, NO) && scan("(abcd)", older, NO), 0, 0);
    check("work limit 1", !scan("(abcd)", older, NO), 0, 0);
    check("text limit told", [older limitReached] && [newest limitReached], 0, 0);
    buffers = 0;
    check("work limit 2", !scan("(a\\nb)", newest, NO) && !scan("<4142>", newest, NO) && buffers == 0, buffers, 0);
    check("number still read", scan("12 ", newest, NO), 0, 0);

    O2PDFxref *xref = document(100, 1000);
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

    // The bytes scanned, whether the object can be read or not.
    older = document(100, 20);
    xref = document(100, 1000);
    [older shareLimitsOf: xref];
    xref->_scanBytesLeft = 100;
    check("object read", parse("<< /A 1 /A 2 >> ", older), 0, 0);
    check("entries handed over", parsedEntries == 2, parsedEntries, 2);
    check("count 3", xref->_scanBytesLeft == 85, 100 - xref->_scanBytesLeft, 15);
    check("failed object", !parse(")                                        ", xref), 0, 0);
    check("count 4", xref->_scanBytesLeft == 85, 85 - xref->_scanBytesLeft, 0);
    check("failed object", !parse("<< 1 2 >> 333333333333333333333333333333", xref), 0, 0);
    check("count 5", xref->_scanBytesLeft == 76, 85 - xref->_scanBytesLeft, 9);
    check("failed object", !parse("<4x                                     ", xref), 0, 0);
    check("count 6", xref->_scanBytesLeft == 74, 76 - xref->_scanBytesLeft, 2);
    for (int i = 0; i < 10; i++)
        parse("(abcdefgh) ", xref);
    check("work limit 4", !parse("12 ", xref) && xref->_scanBytesLeft < 0, xref->_scanBytesLeft, -1);

    check("scan limit told", [xref limitReached] && [older limitReached], 0, 0);

    O2PDFxref *small = document(100, 3);
    check("work limit 5", !parse("123456 ", small) && [small limitReached], 0, 0);

    // Arrays and dictionaries inside one another.
    static char nested[8192];
    for (int levels = 500; levels <= 501; levels++) {
        int used = 0;
        for (int i = 0; i < levels; i++)
            used += sprintf(nested + used, i % 2 == 0 ? "[" : "<</A ");
        used += sprintf(nested + used, " 1 ");
        for (int i = levels - 1; i >= 0; i--)
            used += sprintf(nested + used, i % 2 == 0 ? "]" : ">>");
        O2PDFxref *reader = document(1000, 100000);
        check("nesting", parse(nested, reader) == (levels == 500), levels, 500);
        check("nesting told", [reader limitReached] == (levels == 501), levels, 500);
    }
    O2PDFxref *whole = document(0, 0), *section = document(0, 0);
    [section shareLimitsOf: whole];
    [section reachLimit];
    check("told for the document", [whole limitReached] && [section limitReached], 0, 0);
    int used = sprintf(nested, "[");
    for (int i = 0; i < 600; i++)
        used += sprintf(nested + used, "[] <<>> ");
    sprintf(nested + used, "]");
    check("ordinary nesting", parse(nested, document(1000, 100000)), 600, 600);

    makeObjectStream();
    O2PDFxref *compressed = document(1000000, 1000);
    int read = readAll(compressed);
    check("stream objects read", read == HELD, read, HELD);
    check("read in full", ![compressed limitReached], 0, 0);
    // Decoding the same stream again does not raise the limit again.
    long left = 1000 + 2 * streamLength, expected = 0;
    for (int pass = 0; pass < 10; pass++) {
        left -= headerLength;
        for (int i = 0; i < HELD && left >= 0; i++) {
            left -= strlen(OBJECT);
            expected += left >= 0;
        }
    }
    for (int pass = 1; pass < 10; pass++)
        read += readAll(compressed);
    check("work limit 8", read == expected && expected < 5 * HELD, read, expected);
    check("later reading told", [compressed limitReached], 0, 0);

    // Streams of many numbers, which decode to more than is read.
    O2PDFxref *many = document(1000000, 1000000);
    many->_decodedBytesLeft = 2 * streamLength + streamLength / 2;
    decodings = 0;
    int streams = 0;
    for (int i = 0; i < 10; i++)
        streams += [many objectNumber: 1 inObjectStream: 5000 + i] != nil;
    check("streams read", streams == 2, streams, 2);
    check("work limit 9", decodings == 3, decodings, 3);
    check("stream limit told", [many limitReached], 0, 0);
    many->_objectStreams = O2PDFCreateIntegerMapTable(0);
    check("counted stream read again", [many objectNumber: 1 inObjectStream: 5001] != nil, 0, 0);

    // A stream decoded longer than before counts what is new.
    O2PDFxref *last = document(0, 0), *early = document(0, 0);
    [early shareLimitsOf: last];
    [early allowScanOf: 10 ofObjectStream: 7];
    [last allowScanOf: 10 ofObjectStream: 7];
    [early allowScanOf: 25 ofObjectStream: 7];
    [last allowScanOf: 5 ofObjectStream: 7];
    check("allowed 1", last->_scanBytesLeft == 50 && early->_scanBytesLeft == 0 && last->_decodedBytesLeft == 999975,
          last->_scanBytesLeft, 50);
    last->_decodedBytesLeft = NSIntegerMax;
    [last allowScanOf: NSIntegerMax ofObjectStream: 8];
    check("allowed 2", last->_scanBytesLeft == NSIntegerMax, 0, 0);
    last->_scanBytesLeft = -1;
    last->_decodedBytesLeft = 10;
    check("allowed 3", [last allowScanOf: 10 ofObjectStream: 9] && last->_scanBytesLeft == -1,
          last->_scanBytesLeft, -1);

    // A number too large for an integer, before a delimiter and at the end of the data.
    check("number 1", scan("99999999999999999999 ", nil, NO) && exactValues == 1, exactValues, 1);
    check("number 2", scan("99999999999999999999", nil, NO) && exactValues == 2, exactValues, 2);

    // Page contents, as often as the page is drawn.
    O2PDFStream *stream = [O2PDFStream alloc];
    stream->contents = [NSData alloc];
    stream->contents->text = "(abcdefgh) /Name [1 2] ";
    stream->document = document(40, 100);
    O2PDFScanner *scanner = [O2PDFScanner alloc];
    scanner->_stack = [NSMutableArray array];
    int drawn = 0;
    for (int i = 0; i < 100; i++)
        drawn += [scanner scanStream: stream];
    check("contents read", drawn == 100, drawn, 100);
    check("contents not counted", stream->document->_scanBytesLeft == 100 && stream->document->_stringBytesLeft == 40,
          100 - stream->document->_scanBytesLeft, 0);
    memset(nested, '[', 501);
    nested[501] = '\0';
    stream->contents->text = nested;
    check("contents nesting", ![scanner scanStream: stream] && ![stream->document limitReached], 0, 0);

    O2PDFxref *deep = document(0, 0);
    [deep objectAtNumber: 1 generation: 0];
    check("work limit 6", deepest == 32, deepest, 32);
    check("depth told", [deep limitReached], 0, 0);
    deepest = 0;
    [deep objectAtNumber: 900 generation: 0];
    check("work limit 7", deepest == 32 && deep->_depth == 0, deepest, 32);

    return failures != 0;
}
