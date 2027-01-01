/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <CoreData/NSMergeConflict.h>
#import "NSManagedObject-Private.h"

@implementation NSMergeConflict

@synthesize sourceObject = _sourceObject;
@synthesize objectSnapshot = _objectSnapshot;
@synthesize cachedSnapshot = _cachedSnapshot;
@synthesize persistedSnapshot = _persistedSnapshot;
@synthesize newVersionNumber = _newVersionNumber;
@synthesize oldVersionNumber = _oldVersionNumber;

- (instancetype)initWithSource:(NSManagedObject *)source
                    newVersion:(NSUInteger)newVersion
                    oldVersion:(NSUInteger)oldVersion
                cachedSnapshot:(NSDictionary *)cachedSnapshot
             persistedSnapshot:(NSDictionary *)persistedSnapshot
{
    if ((self = [super init])) {
        _sourceObject = [source retain];
        _objectSnapshot = [[source _objectSnapshot] retain];
        _cachedSnapshot = [cachedSnapshot copy];
        _persistedSnapshot = [persistedSnapshot copy];
        _newVersionNumber = newVersion;
        _oldVersionNumber = oldVersion;
    }
    return self;
}

- (void)dealloc {
    [_sourceObject release];
    [_objectSnapshot release];
    [_cachedSnapshot release];
    [_persistedSnapshot release];
    [super dealloc];
}

@end
