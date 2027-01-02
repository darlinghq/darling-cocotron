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

#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSString.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFObject_const.h>
#import <Onyx2D/O2PDFScanner.h>
#import <Onyx2D/O2PDFStream.h>
#import <Onyx2D/O2PDFxref.h>
#import <Onyx2D/O2PDFSecurity.h>
#import <Onyx2D/O2PDFxrefEntry.h>

// Limits the work per document: the bytes of the strings and names read from it,
// far more than the text of a document of some hundred MiB.
#define O2PDF_STRING_LIMIT (256 * 1024 * 1024)
// And the bytes of the file and of its object streams that are scanned: this
// many times the length of the file, which is taken to be 256 KiB at least, and
// twice the decoded length of each object stream.
#define O2PDF_SCAN_FACTOR 4
#define O2PDF_STREAM_FACTOR 2
// The decoded bytes of object streams read: this many times the same length.
#define O2PDF_DECODED_FACTOR 32
#define O2PDF_SCAN_FLOOR (256 * 1024)
// How deep reading one object may lead into others.
#define O2PDF_DEPTH_LIMIT 32

@implementation O2PDFxref

- initWithData: (NSData *) data {
    _data = [data retain];
    _previous = nil;
    _numberToEntries =
            O2PDFCreateIntegerMapTable(NSNonRetainedObjectMapValueCallBacks);
    _entries = NSCreateMapTable(NSNonRetainedObjectMapKeyCallBacks,
                                NSNonRetainedObjectMapValueCallBacks, 0);
    _entryToObject = NSCreateMapTable(NSNonRetainedObjectMapKeyCallBacks,
                                      NSObjectMapValueCallBacks, 0);
    _entriesInOrder = [NSMutableArray new];
    _trailer = nil;
    _stringBytesLeft = O2PDF_STRING_LIMIT;

    NSUInteger counted = MAX([data length], O2PDF_SCAN_FLOOR);

    _scanBytesLeft = counted > NSIntegerMax / O2PDF_SCAN_FACTOR
                             ? NSIntegerMax
                             : counted * O2PDF_SCAN_FACTOR;
    _decodedBytesLeft = counted > NSIntegerMax / O2PDF_DECODED_FACTOR
                                ? NSIntegerMax
                                : counted * O2PDF_DECODED_FACTOR;
    _objectStreams = O2PDFCreateIntegerMapTable(NSObjectMapValueCallBacks);
    _objectStreamOffsets =
            O2PDFCreateIntegerMapTable(NSObjectMapValueCallBacks);
    _countedStreams = O2PDFCreateIntegerMapTable(NSIntegerMapValueCallBacks);
    return self;
}

- (void) dealloc {
    [_data release];
    [_previous release];
    NSFreeMapTable(_numberToEntries);
    NSFreeMapTable(_entries);
    NSFreeMapTable(_entryToObject);
    [_entriesInOrder release];
    [_trailer release];
    NSFreeMapTable(_objectStreams);
    NSFreeMapTable(_objectStreamOffsets);
    NSFreeMapTable(_countedStreams);
    [_security release];
    [_replacedObjects release];
    [super dealloc];
}

- (void) shareLimitsOf: (O2PDFxref *) newest {
    _limitOwner = newest;
}

- (void) reachLimit {
    O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;

    owner->_limitReached = YES;
}

- (BOOL) limitReached {
    O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;

    return owner->_limitReached;
}

// Counts `count` bytes against the limit of the document. NO once it is reached.
- (BOOL) takeStringBytes: (O2PDFInteger) count {
    O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;

    if (owner->_stringBytesLeft < 0)
        return NO;
    if (count > owner->_stringBytesLeft) {
        owner->_stringBytesLeft = -1;
        owner->_limitReached = YES;
        NSLog(@"O2PDF: a document holds more text than is read");
        return NO;
    }
    owner->_stringBytesLeft -= count;
    return YES;
}

- (BOOL) takeScannedBytes: (O2PDFInteger) count {
    O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;

    if (owner->_scanBytesLeft < 0)
        return NO;
    if (count > owner->_scanBytesLeft) {
        owner->_scanBytesLeft = -1;
        owner->_limitReached = YES;
        NSLog(@"O2PDF: a document is not read further");
        return NO;
    }
    owner->_scanBytesLeft -= count;
    return YES;
}

// Whether object stream `number` is to be decoded: not once the limit on
// decoded bytes is reached, unless it was counted before.
- (BOOL) mayDecodeObjectStream: (O2PDFInteger) number {
    O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;

    return owner->_decodedBytesLeft >= 0 ||
           NSMapGet(owner->_countedStreams, (void *) number) != NULL;
}

// An object stream is usually much shorter in the file than decoded, so its
// decoded length raises the limit on scanning. Counted once for each stream:
// only the part of it that was not counted before. NO once the streams of the
// document decode to more than is read.
- (BOOL) allowScanOf: (O2PDFInteger) length ofObjectStream: (O2PDFInteger) number {
    O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;
    O2PDFInteger counted = (O2PDFInteger) NSMapGet(owner->_countedStreams, (void *) number);

    if (length <= counted)
        return YES;

    O2PDFInteger added = length - counted;

    if (added > owner->_decodedBytesLeft) {
        owner->_decodedBytesLeft = -1;
        owner->_limitReached = YES;
        NSLog(@"O2PDF: a document holds more object streams than are read");
        return NO;
    }
    owner->_decodedBytesLeft -= added;
    NSMapInsert(owner->_countedStreams, (void *) number, (void *) length);
    if (owner->_scanBytesLeft < 0)
        return YES;
    if (added > (NSIntegerMax - owner->_scanBytesLeft) / O2PDF_STREAM_FACTOR)
        owner->_scanBytesLeft = NSIntegerMax;
    else
        owner->_scanBytesLeft += added * O2PDF_STREAM_FACTOR;
    return YES;
}

- (BOOL) isByReference {
    return NO;
}

- (NSData *) data {
    return _data;
}

- (O2PDFxref *) previous {
    return _previous;
}

- (O2PDFxrefEntry *) entryWithNumber: (O2PDFInteger) number {
    id check = NSMapGet(_numberToEntries, (void *) number);

    if (check == nil)
        return [_previous entryWithNumber: number];
    return [check isKindOfClass: [NSArray class]] ? [check objectAtIndex: 0] : check;
}

- (O2PDFxrefEntry *) entryWithNumber: (O2PDFInteger) number
                          generation: (O2PDFInteger) generation
{
    O2PDFxrefEntry *name =
            [[O2PDFxrefEntry alloc] initWithPosition: 0
                                              number: number
                                          generation: generation];
    O2PDFxrefEntry *entry = NSMapGet(_entries, name);

    [name release];
    if (entry != nil)
        return entry;

    // A reference with another generation is to an undefined object (ISO
    // 32000-1 7.3.10). Answering it with an entry of this number would keep the
    // null it reads as for the entry's own generation too.
    if (_merged || NSMapGet(_numberToEntries, (void *) number) != nil)
        return nil;
    return [_previous entryWithNumber: number generation: generation];
}

- (O2PDFObject *) objectAtNumber: (O2PDFInteger) number
                      generation: (O2PDFInteger) generation
{
    O2PDFxrefEntry *lookup = [self entryWithNumber: number
                                        generation: generation];

    if (lookup == nil)
        return [O2PDFObject_const pdfObjectWithMissingObject];
    else {
        O2PDFObject *result = NSMapGet(_entryToObject, lookup);

        if (result == nil) {
            O2PDFxref *owner = _limitOwner != nil ? _limitOwner : self;

            // Limits the work per document. Not kept: the object may be
            // reached by a shorter way.
            if (owner->_depth >= O2PDF_DEPTH_LIMIT) {
                owner->_limitReached = YES;
                return [O2PDFObject_const pdfObjectWithNull];
            }
            owner->_depth++;
            @try {

                // What is found if reading the object leads back to it.
                NSMapInsert(_entryToObject, lookup, [O2PDFObject_const pdfObjectWithNull]);

                if ([lookup objectStream] >= 0)
                    result = [self objectNumber: number
                                 inObjectStream: [lookup objectStream]];
                else if (!O2PDFParseIndirectObject(_data, [lookup position], &result,
                                                   number, generation, self))
                    result = nil;
                else if (_security != nil && number != _encryptObjectNumber)
                    // What an object stream holds is decrypted with the stream, so only objects of the file are.
                    [result decryptWithSecurity: _security objectNumber: number generation: generation];
                // An object that only refers to another one stands for that one.
                if ([result objectTypeNoParsing] == O2PDFObjectType_R)
                    result = [result realObject];
                if (result == nil)
                    result = [O2PDFObject_const pdfObjectWithNull];

                NSMapInsert(_entryToObject, lookup, result);
            } @finally {
                owner->_depth--;
            }
        }

        return result;
    }
}

// Object `number` stored in the object stream `streamNumber` (PDF 7.5.7): the
// stream's data begins with N pairs "number offset", offsets counted from
// First. Returns nil if it is not there.
// An object stream is not held in an object stream (ISO 32000-1 7.5.7), and
// nothing needed to read one is looked up in one: this limits the work.
- (O2PDFObject *) objectNumber: (O2PDFInteger) number
                inObjectStream: (O2PDFInteger) streamNumber
{
    O2PDFStream *stream;
    O2PDFInteger count, first, i, position = 0;

    NSData *decoded = nil;

    if (_readingObjectStream)
        return nil;
    _readingObjectStream = YES;
    @try {
        if ([[self objectAtNumber: streamNumber generation: 0]
                    checkForType: kO2PDFObjectTypeStream
                           value: &stream] &&
            [[stream dictionary] getIntegerForKey: "N" value: &count] &&
            [[stream dictionary] getIntegerForKey: "First" value: &first]) {
            decoded = NSMapGet(_objectStreams, (void *) streamNumber);
            if (decoded == nil && [self mayDecodeObjectStream: streamNumber]) {
                // Limits the work per document.
                if ((decoded = [stream data]) == nil)
                    decoded = [NSData data];
                if ([self allowScanOf: [decoded length] ofObjectStream: streamNumber])
                    NSMapInsert(_objectStreams, (void *) streamNumber, decoded);
                else
                    decoded = nil;
            }
        }
    } @finally {
        _readingObjectStream = NO;
    }
    if (decoded == nil)
        return nil;

    const char *bytes = [decoded bytes];
    unsigned length = [decoded length];
    // Limits the work per document.
    NSMapTable *offsets = NSMapGet(_objectStreamOffsets, (void *) streamNumber);

    if (offsets == NULL) {
        offsets = O2PDFCreateIntegerMapTable(NSIntegerMapValueCallBacks);
        for (i = 0; i < count; i++) {
            O2PDFInteger objectNumber, offset;

            if (!O2PDFScanInteger(bytes, length, position, &position,
                                  &objectNumber) ||
                !O2PDFScanInteger(bytes, length, position, &position, &offset))
                break;
            // The first listing of a number counts. The map cannot hold its
            // marker of a missing key.
            if ((const void *) objectNumber != NSNotAnIntMapKey)
                NSMapInsertIfAbsent(offsets, (void *) objectNumber,
                                    (void *) offset);
        }
        // Limits the work per document.
        [self takeScannedBytes: position];
        NSMapInsert(_objectStreamOffsets, (void *) streamNumber, offsets);
        NSFreeMapTable(offsets);
    }

    O2PDFObject *object;
    O2PDFInteger end;
    void *offset;

    if (!NSMapMember(offsets, (void *) number, NULL, &offset))
        return nil;
    if (first < 0 || (O2PDFInteger) offset < 0 || first >= length ||
        (O2PDFInteger) offset >= length - first)
        return nil;
    position = first + (O2PDFInteger) offset;
    if (!O2PDFParseObject(bytes, length, position, &end, &object, self))
        return nil;
    return object;
}

- (O2PDFDictionary *) trailer {
    return _trailer;
}

- (O2PDFInteger) startxref {
    return _startxref;
}

- (void) setStartxref: (O2PDFInteger) offset {
    _startxref = offset;
}

- (O2PDFInteger) objectNumberLimit {
    O2PDFInteger limit = 0;

    for (O2PDFxref *table = self; table != nil; table = table->_previous) {
        O2PDFInteger size, i, count = [table->_entriesInOrder count];

        if ([table->_trailer getIntegerForKey: "Size" value: &size] && size > limit)
            limit = size;
        for (i = 0; i < count; i++) {
            O2PDFInteger number = [[table->_entriesInOrder objectAtIndex: i] number];

            if (number >= limit)
                limit = number + 1;
        }
    }
    return limit;
}

- (void) setPreviousTable: (O2PDFxref *) table {
    [_previous autorelease];
    _previous = [table retain];
}

// Limits the work per document: call once all sections are read.
- (void) mergePreviousTables {
    for (O2PDFxref *table = _previous; table != nil; table = table->_previous) {
        NSUInteger i, count = [table->_entriesInOrder count];

        for (i = 0; i < count; i++) {
            O2PDFxrefEntry *entry = [table->_entriesInOrder objectAtIndex: i];
            void *key = (void *) [entry number];
            O2PDFxrefEntry *listed = NSMapGet(_numberToEntries, key);

            // A number that a newer section lists hides every entry of it here.
            if (listed == nil)
                NSMapInsert(_numberToEntries, key, entry);
            else if (listed != NSMapGet(table->_numberToEntries, key))
                continue;
            NSMapInsertIfAbsent(_entries, entry, entry);
        }
    }
    _merged = YES;
}

- (void) addEntry: (O2PDFxrefEntry *) entry {
    // The map cannot hold its marker of a missing key.
    if ((const void *) [entry number] == NSNotAnIntMapKey)
        return;
    [_entriesInOrder addObject: entry];
    NSMapInsertIfAbsent(_numberToEntries, (void *) [entry number], entry);
    NSMapInsertIfAbsent(_entries, entry, entry);
}

- (void) addEntry: (O2PDFxrefEntry *) entry object: (O2PDFObject *) object {
    [self addEntry: entry];
    NSMapInsert(_entryToObject, entry, object);
}

- (void) setSecurity: (O2PDFSecurity *) security skippingObject: (O2PDFInteger) number {
    [security retain];
    [_security release];
    _security = security;
    _encryptObjectNumber = number;

    // Callers may still hold what was parsed without the key.
    if (_replacedObjects == nil)
        _replacedObjects = [NSMutableArray new];
    [_replacedObjects addObjectsFromArray: NSAllMapTableValues(_entryToObject)];
    NSResetMapTable(_entryToObject);
    NSResetMapTable(_objectStreams);
    NSResetMapTable(_objectStreamOffsets);

    [_previous setSecurity: security skippingObject: number];
}

- (void) setTrailer: (O2PDFDictionary *) trailer {
    [_trailer autorelease];
    _trailer = [trailer retain];
}

- (void) encodeWithPDFContext: (O2PDFContext *) encoder {
    unsigned startxref = [encoder length];
    int i, count = [_entriesInOrder count];

    [encoder appendCString: "xref\n"];
    [encoder appendFormat: @"%d %d\n", 1, count];
    for (i = 0; i < count; i++) {
        O2PDFxrefEntry *entry = [_entriesInOrder objectAtIndex: i];

        [encoder appendFormat: @"%010d %05d n \n", [entry position],
                               [entry generation]];
    }
    [_trailer setIntegerForKey: "Size"
                         value: [[_entriesInOrder lastObject] number] + 1];
    [encoder appendCString: "trailer\n"];
    [encoder encodePDFObject: _trailer];
    [encoder appendCString: "startxref\n"];
    [encoder appendFormat: @"%d\n", startxref];
    [encoder appendCString: "%%EOF\n"];
}

@end
