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

#import <CoreData/NSBatchDeleteRequest.h>
#import <CoreData/NSBatchInsertRequest.h>
#import <CoreData/NSBatchUpdateRequest.h>
#import <CoreData/NSCoreDataAdditions.h>
#import <CoreData/NSFetchRequest.h>

@class NSManagedObjectModel;

@interface NSBatchDeleteRequest (DarlingExecution)
- (NSArray *) _objectIDs;
@end

@interface NSBatchUpdateRequest (DarlingExecution)
- (NSEntityDescription *) _entityIfKnown;
@end

@interface NSBatchDeleteResult (DarlingExecution)
- (instancetype) _initWithResult: (id) result type: (NSBatchDeleteRequestResultType) type;
@end

@interface NSBatchUpdateResult (DarlingExecution)
- (instancetype) _initWithResult: (id) result type: (NSBatchUpdateRequestResultType) type;
@end

@interface NSBatchInsertRequest (DarlingExecution)
- (NSEntityDescription *) _entityIfKnown;
@end

@interface NSBatchInsertResult (DarlingExecution)
- (instancetype) _initWithResult: (id) result type: (NSBatchInsertRequestResultType) type;
@end

@interface NSPersistentStoreRequest (DarlingExecution)
// A context with this model executes the request: one made from an entity name knows its entity from now on.
- (void) _wasUsedWithModel: (NSManagedObjectModel *) model;
@end

@interface NSAsynchronousFetchRequest (DarlingExecution)
// The result comes filled in, or is filled in on the queue of the context, which then calls the completion block.
- (NSAsynchronousFetchResult *) _executeInContext: (NSManagedObjectContext *) context error: (NSError **) error;
+ (NSAsynchronousFetchResult *) _resultOfFetch: (NSFetchRequest *) fetch
                                     inContext: (NSManagedObjectContext *) context
                                         error: (NSError **) error;
@end
