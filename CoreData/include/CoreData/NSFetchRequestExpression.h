/*
 This file is part of Darling.

 Copyright (C) 2025 Darling Developers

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

#import <Foundation/NSExpression.h>

static const NSExpressionType NSFetchRequestExpressionType = (NSExpressionType) 50;

// The result of a fetch request run in a context, both given by expressions: the objects, or their count.
@interface NSFetchRequestExpression : NSExpression {
    NSExpression *_requestExpression;
    NSExpression *_contextExpression;
    BOOL _countOnlyRequest;
}

+ (NSExpression *) expressionForFetch: (NSExpression *) fetch context: (NSExpression *) context countOnly: (BOOL) countOnly;

@property(readonly, retain) NSExpression *requestExpression;
@property(readonly, retain) NSExpression *contextExpression;
@property(readonly, getter=isCountOnlyRequest) BOOL countOnlyRequest;

@end
