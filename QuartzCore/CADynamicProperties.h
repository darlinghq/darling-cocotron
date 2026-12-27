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

// Properties that a subclass of CALayer declares and leaves @dynamic: the layer supplies their
// accessors and keeps their values with those of the keys it has no property for ("Key-Value
// Coding Extensions" in the Core Animation Programming Guide).

#import "CAKeyedCoding.h"
#import <QuartzCore/CALayer.h>

@interface CALayer (CADynamicProperties)
// Not for a property that CALayer has as well; a subclass may override the accessors.
- (BOOL) _hasDynamicPropertyForKey: (NSString *) key;
// The kind of a struct property as its @encode() string, or NULL
- (const char *) _structTypeOfDynamicPropertyForKey: (NSString *) key;
// Key-value coding for what NSObject cannot do: YES if the key was one of those
- (BOOL) _getDynamicValue: (id *) value forKey: (NSString *) key;
- (BOOL) _setDynamicValue: (id) value forKey: (NSString *) key;
- (void) _encodeDynamicProperties: (CAArchiveWriter *) writer;
- (void) _decodeDynamicProperties: (CAArchiveReader *) reader;
@end
