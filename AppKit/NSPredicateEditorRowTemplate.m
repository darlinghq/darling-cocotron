#import <AppKit/NSPredicateEditorRowTemplate.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCompoundPredicate.h>
#import <Foundation/NSExpression.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSNumber.h>

// A row template describes the rows of a predicate editor that it can show: a comparison template the left expressions, the operators, the
// modifier, the options and either the right expressions or the attribute type of a free right-hand value; a compound template the compound
// types. This class keeps that description and matches predicates against it. It builds no views: there is no rule editor to show them in, so
// -templateViews answers an empty array. GUESS (not confirmed on a Mac, the documented part is the description): a predicate matches with the
// score 1, and 0 when it does not.
@implementation NSPredicateEditorRowTemplate

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [super init];
}

- (instancetype) initWithLeftExpressions: (NSArray *) leftExpressions
            rightExpressionAttributeType: (NSUInteger) attributeType
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options {
    if ((self = [super init])) {
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions = [leftExpressions copy];
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressionAttributeType = attributeType;
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_modifier = modifier;
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators = [operators copy];
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_options = options;
    }
    return self;
}

- (instancetype) initWithLeftExpressions: (NSArray *) leftExpressions
                        rightExpressions: (NSArray *) rightExpressions
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options {
    if ((self = [self initWithLeftExpressions: leftExpressions
                 rightExpressionAttributeType: 0
                                     modifier: modifier
                                    operators: operators
                                      options: options]))
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions = [rightExpressions copy];
    return self;
}

- (instancetype) initWithCompoundTypes: (NSArray *) compoundTypes {
    if ((self = [super init]))
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes = [compoundTypes copy];
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPredicateEditorRowTemplate, self)) {
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate release];
    }
    NS_EXTRA_FREE(NSPredicateEditorRowTemplate, self);
    [super dealloc];
}

- (NSArray *) leftExpressions {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions;
}

- (NSArray *) rightExpressions {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions;
}

- (NSUInteger) rightExpressionAttributeType {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressionAttributeType;
}

- (NSComparisonPredicateModifier) modifier {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_modifier;
}

- (NSArray *) operators {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators;
}

- (NSUInteger) options {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_options;
}

- (NSArray *) compoundTypes {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes;
}

- (double) matchForPredicate: (NSPredicate *) predicate {
    NSArray *compoundTypes = [self compoundTypes];
    if (compoundTypes != nil) {
        if (![predicate isKindOfClass: [NSCompoundPredicate class]])
            return 0;
        NSNumber *type = [NSNumber numberWithUnsignedInteger: [(NSCompoundPredicate *) predicate compoundPredicateType]];
        return [compoundTypes containsObject: type] ? 1 : 0;
    }
    if (![predicate isKindOfClass: [NSComparisonPredicate class]])
        return 0;
    NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;
    if ([comparison comparisonPredicateModifier] != [self modifier])
        return 0;
    if (![[self leftExpressions] containsObject: [comparison leftExpression]])
        return 0;
    NSNumber *op = [NSNumber numberWithUnsignedInteger: [comparison predicateOperatorType]];
    if (![[self operators] containsObject: op])
        return 0;
    NSArray *rights = [self rightExpressions];
    if (rights != nil && ![rights containsObject: [comparison rightExpression]])
        return 0;
    return 1;
}

// No rule editor shows the row, so there are no views to hand out.
- (NSArray *) templateViews {
    return [NSArray array];
}

- (void) setPredicate: (NSPredicate *) predicate {
    predicate = [predicate retain];
    [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate release];
    NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate = predicate;
}

- (NSPredicate *) predicateWithSubpredicates: (NSArray *) subpredicates {
    NSArray *compoundTypes = [self compoundTypes];
    if (compoundTypes != nil) {
        NSCompoundPredicateType type = [compoundTypes count] > 0 ? (NSCompoundPredicateType) [[compoundTypes objectAtIndex: 0] unsignedIntegerValue]
                                                                  : NSAndPredicateType;
        return [[[NSCompoundPredicate alloc] initWithType: type subpredicates: subpredicates ? subpredicates : [NSArray array]] autorelease];
    }
    // the predicate the row was last given: no field of a view holds another value
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate;
}

- (NSArray *) displayableSubpredicatesOfPredicate: (NSPredicate *) predicate {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]])
        return [(NSCompoundPredicate *) predicate subpredicates];
    return nil;
}

@end
