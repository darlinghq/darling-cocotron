#import <Foundation/NSDictionary.h>
#import <Foundation/NSData.h>
#import <Foundation/NSValue.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFUpdate.h>
#import <Onyx2D/O2PDFxref.h>
#import <Onyx2D/O2PDFxrefEntry.h>
#include <string.h>

// ISO 32000-1 annex C, table C.1, as remembered: at most 8,388,607 indirect objects.
enum { kMaximumObjectNumber = 8388607 };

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
    if ([[_xref trailer] getObjectForKey: "Encrypt" value: &encryption] &&
        [encryption objectType] != kO2PDFObjectTypeNull) {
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

// Writing a change comes with the serializer.
- (NSData *) data {
    return [_objects count] == 0 ? _base : nil;
}

@end
