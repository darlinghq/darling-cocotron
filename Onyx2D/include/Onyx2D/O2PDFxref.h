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

#import <Foundation/NSMapTable.h>
#import <Onyx2D/O2PDFObject.h>
@class NSData, NSMutableArray;

@class O2PDFObject;
@class O2PDFxrefEntry;
@class O2PDFDictionary;
@class O2PDFSecurity;

@interface O2PDFxref : NSObject {
    NSData *_data;
    O2PDFxref *_previous;
    // The first entry listed for each object number, and for each number and
    // generation.
    NSMapTable *_numberToEntries;
    NSMapTable *_entries;
    // Set once those two list the earlier sections too.
    BOOL _merged;
    NSMapTable *_entryToObject;
    NSMutableArray *_entriesInOrder;
    O2PDFDictionary *_trailer;
    // Decoded data of the object streams read so far, by object number. The
    // objects parsed from one may point into its bytes, so it stays alive.
    NSMapTable *_objectStreams;
    // For each of those streams, where each object it holds begins.
    NSMapTable *_objectStreamOffsets;
    BOOL _readingObjectStream;
    // The newest section, which counts for all of them; not retained.
    O2PDFxref *_limitOwner;
    O2PDFInteger _stringBytesLeft;
    O2PDFInteger _scanBytesLeft;
    int _depth;
    // The decoded length of each object stream that was counted.
    NSMapTable *_countedStreams;
    O2PDFInteger _decodedBytesLeft;
    BOOL _limitReached;
    O2PDFSecurity *_security;
    O2PDFInteger _encryptObjectNumber;
    NSMutableArray *_replacedObjects;
    O2PDFInteger _startxref;
}

- initWithData: (NSData *) data;

- (NSData *) data;

// Counts for `newest`, which holds this section, from now on.
- (void) shareLimitsOf: (O2PDFxref *) newest;
- (BOOL) takeStringBytes: (O2PDFInteger) count;
- (BOOL) takeScannedBytes: (O2PDFInteger) count;
- (BOOL) mayDecodeObjectStream: (O2PDFInteger) number;
- (BOOL) allowScanOf: (O2PDFInteger) length ofObjectStream: (O2PDFInteger) number;
// Set for good once a limit has left something of the document unread, page
// contents aside.
- (void) reachLimit;
- (BOOL) limitReached;

- (O2PDFxref *) previous;

- (O2PDFObject *) objectAtNumber: (O2PDFInteger) number
                      generation: (O2PDFInteger) generation;

- (O2PDFDictionary *) trailer;

// The entry of the newest section that lists the number, of any generation; free entries are not kept.
- (O2PDFxrefEntry *) entryWithNumber: (O2PDFInteger) number;

// The startxref value that ends the file, as written there. Set on the newest table only.
- (O2PDFInteger) startxref;
- (void) setStartxref: (O2PDFInteger) offset;

// The first object number above every /Size and every entry of this table and the ones before it.
- (O2PDFInteger) objectNumberLimit;

- (void) setPreviousTable: (O2PDFxref *) table;
// Call when all sections are read.
- (void) mergePreviousTables;
- (void) addEntry: (O2PDFxrefEntry *) entry;
- (void) addEntry: (O2PDFxrefEntry *) entry object: (O2PDFObject *) object;
- (void) setTrailer: (O2PDFDictionary *) trailer;

// Objects of this table and the ones before it are decrypted from now on, except the object numbered `number`
// (the encryption dictionary). Objects parsed earlier are parsed again when next asked for.
- (void) setSecurity: (O2PDFSecurity *) security skippingObject: (O2PDFInteger) number;

- (void) encodeWithPDFContext: (O2PDFContext *) encoder;

@end
