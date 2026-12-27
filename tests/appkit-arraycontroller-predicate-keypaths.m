// Copyright (C) 2026 Darling developers
//
// -[NSArrayController _addKeyPathsFromPredicate:toSet:] adds to the set the key paths that stand directly on either
// side of a comparison, through compound predicates, and ignores everything else without an exception.
// Provenance: black-box run of these calls on macOS 26.7.3 (public runtime, output sets only); the three
// hand-built cases ran there as format strings.
// Built without ARC:
//   clang -fno-objc-arc -framework AppKit appkit-arraycontroller-predicate-keypaths.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, name) do { \
        BOOL ok = (c); \
        printf("%s %s\n", ok ? "PASS" : "FAIL", [name UTF8String]); \
        failures += !ok; \
    } while (0)

@interface NSObject (PredicateKeyPaths)
- (void) _addKeyPathsFromPredicate: (id) predicate toSet: (id) set;
@end

// The set starts with "before", so every case also checks that entries are added, not replaced.
static void checkKeyPaths(id controller, NSString *title, id predicate, NSArray *added) {
    NSMutableSet *set = [NSMutableSet setWithObject: @"before"];
    NSMutableSet *expected = [NSMutableSet setWithObject: @"before"];
    [expected addObjectsFromArray: added];
    @try {
        [controller _addKeyPathsFromPredicate: predicate toSet: set];
        CHECK([set isEqualToSet: expected],
              ([NSString stringWithFormat: @"%@: {%@}", title, [[set allObjects] componentsJoinedByString: @", "]]));
    } @catch (NSException *e) {
        CHECK(NO, ([NSString stringWithFormat: @"%@: %@", title, [e name]]));
    }
}

static NSPredicate *comparison(NSExpression *left, NSPredicateOperatorType type, NSExpression *right) {
    return [NSComparisonPredicate predicateWithLeftExpression: left
                                              rightExpression: right
                                                     modifier: NSDirectPredicateModifier
                                                         type: type
                                                      options: 0];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    SEL selector = @selector(_addKeyPathsFromPredicate:toSet:);
    Class classes[] = {[NSArrayController class], [NSTreeController class], [NSObjectController class],
                       [NSController class], [NSObject class]};
    for (int i = 0; i < 5; i++) {
        CHECK([classes[i] instancesRespondToSelector: selector] == (i == 0) && ![classes[i] respondsToSelector: selector],
              ([NSString stringWithFormat: @"%@ instances=%d class=0", NSStringFromClass(classes[i]), i == 0]));
    }

    NSArrayController *controller = [[[NSArrayController alloc] init] autorelease];
    struct {
        NSString *format;
        NSString *keyPaths; // separated by spaces
    } cases[] = {
        {@"name == 'a'", @"name"},
        {@"'a' == name", @"name"},
        {@"a.b.c == 1", @"a.b.c"},
        {@"name == other", @"name other"},
        {@"NOT (x == 1)", @"x"},
        {@"x == 1 AND (y == 2 OR z.w == 3)", @"x y z.w"},
        {@"SELF == 'a'", @""},
        {@"SELF.name == 'a'", @"name"},
        {@"ANY children.name == 'a'", @"children.name"},
        {@"ALL children.age > 3", @"children.age"},
        {@"children.@count == 2", @"children.@count"},
        {@"children.@avg.age > 1", @"children.@avg.age"},
        {@"age BETWEEN {1, 2}", @"age"},
        {@"name IN {'a', 'b'}", @"name"},
        {@"name CONTAINS[cd] 'x'", @"name"},
        {@"age + weight > 3", @""},
        {@"uppercase(name) == 'A'", @""},
        {@"SUBQUERY(children, $x, $x.age > 3).@count > 0", @""},
        {@"age > $limit", @"age"},
        {@"children[0] == 'a'", @""},
        {@"children[FIRST].name == 'a'", @""},
        {@"deleted == nil", @"deleted"},
        {@"TRUEPREDICATE", @""},
        {@"FALSEPREDICATE", @""},
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        NSPredicate *predicate = nil;
        @try {
            predicate = [NSPredicate predicateWithFormat: cases[i].format];
        } @catch (NSException *e) {
        }
        // A nil predicate would satisfy every case that expects nothing.
        if (predicate == nil) {
            CHECK(NO, ([NSString stringWithFormat: @"%@: format not accepted", cases[i].format]));
            continue;
        }
        NSArray *added = [cases[i].keyPaths length] ? [cases[i].keyPaths componentsSeparatedByString: @" "]
                                                    : [NSArray array];
        checkKeyPaths(controller, cases[i].format, predicate, added);
    }

    NSArray *none = [NSArray array];
    // Built by hand: our predicate parser does not take these formats yet.
    NSExpression *name = [NSExpression expressionForKeyPath: @"name"];
    NSExpression *three = [NSExpression expressionForConstantValue: [NSNumber numberWithInt: 3]];
    checkKeyPaths(controller, @"name IN {first, second}",
                  comparison(name, NSInPredicateOperatorType, [NSExpression expressionForAggregate:
                          [NSArray arrayWithObjects: [NSExpression expressionForKeyPath: @"first"],
                                                     [NSExpression expressionForKeyPath: @"second"], nil]]),
                  [NSArray arrayWithObject: @"name"]);
    checkKeyPaths(controller, @"FUNCTION(name, 'length') == 3",
                  comparison([NSExpression expressionForFunction: name selectorName: @"length" arguments: none],
                             NSEqualToPredicateOperatorType, three),
                  none);
    NSExpression *ternary = [NSExpression
            expressionForConditional: comparison([NSExpression expressionForKeyPath: @"flag"], NSEqualToPredicateOperatorType,
                                                 [NSExpression expressionForConstantValue: [NSNumber numberWithInt: 1]])
                      trueExpression: [NSExpression expressionForKeyPath: @"one"]
                     falseExpression: [NSExpression expressionForKeyPath: @"two"]];
    checkKeyPaths(controller, @"TERNARY(flag == 1, one, two) == 3",
                  comparison(ternary, NSEqualToPredicateOperatorType, three), none);
    checkKeyPaths(controller, @"block predicate",
          [NSPredicate predicateWithBlock: ^BOOL(id object, NSDictionary *bindings) { return YES; }], none);
    checkKeyPaths(controller, @"nil predicate", nil, none);
    checkKeyPaths(controller, @"not a predicate", @"text", none);

    BOOL fine = [controller respondsToSelector: selector];
    if (fine) {
        @try {
            [controller _addKeyPathsFromPredicate: [NSPredicate predicateWithFormat: @"a == 1"] toSet: nil];
        } @catch (NSException *e) {
            fine = NO;
        }
    }
    CHECK(fine, @"nil set: fine");

    [pool release];
    printf("appkit-arraycontroller-predicate-keypaths: %s (%d failures)\n",
           failures ? "FAIL" : "PASS", failures);
    return failures ? 1 : 0;
}
