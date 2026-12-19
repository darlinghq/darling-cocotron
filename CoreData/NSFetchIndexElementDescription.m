// SPDX-License-Identifier: MIT
#import <CoreData/NSFetchIndexElementDescription.h>
#import <CoreData/NSPropertyDescription.h>
#import <CoreData/NSFetchIndexDescription.h>

@implementation NSFetchIndexElementDescription

@synthesize propertyName = _propertyName;
@synthesize property = _property;
@synthesize collationType = _collationType;
@synthesize ascending = _ascending;
@synthesize indexDescription = _indexDescription;

- (instancetype) initWithProperty: (NSPropertyDescription *) property
                    collationType: (NSFetchIndexElementType) collationType {
    _property = [property retain];
    _propertyName = [[property name] copy];
    _collationType = collationType;
    _ascending = YES;
    return self;
}

- (void) _setProperty: (NSPropertyDescription *) property {
    [property retain];
    [_property release];
    _property = property;
}

- (void) _setIndexDescription: (NSFetchIndexDescription *) index {
    _indexDescription = index;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class], [coder class]];
    _propertyName = [[coder decodeObjectForKey: @"NSPropertyName"] copy];
    _collationType = [coder decodeIntegerForKey: @"NSFetchIndexElementType"];
    _ascending = [coder decodeBoolForKey: @"NSAscending"];
    // the back reference (NSFetchIndexDescription) is not decoded: the index sets it for its elements
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _propertyName forKey: @"NSPropertyName"];
    [coder encodeInteger: _collationType forKey: @"NSFetchIndexElementType"];
    [coder encodeBool: _ascending forKey: @"NSAscending"];
    [coder encodeConditionalObject: _indexDescription forKey: @"NSFetchIndexDescription"];
}

- copyWithZone: (NSZone *) zone {
    NSFetchIndexElementDescription *copy = [[[self class] allocWithZone: zone] init];
    copy->_propertyName = [_propertyName copy];
    copy->_property = [_property retain];
    copy->_collationType = _collationType;
    copy->_ascending = _ascending;
    return copy;
}

- (void) dealloc {
    [_propertyName release];
    [_property release];
    [super dealloc];
}

@end
