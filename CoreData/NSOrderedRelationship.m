/* Copyright (C) 2026 Lubos Dolezel

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <CoreData/NSManagedObject.h>
#import "NSOrderedRelationship.h"
#import "NSManagedObject-Private.h"
#import <CoreData/NSManagedObjectContext.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSEnumerator.h>
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSKeyValueObserving.h>

@implementation DarlingOrderedMembers

// The abstract set classes' own initializers make sets of their own classes.
- (id)init {
    _members = [[NSMutableOrderedSet alloc] init];
    return self;
}

- (void)dealloc {
    [_members release];
    [super dealloc];
}

- (NSMutableOrderedSet *)orderedMembers { return _members; }
- (NSUInteger)count { return [_members count]; }
- (id)member:(id)object {
    NSUInteger index = object ? [_members indexOfObject:object] : NSNotFound;
    return index == NSNotFound ? nil : [_members objectAtIndex:index];
}
- (NSEnumerator *)objectEnumerator { return [_members objectEnumerator]; }
- (void)addObject:(id)object { [_members addObject:object]; }
- (void)removeObject:(id)object { [_members removeObject:object]; }
- (void)removeAllObjects { [_members removeAllObjects]; }

- (id)copyWithZone:(NSZone *)zone {
    DarlingOrderedMembers *copy = [[DarlingOrderedMembers alloc] init];
    [copy->_members addObjectsFromArray:[_members array]];
    return copy;
}

- (id)mutableCopyWithZone:(NSZone *)zone { return [self copyWithZone:zone]; }

- (BOOL)isEqual:(id)other {
    if ([other isKindOfClass:[DarlingOrderedMembers class]])
        return [_members isEqualToOrderedSet:((DarlingOrderedMembers *)other)->_members];
    return [super isEqual:other];
}

- (NSUInteger)hash { return [_members count]; }

@end

NSMutableSet *DarlingMembers(BOOL ordered) {
    return ordered ? [[[DarlingOrderedMembers alloc] init] autorelease] : [NSMutableSet set];
}

@implementation NSManagedObjectOrderedSet

- (id)initWithObject:(NSManagedObject *)object key:(NSString *)key primitive:(BOOL)primitive {
    _object = [object retain];
    _key = [key copy];
    _primitive = primitive;
    return self;
}

- (void)dealloc {
    [_object release];
    [_key release];
    [super dealloc];
}

- (NSOrderedSet *)_IDs {
    id members = [_object _usedIDsForKey:_key];
    return [members isKindOfClass:[DarlingOrderedMembers class]] ? [members orderedMembers] : [NSOrderedSet orderedSet];
}

- (NSUInteger)count { return [[self _IDs] count]; }

- (id)objectAtIndex:(NSUInteger)index {
    return [[_object managedObjectContext] objectWithID:[[self _IDs] objectAtIndex:index]];
}

- (NSUInteger)indexOfObject:(id)object {
    return [object isKindOfClass:[NSManagedObject class]] ? [[self _IDs] indexOfObject:[object objectID]] : NSNotFound;
}

- (NSArray *)allObjects { return [self array]; }

// The objects in the given order, to become the value; kind is 0 for a change that is no insertion, removal or
// replacement at indexes.
- (void)_change:(NSArray *)objects kind:(NSKeyValueChange)kind indexes:(NSIndexSet *)indexes {
    if (_primitive)
        [_object setPrimitiveValue:[NSOrderedSet orderedSetWithArray:objects] forKey:_key];
    else
        [_object _setOrderedObjects:objects forKey:_key kind:kind indexes:indexes];
}

- (NSMutableArray *)_objects {
    return [NSMutableArray arrayWithArray:[self array]];
}

- (void)darling_insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes {
    NSMutableArray *all = [self _objects];
    if ([objects count] != [indexes count])
        [NSException raise:NSInvalidArgumentException format:@"%@: as many indexes as objects are needed", _key];
    NSUInteger index = [indexes firstIndex];
    NSMutableIndexSet *inserted = [NSMutableIndexSet indexSet];
    for (id object in objects) {
        if (![all containsObject:object]) { // a member keeps its place
            [all insertObject:object atIndex:index];
            [inserted addIndex:index];
        }
        index = [indexes indexGreaterThanIndex:index];
    }
    [self _change:all kind:NSKeyValueChangeInsertion indexes:inserted];
}

- (void)darling_removeObjectsAtIndexes:(NSIndexSet *)indexes {
    NSMutableArray *all = [self _objects];
    [all removeObjectsAtIndexes:indexes];
    [self _change:all kind:NSKeyValueChangeRemoval indexes:indexes];
}

- (void)darling_replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects {
    NSMutableArray *all = [self _objects];
    if ([objects count] != [indexes count])
        [NSException raise:NSInvalidArgumentException format:@"%@: as many indexes as objects are needed", _key];
    NSUInteger index = [indexes firstIndex];
    NSMutableIndexSet *replaced = [NSMutableIndexSet indexSet];
    for (id object in objects) {
        NSUInteger at = [all indexOfObject:object];
        if (at == NSNotFound) { // one that is a member elsewhere is not there twice
            [all replaceObjectAtIndex:index withObject:object];
            [replaced addIndex:index];
        }
        index = [indexes indexGreaterThanIndex:index];
    }
    [self _change:all kind:NSKeyValueChangeReplacement indexes:replaced];
}

- (void)darling_addObjects:(id)objects {
    NSMutableArray *all = [self _objects];
    NSMutableIndexSet *inserted = [NSMutableIndexSet indexSet];
    for (id object in objects)
        if (![all containsObject:object]) {
            [inserted addIndex:[all count]];
            [all addObject:object];
        }
    [self _change:all kind:NSKeyValueChangeInsertion indexes:inserted];
}

- (void)darling_removeObjects:(id)objects {
    NSMutableArray *all = [self _objects];
    NSMutableIndexSet *removed = [NSMutableIndexSet indexSet];
    for (id object in objects) {
        NSUInteger at = [all indexOfObject:object];
        if (at != NSNotFound)
            [removed addIndex:at];
    }
    [all removeObjectsAtIndexes:removed];
    [self _change:all kind:NSKeyValueChangeRemoval indexes:removed];
}

- (void)insertObject:(id)object atIndex:(NSUInteger)index {
    if (index > [self count])
        [NSException raise:NSRangeException format:@"%@: index %lu is beyond %lu", _key, (unsigned long)index,
                                                   (unsigned long)[self count]];
    [self darling_insertObjects:[NSArray arrayWithObject:object] atIndexes:[NSIndexSet indexSetWithIndex:index]];
}

- (void)removeObjectAtIndex:(NSUInteger)index {
    [[self _IDs] objectAtIndex:index]; // raises for an index beyond the end
    [self darling_removeObjectsAtIndexes:[NSIndexSet indexSetWithIndex:index]];
}

- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {
    [[self _IDs] objectAtIndex:index];
    [self darling_replaceObjectsAtIndexes:[NSIndexSet indexSetWithIndex:index] withObjects:[NSArray arrayWithObject:object]];
}

// Reorderings are one change each: done step by step they would hold an object twice on the way.
- (void)exchangeObjectAtIndex:(NSUInteger)first withObjectAtIndex:(NSUInteger)second {
    NSMutableArray *all = [self _objects];
    [all exchangeObjectAtIndex:first withObjectAtIndex:second];
    [self _change:all kind:0 indexes:nil];
}

- (void)moveObjectsAtIndexes:(NSIndexSet *)indexes toIndex:(NSUInteger)index {
    NSMutableArray *all = [self _objects];
    NSArray *moved = [all objectsAtIndexes:indexes];
    [all removeObjectsAtIndexes:indexes];
    [all insertObjects:moved atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(index, [moved count])]];
    [self _change:all kind:0 indexes:nil];
}

#if __BLOCKS__
- (void)sortRange:(NSRange)range options:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    NSMutableArray *all = [self _objects];
    NSArray *sorted = [[all subarrayWithRange:range] sortedArrayWithOptions:options usingComparator:comparator];
    [all replaceObjectsInRange:range withObjectsFromArray:sorted];
    [self _change:all kind:0 indexes:nil];
}

- (void)sortWithOptions:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    [self sortRange:NSMakeRange(0, [self count]) options:options usingComparator:comparator];
}

- (void)sortUsingComparator:(NSComparator)comparator {
    [self sortWithOptions:0 usingComparator:comparator];
}
#endif

@end
