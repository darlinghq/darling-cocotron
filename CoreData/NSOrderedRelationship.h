/* Copyright (C) 2026 Lubos Dolezel

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <CoreData/NSManagedObject.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSSet.h>

// What an ordered to-many relationship holds where an unordered one holds a set: object IDs, or cache nodes, that keep
// their order also in copies. It is a set to the code that only asks for members; two of them are equal when their
// orders are.
@interface DarlingOrderedMembers : NSMutableSet {
    NSMutableOrderedSet *_members;
}
- (NSMutableOrderedSet *)orderedMembers;
@end

// An empty collection for the members of a to-many relationship.
NSMutableSet *DarlingMembers(BOOL ordered);

// The value of an ordered to-many relationship of an object: a view of what the object holds now.
@interface NSManagedObjectOrderedSet : NSMutableOrderedSet {
    NSManagedObject *_object;
    NSString *_key;
    BOOL _primitive;
}
// A primitive view changes the object as -setPrimitiveValue:forKey: does.
- (id)initWithObject:(NSManagedObject *)object key:(NSString *)key primitive:(BOOL)primitive;
// The generated accessors: one change for what they are given.
- (void)darling_insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes;
- (void)darling_removeObjectsAtIndexes:(NSIndexSet *)indexes;
- (void)darling_replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects;
- (void)darling_addObjects:(id)objects;
- (void)darling_removeObjects:(id)objects;
@end
