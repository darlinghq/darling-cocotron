// SPDX-License-Identifier: MIT
#import <CoreData/NSFetchIndexDescription.h>
#import <CoreData/NSFetchIndexElementDescription.h>
#import <Foundation/Foundation.h>

@interface NSFetchIndexElementDescription (Owner)
- (void) _setIndexDescription: (NSFetchIndexDescription *) index;
@end

@implementation NSFetchIndexDescription

@synthesize name = _name;
@synthesize elements = _elements;
@synthesize entity = _entity;
@synthesize partialIndexPredicate = _partialIndexPredicate;

- (instancetype) initWithName: (NSString *) name elements: (NSArray *) elements {
    _name = [name copy];
    [self setElements: elements];
    return self;
}

- (void) setElements: (NSArray *) elements {
    NSArray *copy = [elements copy];
    [_elements release];
    _elements = copy;
    for (NSFetchIndexElementDescription *element in _elements)
        [element _setIndexDescription: self];
}

- (void) _setEntity: (NSEntityDescription *) entity {
    _entity = entity;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class], [coder class]];
    _name = [[coder decodeObjectForKey: @"NSIndexName"] copy];
    _partialIndexPredicate = [[coder decodeObjectForKey: @"NSPartialIndexPredicate"] copy];
    // the back references (NSEntity here, the index in each element) are not decoded: a cycle that
    // reaches a half-made object; the entity sets _entity, setElements: sets the elements' index
    [self setElements: [coder decodeObjectForKey: @"NSIndexElements"]];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _name forKey: @"NSIndexName"];
    [coder encodeObject: _partialIndexPredicate forKey: @"NSPartialIndexPredicate"];
    [coder encodeConditionalObject: _entity forKey: @"NSEntity"];
    [coder encodeObject: _elements forKey: @"NSIndexElements"];
}

- copyWithZone: (NSZone *) zone {
    NSFetchIndexDescription *copy = [[[self class] allocWithZone: zone] init];
    copy->_name = [_name copy];
    copy->_partialIndexPredicate = [_partialIndexPredicate copy];
    NSMutableArray *elements = [NSMutableArray array];
    for (NSFetchIndexElementDescription *element in _elements)
        [elements addObject: [[element copy] autorelease]];
    [copy setElements: elements];
    return copy;
}

- (void) dealloc {
    [_name release];
    [_elements release];
    [_partialIndexPredicate release];
    [super dealloc];
}

@end
