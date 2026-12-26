/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <CoreData/NSFetchIndexDescription.h>
#import <CoreData/NSPropertyDescription.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSString.h>

@implementation NSFetchIndexElementDescription

@synthesize property = _property;
@synthesize collationType = _collationType;
@synthesize ascending = _ascending;

- (instancetype) initWithProperty: (NSPropertyDescription *) property
                    collationType: (NSFetchIndexElementType) collationType {
    if ((self = [super init]) != nil) {
        _property = [property retain];
        _collationType = collationType;
        _ascending = YES;
    }
    return self;
}

- (NSString *) propertyName {
    return _property != nil ? [_property name] : _propertyName;
}

- (void) _setProperty: (NSPropertyDescription *) property {
    [property retain];
    [_property release];
    _property = property;
}

// The keys of a compiled model.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) != nil) {
        _propertyName = [[coder decodeObjectForKey: @"NSPropertyName"] copy];
        _collationType = [coder decodeIntegerForKey: @"NSFetchIndexElementType"];
        _ascending = [coder decodeBoolForKey: @"NSAscending"];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: [self propertyName] forKey: @"NSPropertyName"];
    [coder encodeInteger: _collationType forKey: @"NSFetchIndexElementType"];
    [coder encodeBool: _ascending forKey: @"NSAscending"];
}

- (id) copyWithZone: (NSZone *) zone {
    NSFetchIndexElementDescription *copy = [[[self class] allocWithZone: zone]
            initWithProperty: _property collationType: _collationType];
    copy->_propertyName = [_propertyName copy];
    copy->_ascending = _ascending;
    return copy;
}

- (void) dealloc {
    [_property release];
    [_propertyName release];
    [super dealloc];
}

@end

@implementation NSFetchIndexDescription

@synthesize name = _name;
@synthesize elements = _elements;
@synthesize partialIndexPredicate = _partialIndexPredicate;

- (instancetype) initWithName: (NSString *) name elements: (NSArray *) elements {
    if ((self = [super init]) != nil) {
        _name = [name copy];
        _elements = [elements copy];
    }
    return self;
}

- (NSEntityDescription *) entity {
    return [[[_elements firstObject] property] entity];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [self initWithName: [coder decodeObjectForKey: @"NSIndexName"]
                          elements: [coder decodeObjectForKey: @"NSIndexElements"]]) != nil)
        _partialIndexPredicate = [[coder decodeObjectForKey: @"NSPartialIndexPredicate"] copy];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _name forKey: @"NSIndexName"];
    [coder encodeObject: _elements forKey: @"NSIndexElements"];
    [coder encodeObject: _partialIndexPredicate forKey: @"NSPartialIndexPredicate"];
}

- (id) copyWithZone: (NSZone *) zone {
    NSFetchIndexDescription *copy =
            [[[self class] allocWithZone: zone] initWithName: _name elements: _elements];
    copy->_partialIndexPredicate = [_partialIndexPredicate copy];
    return copy;
}

- (void) dealloc {
    [_name release];
    [_elements release];
    [_partialIndexPredicate release];
    [super dealloc];
}

@end
