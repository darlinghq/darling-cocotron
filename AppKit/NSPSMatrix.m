/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSPSMatrix: the 2D transformation matrix class that old (NSArchiver /
 * typedstream) archives of views hold for the draw matrix. It has no public
 * header: only unarchiving needs it.
 */
#import <Foundation/NSCoder.h>
#import <Foundation/NSObject.h>

@interface NSPSMatrix : NSObject {
    double _matrixElements[12];
    struct {
        unsigned int identity : 1;
        unsigned int rotated : 1;
        unsigned int rotationOnly : 1;
        unsigned int _reserved : 13;
    } _mFlags;
}
@end

// The archived form is version 17: twelve floats (the transformation matrix and
// a second six-element set), then three flag bytes (identity, rotated and
// rotation-only). The in-memory form keeps the twelve elements as doubles.
// Archives of views written by Mac OS X 10.2 to 10.4 hold such an object for a
// view's draw matrix, so the class has to be loadable for those archives to
// decode.
#define PSMATRIX_ELEMENTS 12

@implementation NSPSMatrix

+ (void) initialize {
    if (self == [NSPSMatrix class]) {
        [self setVersion: 17];
    }
}

- init {
    if ((self = [super init]) != nil) {
        static const double identityElements[PSMATRIX_ELEMENTS] = { 1, 0, 0, 1, 0, 0, 0, 0, 1, 1, 1, 0 };

        for (int i = 0; i < PSMATRIX_ELEMENTS; i++) {
            _matrixElements[i] = identityElements[i];
        }
        _mFlags.identity = 1;
    }
    return self;
}

- initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) == nil) {
        return nil;
    }

    float elements[PSMATRIX_ELEMENTS];
    char identity = 0, rotated = 0, rotationOnly = 0;

    [coder decodeArrayOfObjCType: "f" count: PSMATRIX_ELEMENTS at: elements];
    [coder decodeValuesOfObjCTypes: "c", &identity];
    [coder decodeValuesOfObjCTypes: "c", &rotated];
    [coder decodeValuesOfObjCTypes: "c", &rotationOnly];

    for (int i = 0; i < PSMATRIX_ELEMENTS; i++) {
        _matrixElements[i] = elements[i];
    }
    _mFlags.identity = identity != 0;
    _mFlags.rotated = rotated != 0;
    _mFlags.rotationOnly = rotationOnly != 0;
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    float elements[PSMATRIX_ELEMENTS];
    char identity = _mFlags.identity, rotated = _mFlags.rotated, rotationOnly = _mFlags.rotationOnly;

    for (int i = 0; i < PSMATRIX_ELEMENTS; i++) {
        elements[i] = (float) _matrixElements[i];
    }
    [coder encodeArrayOfObjCType: "f" count: PSMATRIX_ELEMENTS at: elements];
    [coder encodeValuesOfObjCTypes: "c", &identity];
    [coder encodeValuesOfObjCTypes: "c", &rotated];
    [coder encodeValuesOfObjCTypes: "c", &rotationOnly];
}

@end
