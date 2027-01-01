// The parts of the Objective-C runtime and of Foundation that the host tests of
// the PDF cross-reference limits need.
// clang-format off

#include <stdarg.h>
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
#define NSNotAnIntMapKey ((const void *) 0x80000000)

// A map table as a plain list. It counts how often it is read, and compares keys as entries when asked to.
typedef struct NSMapTable {
    BOOL entries;
    size_t count;
    const void *key[2048], *value[2048];
} NSMapTable;
static int NSIntegerMapValueCallBacks, NSObjectMapValueCallBacks;
static int mapReads, generationReads;

static BOOL sameEntry(const void *a, const void *b);

static NSMapTable *O2PDFCreateIntegerMapTable(int values) {
    return calloc(1, sizeof(NSMapTable));
}

static BOOL NSMapMember(NSMapTable *table, const void *key, void **originalKey, void **value) {
    mapReads++;
    for (size_t i = 0; i < table->count; i++)
        if (table->entries ? sameEntry(table->key[i], key) : table->key[i] == key) {
            if (value != NULL)
                *value = (void *) table->value[i];
            return YES;
       }
    return NO;
}

static void *NSMapGet(NSMapTable *table, const void *key) {
    void *value = NULL;
    NSMapMember(table, key, NULL, &value);
    return value;
}

static void NSMapInsertIfAbsent(NSMapTable *table, const void *key, const void *value) {
    if (!NSMapMember(table, key, NULL, NULL)) {
        table->key[table->count] = key;
        table->value[table->count++] = value;
   }
}

static void NSMapInsert(NSMapTable *table, const void *key, const void *value) {
    size_t i = 0;
    while (i < table->count && !(table->entries ? sameEntry(table->key[i], key) : table->key[i] == key))
        i++;
    table->key[i] = key;
    table->value[i] = value;
    table->count += i == table->count;
}

// The table under test keeps its own reference.
static void NSFreeMapTable(NSMapTable *table) {
}

@interface Root {
  @public
    Class isa;
}
+ (id) alloc;
+ (Class) class;
- (id) retain;
- (id) autorelease;
- (void) release;
- (BOOL) isKindOfClass: (Class) kind;
@end
@implementation Root
+ (id) alloc { return class_createInstance(self, 0); }
+ (Class) class { return self; }
- (id) retain { return self; }
- (id) autorelease { return self; }
- (void) release {
}
- (BOOL) isKindOfClass: (Class) kind {
    for (Class c = isa; c != Nil; c = class_getSuperclass(c))
        if (c == kind)
            return YES;
    return NO;
}
@end

@interface NSArray : Root {
  @public
    id items[2048];
    int used;
}
- (int) count;
- (id) objectAtIndex: (int) index;
@end
@implementation NSArray
- (int) count { return used; }
- (id) objectAtIndex: (int) index { return items[index]; }
@end
@interface NSMutableArray : NSArray
+ (id) arrayWithObjects: (id) first, ...;
- (void) addObject: (id) object;
@end
@implementation NSMutableArray
+ (id) arrayWithObjects: (id) first, ... {
    NSMutableArray *array = [self alloc];
    va_list arguments;
    va_start(arguments, first);
    for (id object = first; object != nil; object = va_arg(arguments, id))
        [array addObject: object];
    va_end(arguments);
    return array;
}
- (void) addObject: (id) object {
    items[used++] = object;
}
@end

static NSUInteger O2PDFHashIntegers(O2PDFInteger first, O2PDFInteger second) {
    return first * 65599 + second;
}

@interface O2PDFxrefEntry : Root {
  @public
    O2PDFInteger _number, _generation;
}
- (id) initWithPosition: (O2PDFInteger) position number: (O2PDFInteger) number generation: (O2PDFInteger) generation;
+ (id) xrefEntryWithPosition: (O2PDFInteger) position number: (O2PDFInteger) number generation: (O2PDFInteger) generation;
- (O2PDFInteger) number;
- (O2PDFInteger) generation;
- (NSUInteger) hash;
@end
@implementation O2PDFxrefEntry
- (id) initWithPosition: (O2PDFInteger) position number: (O2PDFInteger) number generation: (O2PDFInteger) generation {
    _number = number;
    _generation = generation;
    return self;
}
+ (id) xrefEntryWithPosition: (O2PDFInteger) position number: (O2PDFInteger) number generation: (O2PDFInteger) generation {
    return [[self alloc] initWithPosition: position number: number generation: generation];
}
- (O2PDFInteger) number { return _number; }
- (O2PDFInteger) generation {
    generationReads++;
    return _generation;
}
#include "entry-hash.inc"
@end

static BOOL sameEntry(const void *a, const void *b) {
    const O2PDFxrefEntry *first = a, *second = b;
    return first->_number == second->_number && first->_generation == second->_generation;
}
