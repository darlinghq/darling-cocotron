// Copyright (C) 2026 Lubos Dolezel
//
// NSPredicateEditor, NSRuleEditor and NSPredicateEditorRowTemplate: the views of the row templates, the rows an editor builds from a
// predicate, and the defaults. Expected values were observed on macOS 26.7.3 and 10.14.4 through the public API (template views and their
// titles, rows built from a predicate, row height and frame).
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSObject (RuleEditorTest)
- (CGFloat) rowHeight;
- (NSInteger) nestingMode;
- (BOOL) canRemoveAllRows;
- (BOOL) isEditable;
- (NSInteger) numberOfRows;
- (NSInteger) rowTypeForRow: (NSInteger) row;
- (NSInteger) parentRowForRow: (NSInteger) row;
- (void) addRow: (id) sender;
- (void) setNestingMode: (NSInteger) mode;
- (void) setCanRemoveAllRows: (BOOL) flag;
- (void) insertRowAtIndex: (NSInteger) index withType: (NSInteger) type asSubrowOfRow: (NSInteger) parent animate: (BOOL) animate;
- (void) removeRowAtIndex: (NSInteger) index;
- (void) removeRowsAtIndexes: (NSIndexSet *) indexes includeSubrows: (BOOL) includeSubrows;
- (NSIndexSet *) selectedRowIndexes;
- (void) selectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend;
- (NSArray *) rowTemplates;
- (void) setRowTemplates: (NSArray *) templates;
- (NSArray *) templateViews;
- (NSPredicate *) predicate;
- (instancetype) initWithCompoundTypes: (NSArray *) types;
- (instancetype) initWithLeftExpressions: (NSArray *) left
            rightExpressionAttributeType: (NSUInteger) type
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options;
- (instancetype) initWithLeftExpressions: (NSArray *) left
                        rightExpressions: (NSArray *) right
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options;
@end

static int g_failures;
#define EXPECT(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } } while (0)
#define EXPECT_STR(a, b) do { NSString *_a = (a); if (![_a isEqualToString: (b)]) { fprintf(stderr, "FAIL line %d: '%s' != '%s'\n", __LINE__, [_a UTF8String], [(b) UTF8String]); g_failures++; } } while (0)

enum { kString = 700, kInt32 = 200, kBool = 800, kDate = 900 };

static NSPopUpButton *popUpAt(NSArray *views, NSUInteger i) {
    id v = i < [views count] ? [views objectAtIndex: i] : nil;
    return [v isKindOfClass: [NSPopUpButton class]] ? v : nil;
}

static NSString *at(NSArray *a, NSUInteger i) { return i < [a count] ? [a objectAtIndex: i] : @"(missing)"; }

static NSArray *titles(NSPopUpButton *p) {
    NSMutableArray *r = [NSMutableArray array];
    for (NSMenuItem *i in [p itemArray])
        [r addObject: [i title]];
    return r;
}

static id operatorTemplate(Class T, NSNumber *op, NSUInteger attr) {
    return [[[T alloc] initWithLeftExpressions: [NSArray arrayWithObject: [NSExpression expressionForKeyPath: @"name"]]
                  rightExpressionAttributeType: attr
                                      modifier: NSDirectPredicateModifier
                                     operators: [NSArray arrayWithObject: op]
                                       options: 0] autorelease];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class T = NSClassFromString(@"NSPredicateEditorRowTemplate");
        Class E = NSClassFromString(@"NSPredicateEditor");
        Class R = NSClassFromString(@"NSRuleEditor");
        NSExpression *name = [NSExpression expressionForKeyPath: @"name"];
        NSExpression *weight = [NSExpression expressionForKeyPath: @"weight"];

        // Template views.
        id compound = [[[T alloc] initWithCompoundTypes: [NSArray arrayWithObjects: [NSNumber numberWithInt: NSAndPredicateType],
                                                                                      [NSNumber numberWithInt: NSOrPredicateType],
                                                                                      [NSNumber numberWithInt: NSNotPredicateType], nil]] autorelease];
        NSArray *v = [compound templateViews];
        EXPECT([v count] == 2);
        EXPECT(popUpAt(v, 0) != nil);
        EXPECT(popUpAt(v, 1) != nil);
        NSArray *t0 = titles(popUpAt(v, 0));
        EXPECT([t0 count] == 3);
        EXPECT_STR(at(t0, 0), @"All");
        EXPECT_STR(at(t0, 1), @"Any");
        EXPECT_STR(at(t0, 2), @"None");
        EXPECT([[[popUpAt(v, 0) itemAtIndex: 0] representedObject] intValue] == NSAndPredicateType);
        EXPECT([[[popUpAt(v, 0) itemAtIndex: 2] representedObject] intValue] == NSNotPredicateType);
        NSArray *t1 = titles(popUpAt(v, 1));
        EXPECT([t1 count] == 1);
        EXPECT_STR(at(t1, 0), @"of the following are true");

        id str = [[[T alloc] initWithLeftExpressions: [NSArray arrayWithObjects: name, weight, nil]
                        rightExpressionAttributeType: kString
                                            modifier: NSDirectPredicateModifier
                                           operators: [NSArray arrayWithObjects: [NSNumber numberWithInt: NSEqualToPredicateOperatorType],
                                                                                 [NSNumber numberWithInt: NSContainsPredicateOperatorType],
                                                                                 [NSNumber numberWithInt: NSBeginsWithPredicateOperatorType], nil]
                                             options: 0] autorelease];
        v = [str templateViews];
        EXPECT([v count] == 3);
        t0 = titles(popUpAt(v, 0));
        EXPECT([t0 count] == 2);
        EXPECT_STR(at(t0, 0), @"name");
        EXPECT_STR(at(t0, 1), @"weight");
        t1 = titles(popUpAt(v, 1));
        EXPECT([t1 count] == 3);
        EXPECT_STR(at(t1, 0), @"is");
        EXPECT_STR(at(t1, 1), @"contains");
        EXPECT_STR(at(t1, 2), @"begins with");
        EXPECT([v count] == 3 && [[v objectAtIndex: 2] isKindOfClass: [NSTextField class]] && [(NSTextField *) [v objectAtIndex: 2] isEditable]);
        EXPECT([v count] == 3 && [[v objectAtIndex: 2] isKindOfClass: [NSTextField class]] &&
               [[(NSTextField *) [v objectAtIndex: 2] font] pointSize] == 11.0 &&
               [[(NSTextField *) [v objectAtIndex: 2] cell] controlSize] == NSSmallControlSize);

        struct { NSPredicateOperatorType type; const char *title; } ops[] = {
            {NSLessThanPredicateOperatorType, "is less than"}, {NSLessThanOrEqualToPredicateOperatorType, "is less than or equal to"},
            {NSGreaterThanPredicateOperatorType, "is greater than"}, {NSGreaterThanOrEqualToPredicateOperatorType, "is greater than or equal to"},
            {NSEqualToPredicateOperatorType, "is"}, {NSNotEqualToPredicateOperatorType, "is not"},
            {NSMatchesPredicateOperatorType, "matches"}, {NSLikePredicateOperatorType, "is like"},
            {NSBeginsWithPredicateOperatorType, "begins with"}, {NSEndsWithPredicateOperatorType, "ends with"},
            {NSInPredicateOperatorType, "in"}, {NSContainsPredicateOperatorType, "contains"}, {NSBetweenPredicateOperatorType, "between"},
        };
        for (size_t i = 0; i < sizeof(ops) / sizeof(ops[0]); i++) {
            id t = operatorTemplate(T, [NSNumber numberWithInt: ops[i].type], kString);
            NSArray *tv = [t templateViews];
            NSArray *got0 = titles(popUpAt(tv, 1));
            NSString *got = [got0 count] > 0 ? [got0 objectAtIndex: 0] : @"";
            if (![got isEqualToString: [NSString stringWithUTF8String: ops[i].title]]) {
                fprintf(stderr, "FAIL operator %d title '%s', expected '%s'\n", (int) ops[i].type, [got UTF8String], ops[i].title);
                g_failures++;
            }
        }

        id date = operatorTemplate(T, [NSNumber numberWithInt: NSEqualToPredicateOperatorType], kDate);
        EXPECT([[date templateViews] count] == 3 && [[[date templateViews] objectAtIndex: 2] isKindOfClass: [NSDatePicker class]]);
        id integer = operatorTemplate(T, [NSNumber numberWithInt: NSEqualToPredicateOperatorType], kInt32);
        EXPECT([[integer templateViews] count] == 3 && [[[integer templateViews] objectAtIndex: 2] isKindOfClass: [NSTextField class]]);

        id fixed = [[[T alloc] initWithLeftExpressions: [NSArray arrayWithObject: name]
                                      rightExpressions: [NSArray arrayWithObjects: [NSExpression expressionForConstantValue: @"doc"],
                                                                                   [NSExpression expressionForConstantValue: @"group"], nil]
                                              modifier: NSDirectPredicateModifier
                                             operators: [NSArray arrayWithObject: [NSNumber numberWithInt: NSEqualToPredicateOperatorType]]
                                               options: 0] autorelease];
        v = [fixed templateViews];
        EXPECT([v count] == 3);
        EXPECT(popUpAt(v, 2) != nil);
        t0 = titles(popUpAt(v, 2));
        EXPECT([t0 count] == 2);
        EXPECT_STR(at(t0, 0), @"doc");
        EXPECT_STR(at(t0, 1), @"group");

        // Defaults.
        id editor = [[[E alloc] initWithFrame: NSMakeRect(0, 0, 500, 100)] autorelease];
        EXPECT([editor rowHeight] == 32.0);
        EXPECT([editor nestingMode] == 2);
        EXPECT([editor isEditable]);
        EXPECT([editor canRemoveAllRows]);
        EXPECT([editor numberOfRows] == 0);
        id plain = [[[R alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)] autorelease];
        EXPECT([plain rowHeight] == 32.0);
        EXPECT([plain nestingMode] == 2);

        // Rows built from a predicate.
        id intT = [[[T alloc] initWithLeftExpressions: [NSArray arrayWithObject: weight]
                         rightExpressionAttributeType: kInt32
                                             modifier: NSDirectPredicateModifier
                                            operators: [NSArray arrayWithObjects: [NSNumber numberWithInt: NSEqualToPredicateOperatorType],
                                                                                  [NSNumber numberWithInt: NSLessThanPredicateOperatorType], nil]
                                              options: 0] autorelease];
        [editor setRowTemplates: [NSArray arrayWithObjects: compound, str, intT, nil]];
        NSPredicate *simple = [NSPredicate predicateWithFormat: @"name == 'x'"];
        [editor setObjectValue: simple];
        EXPECT([editor numberOfRows] == 1);
        EXPECT([editor rowTypeForRow: 0] == 0);
        EXPECT([editor parentRowForRow: 0] == -1);
        EXPECT([[editor predicate] isEqual: simple]);

        NSPredicate *both = [NSCompoundPredicate andPredicateWithSubpredicates:
                [NSArray arrayWithObjects: [NSPredicate predicateWithFormat: @"name == 'x'"], [NSPredicate predicateWithFormat: @"weight < 5"], nil]];
        [editor setObjectValue: both];
        EXPECT([editor numberOfRows] == 3);
        EXPECT([editor rowTypeForRow: 0] == 1);
        EXPECT([editor rowTypeForRow: 1] == 0);
        EXPECT([editor rowTypeForRow: 2] == 0);
        EXPECT([editor parentRowForRow: 0] == -1);
        EXPECT([editor parentRowForRow: 1] == 0);
        EXPECT([editor parentRowForRow: 2] == 0);
        EXPECT([[editor predicate] isEqual: both]);
        EXPECT([editor intrinsicContentSize].height == 96.0);
        EXPECT([editor frame].size.height == 96.0);

        [editor setObjectValue: nil];
        EXPECT([editor numberOfRows] == 0);
        EXPECT([editor predicate] == nil);

        // addRow: in the compound nesting mode makes a compound row first, then adds simple rows at the end of the first compound row.
        [editor addRow: nil];
        EXPECT([editor numberOfRows] == 2);
        EXPECT([editor rowTypeForRow: 0] == 1);
        EXPECT([editor rowTypeForRow: 1] == 0);
        EXPECT([editor parentRowForRow: 1] == 0);
        [editor addRow: nil];
        EXPECT([editor numberOfRows] == 3);
        EXPECT([editor parentRowForRow: 2] == 0);

        // A top-level row goes between the subtrees of the other top-level rows; a subrow stays inside its parent's.
        [editor setObjectValue: both];
        [editor insertRowAtIndex: 1 withType: 0 asSubrowOfRow: -1 animate: NO];
        EXPECT([editor numberOfRows] == 4);
        EXPECT([editor parentRowForRow: 1] == 0);
        EXPECT([editor parentRowForRow: 2] == 0);
        EXPECT([editor parentRowForRow: 3] == -1);
        [editor setObjectValue: both];
        [editor insertRowAtIndex: 0 withType: 0 asSubrowOfRow: -1 animate: NO];
        EXPECT([editor numberOfRows] == 4);
        EXPECT([editor rowTypeForRow: 0] == 0);
        EXPECT([editor parentRowForRow: 0] == -1);
        EXPECT([editor rowTypeForRow: 1] == 1);
        EXPECT([editor parentRowForRow: 2] == 1);
        [editor setObjectValue: both];
        [editor insertRowAtIndex: 2 withType: 0 asSubrowOfRow: 0 animate: NO];
        EXPECT([editor numberOfRows] == 4);
        EXPECT([editor parentRowForRow: 2] == 0);
        EXPECT([editor parentRowForRow: 3] == 0);

        // Removing the rows of a compound row without its subrows moves them up; selected rows follow their rows. Programmatic removal
        // ignores canRemoveAllRows.
        [editor setObjectValue: both];
        [editor selectRowIndexes: [NSIndexSet indexSetWithIndex: 2] byExtendingSelection: NO];
        [editor removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: 0] includeSubrows: NO];
        EXPECT([editor numberOfRows] == 2);
        EXPECT([editor parentRowForRow: 0] == -1);
        EXPECT([editor parentRowForRow: 1] == -1);
        EXPECT([editor rowTypeForRow: 0] == 0);
        EXPECT([[editor selectedRowIndexes] count] == 1 && [[editor selectedRowIndexes] containsIndex: 1]);
        [editor setCanRemoveAllRows: NO];
        [editor removeRowAtIndex: 1];
        [editor removeRowAtIndex: 0];
        EXPECT([editor numberOfRows] == 0);
        [editor setCanRemoveAllRows: YES];

        // The single nesting mode holds one row.
        [editor setNestingMode: 0];
        [editor addRow: nil];
        [editor addRow: nil];
        EXPECT([editor numberOfRows] == 1);
        EXPECT([editor rowTypeForRow: 0] == 0);
        EXPECT([editor parentRowForRow: 0] == -1);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
