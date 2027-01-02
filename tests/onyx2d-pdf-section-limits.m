// Checks that the work of reading the cross-reference sections of a PDF document
// is limited. Run tests/onyx2d-pdf-section-limits.sh, which extracts the
// functions and methods under test from Onyx2D.
// clang-format off

#include "onyx2d-pdf-limits-stubs.h"

#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define debugError(...) NO

// A cross-reference stream whose data holds 500 entries.
static unsigned char streamBytes[1500];

@interface NSData : Root
- (const void *) bytes;
- (NSUInteger) length;
@end
@implementation NSData
- (const void *) bytes { return streamBytes; }
- (NSUInteger) length { return sizeof(streamBytes); }
@end

typedef enum { kO2PDFObjectTypeStream } O2PDFObjectType;
@interface O2PDFObject : Root @end
@implementation O2PDFObject @end
@interface O2PDFArray : Root
- (NSUInteger) count;
- (BOOL) getIntegerAtIndex: (NSUInteger) index value: (O2PDFInteger *) value;
@end
@implementation O2PDFArray
- (NSUInteger) count { return 3; }
- (BOOL) getIntegerAtIndex: (NSUInteger) index value: (O2PDFInteger *) value {
    *value = 1;
    return YES;
}
@end
@interface O2PDFDictionary : Root
- (BOOL) getNameForKey: (const char *) key value: (const char **) value;
- (BOOL) getArrayForKey: (const char *) key value: (O2PDFArray **) value;
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value;
@end
@implementation O2PDFDictionary
- (BOOL) getNameForKey: (const char *) key value: (const char **) value {
    *value = "XRef";
    return YES;
}
- (BOOL) getArrayForKey: (const char *) key value: (O2PDFArray **) value {
    *value = [O2PDFArray alloc];
    return key[0] == 'W';
}
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value {
    *value = 500;
    return YES;
}
@end
@interface O2PDFStream : Root
- (id) dictionary;
- (NSData *) data;
- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value;
@end
@implementation O2PDFStream
- (id) dictionary { return [O2PDFDictionary alloc]; }
- (NSData *) data { return [NSData alloc]; }
- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value {
    *(id *) value = self;
    return YES;
}
@end

// A section, with the object it lists and where it leads.
typedef struct {
    long prev, stream, number, generation;
} Section;

@interface O2PDFxref : Root {
  @public
    NSMapTable *_numberToEntries, *_entries;
    NSMutableArray *_entriesInOrder;
    O2PDFxref *_previous;
    BOOL _merged;
    Section section;
    BOOL reached;
}
- (id) initWithData: (NSData *) data;
- (void) shareLimitsOf: (O2PDFxref *) newest;
- (O2PDFxrefEntry *) entryWithNumber: (O2PDFInteger) number generation: (O2PDFInteger) generation;
- (void) addEntry: (O2PDFxrefEntry *) entry;
- (void) setPreviousTable: (O2PDFxref *) table;
- (void) mergePreviousTables;
- (void) setTrailer: (id) trailer;
- (id) trailer;
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value;
@end
static int limitsReached;

@implementation O2PDFxref
- (void) reachLimit {
    limitsReached++;
}
- (id) initWithData: (NSData *) data {
    _numberToEntries = O2PDFCreateIntegerMapTable(0);
    _entries = O2PDFCreateIntegerMapTable(0);
    _entries->entries = YES;
    _entriesInOrder = [NSMutableArray alloc];
    return self;
}
- (void) shareLimitsOf: (O2PDFxref *) newest {}
- (void) setTrailer: (id) trailer {}
- (id) trailer { return self; }
- (BOOL) getIntegerForKey: (const char *) key value: (O2PDFInteger *) value {
    *value = key[0] == 'P' ? section.prev : section.stream;
    return *value != 0;
}
#include "xref.inc"
- (void) setStartxref: (O2PDFInteger) offset {
}
@end

static int O2PDFParseIndirectObject(NSData *data, O2PDFInteger position, id *object, O2PDFInteger number,
                                    O2PDFInteger generation, O2PDFxref *xref) {
    *object = [O2PDFStream alloc];
    return 1;
}

// The reader of one stream section, which the reader of the sections calls with a simpler scanner.
typedef enum { O2PDFIdentifier_startxref } O2PDFIdentifierName;
@interface NSString : Root @end
@implementation NSString @end
@interface O2PDFObject_identifier : Root
- (O2PDFIdentifierName) identifier;
@end
@implementation O2PDFObject_identifier
- (O2PDFIdentifierName) identifier { return O2PDFIdentifier_startxref; }
@end
#define O2PDFScanInteger(bytes, length, position, end, value) (*(end) = 1, *(value) = 1, 1)
#define O2PDFParse_xrefStreamAtPosition readStreamSection
#include "stream.inc"
#undef O2PDFParse_xrefStreamAtPosition

static int O2PDFScanBackwardsToEOF(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *end) {
    return 1;
}
static int O2PDFScanBackwardsByLines(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *end,
                                     int lines) {
    return 1;
}
static int O2PDFScanIdentifier(const char *bytes, unsigned length, O2PDFInteger position, O2PDFInteger *end,
                               O2PDFObject_identifier **identifier) {
    *identifier = [O2PDFObject_identifier alloc];
    return 1;
}

// The sections of the file under test, by position; startxref leads to 1.
enum { SECTIONS = 1000 };
static Section sections[SECTIONS + 1], streams[SECTIONS + 1];
static O2PDFxrefEntry *listed[SECTIONS + 1];
static int sectionsRead, streamsRead, variantC;
static O2PDFInteger allowed;

static O2PDFxref *tableFor(Section section) {
    O2PDFxref *table = [[O2PDFxref alloc] initWithData: nil];
    table->section = section;
    return table;
}
static BOOL O2PDFParse_xrefAtPosition(NSData *data, O2PDFInteger position, O2PDFxref **xrefp, O2PDFxref *newest,
                                      O2PDFInteger *entriesLeft) {
    sectionsRead++;
    allowed = *entriesLeft;
    *xrefp = tableFor(sections[position]);
    listed[position] = [O2PDFxrefEntry xrefEntryWithPosition: 0 number: sections[position].number
                                                  generation: sections[position].generation];
    [*xrefp addEntry: listed[position]];
    [*xrefp addEntry: [O2PDFxrefEntry xrefEntryWithPosition: 0 number: sections[position].number
                                                 generation: sections[position].generation]];
    return YES;
}
static BOOL O2PDFParse_xrefStreamAtPosition(NSData *data, O2PDFInteger position, O2PDFxref **xrefp,
                                            O2PDFxref *newest, O2PDFInteger *entriesLeft) {
    streamsRead++;
    if (variantC) {
        *entriesLeft = -1;
        return NO;
    }
    *xrefp = tableFor(streams[position]);
    return YES;
}

#include "chain.inc"

static O2PDFxref *readSections(void) {
    O2PDFxref *chain = nil;
    sectionsRead = streamsRead = 0;
    return O2PDFParse_xref([NSData alloc], &chain) ? chain : nil;
}

int main(void) {
    O2PDFInteger left = 700;
    O2PDFxref *table = nil;
    BOOL first = readStreamSection([NSData alloc], 1, &table, nil, &left);
    check("first section", first && left == 200, left, 200);
    check("work limit 1", !readStreamSection([NSData alloc], 1, &table, nil, &left) && left < 0, left, -1);
    check("limit told", limitsReached == 1, limitsReached, 1);

    // One section.
    sections[1] = (Section){1, 0, 1, 0};
    readSections();
    check("work limit 2", sectionsRead == 1, sectionsRead, 1);
    check("work limit 3", allowed == 256 * 1024, allowed, 256 * 1024);

    // Number 5 is listed in generation 1 by the newest section and in generation 0 before it; number 6 twice.
    sections[1] = (Section){2, 0, 5, 1};
    sections[2] = (Section){3, 0, 5, 0};
    sections[3] = (Section){4, 0, 6, 0};
    sections[4] = (Section){5, 0, 6, 0};
    for (int i = 5; i <= SECTIONS; i++)
        sections[i] = (Section){i < SECTIONS ? i + 1 : 0, 0, i + 10, 0};
    O2PDFxref *chain = readSections();
    check("sections read", sectionsRead == SECTIONS, sectionsRead, SECTIONS);
    check("newest entry", [chain entryWithNumber: 5 generation: 1] == listed[1], 0, 0);
    check("older generation hidden", [chain entryWithNumber: 5 generation: 0] == nil, 0, 0);
    check("newer section first", [chain entryWithNumber: 6 generation: 0] == listed[3], 0, 0);
    check("oldest entry", [chain entryWithNumber: SECTIONS + 10 generation: 0] == listed[SECTIONS], 0, 0);
    mapReads = 0;
    int found = 0;
    for (int i = 0; i < SECTIONS; i++)
        found += [chain entryWithNumber: 2 * SECTIONS + i generation: 0] != nil;
    check("work limit 4", found == 0 && mapReads <= 3 * SECTIONS, mapReads, 3 * SECTIONS);

    // Three hybrid sections.
    sections[1] = (Section){2, 7, 1, 0};
    sections[2] = (Section){3, 7, 2, 0};
    sections[3] = (Section){0, 7, 3, 0};
    streams[7] = (Section){0, 0, 0, 0};
    readSections();
    check("work limit 5", streamsRead == 1, streamsRead, 1);

    // A hybrid file with an earlier section.
    sections[1] = (Section){7, 7, 1, 0};
    sections[7] = (Section){8, 0, 7, 0};
    sections[8] = (Section){0, 0, 8, 0};
    chain = readSections();
    check("earlier section", [chain entryWithNumber: 8 generation: 0] == listed[8], 0, 0);

    variantC = 1;
    sections[1] = (Section){0, 7, 1, 0};
    check("work limit 6", readSections() == nil, 0, 0);

    return failures != 0;
}
