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

#import "NSSQLitePersistentStore.h"

@class NSArray, NSEntityDescription, NSPredicate;

@interface NSSQLitePersistentStore (DarlingFetch)
// collations and missing indexes, once the database is known to be this model's store
- (void) _prepareForFetches;
// The IDs of the matching rows in order, or nil when SQL would not answer the request as matching the rows does.
- (NSArray *) _objectIDsOfEntity: (NSEntityDescription *) requested subentities: (BOOL) subentities
                      predicate: (NSPredicate *) predicate sortDescriptors: (NSArray *) descriptors
                         offset: (NSUInteger) offset limit: (NSUInteger) limit;
@end
