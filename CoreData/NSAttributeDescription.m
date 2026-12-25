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
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSEntityDescription.h>
#import <Foundation/NSKeyedUnarchiver.h>

#import "NSPropertyDescription-Private.h"

@implementation NSAttributeDescription

- init {
    self = [super init];
    if (self)
        _optional = YES;
    return self;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class],
                            [coder class]];

    [super initWithCoder: coder];

    _attributeType = [coder decodeIntForKey: @"NSAttributeType"];
    _valueClassName =
            [[coder decodeObjectForKey: @"NSAttributeValueClassName"] retain];
    _defaultValue = [[coder decodeObjectForKey: @"NSDefaultValue"] retain];
    _valueTransformerName =
            [[coder decodeObjectForKey: @"NSValueTransformerName"] retain];
    // The keys compiled models use for these are not known: these are Darling's own.
    _allowsExternalBinaryDataStorage = [coder decodeBoolForKey: @"DarlingAllowsExternalBinaryDataStorage"];
    _allowsCloudEncryption = [coder decodeBoolForKey: @"DarlingAllowsCloudEncryption"];
    _preservesValueInHistoryOnDeletion = [coder decodeBoolForKey: @"DarlingPreservesValueInHistoryOnDeletion"];

    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [self _encodePropertyWithCoder: coder];
    [coder encodeInt: _attributeType forKey: @"NSAttributeType"];
    [coder encodeObject: _valueClassName forKey: @"NSAttributeValueClassName"];
    [coder encodeObject: _defaultValue forKey: @"NSDefaultValue"];
    [coder encodeObject: _valueTransformerName forKey: @"NSValueTransformerName"];
    [coder encodeBool: _allowsExternalBinaryDataStorage forKey: @"DarlingAllowsExternalBinaryDataStorage"];
    [coder encodeBool: _allowsCloudEncryption forKey: @"DarlingAllowsCloudEncryption"];
    [coder encodeBool: _preservesValueInHistoryOnDeletion forKey: @"DarlingPreservesValueInHistoryOnDeletion"];
}

- copyWithZone: (NSZone *) zone {
    NSAttributeDescription *copy = [super copyWithZone: zone];
    if (copy) {
        copy->_attributeType = _attributeType;
        copy->_allowsExternalBinaryDataStorage = _allowsExternalBinaryDataStorage;
        copy->_allowsCloudEncryption = _allowsCloudEncryption;
        copy->_preservesValueInHistoryOnDeletion = _preservesValueInHistoryOnDeletion;
        copy->_valueClassName = [_valueClassName copyWithZone: zone];
        copy->_defaultValue =
                [_defaultValue respondsToSelector: @selector(copyWithZone:)]
                        ? [_defaultValue copyWithZone: zone]
                        : [_defaultValue retain];
        copy->_valueTransformerName = [_valueTransformerName copyWithZone: zone];
    }
    return copy;
}

- (void)_takeValuesFrom:(NSPropertyDescription *)property {
    [super _takeValuesFrom: property];
    NSAttributeDescription *source = (NSAttributeDescription *) property;
    _attributeType = source->_attributeType;
    [source->_valueClassName retain];
    [_valueClassName release];
    _valueClassName = source->_valueClassName;
    [source->_defaultValue retain];
    [_defaultValue release];
    _defaultValue = source->_defaultValue;
    [source->_valueTransformerName retain];
    [_valueTransformerName release];
    _valueTransformerName = source->_valueTransformerName;
    _allowsExternalBinaryDataStorage = ((NSAttributeDescription *) property)->_allowsExternalBinaryDataStorage;
    _allowsCloudEncryption = ((NSAttributeDescription *) property)->_allowsCloudEncryption;
    _preservesValueInHistoryOnDeletion = ((NSAttributeDescription *) property)->_preservesValueInHistoryOnDeletion;
}

- (void) dealloc {
    [_valueClassName release];
    [_defaultValue release];
    [_valueTransformerName release];
    [super dealloc];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<NSAttributeDescription: %@ %@>",
                                       _valueClassName, _propertyName];
}

- (NSString *) attributeValueClassName {
    return _valueClassName;
}

- (NSAttributeType) attributeType {
    return _attributeType;
}

- (id) defaultValue {
    return _defaultValue;
}

- (void) setAttributeType: (NSAttributeType) value {
    [self _checkMutable];

    _attributeType = value;
}

- (void) setDefaultValue: (id) value {
    [self _checkMutable];

    value = [value retain];
    [_defaultValue release];
    _defaultValue = value;
}

- (NSString *) valueTransformerName {
    return _valueTransformerName;
}

- (void) setValueTransformerName: (NSString *) value {
    [self _checkMutable];

    value = [value copy];
    [_valueTransformerName release];
    _valueTransformerName = value;
}

- (void) setAttributeValueClassName: (NSString *) value {
    [self _checkMutable];

    value = [value copy];
    [_valueClassName release];
    _valueClassName = value;
}

- (BOOL) allowsExternalBinaryDataStorage {
    return _allowsExternalBinaryDataStorage;
}

- (void) setAllowsExternalBinaryDataStorage: (BOOL) value {
    [self _checkMutable];
    _allowsExternalBinaryDataStorage = value;
}

- (BOOL) allowsCloudEncryption {
    return _allowsCloudEncryption;
}

- (void) setAllowsCloudEncryption: (BOOL) value {
    [self _checkMutable];
    _allowsCloudEncryption = value;
}

- (BOOL) preservesValueInHistoryOnDeletion {
    return _preservesValueInHistoryOnDeletion;
}

- (void) setPreservesValueInHistoryOnDeletion: (BOOL) value {
    [self _checkMutable];
    _preservesValueInHistoryOnDeletion = value;
}

@end
