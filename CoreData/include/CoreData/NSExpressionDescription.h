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

#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSPropertyDescription.h>

@class NSExpression;

// A property of a fetch request that is computed from an expression, for fetches that return dictionaries.
@interface NSExpressionDescription : NSPropertyDescription {
    NSExpression *_expression;
    NSAttributeType _expressionResultType;
}

@property(nonatomic, retain) NSExpression *expression;
@property(nonatomic) NSAttributeType expressionResultType;

@end
