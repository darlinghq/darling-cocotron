/* Copyright (c) 2026 Darling developers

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

#import <AppKit/NSPDFInfo.h>

@implementation NSPDFInfo

@synthesize URL = _URL;
@synthesize fileExtensionHidden = _fileExtensionHidden;
@synthesize tagNames = _tagNames;
@synthesize orientation = _orientation;
@synthesize paperSize = _paperSize;
@synthesize attributes = _attributes;

// QUIRK: a hidden extension, no URL, tags or attributes, portrait and 612 x 792 points, whatever the shared print
// info says. Not documented. Public-API programs on macOS 26.7.3 saw these values, the last two with the shared
// print info in landscape and in portrait. GUESS: also where the paper of the locale is not
// 612 x 792. Test: tests/appkit-pdf-info.m.
- (instancetype) init {
    if ((self = [super init])) {
        _fileExtensionHidden = YES;
        _tagNames = [NSArray new];
        _paperSize = NSMakeSize(612, 792);
        _orientation = NSPaperOrientationPortrait;
        _attributes = [NSMutableDictionary new];
    }
    return self;
}

- (void) dealloc {
    [_URL release];
    [_tagNames release];
    [_attributes release];
    [super dealloc];
}

// GUESS: a copy has its own attributes dictionary with the same entries.
- (id) copyWithZone: (NSZone *) zone {
    NSPDFInfo *copy = [[[self class] allocWithZone: zone] init];

    [copy setURL: _URL];
    [copy setFileExtensionHidden: _fileExtensionHidden];
    [copy setTagNames: _tagNames];
    [copy setOrientation: _orientation];
    [copy setPaperSize: _paperSize];
    [[copy attributes] setDictionary: _attributes];
    return copy;
}

// The keys are this implementation's: archives are not exchangeable with macOS (GUESS).
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _URL forKey: @"URL"];
    [coder encodeBool: _fileExtensionHidden forKey: @"fileExtensionHidden"];
    [coder encodeObject: _tagNames forKey: @"tagNames"];
    [coder encodeInteger: _orientation forKey: @"orientation"];
    [coder encodeSize: _paperSize forKey: @"paperSize"];
    [coder encodeObject: _attributes forKey: @"attributes"];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [self init])) {
        [self setURL: [coder decodeObjectForKey: @"URL"]];
        [self setFileExtensionHidden: [coder decodeBoolForKey: @"fileExtensionHidden"]];
        [self setTagNames: [coder decodeObjectForKey: @"tagNames"]];
        [self setOrientation: (NSPaperOrientation) [coder decodeIntegerForKey: @"orientation"]];
        [self setPaperSize: [coder decodeSizeForKey: @"paperSize"]];
        [_attributes addEntriesFromDictionary: [coder decodeObjectForKey: @"attributes"]];
    }
    return self;
}

@end
