#import <Foundation/NSDictionary.h>
#import <Foundation/NSData.h>
#import <Foundation/NSValue.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFObject_R.h>
#import <Onyx2D/O2PDFStream.h>
#import <Onyx2D/O2PDFString.h>
#import <Onyx2D/O2PDFUpdate.h>
#import <Onyx2D/O2PDFUpdateCheck.h>
#import <Onyx2D/O2PDFxref.h>
#import <Onyx2D/O2PDFxrefEntry.h>
#include <stdlib.h>
#include <string.h>

// ISO 32000-1 annex C, table C.1, as remembered: at most 8,388,607 indirect objects.
enum { kMaximumObjectNumber = 8388607, kMaximumDepth = 100 };

static void appendFormat(NSMutableData *output, const char *format, ...) {
    char text[128];
    va_list arguments;

    va_start(arguments, format);
    int length = vsnprintf(text, sizeof(text), format, arguments);
    va_end(arguments);
    [output appendBytes: text length: length];
}

static void appendString(NSMutableData *output, const char *string) {
    [output appendBytes: string length: strlen(string)];
}

// 7.3.5. The parser keeps a "#00" it read as those three characters, which would be written as another name.
static BOOL appendName(NSMutableData *output, const char *name) {
    if (strstr(name, "#00") != NULL) {
        NSLog(@"O2PDFUpdate: a name with #00");
        return NO;
    }
    appendString(output, "/");
    for (; *name != '\0'; name++) {
        unsigned char c = *name;

        if (c < 0x21 || c > 0x7E || strchr("#()<>[]{}/%", c) != NULL)
            appendFormat(output, "#%02X", c);
        else
            [output appendBytes: &c length: 1];
    }
    return YES;
}

static void appendHexString(NSMutableData *output, const unsigned char *bytes, NSUInteger length) {
    appendString(output, "<");
    for (NSUInteger i = 0; i < length; i++)
        appendFormat(output, "%02X", bytes[i]);
    appendString(output, ">");
}

typedef struct {
    const char *key;
    O2PDFObject *value;
} Member;

static void collectMember(const char *key, O2PDFObject *value, void *info) {
    Member member = {key, value};
    [(NSMutableData *) info appendBytes: &member length: sizeof(member)];
}

static int compareMembers(const void *a, const void *b) {
    return strcmp(((const Member *) a)->key, ((const Member *) b)->key);
}

static BOOL appendValue(NSMutableData *output, O2PDFObject *object, O2PDFxref *xref, int depth);

// "<< " and the entries in the order of their keys, without those named in `skip`; the caller closes it.
static BOOL appendMembers(NSMutableData *output, O2PDFDictionary *dictionary, const char *const *skip,
                          O2PDFxref *xref, int depth) {
    NSMutableData *members = [NSMutableData data];

    // Written out, it would lose the entry it does not hold.
    if ([dictionary hasLeftOutName]) {
        NSLog(@"O2PDFUpdate: a dictionary that was not read in full");
        return NO;
    }
    [dictionary applyRawFunction: collectMember info: members];
    Member *member = [members mutableBytes];
    NSUInteger count = [members length] / sizeof(Member);
    if (count > 1)
        qsort(member, count, sizeof(Member), compareMembers);

    appendString(output, "<< ");
    for (NSUInteger i = 0; i < count; i++) {
        const char *const *skipped = skip;

        while (skipped != NULL && *skipped != NULL && strcmp(*skipped, member[i].key) != 0)
            skipped++;
        if (skipped != NULL && *skipped != NULL)
            continue;
        if (!appendName(output, member[i].key))
            return NO;
        appendString(output, " ");
        if (!appendValue(output, member[i].value, xref, depth + 1))
            return NO;
        appendString(output, " ");
    }
    return YES;
}

// A direct value or a reference, as 7.3 spells it. NO, with the reason logged, for anything else.
static BOOL appendValue(NSMutableData *output, O2PDFObject *object, O2PDFxref *xref, int depth) {
    if (depth > kMaximumDepth) {
        NSLog(@"O2PDFUpdate: a value nests too deeply or contains itself");
        return NO;
    }

    switch ([object objectTypeNoParsing]) {
    case kO2PDFObjectTypeNull:
        appendString(output, "null");
        return YES;

    case kO2PDFObjectTypeBoolean: {
        O2PDFBoolean value;
        [object checkForType: kO2PDFObjectTypeBoolean value: &value];
        appendString(output, value ? "true" : "false");
        return YES;
    }
    case kO2PDFObjectTypeInteger: {
        O2PDFInteger value;
        [object checkForType: kO2PDFObjectTypeInteger value: &value];
        // The scanner keeps a number too large for an integer as the largest one.
        if (value == NSIntegerMax || value == -NSIntegerMax) {
            NSLog(@"O2PDFUpdate: an integer too large to have been read");
            return NO;
        }
        appendFormat(output, "%ld", (long) value);
        return YES;
    }
    case kO2PDFObjectTypeReal: {
        O2PDFReal value;
        [object checkForType: kO2PDFObjectTypeReal value: &value];
        // 7.3.3 has no exponential notation, infinity or NaN.
        if (!isfinite(value) || fabs(value) >= 1e18) {
            NSLog(@"O2PDFUpdate: a real number that cannot be written");
            return NO;
        }
        // Ten decimals, put together from integers: %f takes its decimal point from the locale.
        double magnitude = fabs((double) value);
        unsigned long long whole = magnitude;
        unsigned long long part = (magnitude - whole) * 1e10 + 0.5;
        if (part >= 10000000000ULL) {
            whole++;
            part = 0;
        }
        if (value != 0 && whole == 0 && part == 0) {
            NSLog(@"O2PDFUpdate: a real number too small to be written");
            return NO;
        }
        appendFormat(output, "%s%llu", value < 0 ? "-" : "", whole);
        if (part != 0) {
            int digits = 10;
            for (; part % 10 == 0; part /= 10)
                digits--;
            appendFormat(output, ".%0*llu", digits, part);
        }
        return YES;
    }
    case kO2PDFObjectTypeName: {
        const char *name;
        [object checkForType: kO2PDFObjectTypeName value: &name];
        return appendName(output, name);
    }
    case kO2PDFObjectTypeString:
        appendHexString(output, [(O2PDFString *) object bytes], [(O2PDFString *) object length]);
        return YES;

    case kO2PDFObjectTypeArray: {
        O2PDFArray *array = (O2PDFArray *) object;

        appendString(output, "[ ");
        for (NSUInteger i = 0; i < [array count]; i++) {
            if (!appendValue(output, [array objectAtIndex: i], xref, depth + 1))
                return NO;
            appendString(output, " ");
        }
        appendString(output, "]");
        return YES;
    }
    case kO2PDFObjectTypeDictionary:
        if (!appendMembers(output, (O2PDFDictionary *) object, NULL, xref, depth))
            return NO;
        appendString(output, ">>");
        return YES;

    case O2PDFObjectType_R: {
        O2PDFObject_R *reference = (O2PDFObject_R *) object;

        // Another document's numbers mean something else here.
        if ([reference xref] != xref) {
            NSLog(@"O2PDFUpdate: a reference into another document");
            return NO;
        }
        appendFormat(output, "%ld %ld R", (long) [reference objectNumber], (long) [reference generation]);
        return YES;
    }
    default:
        // A stream is an indirect object of its own (7.3.8).
        NSLog(@"O2PDFUpdate: a value that cannot be written here: %@", [object class]);
        return NO;
    }
}

// Whether "N G obj" is at the offset, which may have white space before it; -1 stands for any number or generation.
static BOOL isObjectAt(NSData *data, long offset, long number, long generation) {
    const char *bytes = [data bytes];
    long length = [data length];
    long expected[2] = {number, generation};

    if (offset < 0)
        return NO;
    for (int i = 0; i < 3; i++) {
        while (offset < length && strchr("\r\n\t\f ", bytes[offset]) != NULL)
            offset++;
        if (i == 2)
            break;
        long value = 0, start = offset;
        while (offset < length && bytes[offset] >= '0' && bytes[offset] <= '9' && value <= kMaximumObjectNumber)
            value = value * 10 + (bytes[offset++] - '0');
        if (offset == start || (expected[i] >= 0 && value != expected[i]))
            return NO;
    }
    return length - offset >= 3 && memcmp(bytes + offset, "obj", 3) == 0;
}

// Whether the object of the file is a dictionary, or a stream with one, that was not read in full.
static BOOL isReadInPart(O2PDFObject *object) {
    O2PDFDictionary *dictionary;
    O2PDFStream *stream;

    if ([object checkForType: kO2PDFObjectTypeStream value: &stream])
        dictionary = [stream dictionary];
    else if (![object checkForType: kO2PDFObjectTypeDictionary value: &dictionary])
        return NO;
    return [dictionary hasLeftOutName];
}

@implementation O2PDFUpdate

// Finds the section the file ends with, for Prev (7.5.6) and to continue in its kind (7.5.4, 7.5.8).
- (BOOL) readBase {
    const char *bytes = [_base bytes];
    long length = [_base length];
    O2PDFObject *encryption;

    if (_xref == nil || [_base length] > 0x7FFFFFFF) {
        NSLog(@"O2PDFUpdate: no file, or one over 2 GB");
        return NO;
    }
    // What was left unread may forbid the update.
    if ([_xref limitReached]) {
        NSLog(@"O2PDFUpdate: the document was not read in full");
        return NO;
    }
    // A reference that leads nowhere for this parser may lead to the dictionary for another reader: only a literal
    // null says that the file is not encrypted.
    encryption = [[_xref trailer] rawObjectForKey: "Encrypt"];
    if (encryption != nil && [encryption objectTypeNoParsing] != kO2PDFObjectTypeNull) {
        NSLog(@"O2PDFUpdate: the document is encrypted");
        return NO;
    }
    _previous = [_xref startxref];
    while (_previous >= 0 && _previous < length && strchr("\r\n\t\f ", bytes[_previous]) != NULL)
        _previous++;
    _streamSection = !(_previous >= 0 && length - _previous >= 4 && memcmp(bytes + _previous, "xref", 4) == 0);
    if (_streamSection && !isObjectAt(_base, _previous, -1, -1)) {
        NSLog(@"O2PDFUpdate: startxref does not lead to a cross-reference section");
        return NO;
    }
    _firstNewNumber = _nextNewNumber = MAX([_xref objectNumberLimit], 1);
    if (_firstNewNumber > kMaximumObjectNumber) {
        NSLog(@"O2PDFUpdate: no object number is left");
        return NO;
    }
    return YES;
}

- (id) initWithDocument: (O2PDFDocument *) document {
    _document = [document retain];
    _xref = [document xref];
    _base = [_xref data];
    _objects = [NSMutableDictionary new];
    if (![self readBase]) {
        [self release];
        return nil;
    }
    return self;
}

- (void) dealloc {
    [_document release];
    [_objects release];
    [super dealloc];
}

- (O2PDFInteger) reserveObjectNumber {
    return _nextNewNumber++;
}

- (void) setObject: (O2PDFObject *) object forNumber: (O2PDFInteger) number {
    [_objects setObject: object forKey: [NSNumber numberWithLong: number]];
}

// The generation the object is written with, or -1 for a number that is neither in the file nor reserved, or whose
// object is not where the file says.
- (long) generationForNumber: (long) number {
    O2PDFxrefEntry *entry = [_xref entryWithNumber: number];

    if (entry == nil)
        return number >= _firstNewNumber && number < _nextNewNumber ? 0 : -1;
    // 7.5.7: an object of an object stream has generation 0.
    if ([entry objectStream] >= 0)
        return 0;
    if ([entry generation] > 65535 || !isObjectAt(_base, [entry position], number, [entry generation]))
        return -1;
    return [entry generation];
}

- (BOOL) appendObject: (O2PDFObject *) object to: (NSMutableData *) output {
    if ([object objectTypeNoParsing] == kO2PDFObjectTypeStream) {
        static const char *const skip[] = {"Length", NULL};
        O2PDFStream *stream = (O2PDFStream *) object;
        // The bytes as the file keeps them, filters and all.
        NSData *raw = [stream mutableData];

        if (!appendMembers(output, [stream dictionary], skip, _xref, 0))
            return NO;
        appendFormat(output, "/Length %lu >>\nstream\n", (unsigned long) [raw length]);
        [output appendData: raw];
        appendString(output, "\nendstream");
        return YES;
    }
    return appendValue(output, object, _xref, 0);
}

// The entries of the newest trailer, without those that describe its own section (7.5.5, 7.5.8.2), and with the
// second file identifier renewed (14.4).
- (BOOL) appendTrailerMembersTo: (NSMutableData *) output {
    // The names after "ID" belong to a cross-reference stream.
    static const char *const ofStream[] = {"XRefStm", "Prev",   "Size",        "ID", "Encrypt",      "Type",    "W",
                                           "Index",   "Length", "Filter",      "DL", "F",            "FFilter",
                                           "DecodeParms", "FDecodeParms", NULL};
    static const char *const ofTable[] = {"XRefStm", "Prev", "Size", "ID", "Encrypt", NULL};
    O2PDFDictionary *trailer = [_xref trailer];
    O2PDFArray *identifiers;
    O2PDFString *first;
    O2PDFObject *identifier;

    if (!appendMembers(output, trailer, _streamSection ? ofStream : ofTable, _xref, 0))
        return NO;
    if ([trailer getArrayForKey: "ID" value: &identifiers] && [identifiers count] == 2 &&
        [identifiers getStringAtIndex: 0 value: &first]) {
        unsigned char renewed[16];

        arc4random_buf(renewed, sizeof(renewed));
        appendString(output, "/ID [ ");
        appendHexString(output, [first bytes], [first length]);
        appendString(output, " ");
        appendHexString(output, renewed, sizeof(renewed));
        appendString(output, " ] ");
    } else if ([trailer getObjectForKey: "ID" value: &identifier]) {
        NSLog(@"O2PDFUpdate: the file identifier is not two strings");
        return NO;
    }
    return YES;
}

// 7.5.4 or 7.5.8, for the objects at `offsets`, both in ascending order of their numbers.
- (BOOL) appendSectionTo: (NSMutableData *) output
                 numbers: (const long *) numbers
             generations: (const long *) generations
                 offsets: (const unsigned long *) offsets
                   count: (NSUInteger) count
{
    unsigned long section = [output length];
    long size = MAX([_xref objectNumberLimit], numbers[count - 1] + 1);
    // A cross-reference stream is an object too, and lists itself.
    long own = _nextNewNumber;
    NSUInteger entries = _streamSection ? count + 1 : count;
    NSMutableData *table = [NSMutableData data], *index = [NSMutableData data];

    for (NSUInteger i = 0, end; i < entries; i = end) {
        long first = i < count ? numbers[i] : own;

        for (end = i + 1; end < entries && (end < count ? numbers[end] : own) == first + (long) (end - i); end++)
            ;
        if (_streamSection)
            appendFormat(index, "%ld %lu ", first, (unsigned long) (end - i));
        else
            appendFormat(table, "%ld %lu\n", first, (unsigned long) (end - i));
        for (NSUInteger j = i; j < end; j++) {
            unsigned long offset = j < count ? offsets[j] : section;
            long generation = j < count ? generations[j] : 0;

            if (_streamSection) {
                unsigned char entry[7] = {1, offset >> 24, offset >> 16, offset >> 8, offset,
                                          generation >> 8, generation};
                [table appendBytes: entry length: sizeof(entry)];
            } else
                appendFormat(table, "%010lu %05ld n\r\n", offset, generation);
        }
    }

    if (_streamSection) {
        size = MAX(size, own + 1);
        appendFormat(output, "%ld 0 obj\n", own);
    } else {
        appendString(output, "xref\n");
        [output appendData: table];
        appendString(output, "trailer\n");
    }
    if (![self appendTrailerMembersTo: output])
        return NO;
    if (_streamSection) {
        appendString(output, "/Type /XRef /W [ 1 4 2 ] /Index [ ");
        [output appendData: index];
        appendFormat(output, "] /Length %lu ", (unsigned long) [table length]);
    }
    appendFormat(output, "/Prev %ld /Size %ld >>\n", _previous, size);
    if (_streamSection) {
        appendString(output, "stream\n");
        [output appendData: table];
        appendString(output, "\nendstream\nendobj\n");
    }
    appendFormat(output, "startxref\n%lu\n%%%%EOF\n", section);
    return YES;
}

- (NSData *) data {
    NSUInteger count = [_objects count];

    // Left unset, a reference to it would dangle, and the next update would hand the number out again.
    for (long number = _firstNewNumber; number < _nextNewNumber; number++)
        if ([_objects objectForKey: [NSNumber numberWithLong: number]] == nil) {
            NSLog(@"O2PDFUpdate: object %ld is reserved and has no value", number);
            return nil;
        }

    if (count == 0)
        return _base;

    NSArray *keys = [[_objects allKeys] sortedArrayUsingSelector: @selector(compare:)];
    NSMutableData *arrays = [NSMutableData dataWithLength: count * (2 * sizeof(long) + sizeof(unsigned long))];
    long *numbers = [arrays mutableBytes];
    long *generations = numbers + count;
    unsigned long *offsets = (unsigned long *) (generations + count);
    NSMutableData *output = [NSMutableData dataWithData: _base];
    char last = ((const char *) [_base bytes])[[_base length] - 1];

    // Or the first object would join the %%EOF comment (7.2.3).
    if (last != '\n' && last != '\r')
        appendString(output, "\n");

    for (NSUInteger i = 0; i < count; i++) {
        NSNumber *key = [keys objectAtIndex: i];

        numbers[i] = [key longValue];
        generations[i] = [self generationForNumber: numbers[i]];
        if (generations[i] < 0) {
            NSLog(@"O2PDFUpdate: object %ld is neither reserved nor where the file says", numbers[i]);
            return nil;
        }
        // Also when the new value is a copy, which does not carry the mark.
        if (numbers[i] < _firstNewNumber &&
            isReadInPart([_xref objectAtNumber: numbers[i] generation: generations[i]])) {
            NSLog(@"O2PDFUpdate: object %ld was not read in full", numbers[i]);
            return nil;
        }
        offsets[i] = [output length];
        appendFormat(output, "%ld %ld obj\n", numbers[i], generations[i]);
        if (![self appendObject: [_objects objectForKey: key] to: output])
            return nil;
        appendString(output, "\nendobj\n");
    }

    if (![self appendSectionTo: output
                       numbers: numbers
                   generations: generations
                       offsets: offsets
                         count: count])
        return nil;

    const char *wrong = O2PDFUpdateCheckBytes([output bytes], [output length], [_base bytes], [_base length],
                                              numbers, count);
    if (wrong != NULL) {
        NSLog(@"O2PDFUpdate: the update failed its check: %s", wrong);
        return nil;
    }
    // Asked again: reading goes on after the start.
    if ([_xref limitReached]) {
        NSLog(@"O2PDFUpdate: the document was not read in full");
        return nil;
    }
    return output;
}

@end
