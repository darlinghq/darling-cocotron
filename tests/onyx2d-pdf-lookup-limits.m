// Checks that the work of looking up the numbered objects of a PDF document is
// limited. Run tests/onyx2d-pdf-lookup-limits.sh, which extracts the methods
// under test from Onyx2D.
// clang-format off

#include "onyx2d-pdf-limits-stubs.h"

// An object stream and the reader of its header.
enum { HELD = 500, FIRST = 8 };
static char streamBytes[FIRST + 3 * HELD];
// Settings for the next stream.
static int variantB, depth, deepest, integerReads, parses;
static long firstValue = FIRST;

static int O2PDFScanInteger(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *end,
                            O2PDFInteger *value) {
    integerReads++;
    if (position >= 2 * HELD)
        return 0;
    *value = position % 2 == 0 ? 100 + position / 2 : position / 2;
    *end = position + 1;
    return 1;
}

typedef enum { kO2PDFObjectTypeStream } O2PDFObjectType;
@interface O2PDFObject : Root {
  @public
    int position;
}
@end
@implementation O2PDFObject @end

static int O2PDFParseObject(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *end,
                            O2PDFObject **object, id xref) {
    parses++;
    *object = [O2PDFObject alloc];
    (*object)->position = position;
    *end = position + 1;
    return 1;
}

@interface NSData : Root
+ (id) data;
- (const void *) bytes;
- (NSUInteger) length;
@end
@implementation NSData
+ (id) data { return nil; }
- (const void *) bytes { return streamBytes; }
- (NSUInteger) length { return sizeof(streamBytes); }
@end

@interface O2PDFStream : Root
- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value;
- (id) dictionary;
- (NSData *) data;
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value;
@end

@interface O2PDFxref : Root {
  @public
    NSMapTable *_numberToEntries, *_entries, *_objectStreams, *_objectStreamOffsets;
    NSMutableArray *_entriesInOrder;
    O2PDFxref *_previous;
    BOOL _merged, _readingObjectStream;
}
- (id) objectAtNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
- (O2PDFObject *) objectNumber: (O2PDFInteger) number inObjectStream: (O2PDFInteger) streamNumber;
- (O2PDFxrefEntry *) entryWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
- (void) addEntry: (O2PDFxrefEntry *) entry;
- (BOOL) takeScannedBytes: (O2PDFInteger) count;
- (BOOL) mayDecodeObjectStream: (O2PDFInteger) number;
- (BOOL) allowScanOf: (O2PDFInteger) length ofObjectStream: (O2PDFInteger) number;
@end
static long scanned;

@implementation O2PDFxref
- (id) objectAtNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation { return [O2PDFStream alloc]; }
- (BOOL) takeScannedBytes: (O2PDFInteger) count {
    scanned += count;
    return YES;
}
- (BOOL) mayDecodeObjectStream: (O2PDFInteger) number { return YES; }
- (BOOL) allowScanOf: (O2PDFInteger) length ofObjectStream: (O2PDFInteger) number { return YES; }
#include "xref.inc"
@end

static O2PDFxref *current;

@implementation O2PDFStream
- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value {
    *(id *) value = self;
    return YES;
}
- (id) dictionary { return self; }
- (NSData *) data { return [NSData alloc]; }
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value {
    if (variantB && depth < 10) {
        if (++depth > deepest)
            deepest = depth;
        [current objectNumber: 100 inObjectStream: 8];
        depth--;
    }
    *value = key[0] == 'N' ? HELD : firstValue;
    return YES;
}
@end

static O2PDFxref *emptyTable(void) {
    O2PDFxref *table = [O2PDFxref alloc];
    table->_numberToEntries = O2PDFCreateIntegerMapTable(0);
    table->_entries = O2PDFCreateIntegerMapTable(0);
    table->_entries->entries = YES;
    table->_objectStreams = O2PDFCreateIntegerMapTable(0);
    table->_objectStreamOffsets = O2PDFCreateIntegerMapTable(0);
    table->_entriesInOrder = [NSMutableArray alloc];
    return table;
}

int main(void) {
    O2PDFxref *xref = emptyTable();
    int found = 0;
    for (int i = 0; i < HELD; i++) {
        O2PDFObject *object = [xref objectNumber: 100 + i inObjectStream: 7];
        found += object != nil && object->position == FIRST + i;
    }
    check("objects found", found == HELD, found, HELD);
    check("header counted", scanned == 2 * HELD, scanned, 2 * HELD);
    check("work limit 1", integerReads <= 2 * HELD, integerReads, 2 * HELD);
    check("absent object", [xref objectNumber: 99 inObjectStream: 7] == nil, 0, 0);

    enum { LISTED = 1000 };
    O2PDFxrefEntry *entries[LISTED];
    for (int i = 0; i < LISTED; i++) {
        entries[i] = [O2PDFxrefEntry xrefEntryWithPosition: 0 number: 5 generation: i];
        [xref addEntry: entries[i]];
    }
    generationReads = 0;
    found = 0;
    for (int i = 0; i < LISTED; i++)
        found += [xref entryWithNumber: 5 generation: i] == entries[i];
    check("entries found", found == LISTED, found, LISTED);
    check("work limit 2", generationReads <= LISTED, generationReads, LISTED);
    check("absent entry", [xref entryWithNumber: 5 generation: LISTED] == nil, 0, 0);
    check("work limit 3", [entries[0] hash] != [entries[1] hash], 0, 0);
    [xref addEntry: [O2PDFxrefEntry xrefEntryWithPosition: 0 number: (long) NSNotAnIntMapKey generation: 0]];
    check("number 1", [xref->_entriesInOrder count] == LISTED, [xref->_entriesInOrder count], LISTED);

    parses = 0;
    firstValue = -4 * HELD;
    check("position 1", [emptyTable() objectNumber: 101 inObjectStream: 7] == nil && parses == 0,
          parses, 0);
    firstValue = FIRST;

    variantB = 1;
    current = emptyTable();
    check("object found", [current objectNumber: 101 inObjectStream: 7] != nil, 0, 0);
    check("work limit 4", deepest <= 2, deepest, 2);

    return failures != 0;
}
