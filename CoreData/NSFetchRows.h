/* Copyright (C) 2026 Lubos Dolezel

This file is part of Darling.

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

// Matching and ordering a fetch on the values a store has of its rows, without managed objects.

@class NSAtomicStoreCacheNode, NSEntityDescription, NSManagedObjectID, NSPredicate, NSSortDescriptor, NSMutableSet;

// One row as predicates and sort descriptors see it: it answers the keys of the entity's stored properties. Two rows,
// and rows made of an ID alone to stand for a constant, are equal when their object IDs are.
@interface DarlingRow : NSObject <NSCopying> {
    NSAtomicStoreCacheNode *_node;
    NSManagedObjectID *_objectID;
}
- (instancetype) initWithNode: (NSAtomicStoreCacheNode *) node objectID: (NSManagedObjectID *) objectID;
- (NSManagedObjectID *) objectID;
@end

// Whether rows of the entity tell all the predicate, or the descriptor, asks about. The entities whose rows are reached
// through a relationship are added to reached.
BOOL DarlingRowsCanMatch(NSPredicate *predicate, NSEntityDescription *entity, NSMutableSet *reached);
BOOL DarlingRowsCanSort(NSSortDescriptor *descriptor, NSEntityDescription *entity, NSMutableSet *reached);

// The predicate with rows in place of the managed objects and object IDs it compares with.
NSPredicate *DarlingRowPredicate(NSPredicate *predicate);

// Whether the expression is the key path objectID, or ends in it: what it is compared with are object IDs.
BOOL DarlingExpressionGivesObjectIDs(NSExpression *expression);
