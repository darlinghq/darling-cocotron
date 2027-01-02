#import <Foundation/NSObject.h>
#import <Onyx2D/O2PDFObject.h>

@class NSData, NSMutableDictionary, O2PDFDocument, O2PDFxref;

// An incremental update (ISO 32000-1 7.5.6): the bytes of the opened file stay as they are, new and replaced objects
// and a cross-reference section of the kind the file ends with are appended.
@interface O2PDFUpdate : NSObject {
    O2PDFDocument *_document;
    O2PDFxref *_xref;
    NSData *_base;
    NSMutableDictionary *_objects;
    long _previous;
    BOOL _streamSection;
    long _firstNewNumber;
    long _nextNewNumber;
}

// nil, with the reason logged, for an encrypted document, a file over 2 GB and one that cannot be extended.
- (id) initWithDocument: (O2PDFDocument *) document;

// An object number the file does not use.
- (O2PDFInteger) reserveObjectNumber;

// The value of a replaced or reserved object. It is read when -data writes it. References in it are to this
// document, made with its xref.
- (void) setObject: (O2PDFObject *) object forNumber: (O2PDFInteger) number;

// The file with the update, the opened bytes when nothing was set, or nil with the reason logged when something
// cannot be written as it is.
- (NSData *) data;

@end
