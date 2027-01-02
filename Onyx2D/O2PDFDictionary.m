/* Copyright (c) 2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFSecurity.h>
#import <Onyx2D/O2PDFObject_R.h>

#import <Foundation/NSString.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2PDFObject_Boolean.h>
#import <Onyx2D/O2PDFObject_Integer.h>
#import <Onyx2D/O2PDFObject_Name.h>
#import <Onyx2D/O2PDFObject_Real.h>
#import <Onyx2D/O2PDFStream.h>
#import <stddef.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>

// SipHash-2-4, seeded per process: the work per document is limited.
// Enumeration of a table that uses it has no stable order.
static uint64_t O2PDFHashSeed[2];

__attribute__((constructor)) static void O2PDFSeedHash(void) {
    arc4random_buf(O2PDFHashSeed, sizeof(O2PDFHashSeed));
}

#define O2PDF_ROTATE(x, b) (((x) << (b)) | ((x) >> (64 - (b))))
#define O2PDF_SIPROUND                                                         \
    do {                                                                       \
        v0 += v1;                                                              \
        v1 = O2PDF_ROTATE(v1, 13);                                             \
        v1 ^= v0;                                                              \
        v0 = O2PDF_ROTATE(v0, 32);                                             \
        v2 += v3;                                                              \
        v3 = O2PDF_ROTATE(v3, 16);                                             \
        v3 ^= v2;                                                              \
        v0 += v3;                                                              \
        v3 = O2PDF_ROTATE(v3, 21);                                             \
        v3 ^= v0;                                                              \
        v2 += v1;                                                              \
        v1 = O2PDF_ROTATE(v1, 17);                                             \
        v1 ^= v2;                                                              \
        v2 = O2PDF_ROTATE(v2, 32);                                             \
    } while (0)

static uint64_t O2PDFSipHash(const uint64_t key[2], const void *data,
                             size_t length) {
    const unsigned char *bytes = data;
    uint64_t v0 = key[0] ^ 0x736f6d6570736575ULL,
             v1 = key[1] ^ 0x646f72616e646f6dULL;
    uint64_t v2 = key[0] ^ 0x6c7967656e657261ULL,
             v3 = key[1] ^ 0x7465646279746573ULL;
    uint64_t last = (uint64_t) length << 56;
    size_t i, j;

    for (i = 0; length - i >= 8; i += 8) {
        uint64_t word = 0;

        for (j = 0; j < 8; j++)
            word |= (uint64_t) bytes[i + j] << (8 * j);
        v3 ^= word;
        O2PDF_SIPROUND;
        O2PDF_SIPROUND;
        v0 ^= word;
    }
    for (j = 0; i + j < length; j++)
        last |= (uint64_t) bytes[i + j] << (8 * j);
    v3 ^= last;
    O2PDF_SIPROUND;
    O2PDF_SIPROUND;
    v0 ^= last;
    v2 ^= 0xff;
    O2PDF_SIPROUND;
    O2PDF_SIPROUND;
    O2PDF_SIPROUND;
    O2PDF_SIPROUND;
    return v0 ^ v1 ^ v2 ^ v3;
}

NSUInteger O2PDFHashIntegers(O2PDFInteger first, O2PDFInteger second) {
    O2PDFInteger pair[2] = {first, second};

    return (NSUInteger) O2PDFSipHash(O2PDFHashSeed, pair, sizeof(pair));
}

static NSUInteger O2PDFHashIntegerKey(NSMapTable *table, const void *key) {
    return O2PDFHashIntegers((O2PDFInteger) key, 0);
}

NSMapTable *
O2PDFCreateIntegerMapTable(NSMapTableValueCallBacks valueCallBacks) {
    NSMapTableKeyCallBacks keyCallBacks = NSIntegerMapKeyCallBacks;

    keyCallBacks.hash = O2PDFHashIntegerKey;
    return NSCreateMapTable(keyCallBacks, valueCallBacks, 0);
}

// Limits the work per document. Far above the 127 bytes of ISO 32000-1
// Annex C.
#define O2PDF_NAME_LIMIT 1023

static BOOL O2PDFNameIsTooLong(const char *name) {
    return name != NULL && strnlen(name, O2PDF_NAME_LIMIT + 1) > O2PDF_NAME_LIMIT;
}

NSUInteger O2PDFHashCString(NSMapTable *table, const void *data) {
    const char *s = data;

    return (s != NULL)
                   ? (NSUInteger) O2PDFSipHash(O2PDFHashSeed, s,
                                               strnlen(s, O2PDF_NAME_LIMIT + 1))
                   : 0;
}

BOOL O2PDFIsEqualCString(NSMapTable *table, const void *data1,
                         const void *data2)
{
    if (data1 == data2)
        return YES;

    if (!data1)
        return !strlen((char *) data2);

    if (!data2)
        return !strlen((char *) data1);

    if (((char *) data1)[0] != ((char *) data2)[0])
        return NO;

    return (strcmp((char *) data1, (char *) data2)) ? NO : YES;
}

void O2PDFFreeCString(NSMapTable *table, void *data) {
    NSZoneFree(NULL, data);
}

NSMapTableKeyCallBacks O2PDFOwnedCStringKeyCallBacks = {O2PDFHashCString,
                                                        O2PDFIsEqualCString,
                                                        NULL,
                                                        O2PDFFreeCString,
                                                        NULL,
                                                        NULL};

typedef struct {
    const char *key;
    O2PDFObject *value;
} O2PDFDictionaryEntry;

static int O2PDFCompareEntries(const void *first, const void *second) {
    return strcmp(((const O2PDFDictionaryEntry *) first)->key,
                  ((const O2PDFDictionaryEntry *) second)->key);
}

@interface O2PDFDictionary (O2PDFSortedEntries)
- (O2PDFDictionaryEntry *) copySortedEntries: (NSUInteger *) countp;
@end

@implementation O2PDFDictionary

- init {
    _table = NSCreateMapTable(O2PDFOwnedCStringKeyCallBacks,
                              NSObjectMapValueCallBacks, 0);
    return self;
}

+ (O2PDFDictionary *) pdfDictionary {
    return [[[self alloc] init] autorelease];
}

- (void) dealloc {
    NSFreeMapTable(_table);
    if (_doubledKeys != NULL)
        NSFreeMapTable(_doubledKeys);
    [super dealloc];
}

- (O2PDFObjectType) objectType {
    return kO2PDFObjectTypeDictionary;
}

- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value {
    if (type != kO2PDFObjectTypeDictionary)
        return NO;

    *((O2PDFDictionary **) value) = self;
    return YES;
}

- (void) setObjectForKey: (const char *) key value: (O2PDFObject *) object {
    if (O2PDFNameIsTooLong(key)) {
        _leftOutName = YES;
        return;
    }

    char *keyCopy = NSZoneMalloc(NULL, strlen(key) + 1);

    strcpy(keyCopy, key);

    NSMapInsert(_table, keyCopy, object);
}

// As setObjectForKey:value:, for the entries a file lists: a key may come twice
// there, and the later call wins.
- (void) setParsedObjectForKey: (const char *) key
                         value: (O2PDFObject *) object
{
    if (!O2PDFNameIsTooLong(key) && NSMapGet(_table, key) != NULL) {
        if (_doubledKeys == NULL)
            _doubledKeys = NSCreateMapTable(O2PDFOwnedCStringKeyCallBacks,
                                            NSIntegerMapValueCallBacks, 0);
        if (NSMapGet(_doubledKeys, key) == NULL) {
            char *keyCopy = NSZoneMalloc(NULL, strlen(key) + 1);

            strcpy(keyCopy, key);
            NSMapInsert(_doubledKeys, keyCopy, (void *) 1);
        }
    }
    [self setObjectForKey: key value: object];
}

- (BOOL) hasDoubledKey: (const char *) key {
    return _doubledKeys != NULL && !O2PDFNameIsTooLong(key) &&
           NSMapGet(_doubledKeys, key) != NULL;
}

- (BOOL) hasLeftOutName {
    return _leftOutName;
}

- (void) setBooleanForKey: (const char *) key value: (O2PDFBoolean) value {
    [self setObjectForKey: key
                    value: [O2PDFObject_Boolean pdfObjectWithBoolean: value]];
}

- (void) setIntegerForKey: (const char *) key value: (O2PDFInteger) value {
    [self setObjectForKey: key
                    value: [O2PDFObject_Integer pdfObjectWithInteger: value]];
}

- (void) setNumberForKey: (const char *) key value: (O2PDFReal) value {
    [self setObjectForKey: key
                    value: [O2PDFObject_Real pdfObjectWithReal: value]];
}

- (void) setNameForKey: (const char *) key value: (const char *) value {
    [self setObjectForKey: key
                    value: [O2PDFObject_Name pdfObjectWithCString: value]];
}

- (O2PDFObject *) objectForCStringKey: (const char *) key {
    if (O2PDFNameIsTooLong(key))
        return nil;

    O2PDFObject *object = NSMapGet(_table, key);

    return [object realObject];
}

- (O2PDFObject *) inheritedForCStringKey: (const char *) cStringKey
                               typecheck: (O2PDFObjectType) type
{
    O2PDFDictionary *parent = self;
    O2PDFObject *object;

    do {
        if ((object = [parent objectForCStringKey: cStringKey]) != nil) {
            if ([object objectType] == type)
                return object;
        }

    } while ([parent getDictionaryForKey: "Parent" value: &parent]);

    return nil;
}

- (BOOL) getObjectForKey: (const char *) key value: (O2PDFObject **) objectp {
    *objectp = [self objectForCStringKey: key];

    return (*objectp != NULL) ? YES : NO;
}

- (BOOL) getNullForKey: (const char *) key {
    O2PDFObject *object = [self objectForCStringKey: key];

    return ([object objectType] == kO2PDFObjectTypeNull) ? YES : NO;
}

- (BOOL) getBooleanForKey: (const char *) key value: (O2PDFBoolean *) valuep {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeBoolean value: valuep];
}

- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) valuep {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeInteger value: valuep];
}

- (BOOL) getNumberForKey: (const char *) key value: (O2PDFReal *) valuep {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeReal value: valuep];
}

- (BOOL) getNameForKey: (const char *) key value: (const char **) namep {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeName value: namep];
}

- (BOOL) getStringForKey: (const char *) key value: (O2PDFString **) stringp {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeString value: stringp];
}

- (BOOL) getArrayForKey: (const char *) key value: (O2PDFArray **) arrayp {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeArray value: arrayp];
}

- (BOOL) getDictionaryForKey: (const char *) key
                       value: (O2PDFDictionary **) dictionaryp
{
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeDictionary value: dictionaryp];
}

- (BOOL) getStreamForKey: (const char *) key value: (O2PDFStream **) streamp {
    O2PDFObject *object = [self objectForCStringKey: key];

    return [object checkForType: kO2PDFObjectTypeStream value: streamp];
}

- (NSUInteger) count {
    return NSCountMapTable(_table);
}

- (O2PDFObject *) rawObjectForKey: (const char *) key {
    return O2PDFNameIsTooLong(key) ? nil : NSMapGet(_table, key);
}

- (void) applyRawFunction: (void (*)(const char *key, O2PDFObject *value,
                                    void *info)) function
                     info: (void *) info
{
    NSUInteger i, count;
    O2PDFDictionaryEntry *entries = [self copySortedEntries: &count];

    for (i = 0; i < count; i++)
        function(entries[i].key, entries[i].value, info);
    NSZoneFree(NULL, entries);
}

// The entries ordered by name, so that callers and written files see the same
// order in every process. The caller frees the result.
- (O2PDFDictionaryEntry *) copySortedEntries: (NSUInteger *) countp {
    NSUInteger count = 0;
    O2PDFDictionaryEntry *entries = NSZoneMalloc(
            NULL, (NSCountMapTable(_table) + 1) * sizeof(*entries));
    NSMapEnumerator state = NSEnumerateMapTable(_table);
    const char *key;
    O2PDFObject *value;

    while (NSNextMapEnumeratorPair(&state, (void **) &key, (void **) &value)) {
        entries[count].key = key;
        entries[count].value = value;
        count++;
    }
    NSEndMapTableEnumeration(&state);
    qsort(entries, count, sizeof(*entries), O2PDFCompareEntries);
    *countp = count;
    return entries;
}

- (void) applyFunction: (void (*)(const char *key, O2PDFObject *value,
                                  void *info)) function
                  info: (void *) info
{
    NSUInteger i, count;
    O2PDFDictionaryEntry *entries = [self copySortedEntries: &count];

    // A reference to a missing object resolves to the shared missing-object
    // marker.
    for (i = 0; i < count; i++)
        function(entries[i].key, [entries[i].value realObject], info);
    NSZoneFree(NULL, entries);
}

- (NSString *) description {
    NSMutableString *result = [NSMutableString string];
    NSUInteger i, count;
    O2PDFDictionaryEntry *entries = [self copySortedEntries: &count];

    [result appendString: @"<<\n"];
    for (i = 0; i < count; i++)
        [result appendFormat: @"%s %@\n", entries[i].key, entries[i].value];
    NSZoneFree(NULL, entries);
    [result appendString: @">>\n"];

    return result;
}

- (void) encodeWithPDFContext: (O2PDFContext *) encoder {
    NSUInteger i, count;
    O2PDFDictionaryEntry *entries = [self copySortedEntries: &count];

    [encoder appendString: @"<<\n"];
    for (i = 0; i < count; i++) {
        [encoder appendFormat: @"/%s ", entries[i].key];
        [encoder encodePDFObject: entries[i].value];
    }
    NSZoneFree(NULL, entries);
    [encoder appendString: @">>\n"];
}

- (void) decryptWithSecurity: (O2PDFSecurity *) security
                objectNumber: (O2PDFInteger) number
                  generation: (O2PDFInteger) generation
{
    NSMapEnumerator state = NSEnumerateMapTable(_table);
    const char *key;
    O2PDFObject *value;

    while (NSNextMapEnumeratorPair(&state, (void **) &key, (void **) &value))
        [value decryptWithSecurity: security objectNumber: number generation: generation];
    NSEndMapTableEnumeration(&state);
}

// The object number a value refers to, or -1 when it is not a reference.
- (O2PDFInteger) objectNumberOfReferenceForKey: (const char *) key {
    O2PDFObject *value = NSMapGet(_table, key);

    return [value objectTypeNoParsing] == O2PDFObjectType_R ? [(O2PDFObject_R *) value objectNumber] : -1;
}

@end
