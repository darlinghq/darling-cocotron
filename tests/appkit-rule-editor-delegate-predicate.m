// CFLAGS: -framework AppKit
// Copyright (C) 2027 Lubos Dolezel
//
// NSRuleEditor rows described by a delegate: the criteria new rows take, and the predicates made from
// -ruleEditor:predicatePartsForCriterion:withDisplayValue:inRow:. The expected values are those of the same calls
// on macOS 10.14.4 and 26.7.3. No window and no events.
// Usage: appkit-rule-editor-delegate-predicate (no arguments). Prints FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

// Simple rows: field, operator, value. Compound rows: all, any or none.
@interface Delegate : NSObject <NSRuleEditorDelegate>
@end

@implementation Delegate
- (NSArray *) childrenOf: (id) c type: (NSRuleEditorRowType) t {
    if (c == nil)
        return t == NSRuleEditorRowTypeCompound ? @[@"all", @"any", @"none"] : @[@"name", @"size", @"odd"];
    if ([c isEqual: @"name"])
        return @[@"is", @"contains", @"custom"];
    if ([c isEqual: @"size"])
        return @[@"gt"];
    if ([c isEqual: @"odd"])
        return @[@"nothing"];
    if ([@[@"is", @"contains", @"custom", @"gt"] containsObject: c])
        return @[@"value"];
    return @[];
}
- (NSInteger) ruleEditor: (NSRuleEditor *) e numberOfChildrenForCriterion: (id) c withRowType: (NSRuleEditorRowType) t {
    return [[self childrenOf: c type: t] count];
}
- (id) ruleEditor: (NSRuleEditor *) e child: (NSInteger) i forCriterion: (id) c withRowType: (NSRuleEditorRowType) t {
    return [[self childrenOf: c type: t] objectAtIndex: i];
}
- (id) ruleEditor: (NSRuleEditor *) e displayValueForCriterion: (id) c inRow: (NSInteger) r {
    if ([c isEqual: @"value"]) {
        NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 22)] autorelease];
        [field setStringValue: @"v"];
        return field;
    }
    return c;
}
- (NSDictionary *) ruleEditor: (NSRuleEditor *) e predicatePartsForCriterion: (id) c withDisplayValue: (id) v inRow: (NSInteger) r {
    if ([c isEqual: @"all"])
        return @{NSRuleEditorPredicateCompoundType: @(NSAndPredicateType)};
    if ([c isEqual: @"any"])
        return @{NSRuleEditorPredicateCompoundType: @(NSOrPredicateType)};
    if ([c isEqual: @"none"])
        return @{NSRuleEditorPredicateCompoundType: @(NSNotPredicateType)};
    if ([c isEqual: @"name"] || [c isEqual: @"size"])
        return @{NSRuleEditorPredicateLeftExpression: [NSExpression expressionForKeyPath: c]};
    if ([c isEqual: @"is"])
        return @{NSRuleEditorPredicateOperatorType: @(NSEqualToPredicateOperatorType)};
    if ([c isEqual: @"contains"])
        return @{NSRuleEditorPredicateOperatorType: @(NSContainsPredicateOperatorType),
                 NSRuleEditorPredicateOptions: @(NSCaseInsensitivePredicateOption)};
    if ([c isEqual: @"custom"])
        return @{NSRuleEditorPredicateCustomSelector: @"isEqualToString:",
                 NSRuleEditorPredicateOperatorType: @(NSEqualToPredicateOperatorType)};
    if ([c isEqual: @"gt"])
        return @{NSRuleEditorPredicateOperatorType: @(NSGreaterThanPredicateOperatorType)};
    if ([c isEqual: @"value"])
        return @{NSRuleEditorPredicateRightExpression: [NSExpression expressionForConstantValue: [v stringValue]]};
    return nil;
}
@end

static NSExpression *path(NSString *name) { return [NSExpression expressionForKeyPath: name]; }
static NSExpression *v(void) { return [NSExpression expressionForConstantValue: @"v"]; }
static NSPredicate *compare(NSString *name, NSPredicateOperatorType type, NSUInteger options) {
    return [NSComparisonPredicate predicateWithLeftExpression: path(name) rightExpression: v()
                                                     modifier: NSDirectPredicateModifier type: type options: options];
}
static BOOL same(NSPredicate *a, NSPredicate *b) {
    return a != nil && [[a description] isEqualToString: [b description]];
}
static NSString *criteria(NSRuleEditor *e, NSInteger row) {
    return [[e criteriaForRow: row] componentsJoinedByString: @" "];
}
static void set(NSRuleEditor *e, NSInteger row, NSArray *c) {
    NSMutableArray *values = [NSMutableArray array];
    for (id criterion in c)
        [values addObject: [[e delegate] ruleEditor: e displayValueForCriterion: criterion inRow: row]];
    [e setCriteria: c andDisplayValues: values forRowAtIndex: row];
    [e reloadPredicate];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate alloc] init];
        NSRuleEditor *e = [[NSRuleEditor alloc] initWithFrame: NSMakeRect(0, 0, 500, 100)];
        [e setDelegate: delegate];
        CHECK([e predicate] == nil);

        [e addRow: nil];
        CHECK([e numberOfRows] == 2);
        CHECK([criteria(e, 0) isEqualToString: @"all"]);
        CHECK([criteria(e, 1) isEqualToString: @"name is value"]);
        CHECK([[e displayValuesForRow: 1] count] == 3);
        CHECK([[[e displayValuesForRow: 1] objectAtIndex: 2] isKindOfClass: [NSTextField class]]);
        CHECK(same([e predicateForRow: 1], compare(@"name", NSEqualToPredicateOperatorType, 0)));
        CHECK(same([e predicate], compare(@"name", NSEqualToPredicateOperatorType, 0)));

        [e addRow: nil];
        [e addRow: nil];
        [e addRow: nil];
        CHECK([criteria(e, 2) isEqualToString: @"size gt value"]);
        CHECK([criteria(e, 3) isEqualToString: @"odd nothing"]);
        CHECK([criteria(e, 4) isEqualToString: @"name contains value"]);
        // a row without complete parts leaves its compound row, and the editor, without a predicate
        CHECK([e predicateForRow: 3] == nil);
        CHECK([e predicateForRow: 0] == nil);
        CHECK([e predicate] == nil);

        [e removeRowAtIndex: 4];
        [e removeRowAtIndex: 3];
        NSArray *both = @[compare(@"name", NSEqualToPredicateOperatorType, 0), compare(@"size", NSGreaterThanPredicateOperatorType, 0)];
        CHECK(same([e predicate], [NSCompoundPredicate andPredicateWithSubpredicates: both]));
        set(e, 0, @[@"any"]);
        CHECK(same([e predicate], [NSCompoundPredicate orPredicateWithSubpredicates: both]));
        set(e, 0, @[@"none"]);
        CHECK(same([e predicate], [NSCompoundPredicate notPredicateWithSubpredicate: [NSCompoundPredicate orPredicateWithSubpredicates: both]]));
        set(e, 1, @[@"name", @"custom", @"value"]);
        CHECK(same([e predicateForRow: 1], [NSComparisonPredicate predicateWithLeftExpression: path(@"name")
                                                                             rightExpression: v()
                                                                              customSelector: @selector(isEqualToString:)]));

        // an empty compound row has a predicate of its own, the editor holding only that has none
        [e removeRowAtIndex: 2];
        [e removeRowAtIndex: 1];
        set(e, 0, @[@"all"]);
        CHECK(same([e predicateForRow: 0], [NSPredicate predicateWithValue: YES]));
        CHECK([e predicate] == nil);
        set(e, 0, @[@"any"]);
        CHECK(same([e predicateForRow: 0], [NSPredicate predicateWithValue: NO]));

        // several top-level rows: any of them
        NSRuleEditor *two = [[NSRuleEditor alloc] initWithFrame: NSMakeRect(0, 0, 500, 100)];
        [two setDelegate: delegate];
        [two insertRowAtIndex: 0 withType: NSRuleEditorRowTypeSimple asSubrowOfRow: -1 animate: NO];
        [two insertRowAtIndex: 1 withType: NSRuleEditorRowTypeSimple asSubrowOfRow: -1 animate: NO];
        CHECK(same([two predicate], [NSCompoundPredicate orPredicateWithSubpredicates: both]));
        [two release];
        [e release];
        [delegate release];
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures ? 1 : 0;
}
