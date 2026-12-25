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
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSRelationshipDescription.h>
#import <Foundation/NSKeyedUnarchiver.h>

#import "NSPropertyDescription-Private.h"

@implementation NSRelationshipDescription

- init {
    self = [super init];
    if (self)
        _deleteRule = NSNullifyDeleteRule;
    return self;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class],
                            [coder class]];

    [super initWithCoder: coder];

    _deleteRule = [coder decodeIntForKey: @"NSDeleteRule"];
    _destinationEntity = [coder decodeObjectForKey: @"NSDestinationEntity"];
    _inverseRelationship = [coder decodeObjectForKey: @"NSInverseRelationship"];
    _optional = [coder decodeBoolForKey: @"NSIsOptional"];
    _maxCount = [coder decodeIntForKey: @"NSMaxCount"];
    _minCount = [coder decodeIntForKey: @"NSMinCount"];

    _destinationEntityName =
            [[coder decodeObjectForKey: @"_NSDestinationEntityName"] copy];
    _inverseRelationshipName =
            [[coder decodeObjectForKey: @"_NSInverseRelationshipName"] copy];
    // The key compiled models use for this is not known: this is Darling's own.
    _ordered = [coder decodeBoolForKey: @"DarlingIsOrdered"];

    return self;
}

- (void)dealloc {
    [_destinationEntityName release];
    [_inverseRelationshipName release];
    [super dealloc];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [self _encodePropertyWithCoder: coder];
    [coder encodeInt: _deleteRule forKey: @"NSDeleteRule"];
    [coder encodeObject: _destinationEntity forKey: @"NSDestinationEntity"];
    [coder encodeObject: _inverseRelationship forKey: @"NSInverseRelationship"];
    [coder encodeInt: _maxCount forKey: @"NSMaxCount"];
    [coder encodeInt: _minCount forKey: @"NSMinCount"];
    [coder encodeObject: _destinationEntityName forKey: @"_NSDestinationEntityName"];
    [coder encodeObject: _inverseRelationshipName forKey: @"_NSInverseRelationshipName"];
    [coder encodeBool: _ordered forKey: @"DarlingIsOrdered"];
}

- (id) copyWithZone: (NSZone *) zone {
    NSRelationshipDescription *copy = [super copyWithZone: zone];
    if (copy) {
        copy->_deleteRule = _deleteRule;
        copy->_ordered = _ordered;
        copy->_destinationEntity = nil;
        copy->_inverseRelationship = nil;
        copy->_maxCount = _maxCount;
        copy->_minCount = _minCount;
        copy->_destinationEntityName = [_destinationEntityName copyWithZone: zone];
        copy->_inverseRelationshipName = [_inverseRelationshipName copyWithZone: zone];
    }
    return copy;
}

// The copy keeps the inverse of the original, whose own inverse stays the original (as on macOS).
- (void)_takeValuesFrom:(NSPropertyDescription *)property {
    [super _takeValuesFrom: property];
    NSRelationshipDescription *source = (NSRelationshipDescription *) property;
    _deleteRule = source->_deleteRule;
    _ordered = source->_ordered;
    _destinationEntity = source->_destinationEntity;
    _inverseRelationship = source->_inverseRelationship;
    _maxCount = source->_maxCount;
    _minCount = source->_minCount;
    [source->_destinationEntityName retain];
    [_destinationEntityName release];
    _destinationEntityName = source->_destinationEntityName;
    [source->_inverseRelationshipName retain];
    [_inverseRelationshipName release];
    _inverseRelationshipName = source->_inverseRelationshipName;
}

- (NSString *) _destinationEntityName {
    return _destinationEntityName;
}

- (NSString *) _inverseRelationshipName {
    return _inverseRelationshipName;
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<NSRelationshipDescription: %@->%@>",
                                       _propertyName, _destinationEntityName];
}

- (BOOL) isToMany {
    return _maxCount != 1;
}

- (NSUInteger) maxCount {
    return _maxCount;
}

- (NSUInteger) minCount {
    return _minCount;
}

- (NSDeleteRule) deleteRule {
    return _deleteRule;
}

- (NSEntityDescription *) destinationEntity {
    return _destinationEntity;
}

- (NSRelationshipDescription *) inverseRelationship {
    return _inverseRelationship;
}

- (BOOL) isOrdered {
    return _ordered;
}

- (void) setOrdered: (BOOL) value {
    [self _checkMutable];
    _ordered = value;
}

- (void) setMaxCount: (NSUInteger) value {
    [self _checkMutable];

    /*
     * QUIRK: the cardinality is kept as a 32-bit value; a larger NSUInteger is
     * truncated on assignment (0xFFFFFFFF + 7 reads back as 6).
     * Evidence: black-box observation on macOS 10.14.4 (x86_64, i386) and
     * macOS 26.7.3 (tier 2).
     * Test: coredata-container-contract (relationship cardinality is 32 bits).
     */
    _maxCount = (uint32_t)value;
}

- (void) setMinCount: (NSUInteger) value {
    [self _checkMutable];

    _minCount = (uint32_t)value; /* 32-bit, see the QUIRK in -setMaxCount: */
}

- (void) setDeleteRule: (NSDeleteRule) value {
    [self _checkMutable];

    _deleteRule = value;
}

- (void) setDestinationEntity: (NSEntityDescription *) value {
    [self _checkMutable];

    _destinationEntity = value;
    [_destinationEntityName release];
    _destinationEntityName = [[value name] copy];
}

- (void) setInverseRelationship: (NSRelationshipDescription *) value {
    [self _checkMutable];

    _inverseRelationship = value;
    [_inverseRelationshipName release];
    _inverseRelationshipName = [[value name] copy];
}

@end
