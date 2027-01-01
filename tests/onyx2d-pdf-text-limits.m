// Checks that the work of parsing a PDF document is limited: the text copied,
// the bytes scanned and how deep objects lead into others. Run
// tests/onyx2d-pdf-text-limits.sh, which extracts the functions and methods
// under test from Onyx2D. The limits are lowered here.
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
typedef enum {
    kO2PDFObjectTypeNull, kO2PDFObjectTypeBoolean, kO2PDFObjectTypeInteger, kO2PDFObjectTypeReal,
    kO2PDFObjectTypeName, kO2PDFObjectTypeString, O2PDFObjectTypeMark_array_open,
    O2PDFObjectTypeMark_array_close, O2PDFObjectTypeMark_dictionary_open,
    O2PDFObjectTypeMark_dictionary_close, O2PDFObjectType_identifier, O2PDFObjectType_R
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
    return type == wanted;
}
+ (id) pdfObjectArrayMark { return [self make: O2PDFObjectTypeMark_array_open]; }
+ (id) pdfObjectArrayMarkEnd { return [self make: O2PDFObjectTypeMark_array_close]; }
+ (id) pdfObjectDictionaryMark { return [self make: O2PDFObjectTypeMark_dictionary_open]; }
+ (id) pdfObjectDictionaryMarkEnd { return [self make: O2PDFObjectTypeMark_dictionary_close]; }
+ (id) pdfObjectWithNull { return [self make: kO2PDFObjectTypeNull]; }
+ (id) pdfObjectWithMissingObject { return [self make: kO2PDFObjectTypeNull]; }
+ (id) pdfObjectWithInteger: (O2PDFInteger) value { return [self make: kO2PDFObjectTypeInteger]; }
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
    NSMapTable *_entryToObject;
    id _data, _security;
}
- (void) shareLimitsOf: (O2PDFxref *) newest;
- (BOOL) takeStringBytes: (O2PDFInteger) count;
- (BOOL) takeScannedBytes: (O2PDFInteger) count;
- (id) entryWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
- (id) objectNumber: (O2PDFInteger) number inObjectStream: (O2PDFInteger) stream;
- (O2PDFObject *) objectAtNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
@end
@interface NSObject : Root
- (void) decryptWithSecurity: (id) security objectNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
@end
@implementation NSObject @end

// Reading an object asks for the next one.
static int depth, deepest;
static int O2PDFParseIndirectObject(id data, O2PDFInteger position, O2PDFObject **object, O2PDFInteger number,
                                    O2PDFInteger generation, O2PDFxref *xref) {
    if (++depth > deepest)
        deepest = depth;
    if (number < 1000)
        [xref objectAtNumber: number + 1 generation: 0];
    depth--;
    *object = [O2PDFObject make: kO2PDFObjectTypeInteger];
    return 1;
}

#include "depth.inc"

@implementation O2PDFxref
- (id) entryWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation {
    return [O2PDFxrefEntry alloc];
}
- (id) objectNumber: (O2PDFInteger) number inObjectStream: (O2PDFInteger) stream { return nil; }
#include "xref.inc"
@end

#include "scan.inc"

// The reader of page contents.
@interface NSData : Root {
  @public
    const char *text;
}
- (const void *) bytes;
- (NSUInteger) length;
@end
@implementation NSData
- (const void *) bytes { return text; }
- (NSUInteger) length { return strlen(text); }
@end
@interface O2PDFStream : Root {
  @public
    O2PDFxref *document;
    NSData *contents;
}
- (O2PDFxref *) xref;
- (NSData *) data;
@end
@implementation O2PDFStream
- (O2PDFxref *) xref { return document; }
- (NSData *) data { return contents; }
@end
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
    return xref;
}

static BOOL scan(const char *text, O2PDFxref *xref, BOOL tokensOnly) {
    O2PDFInteger end;
    id object = nil;
    return O2PDFScanObjectIn(text, strlen(text), 0, &end, &object, xref, tokensOnly) && object != nil;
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
    }

    O2PDFxref *newest = document(10, 1000), *older = document(10, 1000);
    [older shareLimitsOf: newest];
    check("within the limit", scan("(abcd)", newest, NO) && scan("(abcd)", older, NO), 0, 0);
    check("work limit 1", !scan("(abcd)", older, NO), 0, 0);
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

    check("work limit 5", !parse("123456 ", document(100, 3)), 0, 0);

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

    O2PDFxref *deep = document(0, 0);
    [deep objectAtNumber: 1 generation: 0];
    check("work limit 6", deepest == 32, deepest, 32);
    deepest = 0;
    [deep objectAtNumber: 900 generation: 0];
    check("work limit 7", deepest == 32 && deep->_depth == 0, deepest, 32);

    return failures != 0;
}
