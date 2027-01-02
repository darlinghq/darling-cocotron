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

#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFObject.h>
#import <Onyx2D/O2PDFxrefEntry.h>

@implementation O2PDFxrefEntry

- initWithPosition: (O2PDFInteger) position
            number: (O2PDFInteger) number
        generation: (O2PDFInteger) generation
{
    _position = position;
    _number = number;
    _generation = generation;
    _objectStream = -1;
    return self;
}

+ (O2PDFxrefEntry *) xrefEntryInObjectStream: (O2PDFInteger) objectStream
                                        index: (O2PDFInteger) index
                                       number: (O2PDFInteger) number
{
    O2PDFxrefEntry *entry = [self xrefEntryWithPosition: 0
                                                 number: number
                                             generation: 0];

    entry->_objectStream = objectStream;
    entry->_indexInObjectStream = index;
    return entry;
}

- (O2PDFInteger) objectStream {
    return _objectStream;
}

- (O2PDFInteger) indexInObjectStream {
    return _indexInObjectStream;
}

+ (O2PDFxrefEntry *) xrefEntryWithPosition: (O2PDFInteger) position
                                    number: (O2PDFInteger) number
                                generation: (O2PDFInteger) generation
{
    return [[[self alloc] initWithPosition: position
                                    number: number
                                generation: generation] autorelease];
}

- (NSUInteger) hash {
    return O2PDFHashIntegers(_number, _generation);
}

- (BOOL) isEqual: other {
    O2PDFxrefEntry *otherEntry;

    if (![other isKindOfClass: [O2PDFxrefEntry class]])
        return NO;

    otherEntry = other;

    return (_number == otherEntry->_number) &&
           (_generation == otherEntry->_generation);
}

- (O2PDFInteger) position {
    return _position;
}

- (O2PDFInteger) number {
    return _number;
}

- (O2PDFInteger) generation {
    return _generation;
}

- (void) setPosition: (O2PDFInteger) value {
    _position = value;
}

@end
