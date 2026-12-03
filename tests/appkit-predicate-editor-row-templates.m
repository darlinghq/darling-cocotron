// Copyright (C) 2026 fr4nck
//
// NSPredicateEditorRowTemplate and NSPredicateEditor's rowTemplates. The class was a placeholder without any of its initializers; DEVONthink
// makes row templates in a subclass (-initWithLeftExpressions:rightExpressionAttributeType:modifier:operators:options:) while its search editor
// loads, and the missing initializer raised unrecognized selector, which aborted the search editor. The documented part, checked here: the three
// initializers keep what they are given and the accessors answer it; matchForPredicate: tells a predicate the template can show from one it
// cannot; a compound template makes a compound predicate of its first type; an editor keeps its row templates. GUESS (marked in the source, not
// confirmed on a Mac): the match score is 1 or 0, and there are no template views.
// Build: clang -fobjc-arc -framework AppKit appkit-predicate-editor-row-templates.m
// Not covered: the views of a template and the rows of an editor, which need a rule editor.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

// -options is declared with other result types elsewhere, so it is called with its own prototype
#define OPTIONS(o) (((NSUInteger (*)(id, SEL))objc_msgSend)((o), @selector(options)))

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The SDK headers of the build do not declare these two classes, so they are reached by name, and their methods are declared on NSObject.
@interface NSObject (RowTemplateTest)
- (instancetype)initWithLeftExpressions:(NSArray *)left rightExpressionAttributeType:(NSUInteger)type modifier:(NSComparisonPredicateModifier)modifier
                              operators:(NSArray *)operators options:(NSUInteger)options;
- (instancetype)initWithLeftExpressions:(NSArray *)left rightExpressions:(NSArray *)right modifier:(NSComparisonPredicateModifier)modifier
                              operators:(NSArray *)operators options:(NSUInteger)options;
- (instancetype)initWithCompoundTypes:(NSArray *)types;
- (double)matchForPredicate:(NSPredicate *)predicate;
- (NSArray *)templateViews;
- (void)setPredicate:(NSPredicate *)predicate;
- (NSPredicate *)predicateWithSubpredicates:(NSArray *)subpredicates;
- (NSArray *)displayableSubpredicatesOfPredicate:(NSPredicate *)predicate;
- (NSArray *)leftExpressions;
- (NSArray *)rightExpressions;
- (NSUInteger)rightExpressionAttributeType;
- (NSComparisonPredicateModifier)modifier;
- (NSArray *)operators;
- (NSArray *)compoundTypes;
- (NSArray *)rowTemplates;
- (void)setRowTemplates:(NSArray *)templates;
@end

int main(void) {
    @autoreleasepool {
        Class templateClass = NSClassFromString(@"NSPredicateEditorRowTemplate");
        Class editorClass = NSClassFromString(@"NSPredicateEditor");
        CHECK(templateClass != Nil && editorClass != Nil);
        // an application's template is a subclass, made here at run time, as DEVONthink's is
        Class mine = objc_allocateClassPair(templateClass, "MyTemplate", 0);
        objc_registerClassPair(mine);
        NSMutableArray *left = [NSMutableArray array];
        for (NSString *k in @[ @"name", @"comment" ]) [left addObject:[NSExpression expressionForKeyPath:k]];
        id t = [[mine alloc] initWithLeftExpressions:left rightExpressionAttributeType:700 modifier:NSDirectPredicateModifier
                                           operators:@[ @(NSContainsPredicateOperatorType), @(NSEqualToPredicateOperatorType) ]
                                             options:NSCaseInsensitivePredicateOption];
        CHECK(t != nil);
        CHECK([[t leftExpressions] count] == 2);
        CHECK([t rightExpressionAttributeType] == 700);
        CHECK([t modifier] == NSDirectPredicateModifier);
        CHECK([[t operators] count] == 2);
        CHECK(OPTIONS(t) == NSCaseInsensitivePredicateOption);
        CHECK([t rightExpressions] == nil && [t compoundTypes] == nil);

        NSPredicate *good = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"name"]
                                                               rightExpression:[NSExpression expressionForConstantValue:@"x"]
                                                                      modifier:NSDirectPredicateModifier type:NSContainsPredicateOperatorType
                                                                       options:NSCaseInsensitivePredicateOption];
        NSPredicate *wrongKey = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"size"]
                                                                   rightExpression:[NSExpression expressionForConstantValue:@"x"]
                                                                          modifier:NSDirectPredicateModifier type:NSContainsPredicateOperatorType
                                                                           options:0];
        NSPredicate *wrongOperator = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"name"]
                                                                        rightExpression:[NSExpression expressionForConstantValue:@"x"]
                                                                               modifier:NSDirectPredicateModifier type:NSLessThanPredicateOperatorType
                                                                                options:0];
        CHECK([t matchForPredicate:good] > 0);
        CHECK([t matchForPredicate:wrongKey] == 0);
        CHECK([t matchForPredicate:wrongOperator] == 0);
        CHECK([t matchForPredicate:[NSCompoundPredicate andPredicateWithSubpredicates:@[ good ]]] == 0);

        // the second initializer keeps its right expressions, and only a predicate with one of them matches
        id fixed = [[templateClass alloc]
            initWithLeftExpressions:@[ [NSExpression expressionForKeyPath:@"kind"] ]
                   rightExpressions:@[ [NSExpression expressionForConstantValue:@"PDF"] ]
                           modifier:NSDirectPredicateModifier operators:@[ @(NSEqualToPredicateOperatorType) ] options:0];
        CHECK([[fixed rightExpressions] count] == 1);
        NSPredicate *pdf = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"kind"]
                                                              rightExpression:[NSExpression expressionForConstantValue:@"PDF"]
                                                                     modifier:NSDirectPredicateModifier type:NSEqualToPredicateOperatorType options:0];
        NSPredicate *png = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"kind"]
                                                              rightExpression:[NSExpression expressionForConstantValue:@"PNG"]
                                                                     modifier:NSDirectPredicateModifier type:NSEqualToPredicateOperatorType options:0];
        CHECK([fixed matchForPredicate:pdf] > 0);
        CHECK([fixed matchForPredicate:png] == 0);

        // a compound template
        id compound = [[templateClass alloc] initWithCompoundTypes:@[ @(NSOrPredicateType), @(NSAndPredicateType) ]];
        CHECK([[compound compoundTypes] count] == 2);
        NSPredicate *either = [NSCompoundPredicate orPredicateWithSubpredicates:@[ good, pdf ]];
        CHECK([compound matchForPredicate:either] > 0);
        CHECK([compound matchForPredicate:good] == 0);
        NSArray *subs = [compound displayableSubpredicatesOfPredicate:either];
        CHECK([subs count] == 2);
        NSPredicate *built = [compound predicateWithSubpredicates:subs];
        CHECK([built isKindOfClass:[NSCompoundPredicate class]]);
        CHECK([(NSCompoundPredicate *)built compoundPredicateType] == NSOrPredicateType);
        CHECK([[(NSCompoundPredicate *)built subpredicates] count] == 2);
        CHECK([t displayableSubpredicatesOfPredicate:good] == nil);

        // a comparison template answers the predicate it was given
        [t setPredicate:good];
        CHECK([t predicateWithSubpredicates:nil] == good);
        CHECK([[t templateViews] count] == 0);

        // an editor keeps its row templates
        id editor = [[editorClass alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        CHECK([[editor rowTemplates] count] == 0);
        [editor setRowTemplates:@[ t, compound ]];
        CHECK([[editor rowTemplates] count] == 2 && [[editor rowTemplates] objectAtIndex:0] == t);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
