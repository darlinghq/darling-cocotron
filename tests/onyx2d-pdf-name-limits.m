// Checks that the work of reading the names of a PDF document is limited. Run
// tests/onyx2d-pdf-name-limits.sh, which extracts the functions and methods
// under test from Onyx2D.
// clang-format off

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef NSInteger O2PDFInteger;
typedef signed char BOOL;
#define YES ((BOOL) 1)
#define NO ((BOOL) 0)
#define nil ((id) 0)
#define Nil ((Class) 0)
// The parts of libobjc used here; its headers are not installed everywhere.
id class_createInstance(Class cls, size_t extraBytes);
Class class_getSuperclass(Class cls);

static int failures;

static void check(const char *name, BOOL passed, long got, long limit) {
    printf("%s %s: %ld, limit %ld\n", passed ? "ok  " : "FAIL", name, got, limit);
    failures += !passed;
}

typedef struct NSMapTable NSMapTable;
typedef struct {
    NSUInteger (*hash)(NSMapTable *, const void *);
} NSMapTableKeyCallBacks;
typedef int NSMapTableValueCallBacks;
static NSMapTableKeyCallBacks NSIntegerMapKeyCallBacks;
static NSMapTableValueCallBacks NSIntegerMapValueCallBacks;
static NSMapTableKeyCallBacks O2PDFOwnedCStringKeyCallBacks;
// A table of a few names, kept in the order they were added; it counts how often it is read.
struct NSMapTable {
    int count, reads;
    const char *key[4];
    id value[4];
};

static void NSMapInsert(NSMapTable *table, const void *key, const void *value) {
    // The first names stay readable; every one is counted.
    if (table->count < 4) {
        table->key[table->count] = key;
        table->value[table->count] = (id) value;
    }
    table->count++;
}

static void *NSMapGet(NSMapTable *table, const void *key) {
    table->reads++;
    for (int i = 0; i < table->count && i < 4; i++)
        if (strcmp(table->key[i], key) == 0)
            return table->value[i];
    return NULL;
}

typedef struct {
    NSMapTable *table;
    int next;
} NSMapEnumerator;

static NSMapEnumerator NSEnumerateMapTable(NSMapTable *table) {
    return (NSMapEnumerator){table, 0};
}

static BOOL NSNextMapEnumeratorPair(NSMapEnumerator *state, void **key, void **value) {
    if (state->next >= state->table->count)
        return NO;
    *key = (void *) state->table->key[state->next];
    *value = (void *) state->table->value[state->next++];
    return YES;
}

static void NSEndMapTableEnumeration(NSMapEnumerator *state) {
}

static NSUInteger NSCountMapTable(NSMapTable *table) {
    return table->count;
}

static void NSZoneFree(void *zone, void *data) {
    free(data);
}

static int tables;
static NSMapTable *NSCreateMapTable(NSMapTableKeyCallBacks keys, NSMapTableValueCallBacks values, NSUInteger capacity) {
    tables++;
    return calloc(1, sizeof(NSMapTable));
}

static void *NSZoneMalloc(void *zone, size_t size) {
    return malloc(size);
}

#include "hash.inc"

@interface O2PDFObject {
  @public
    Class isa;
}
+ (id) alloc;
- (id) realObject;
@end
@implementation O2PDFObject
+ (id) alloc {
    return class_createInstance(self, 0);
}
- (id) realObject {
    return self;
}
@end

#include "sort.inc"

@interface O2PDFDictionary : O2PDFObject {
  @public
    NSMapTable *_table, *_doubledKeys;
    BOOL _leftOutName;
}
- (void) setObjectForKey: (const char *) key value: (O2PDFObject *) object;
- (O2PDFObject *) objectForCStringKey: (const char *) key;
- (BOOL) hasLeftOutName;
- (void) setParsedObjectForKey: (const char *) key value: (O2PDFObject *) object;
- (BOOL) hasDoubledKey: (const char *) key;
- (void) applyFunction: (void (*)(const char *key, O2PDFObject *value, void *info)) function info: (void *) info;
@end
@implementation O2PDFDictionary
#include "dictionary.inc"
@end

static void append(const char *key, O2PDFObject *value, void *info) {
    strcat(info, key);
}

int main(int argc, char **argv) {
    if (argc > 1) {
        printf("%lu %lu\n", O2PDFHashCString(NULL, "Type"), O2PDFHashCString(NULL, "Kids"));
        return 0;
    }

    char name[] = "Type";
    check("equal names", O2PDFHashCString(NULL, "Type") == O2PDFHashCString(NULL, name), 0, 0);

#ifdef HAVE_SIPHASH
    // The reference values of SipHash-2-4 for the key 00..0f and the messages of 0 and 15 bytes 00..0e.
    const uint64_t key[2] = {0x0706050403020100ULL, 0x0f0e0d0c0b0a0908ULL};
    unsigned char message[15];
    for (int i = 0; i < 15; i++)
        message[i] = i;
    check("reference value 1", O2PDFSipHash(key, message, 0) == 0x726fdb47dd0e0e31ULL, 0, 0);
    check("reference value 2", O2PDFSipHash(key, message, 15) == 0xa129ca6149be45e5ULL, 0, 0);
#endif

    enum { LONG = 100000 };
    char *longName = malloc(LONG + 1);
    memset(longName, 'a', LONG);
    longName[LONG] = '\0';
    NSMapTable table = {0};
    O2PDFDictionary *dictionary = [O2PDFDictionary alloc];
    dictionary->_table = &table;
    O2PDFObject *value = [O2PDFObject alloc];
    [dictionary setObjectForKey: "Name" value: value];
    check("complete", ![dictionary hasLeftOutName], 0, 0);
    [dictionary setObjectForKey: longName value: value];
    check("marked as incomplete", [dictionary hasLeftOutName], 0, 0);
    check("ordinary name", [dictionary objectForCStringKey: "Name"] == value, 0, 0);
    check("name limit 1", table.count == 1, table.count, 1);
    table.reads = 0;
    check("name limit 2", [dictionary objectForCStringKey: longName] == nil, 0, 0);
    check("name limit 3", table.reads == 0, table.reads, 0);
    unsigned long first = O2PDFHashCString(NULL, longName);
    longName[LONG - 1] = 'b';
    check("name limit 4", O2PDFHashCString(NULL, longName) == first, 0, 0);

    NSMapTable unsorted = {0};
    dictionary->_table = &unsorted;
    [dictionary setObjectForKey: "Size" value: value];
    [dictionary setObjectForKey: "Kids" value: value];
    [dictionary setObjectForKey: "Root" value: value];
    char order[16] = "";
    [dictionary applyFunction: append info: order];
    check("name order", strcmp(order, "KidsRootSize") == 0, 0, 0);

    NSMapTable parsed = {0};
    dictionary->_table = &parsed;
    tables = 0;
    [dictionary setParsedObjectForKey: "Annots" value: value];
    [dictionary setParsedObjectForKey: "Type" value: value];
    check("no second table", tables == 0 && ![dictionary hasDoubledKey: "Annots"], tables, 0);
    [dictionary setParsedObjectForKey: "Annots" value: value];
    [dictionary setParsedObjectForKey: "Annots" value: value];
    check("doubled key", [dictionary hasDoubledKey: "Annots"] && dictionary->_doubledKeys->count == 1,
          dictionary->_doubledKeys->count, 1);
    check("single key", ![dictionary hasDoubledKey: "Type"] && ![dictionary hasDoubledKey: "Kids"], 0, 0);

    return failures != 0;
}
