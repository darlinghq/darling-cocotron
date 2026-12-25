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
    _optional = source->_optional;
    _optionalWasSet = source->_optionalWasSet;
    _transient = source->_transient;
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
    [_propertyName release];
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
}

- (BOOL) isEqual: (id) object {
    if (![object isKindOfClass: [NSPropertyDescription class]])
        return NO;
    NSPropertyDescription *property = (NSPropertyDescription *) object;
    if (![_propertyName isEqualToString: [property name]])
        return NO;
    if (_entity == [property entity])
        return YES;
    // As on macOS, the copy a sub-entity holds equals the property it was copied from.
    for (NSEntityDescription *entity = [_entity superentity]; entity; entity = [entity superentity])
        if (entity == [property entity])
            return YES;
    for (NSEntityDescription *entity = [[property entity] superentity]; entity; entity = [entity superentity])
        if (entity == _entity)
            return YES;
    return NO;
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
                    format:@"The validation predicates and validation warnings must have the same number of elements."];
    predicates = [predicates copy];
    warnings = [warnings copy];
    [_validationPredicates release];
    [_validationWarnings release];
    _validationPredicates = predicates;
    _validationWarnings = warnings;
}

@end
