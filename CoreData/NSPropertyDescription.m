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
#import <CoreData/NSPropertyDescription.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSRaise.h>
#import "NSPropertyDescription-Private.h"
#import "NSEntityDescription-Private.h"

@implementation NSPropertyDescription

- init {
    if ([self class] == [NSPropertyDescription class]) {
        NSInvalidAbstractInvocation();
        return nil;
    }
    if ((self = [super init]) != nil)
        _optional = YES;   // the documented default of isOptional
    return self;
}

- (BOOL) _optionalWasSet {
    return _optionalWasSet;
}

- (void)_setEntity:(NSEntityDescription *)entity {
    _entity = entity;
}

- (void)_takeValuesFrom:(NSPropertyDescription *)source {
    if (source->_lineage == nil)
        source->_lineage = [[NSObject alloc] init];
    [source->_lineage retain];
    [_lineage release];
    _lineage = source->_lineage;
    _optional = source->_optional;
    _optionalWasSet = source->_optionalWasSet;
    _transient = source->_transient;
    _indexed = source->_indexed;
    _indexedBySpotlight = source->_indexedBySpotlight;
    _storedInExternalRecord = source->_storedInExternalRecord;
    [source->_renamingIdentifier retain];
    [_renamingIdentifier release];
    _renamingIdentifier = source->_renamingIdentifier;
    [source->_versionHashModifier retain];
    [_versionHashModifier release];
    _versionHashModifier = source->_versionHashModifier;
    [source->_userInfo retain];
    [_userInfo release];
    _userInfo = source->_userInfo;
    [source->_validationPredicates retain];
    [_validationPredicates release];
    _validationPredicates = source->_validationPredicates;
    [source->_validationWarnings retain];
    [_validationWarnings release];
    _validationWarnings = source->_validationWarnings;
}

- (void)_checkMutable {
    if ([_entity _hasBeenInstantiated])
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];
}

- (void)dealloc {
    [_lineage release];
    [_propertyName release];
    [_renamingIdentifier release];
    [_versionHashModifier release];
    [_userInfo release];
    [_validationPredicates release];
    [_validationWarnings release];
    [super dealloc];
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class],
                            [coder class]];

    _entity = [coder decodeObjectForKey: @"NSEntity"];
    _propertyName = [[coder decodeObjectForKey: @"NSPropertyName"] copy];
    _optional = [coder decodeBoolForKey: @"NSIsOptional"];
    _optionalWasSet = YES;
    _transient = [coder decodeBoolForKey: @"NSIsTransient"];
    // momc records the property's name here also where no renaming identifier was given
    NSString *renaming = [coder decodeObjectForKey: @"NSRenamingIdentifier"];
    if (![renaming isEqual: _propertyName])
        _renamingIdentifier = [renaming copy];
    _versionHashModifier = [[coder decodeObjectForKey: @"NSVersionHashModifier"] copy];
    // macOS also makes a fetch index of an indexed property; here the flag alone records it
    _indexed = [coder decodeBoolForKey: @"NSIsIndexed"];
    _indexedBySpotlight = [coder decodeBoolForKey: @"NSIndexedBySpotlight"];
    _storedInExternalRecord = [coder decodeBoolForKey: @"NSIsStoredInTruth"];
    // the key an entity has its user info under, and a property too in an archive made on macOS 26.7.3
    _userInfo = [[coder decodeObjectForKey: @"NSUserInfo"] copy];

    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSInvalidAbstractInvocation();
}

- (void)_encodePropertyWithCoder:(NSCoder *)coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException format: @"%@ requires keyed coding", [self class]];

    [coder encodeConditionalObject: _entity forKey: @"NSEntity"];
    [coder encodeObject: _propertyName forKey: @"NSPropertyName"];
    [coder encodeBool: _optional forKey: @"NSIsOptional"];
    [coder encodeBool: _transient forKey: @"NSIsTransient"];
    [coder encodeObject: [self renamingIdentifier] forKey: @"NSRenamingIdentifier"];
    [coder encodeObject: _versionHashModifier forKey: @"NSVersionHashModifier"];
    // as on macOS, absent when NO
    if (_indexed)
        [coder encodeBool: YES forKey: @"NSIsIndexed"];
    if (_indexedBySpotlight)
        [coder encodeBool: YES forKey: @"NSIndexedBySpotlight"];
    if (_storedInExternalRecord)
        [coder encodeBool: YES forKey: @"NSIsStoredInTruth"];
    if ([_userInfo count] > 0)
        [coder encodeObject: _userInfo forKey: @"NSUserInfo"];
}

- (BOOL) isEqual: (id) object {
    if (![object isKindOfClass: [NSPropertyDescription class]])
        return NO;
    NSPropertyDescription *property = (NSPropertyDescription *) object;
    if (![_propertyName isEqualToString: [property name]])
        return NO;
    // As on macOS, the copy a sub-entity holds equals the property it was copied from. Neither entity is read: a
    // property may outlive the entities.
    return _entity == property->_entity || (_lineage != nil && _lineage == property->_lineage);
}

- (NSUInteger) hash {
    return [_propertyName hash];
}

- (id) copyWithZone: (NSZone *) zone {
    NSPropertyDescription *copy = [[[self class] allocWithZone: zone] init];
    if (copy) {
        copy->_entity = nil;
        copy->_propertyName = [_propertyName copyWithZone: zone];
        copy->_optional = _optional;
        copy->_optionalWasSet = _optionalWasSet;
        copy->_transient = _transient;
        copy->_renamingIdentifier = [_renamingIdentifier copyWithZone: zone];
        copy->_versionHashModifier = [_versionHashModifier copyWithZone: zone];
        copy->_indexed = _indexed;
        copy->_indexedBySpotlight = _indexedBySpotlight;
        copy->_storedInExternalRecord = _storedInExternalRecord;
        copy->_userInfo = [_userInfo copyWithZone: zone];
        copy->_validationPredicates = [_validationPredicates copyWithZone: zone];
        copy->_validationWarnings = [_validationWarnings copyWithZone: zone];
    }
    return copy;
}

- (NSEntityDescription *) entity {
    return _entity;
}

- (NSString *) name {
    return _propertyName;
}

- (BOOL) isOptional {
    return _optional;
}

- (BOOL) isTransient {
    return _transient;
}

// As on macOS, the own name where none was set, so it follows a rename.
- (NSString *) renamingIdentifier {
    return _renamingIdentifier ?: _propertyName;
}

- (NSString *) versionHashModifier {
    return _versionHashModifier;
}

- (BOOL) isIndexed {
    return _indexed;
}

- (BOOL) isIndexedBySpotlight {
    return _indexedBySpotlight;
}

- (BOOL) isStoredInExternalRecord {
    return _storedInExternalRecord;
}

- (void) setRenamingIdentifier: (NSString *) value {
    [self _checkMutable];
    value = [value copy];
    [_renamingIdentifier release];
    _renamingIdentifier = value;
}

- (void) setVersionHashModifier: (NSString *) value {
    [self _checkMutable];
    value = [value copy];
    [_versionHashModifier release];
    _versionHashModifier = value;
}

- (void) setIndexed: (BOOL) value {
    [self _checkMutable];
    _indexed = value;
}

- (void) setIndexedBySpotlight: (BOOL) value {
    [self _checkMutable];
    _indexedBySpotlight = value;
}

- (void) setStoredInExternalRecord: (BOOL) value {
    [self _checkMutable];
    _storedInExternalRecord = value;
}

// Observed on macOS 10.14.4 and 26.7.3 (black-box, tier 2): a new property has an empty user info
// dictionary and empty validation arrays (never nil), setting nil user info gives the empty
// dictionary again, and the dictionary is copied. Test: coredata-property-description-accessors.
- (NSDictionary *) userInfo {
    return _userInfo ? _userInfo : [NSDictionary dictionary];
}

- (NSArray *) validationPredicates {
    return _validationPredicates ? _validationPredicates : [NSArray array];
}

- (NSArray *) validationWarnings {
    return _validationWarnings ? _validationWarnings : [NSArray array];
}

- (void) setName: (NSString *) value {
    [self _checkMutable];
    if (![value length])
        [NSException raise:NSInvalidArgumentException format:@"A property requires a nonempty name."];
    NSString *name = [value copy];
    @try {
        [_entity _renameProperty:self from:_propertyName to:name];
    } @catch (id exception) {
        [name release];
        @throw;
    }
    [_propertyName release];
    _propertyName = name;
}

- (void) setOptional: (BOOL) value {
    [self _checkMutable];
    _optional = value;
    _optionalWasSet = YES;
}

- (void) setTransient: (BOOL) value {
    [self _checkMutable];
    _transient = value;
}

// Observed on macOS 10.14.4 and 26.7.3: the user info can still be changed after a persistent
// store coordinator started using the model (no exception).
- (void) setUserInfo: (NSDictionary *) value {
    value = [value copy];
    [_userInfo release];
    _userInfo = value;
}

// Observed on macOS 10.14.4 and 26.7.3 (black-box, tier 2): arrays of different lengths (also nil
// predicates with warnings) raise NSInvalidArgumentException, nil and nil clear both, the arrays
// are copied, and once the model is in use the call raises NSInternalInconsistencyException.
// Test: coredata-property-description-accessors.
- (void) setValidationPredicates: (NSArray *) predicates
          withValidationWarnings: (NSArray *) warnings
{
    if ([_entity _hasBeenInstantiated])
        [NSException raise:NSInternalInconsistencyException format:@"The managed object model is in use."];
    if ([predicates count] != [warnings count])
        [NSException raise:NSInvalidArgumentException
                    format:@"Each validation predicate needs one warning, but the array counts differ."];
    predicates = [predicates copy];
    warnings = [warnings copy];
    [_validationPredicates release];
    [_validationWarnings release];
    _validationPredicates = predicates;
    _validationWarnings = warnings;
}

@end
