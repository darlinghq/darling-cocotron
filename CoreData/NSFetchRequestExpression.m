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

#import <CoreData/NSFetchRequestExpression.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectContext.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

@implementation NSFetchRequestExpression

@synthesize requestExpression = _requestExpression;
@synthesize contextExpression = _contextExpression;
@synthesize countOnlyRequest = _countOnlyRequest;

+ (NSExpression *) expressionForFetch: (NSExpression *) fetch context: (NSExpression *) context countOnly: (BOOL) countOnly {
    NSFetchRequestExpression *expression = [[self alloc] initWithExpressionType: NSFetchRequestExpressionType];

    expression->_requestExpression = [fetch retain];
    expression->_contextExpression = [context retain];
    expression->_countOnlyRequest = countOnly;
    return [expression autorelease];
}

- (void) dealloc {
    [_requestExpression release];
    [_contextExpression release];
    [super dealloc];
}

- (id) expressionValueWithObject: (id) object context: (NSMutableDictionary *) bindings {
    id request = [_requestExpression expressionValueWithObject: object context: bindings];
    id context = [_contextExpression expressionValueWithObject: object context: bindings];

    if (request == nil || context == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"A fetch request expression needs both a request and a context, "
                            "but at least one of them evaluated to nil."];
    if (![request isKindOfClass: [NSFetchRequest class]])
        [NSException raise: NSInvalidArgumentException
                    format: @"Only a fetch request can be run here, and the expression gave %@.", request];
    if (!_countOnlyRequest)
        return [context executeFetchRequest: request error: NULL];
    NSUInteger count = [context countForFetchRequest: request error: NULL];

    return count == NSNotFound ? nil : [NSNumber numberWithUnsignedInteger: count];
}

- (NSString *) predicateFormat {
    return [NSString stringWithFormat: @"FETCH(%@, %@, %@)", _requestExpression, _contextExpression,
                                       _countOnlyRequest ? @"YES" : @"NO"];
}

- (BOOL) isEqual: (id) other {
    if (![other isKindOfClass: [NSFetchRequestExpression class]])
        return NO;
    NSFetchRequestExpression *expression = other;

    return _countOnlyRequest == expression->_countOnlyRequest
            && [_requestExpression isEqual: expression->_requestExpression]
            && [_contextExpression isEqual: expression->_contextExpression];
}

- (NSUInteger) hash {
    return [_requestExpression hash] ^ [_contextExpression hash] ^ _countOnlyRequest;
}

// immutable
- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeObject: _requestExpression forKey: @"DarlingRequestExpression"];
    [coder encodeObject: _contextExpression forKey: @"DarlingContextExpression"];
    [coder encodeBool: _countOnlyRequest forKey: @"DarlingCountOnly"];
}

- (id) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        _requestExpression = [[coder decodeObjectOfClass: [NSExpression class] forKey: @"DarlingRequestExpression"] retain];
        _contextExpression = [[coder decodeObjectOfClass: [NSExpression class] forKey: @"DarlingContextExpression"] retain];
        _countOnlyRequest = [coder decodeBoolForKey: @"DarlingCountOnly"];
    }
    return self;
}

@end
