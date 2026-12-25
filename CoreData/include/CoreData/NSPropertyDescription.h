/* Copyright (c) 2008 Dan Knapp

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
#import <Foundation/NSObject.h>

@class NSEntityDescription, NSArray, NSDictionary;

@interface NSPropertyDescription : NSObject <NSCoding, NSCopying> {
    NSEntityDescription *_entity;
    id _lineage; // the same object in a property and in the copies sub-entities hold of it
    NSString *_propertyName;
    BOOL _optional;
    BOOL _transient;
    BOOL _optionalWasSet; // by -setOptional: or an archive
    NSString *_renamingIdentifier;
    NSString *_versionHashModifier;
    BOOL _indexed;
    BOOL _indexedBySpotlight;
    BOOL _storedInExternalRecord;
    NSDictionary *_userInfo;
    NSArray *_validationPredicates;
    NSArray *_validationWarnings;
}

- (NSEntityDescription *) entity;

- (NSString *) name;
- (BOOL) isOptional;
- (BOOL) isTransient;
- (NSDictionary *) userInfo;
- (NSArray *) validationPredicates;
- (NSArray *) validationWarnings;

- (NSData *) versionHash;
- (NSString *) renamingIdentifier;
- (NSString *) versionHashModifier;
// Recorded with the model; no store uses them.
- (BOOL) isIndexed;
- (BOOL) isIndexedBySpotlight;
- (BOOL) isStoredInExternalRecord;
- (void) setRenamingIdentifier: (NSString *) value;
- (void) setVersionHashModifier: (NSString *) value;
- (void) setIndexed: (BOOL) value;
- (void) setIndexedBySpotlight: (BOOL) value;
- (void) setStoredInExternalRecord: (BOOL) value;
- (void) setName: (NSString *) value;
- (void) setOptional: (BOOL) value;
- (void) setTransient: (BOOL) value;
- (void) setUserInfo: (NSDictionary *) value;
- (void) setValidationPredicates: (NSArray *) predicates
          withValidationWarnings: (NSArray *) warnings;

@end
