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

#import <CoreData/NSExpressionDescription.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSExpression.h>
#import "NSPropertyDescription-Private.h"

@implementation NSExpressionDescription

@synthesize expression = _expression;
@synthesize expressionResultType = _expressionResultType;

- initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder])) {
        _expression = [[coder decodeObjectForKey: @"DarlingExpression"] retain];
        _expressionResultType = [coder decodeIntegerForKey: @"DarlingExpressionResultType"];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [self _encodePropertyWithCoder: coder];
    [coder encodeObject: _expression forKey: @"DarlingExpression"];
    [coder encodeInteger: _expressionResultType forKey: @"DarlingExpressionResultType"];
}

- (id) copyWithZone: (NSZone *) zone {
    NSExpressionDescription *copy = [[[self class] allocWithZone: zone] init];
    [copy setName: [self name]];
    [copy setOptional: [self isOptional]];
    [copy setTransient: [self isTransient]];
    [copy setUserInfo: [self userInfo]];
    [copy setValidationPredicates: [self validationPredicates]
         withValidationWarnings: [self validationWarnings]];
    copy->_expression = [_expression retain];
    copy->_expressionResultType = _expressionResultType;
    return copy;
}

- (void)_takeValuesFrom:(NSPropertyDescription *)property {
    [super _takeValuesFrom: property];
    NSExpressionDescription *source = (NSExpressionDescription *) property;
    self.expression = source.expression;
    _expressionResultType = source->_expressionResultType;
}

- (void) dealloc {
    [_expression release];
    [super dealloc];
}

@end
